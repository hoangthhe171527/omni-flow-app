import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/json.dart';
import '../../inventory/inventory.dart';
import '../domain/order_list.dart';
import '../domain/order_units.dart';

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
      cancelled: o.str('status') == 'cancelled',
      payments: o.mapList('payments').map(OrderPayment.fromJson).toList(),
      units: data.mapList('units').map(OrderUnit.fromJson).toList(),
    );
  }

  /// Danh sách đơn (`GET /orders`), mới nhất trước. API lọc mỗi khoá một giá
  /// trị nên "Cần thu" (chưa thu + thu một phần) lọc ở app trên trang này.
  /// Một TRANG đơn (`GET /orders`, mới nhất trước; server cắt `per_page`
  /// ở 100). Trước 27/11/2026 app chỉ gọi trang đầu 100 đơn và không tải
  /// thêm: đơn thứ 101 trở đi không bao giờ hiện ở "Tất cả".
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
