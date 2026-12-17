import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/json.dart';
import '../domain/inventory_models.dart';
import '../domain/presale.dart';
import '../domain/price_warning.dart';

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

/// Phần bán của Kho: thêm hàng vào đơn đang mở, lưu báo giá, gỡ cây khỏi đơn,
/// tài khoản nhận cọc, lô còn mở bán trước. Đơn đang soạn ở
/// `order_draft_api.dart`; danh sách, chi tiết và ghi thu đơn ở
/// `orders/data/orders_api.dart`; Kho mới (`/kho/*`) ở `kho_api.dart`.
class InventoryApi {
  InventoryApi(this._api, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _api;

  /// Khoá chống gửi lặp: một khoá cho một lượt gửi.
  final IdempotencyKeys _keys;

  static String _e(String id) => Uri.encodeComponent(id);

  /// Tài khoản nhận tiền của Sổ chi phí cho đơn (`GET /orders/money-accounts`,
  /// quyền ghi đơn hoặc ghi thu): cọc của đơn mới, hoàn tiền khi huỷ.
  Future<List<MoneyAccount>> orderMoneyAccounts() async {
    final res = await _api.get('/orders/money-accounts');
    return res.list.map(MoneyAccount.fromJson).toList();
  }

  // ---------------- bán ----------------

  /// Hàng của lô chưa về còn bán trước được.
  Future<List<PresaleLot>> presaleLots() async =>
      PresaleLot.parse((await _api.get('/sales/preorders')).object);

  /// Thêm hàng vào đơn đang mở (`POST /orders/from-units` kèm `order_id`, thân
  /// `appendOrderBody`). Trả cảnh báo giá: không chặn.
  Future<List<PriceWarning>> addToOrder(Map<String, Object?> body) async =>
      (await _postOnce(
        '/orders/from-units',
        body,
      )).object.mapList('price_warnings').map(PriceWarning.fromJson).toList();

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

  /// "Lưu thành báo giá" (`POST /quotes`, thân `quoteFromDraft`): số do máy
  /// chủ cấp (`BG-0001`).
  Future<({String id, String no})> createQuote(
    Map<String, Object?> body,
  ) async {
    final o = (await _postOnce('/quotes', body)).object;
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
}
