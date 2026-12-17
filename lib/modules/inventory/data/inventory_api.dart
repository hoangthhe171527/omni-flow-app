import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/json.dart';
import '../../customers/customers.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart';
import '../domain/sell_lines.dart';

final inventoryApiProvider = Provider<InventoryApi>((ref) {
  return InventoryApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  );
});

/// Số của lệnh gỡ một cây khỏi đơn (omni-flow-docs/api/kho-moi/03): bản xem trước
/// `GET /orders/{id}/units/{unitId}/removal` hoặc `meta` của lệnh gỡ.
/// [blocked] = câu chặn của server (cùng câu 422), null = gỡ được.
typedef OrderUnitRemoval = ({
  double price,
  double valueBefore,
  double valueAfter,
  double paid,
  double deposit,
  bool depositOverValue,
  String? blocked,
});

OrderUnitRemoval _removal(Map<String, dynamic> m) {
  final removed = m['removed'] is Map
      ? (m['removed'] as Map).cast<String, dynamic>()
      : const <String, dynamic>{};
  final blocked = m['blocked'] is Map
      ? (m['blocked'] as Map).cast<String, dynamic>().str('message')
      : null;
  return (
    price: removed.dbl('price') ?? 0,
    valueBefore: m.dbl('value_before') ?? 0,
    valueAfter: m.dbl('value_after') ?? 0,
    paid: m.dbl('paid') ?? 0,
    deposit: m.dbl('deposit') ?? 0,
    depositOverValue: m['deposit_over_value'] == true,
    blocked: blocked,
  );
}

/// Đơn vừa tạo (mỗi lô một đơn) và cảnh báo giá. `waiting` = chờ duyệt.
typedef PlacedOrders = ({
  List<({String id, String code, bool waiting})> orders,
  List<PriceWarning> warnings,
});

