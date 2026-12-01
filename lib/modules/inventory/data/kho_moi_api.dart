import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../domain/kho_moi_models.dart';

final khoMoiApiProvider = Provider<KhoMoiApi>((ref) {
  return KhoMoiApi(ref.watch(apiClientProvider));
});

/// Một trang cây của `GET /kho/units` (`meta: {total, page, per_page}`).
typedef KhoUnitPage = ({List<KhoUnit> items, int total, int page});

/// Client `/kho/*` của app (capability `kho`, cờ `kho_moi`, quyền `kho.*`) —
/// cùng đường dẫn và tên khoá với web `src/modules/kho/application/kho-api.ts`.
/// Bán / Đặt trước vẫn qua `POST /orders/from-units` (InventoryApi.sell), như
/// web `sales-stock.ts`.
class KhoMoiApi {
  KhoMoiApi(this._api);

  final ApiClient _api;

  /// Trần `per_page` của API (`KhoStockController::units`).
  static const maxPerPage = 100;

  static String _e(String id) => Uri.encodeComponent(id);

  static String? _q(String? q) {
    final t = q?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  Future<KhoMeta> meta() async =>
      KhoMeta.fromJson((await _api.get('/kho/meta')).object);

  /// Một trang cây theo phân đoạn (`tab`: available · reserved · …).
  Future<KhoUnitPage> units({
    required String tab,
    String? q,
    String? kindId,
    KhoWork? work,
    int page = 1,
    int perPage = maxPerPage,
  }) async {
    final res = await _api.get(
      '/kho/units',
      query: {
        'tab': tab,
        'q': _q(q),
        'kind_id': kindId,
        'work': work?.name,
        'page': page,
        'per_page': perPage,
      },
    );
    final meta = res.raw['meta'] is Map
        ? (res.raw['meta'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final items = res.list.map(KhoUnit.fromJson).toList();
    return (
      items: items,
      total: meta.intOr('total', items.length),
      page: meta.intOr('page', page),
    );
  }

  Future<KhoUnitSummary> unitSummary({
    String? q,
    String? kindId,
    KhoWork? work,
  }) async => KhoUnitSummary.fromJson(
    (await _api.get(
      '/kho/units/summary',
      query: {'q': _q(q), 'kind_id': kindId, 'work': work?.name},
    )).object,
  );

  Future<KhoUnitDetail> unit(String id) async =>
      KhoUnitDetail.fromJson((await _api.get('/kho/units/${_e(id)}')).object);

  /// Hàng mới (danh sách có trần 2.000 mã ở server).
  Future<List<KhoItem>> items({String? q, String? kindId}) async {
    final res = await _api.get(
      '/kho/items',
      query: {'q': _q(q), 'kind_id': kindId},
    );
    return res.list.map(KhoItem.fromJson).toList();
  }

  // ---------------- kiểm kê ----------------

  /// Phiếu kiểm kê mới nhất trước (`GET /kho/docs?type=KK`, bỏ phiếu huỷ).
  Future<List<KhoCount>> counts() async {
    final res = await _api.get(
      '/kho/docs',
      query: {'type': 'KK', 'page': 1, 'per_page': 20},
    );
    return [
      for (final d in res.list.map(KhoCount.fromJson))
        if (d.status != 'cancelled') d,
    ];
  }

  Future<KhoCount> count(String id) async =>
      KhoCount.fromJson((await _api.get('/kho/docs/${_e(id)}')).object);

  /// Mở phiếu kiểm cho một kho (null = kho mặc định). Mỗi kho một phiếu đang
  /// kiểm — API trả 422 nếu đã có.
  Future<KhoCount> openCount({String? warehouseId}) async => KhoCount.fromJson(
    (await _api.post(
      '/kho/counts',
      body: {'warehouse_id': warehouseId},
    )).object,
  );

  Future<KhoScan> scan(String countId, String serial) async {
    final d = (await _api.post(
      '/kho/counts/${_e(countId)}/scan',
      body: {'serial': serial.trim()},
    )).object;
    final line = d.child('line');
    final unit = d.child('unit');
    return (
      result: switch (d.str('result')) {
        'found' => KhoScanResult.found,
        'not_in_list' => KhoScanResult.notInList,
        _ => KhoScanResult.unknown,
      },
      name: line.str('name') ?? unit.str('model'),
      warehouseId: unit.str('warehouse_id'),
    );
  }

  /// Đánh dấu tay một cây (`r`: ok · miss · null) hoặc ghi số đếm hàng mới.
  Future<KhoCount> updateCount(
    String countId, {
    Map<String, KhoCountMark>? marks,
    Map<String, int?>? counted,
  }) async => KhoCount.fromJson(
    (await _api.put(
      '/kho/counts/${_e(countId)}',
      body: {
        if (marks != null)
          'lines': [
            for (final e in marks.entries)
              {
                'unit_id': e.key,
                'r': switch (e.value) {
                  KhoCountMark.seen => 'ok',
                  KhoCountMark.missing => 'miss',
                  KhoCountMark.pending => null,
                },
              },
          ],
        if (counted != null)
          'qty_lines': [
            for (final e in counted.entries) {'item_id': e.key, 'cnt': e.value},
          ],
      },
    )).object,
  );

  /// Hoàn tất: cây chưa kiểm thành "Không thấy" (chờ duyệt trên web), hàng
  /// mới lệch ghi chênh lệch.
  Future<KhoCount> completeCount(String countId) async => KhoCount.fromJson(
    (await _api.post('/kho/counts/${_e(countId)}/complete')).object,
  );
}
