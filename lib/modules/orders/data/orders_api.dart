import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/json.dart';
import '../../inventory/inventory.dart';
import '../domain/order_list.dart';
import '../domain/order_units.dart';
import '../domain/preorders.dart';

final ordersApiProvider = Provider<OrdersApi>((ref) {
  return OrdersApi(ref.watch(apiClientProvider));
});

/// Client `/orders/*` của app: danh sách, chi tiết theo cây, ghi thu. Tách
/// khỏi `InventoryApi` ngày 29/11/2026; tạo đơn từ cây (`POST
/// /orders/from-units`) vẫn nằm ở Kho vì nó đi từ màn bán của Kho.
class OrdersApi {
  OrdersApi(this._api);

  final ApiClient _api;

  static String _e(String id) => Uri.encodeComponent(id);

  /// Chi tiết đơn theo cây (TNP_DON_HANG_THEO_CAY §4.1): `GET /orders/{id}`
  /// (mã, khách, giá trị, đã thu) + `GET /orders/{id}/units` (cây theo nhóm).
  Future<OrderUnits> orderUnits(String orderId) async {
    final id = _e(orderId);
    final (order, units) = await (
      _api.get('/orders/$id'),
      _api.get('/orders/$id/units'),
    ).wait;
    final o = order.object;
    final data = units.object;
    return OrderUnits(
      code: o.str('code') ?? orderId,
      customerName: o.str('customer_name') ?? '',
      value: o.dbl('value') ?? 0,
      paid: o.dbl('paid') ?? 0,
      status: OrderStatus.parse(o['status']),
      payStatus: OrderPayStatus.parse(o['pay_status']),
      payments: o.mapList('payments').map(OrderPayment.fromJson).toList(),
      units: data.mapList('units').map(OrderUnit.fromJson).toList(),
      deliverOn: _ymd(o['deliver_on']),
      deliveredOn: _ymd(o['delivered_on']),
      ownerName: o.str('owner_name'),
      kept: switch (o['cancel_settlement']) {
        {'kept': final num k} => k.toDouble(),
        _ => 0,
      },
    );
  }

  /// Đơn đặt trước (`GET /sales/preorders`, Đợt 5 câu 36): đơn còn hàng chưa
  /// về, gom theo lô + lô còn mở bán trước.
  Future<Preorders> preorders() async =>
      Preorders.fromJson((await _api.get('/sales/preorders')).object);

  static DateTime? _ymd(Object? raw) =>
      raw is String && raw.isNotEmpty ? DateTime.tryParse(raw) : null;

  /// Danh sách đơn (`GET /orders`), mới nhất trước. API lọc mỗi khoá một giá
  /// trị nên "Cần thu" (chưa thu + thu một phần) lọc ở app trên trang này.
  /// Một TRANG đơn (`GET /orders`, mới nhất trước; server cắt `per_page`
  /// ở 100). Trước 27/11/2026 app chỉ gọi trang đầu 100 đơn và không tải
  /// thêm: đơn thứ 101 trở đi không bao giờ hiện ở "Tất cả".
  ///
  /// `with_units=1` (câu 15): mỗi đơn kèm `units_progress` — số cây x/y và
  /// "Sẵn sàng giao" (suy) cho dòng danh sách.
  Future<Paged<OrderRow>> listOrders({
    String? search,
    String? status,
    int page = 1,
    int perPage = 50,
  }) async {
    final res = await _api.get(
      '/orders',
      query: {
        'search': search,
        'status': status,
        'page': page,
        'per_page': perPage,
        'with_units': 1,
      },
    );
    final items = res.list.map(OrderRow.fromJson).toList();
    return Paged(
      items: items,
      // API cũ không gửi `pagination`: coi là trang cuối, không lặp mãi.
      pagination:
          res.pagination ??
          ApiPagination(
            currentPage: page,
            lastPage: page,
            perPage: perPage,
            total: items.length,
          ),
    );
  }

  /// Tổng còn phải thu và số đơn chờ thu (`GET /orders/summary`).
  Future<OrdersDue> ordersDue() async {
    final s = (await _api.get('/orders/summary')).object;
    return (
      outstanding:
          s.dbl('outstanding') ??
          ((s.dbl('total_value') ?? 0) - (s.dbl('total_paid') ?? 0)),
      awaiting: s.intOr('awaiting_payment'),
      // Cần giao = Đã chốt (gồm Sẵn sàng giao — không gửi `split_ready`).
      toDeliver: switch (s['by_status']) {
        {'processing': final num n} => n.toInt(),
        _ => s.intOr('processing'),
      },
    );
  }

  /// Sửa đơn: `PUT /orders/{id}` — đổi trạng thái (Chốt, Đã giao, Mở lại,
  /// Huỷ + [settlement]) hoặc hẹn giao. App chỉ gửi trạng thái trong
  /// `OrderStatus.wire` (không bao giờ `awaiting` / `partial`); sai thứ tự,
  /// cây chưa giữ / chưa về → 422 mang câu của server.
  Future<void> update(
    String orderId, {
    OrderStatus? status,
    OrderSettlement? settlement,
    DateTime? deliverOn,
    bool clearDeliverOn = false,
  }) async {
    await _api.put(
      '/orders/${_e(orderId)}',
      body: {
        'status': ?status?.wire,
        if (settlement != null) 'settlement': settlement.toJson(),
        if (deliverOn != null)
          'deliver_on': InventoryFormat.isoDay(deliverOn)
        else if (clearDeliverOn)
          'deliver_on': null,
      },
    );
  }

  /// Ghi một đợt thu: `POST /orders/{id}/payments` (như web).
  Future<void> recordPayment(
    String orderId, {
    required int amount,
    required DateTime paidAt,
    required PaymentMethod method,
    String? note,
  }) async {
    await _api.post(
      '/orders/${_e(orderId)}/payments',
      body: {
        'amount': amount,
        'paid_at': InventoryFormat.isoDay(paidAt),
        'method': method.wire,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
  }
}