/// Phần bán của Kho: tạo đơn (`POST /orders`), thêm hàng vào đơn đang mở,
/// lưu báo giá, gỡ cây khỏi đơn, tài khoản nhận cọc, đơn còn mở của khách + tìm / tạo nhanh khách.
/// Danh sách, chi tiết và ghi thu đơn ở `orders/data/orders_api.dart`; Kho
/// mới (`/kho/*`) ở `kho_api.dart`. Kho cũ (`/inventory/*`) đã gỡ ngày
/// 03/12/2026 — client này không gọi đường dẫn nào của nó. Đường dẫn tương
/// đối với `/api/v1`.
///
/// Thân gửi dựng ở `sell_lines.dart`, đúng tên khoá của controller API.
class InventoryApi {
  InventoryApi(this._api, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _api;

  /// Khoá chống gửi lặp của lệnh Bán (`POST /orders/from-units`, middleware
  /// `idempotency` từ API #277): một khoá cho một lượt gửi.
  final IdempotencyKeys _keys;

  static String _e(String id) => Uri.encodeComponent(id);

  /// Tài khoản nhận tiền của Sổ chi phí cho đơn (`GET /orders/money-accounts`,
  /// quyền ghi đơn hoặc ghi thu): cọc của đơn mới, hoàn tiền khi huỷ.
  Future<List<MoneyAccount>> orderMoneyAccounts() async {
    final res = await _api.get('/orders/money-accounts');
    return res.list.map(MoneyAccount.fromJson).toList();
  }

  // ---------------- bán ----------------

  /// Tạo đơn (`POST /orders`, Bản Chính đợt 2): một cửa cho cây, hàng mới,
  /// đặt trước theo lô và dòng khác. Hàng của nhiều lô thì máy chủ tách mỗi lô
  /// một đơn; người không có `orders.approve` tạo ra đơn Chờ duyệt.
  Future<PlacedOrders> placeOrder(PlaceOrderDraft draft) async {
    final res = await _postOnce('/orders', draft.toJson());
    final rows = switch (res.raw['orders']) {
      final List<dynamic> l => [
        for (final o in l.whereType<Map<String, dynamic>>()) o,
      ],
      _ => const <Map<String, dynamic>>[],
    };
    return (
      orders: [
        for (final o in rows.isEmpty ? [res.object] : rows)
          (
            id: o.strOr('id', ''),
            code: o.str('code') ?? o.strOr('id', ''),
            waiting: o.str('status') == 'new',
          ),
      ],
      warnings: _warnings(res.object),
    );
  }

  /// Thêm hàng vào đơn đang mở (`POST /orders/from-units` kèm `order_id`).
  /// Trả cảnh báo giá (dưới sàn / dưới vốn, câu 39 + 41): không chặn.
  Future<List<PriceWarning>> addToOrder(AppendOrderDraft draft) async =>
      _warnings((await _postOnce('/orders/from-units', draft.toJson())).object);

  static List<PriceWarning> _warnings(Map<String, dynamic> o) =>
      o.mapList('price_warnings').map(PriceWarning.fromJson).toList();

  /// Một khoá cho một lượt gửi: bấm lại khi lượt trước chưa có câu trả lời
  /// (mất mạng, 409 đang xử lý) dùng chung khoá — không tạo hai đơn.
  Future<ApiEnvelope> _postOnce(String path, Map<String, Object?> body) =>
      _keys.run(
        IdempotencyKeys.signature('POST', path, body),
        (headers) => _api.send('POST', path, body: body, headers: headers),
      );

  /// Xem trước lệnh gỡ một cây khỏi đơn — không ghi (hộp xác nhận).
  Future<OrderUnitRemoval> orderUnitRemoval(
    String orderId,
    String unitId,
  ) async {
    final res = await _api.get(
      '/orders/${_e(orderId)}/units/${_e(unitId)}/removal',
    );
    return _removal(res.object);
  }

  /// Gỡ một cây khỏi đơn còn sống: `DELETE /orders/{id}/units/{unitId}`
  /// (quyền `orders.write` + `inventory.reserve`). Cây về Còn bán, giá trị đơn
  /// giảm đúng giá dòng; 422 mang câu của server (thu vượt, cây đã giao…).
  Future<OrderUnitRemoval> removeFromOrder(
    String orderId,
    String unitId,
  ) async {
    final res = await _api.delete('/orders/${_e(orderId)}/units/${_e(unitId)}');
    final meta = res.raw['meta'];
    return _removal(
      meta is Map ? meta.cast<String, dynamic>() : const <String, dynamic>{},
    );
  }

  /// Trạng thái đơn đã đóng với việc thêm hàng (`OrderLifecycle::isOpen` của
  /// API): đã giao, hoàn tất, huỷ, gộp. Đơn cũ `awaiting`/`partial` vẫn mở.
  static const _closedOrderStatuses = {
    'delivered',
    'completed',
    'cancelled',
    'merged',
  };

  /// Đơn còn mở (chưa giao, chưa huỷ) của một khách.
  Future<List<OpenOrder>> openOrders(String customerId) async {
    final res = await _api.get(
      '/orders',
      query: {'customer_id': customerId, 'per_page': 20},
    );
    return [
      for (final o in res.list)
        if (!_closedOrderStatuses.contains(o.str('status')))
          OpenOrder(
            id: o.strOr('id', ''),
            code: o.str('code') ?? o.strOr('id', ''),
            value: o.dbl('value') ?? 0,
          ),
    ];
  }

  /// Công nợ + hạn mức của khách (`GET /customers/{id}/summary`): `debt`
  /// (thiếu thì `outstanding`), `credit_limit` (null / 0 = không giới hạn).
  Future<({int debt, int? limit})> customerCredit(String customerId) async {
    final o = (await _api.get('/customers/${_e(customerId)}/summary')).object;
    return (
      debt: (o.dbl('debt') ?? o.dbl('outstanding') ?? 0).round(),
      limit: o.dbl('credit_limit')?.round(),
    );
  }

  /// "Lưu thành báo giá" (`POST /quotes`): số do máy chủ cấp (`BG-0001`).
  Future<({String id, String no})> createQuote(QuoteDraft draft) async {
    final o = (await _postOnce('/quotes', draft.toJson())).object;
    return (id: o.strOr('id', ''), no: o.strOr('quote_no', ''));
  }

  /// Dòng của một cây trong đơn (`GET /orders/{id}` → `lines[]`): id dòng +
  /// cờ Nguyên kiện, và đơn còn mở không. null = cây không có dòng trong đơn.
  Future<({String lineId, bool intact, bool open})?> orderUnitLine(
    String orderId,
    String unitId,
  ) async {
    final o = (await _api.get('/orders/${_e(orderId)}')).object;
    final open = !_closedOrderStatuses.contains(o.str('status'));
    for (final l in o.mapList('lines')) {
      if (l.str('kind') == 'unit' && l.str('unit_id') == unitId) {
        return (
          lineId: l.strOr('id', ''),
          intact: l['intact'] == true,
          open: open,
        );
      }
    }
    return null;
  }

  /// Bật / tắt Nguyên kiện một dòng cây (`PATCH /orders/{id}/lines/{lineId}
  /// /intact`, quyền `kho.write`): giao ngay, không vào xưởng.
  Future<void> setLineIntact(String orderId, String lineId, bool intact) =>
      _api.patch(
        '/orders/${_e(orderId)}/lines/${_e(lineId)}/intact',
        body: {'intact': intact},
      );

  /// Tìm khách theo tên / SĐT (`GET /customers?search=`).
  Future<List<InventoryCustomer>> searchCustomers(String search) async {
    final res = await _api.get(
      '/customers',
      query: {'search': search.trim(), 'page': 1, 'per_page': 6},
    );
    return [
      for (final row in res.list)
        if (Customer.fromJson(row) case final c)
          InventoryCustomer(
            id: c.id,
            name: c.name,
            phone: c.phone,
            priceTier: row.str('price_tier'),
          ),
    ];
  }

  /// Khách đã có SĐT này (`GET /customers/check-duplicate`) — null nếu chưa
  /// có hoặc hồ sơ thuộc người khác (không mở được).
  Future<InventoryCustomer?> customerByPhone(String phone) async {
    if (InventoryFormat.digits(phone).length < 6) return null;
    final res = await _api.get(
      '/customers/check-duplicate',
      query: {'phone': phone.trim()},
    );
    final data = res.data;
    final match = data is List
        ? (data.isEmpty ? null : (data.first as Map).cast<String, dynamic>())
        : res.object;
    if (match == null || match.isEmpty || match['in_scope'] == false) {
      return null;
    }
    final id = match.str('id');
    if (id == null) return null;
    return InventoryCustomer(
      id: id,
      name: match.str('display_name') ?? match.strOr('legal_name', 'Khách'),
      phone: match.strOr('primary_contact_phone', phone.trim()),
    );
  }

  /// Tạo nhanh khách lẻ (`POST /customers`, `DIRECT_CLIENT`).
  Future<InventoryCustomer> createCustomer({
    required String name,
    String? phone,
  }) async {
    final n = name.trim();
    final p = phone?.trim() ?? '';
    final res = await _api.post(
      '/customers',
      body: {
        'legal_name': n,
        'display_name': n,
        'customer_type': 'DIRECT_CLIENT',
        'primary_contact_name': n,
        if (p.isNotEmpty) 'primary_contact_phone': p,
      },
    );
    final c = Customer.fromJson(res.object);
    return InventoryCustomer(
      id: c.id,
      name: c.name.isEmpty ? n : c.name,
      phone: c.phone.isEmpty ? p : c.phone,
    );
  }
}
