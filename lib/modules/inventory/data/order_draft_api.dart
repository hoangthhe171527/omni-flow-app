import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../domain/order_draft.dart';

final orderDraftApiProvider = Provider<OrderDraftApi>(
  (ref) => OrderDraftApi(ref.watch(apiClientProvider)),
);

/// Đơn đang soạn của người đang đăng nhập (`/order-draft`).
class OrderDraftApi {
  OrderDraftApi(this._api);

  final ApiClient _api;
  static const _path = '/order-draft';

  Future<OrderDraft> get() async =>
      OrderDraft.fromJson((await _api.get(_path)).object);

  /// Ghi cả giỏ. [rev] cũ hơn máy chủ → 409 `ORDER_DRAFT_MOVED`.
  Future<OrderDraft> put(int rev, DraftFields fields) async =>
      OrderDraft.fromJson(
        (await _api.put(_path, body: {'rev': rev, ...fields.toJson()})).object,
      );

  Future<OrderDraft> clear() async =>
      OrderDraft.fromJson((await _api.delete(_path)).object);

  /// Tạo đơn từ giỏ: mỗi nhóm hàng một đơn. Khoá chống gửi lặp do
  /// [ApiClient.post] gắn.
  Future<List<DraftPlacedOrder>> place(
    int rev, {
    String? owner,
    Map<String, int?>? lineWarranties,
  }) async {
    final res = await _api.post(
      '$_path/place',
      body: {
        'rev': rev,
        if (owner != null && owner.isNotEmpty) 'owner': owner,
        if (lineWarranties != null && lineWarranties.isNotEmpty)
          'line_warranties': lineWarranties,
      },
    );
    final rows = res.raw.mapList('orders');
    return [
      for (final o in rows.isEmpty ? [res.object] : rows) draftPlacedOrder(o),
    ];
  }

  /// Đưa báo giá vào giỏ. Giỏ đang có hàng mà chưa [replace] → 409
  /// `ORDER_DRAFT_IN_USE`.
  Future<OrderDraft> fromQuote(String quoteId, {bool replace = false}) async =>
      OrderDraft.fromJson(
        (await _api.post(
          '/quotes/${Uri.encodeComponent(quoteId)}/to-draft',
          body: {if (replace) 'replace': true},
        )).object,
      );
}

/// Thân 409 của giỏ: giỏ hiện tại và đơn đã tạo (nếu có).
typedef DraftConflict = ({OrderDraft data, List<DraftPlacedOrder> orders});

const draftInUse = 'ORDER_DRAFT_IN_USE';

DraftConflict? draftConflict(Object e) {
  if (e is! RequestRejectedException || e.code != '409') return null;
  if (!(e.reason?.startsWith('ORDER_DRAFT_') ?? false)) return null;
  final data = e.data;
  if (data is! Map) return null;
  return (
    data: OrderDraft.fromJson(data.cast<String, dynamic>()),
    orders: [for (final o in e.body.mapList('orders')) draftPlacedOrder(o)],
  );
}
