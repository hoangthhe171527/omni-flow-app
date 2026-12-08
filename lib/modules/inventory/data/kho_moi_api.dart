import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../domain/kho_adjust_models.dart';
import '../domain/kho_catalog.dart';
import '../domain/kho_files.dart';
import '../domain/kho_inbound.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_moi_models.dart';
import '../domain/kho_out.dart';
import '../domain/kho_report_models.dart';
import '../domain/kho_reports.dart';
import '../domain/kho_stock.dart';
import '../domain/kho_stock_import.dart';
import '../domain/kho_suppliers.dart';
import '../domain/kho_transfer.dart';

final khoMoiApiProvider = Provider<KhoMoiApi>((ref) {
  return KhoMoiApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  );
});

/// Một trang cây của `GET /kho/units` (`meta: {total, page, per_page}`).
typedef KhoUnitPage = ({List<KhoUnit> items, int total, int page});

/// Client `/kho/*` của app (capability `kho`, quyền `kho.*`) —
/// cùng đường dẫn và tên khoá với web `src/modules/kho/application/kho-api.ts`.
/// Bán / Đặt trước vẫn qua `POST /orders/from-units` (InventoryApi.sell), như
/// web `sales-stock.ts`.
class KhoMoiApi {
  KhoMoiApi(this._api, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _api;

  /// Khoá chống gửi lặp cho route có middleware `idempotency` (NCC, chuyển
  /// kho, chốt giá vốn).
  final IdempotencyKeys _keys;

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
    String? supplierId,
    String? warehouseId,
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
        // Đợt 4 (KH-30): cây của lô / phiếu mua của một NCC.
        'supplier_id': ?supplierId,
        // KHO-5: cây của một kho (lập phiếu điều chỉnh).
        'warehouse_id': ?warehouseId,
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
    String? supplierId,
  }) async => KhoUnitSummary.fromJson(
    (await _api.get(
      '/kho/units/summary',
      query: {
        'q': _q(q),
        'kind_id': kindId,
        'work': work?.name,
        'supplier_id': ?supplierId,
      },
    )).object,
  );

  // ---------------- Tồn kho (KHO-1) ----------------

  /// Một trang cây của màn Tồn kho theo [query] (phân đoạn, lọc, sắp xếp —
  /// `KhoStockController::units`).
  Future<KhoUnitPage> stockUnits(
    KhoStockQuery query, {
    int page = 1,
    int perPage = maxPerPage,
  }) async {
    final res = await _api.get(
      '/kho/units',
      query: {...query.listParams(), 'page': page, 'per_page': perPage},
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

  /// Ô số + số trên phân đoạn theo lọc của [query] (không theo phân đoạn).
  Future<KhoUnitSummary> stockSummary(KhoStockQuery query) async =>
      KhoUnitSummary.fromJson(
        (await _api.get(
          '/kho/units/summary',
          query: query.filterParams(),
        )).object,
      );

  /// Giá trị khác nhau của một cột trong các cây khớp lọc (`GET
  /// /kho/units/values`, K-04b) — `value` null = ô trống.
  Future<List<KhoUnitValue>> unitValues(
    KhoValueField field,
    KhoStockQuery query,
  ) async {
    final res = await _api.get(
      '/kho/units/values',
      query: {
        'field': field.wire,
        'tab': query.tab.wire,
        ...query.filterParams(),
      },
    );
    return [
      for (final r in res.list)
        (value: r.str('value'), count: r.intOr('count')),
    ];
  }

  /// Bật / tắt Dành bán lẻ cho nhiều cây (`POST /kho/units-retail`,
  /// `kho.write`, ≤ 500 id). Cây đang giữ cho đơn API bỏ qua. Trả số cây đã
  /// đổi.
  Future<int> setRetail(List<String> ids, bool on) async {
    final res = await _api.post(
      '/kho/units-retail',
      body: {'ids': ids, 'retail_only': on},
    );
    return res.object.intOr('changed');
  }

  Future<KhoUnitDetail> unit(String id) async =>
      KhoUnitDetail.fromJson((await _api.get('/kho/units/${_e(id)}')).object);

  /// Hàng mới (danh sách có trần 2.000 mã ở server).
  Future<List<KhoItem>> items({
    String? q,
    String? kindId,
    String? warehouseId,
  }) async {
    final res = await _api.get(
      '/kho/items',
      query: {'q': _q(q), 'kind_id': kindId, 'warehouse_id': warehouseId},
    );
    return res.list.map(KhoItem.fromJson).toList();
  }

  // ---------------- Hàng mới đủ như web (KHO-3) ----------------

  /// Một mã hàng mới kèm sổ (`GET /kho/items/{id}`, `kho.read`).
  Future<KhoItemDetail> item(String id) async {
    final o = (await _api.get('/kho/items/${_e(id)}')).object;
    return (
      item: KhoItem.fromJson(o),
      ledger: o.mapList('ledger').map(KhoItemLedgerRow.fromJson).toList(),
    );
  }

  /// Lịch sử nhập xuất hàng mới, mọi model (`GET /kho/items-ledger`, K-15).
  Future<List<KhoItemLedgerRow>> itemsLedger({int limit = 10}) async {
    final res = await _api.get('/kho/items-ledger', query: {'limit': limit});
    return res.list.map(KhoItemLedgerRow.fromJson).toList();
  }

  /// Nhập hàng mới (`POST /kho/new-goods`, `kho.write`, `idempotency`). Một
  /// dòng: `item_id` (mã có sẵn) hoặc `item` (mã mới). Trả mã phiếu NK.
  Future<String?> receiveNewGoods(Map<String, Object?> body) {
    const path = '/kho/new-goods';
    return _keys.run(IdempotencyKeys.signature('POST', path, body), (
      headers,
    ) async {
      final res = await _api.send('POST', path, body: body, headers: headers);
      return res.object.str('code');
    });
  }

  /// Sửa model hàng mới (`PUT /kho/items/{id}`, `kho.adjust`).
  Future<KhoItem> updateItem(String id, Map<String, Object?> body) async =>
      KhoItem.fromJson(
        (await _api.put('/kho/items/${_e(id)}', body: body)).object,
      );

  /// Xoá model (`DELETE /kho/items/{id}`, `kho.adjust`): chỉ khi tồn 0 và
  /// không giữ cho đơn (422 `id` ngược lại).
  Future<void> deleteItem(String id) => _api.delete('/kho/items/${_e(id)}');

  /// Số chiếc dành bán lẻ (`PUT /kho/items/{id}/retail-qty`, `kho.write`).
  Future<KhoItem> setItemRetailQty(String id, int qty) async =>
      KhoItem.fromJson(
        (await _api.put(
          '/kho/items/${_e(id)}/retail-qty',
          body: {'retail_qty': qty},
        )).object,
      );

  /// Thẻ kho của một mã hàng mới (`GET /kho/reports/card?item_id=`).
  Future<KhoCard> itemCard(
    String itemId, {
    required String from,
    String? to,
    String? warehouseId,
  }) async => KhoCard.fromJson(
    (await _api.get(
      '/kho/reports/card',
      query: {
        'item_id': itemId,
        'from': from,
        'to': to,
        'warehouse_id': warehouseId,
      },
    )).object,
  );

  // ---------------- Danh mục hàng (KHO-3) ----------------

  /// Loại hàng đủ trường (`GET /kho/kinds`).
  Future<List<KhoKind>> kinds() async =>
      (await _api.get('/kho/kinds')).list.map(KhoKind.fromJson).toList();

  /// Nơi đang dùng loại (`GET /kho/kinds/{id}/usage`).
  Future<KhoKindUsage> kindUsage(String id) async => KhoKindUsage.fromJson(
    (await _api.get('/kho/kinds/${_e(id)}/usage')).object,
  );

  /// Thêm / sửa / xoá loại (`kho.settings`).
  Future<KhoKind> createKind(Map<String, Object?> body) async =>
      KhoKind.fromJson((await _api.post('/kho/kinds', body: body)).object);

  Future<KhoKind> updateKind(String id, Map<String, Object?> body) async =>
      KhoKind.fromJson(
        (await _api.put('/kho/kinds/${_e(id)}', body: body)).object,
      );

  Future<void> deleteKind(String id) => _api.delete('/kho/kinds/${_e(id)}');

  /// Mọi mã của danh mục (`GET /kho/catalog`, `kho.read`).
  Future<List<KhoCatalogEntry>> catalog() async => (await _api.get(
    '/kho/catalog',
  )).list.map(KhoCatalogEntry.fromJson).toList();

  /// Thêm / sửa / xoá mã (`kho.settings`). Xoá không đổi tồn.
  Future<KhoCatalogEntry> createCatalog(Map<String, Object?> body) async =>
      KhoCatalogEntry.fromJson(
        (await _api.post('/kho/catalog', body: body)).object,
      );

  Future<KhoCatalogEntry> updateCatalog(
    String id,
    Map<String, Object?> body,
  ) async => KhoCatalogEntry.fromJson(
    (await _api.put('/kho/catalog/${_e(id)}', body: body)).object,
  );

  Future<void> deleteCatalog(String id) =>
      _api.delete('/kho/catalog/${_e(id)}');

  /// Số liệu theo loại / mã (`GET /kho/stats`).
  Future<KhoStats> stats() async =>
      KhoStats.fromJson((await _api.get('/kho/stats')).object);

  /// Model có cây trong kho mà danh mục chưa có (`GET /kho/catalog-pull`).
  Future<List<KhoPullCandidate>> catalogPullPreview() async => (await _api.get(
    '/kho/catalog-pull',
  )).list.map(KhoPullCandidate.fromJson).toList();

  /// Thêm các model [keys] vào danh mục (`POST /kho/catalog-pull`,
  /// `kho.settings`). Trả số mã đã thêm.
  Future<int> catalogPull(List<String> keys) async => (await _api.post(
    '/kho/catalog-pull',
    body: {'keys': keys},
  )).object.intOr('created');

  // ---------------- báo cáo (Đợt 5, câu 33–34, 40) ----------------

  /// Tồn lâu tới hôm nay (`GET /kho/reports/aged`); lọc kho / loại (KHO-7).
  Future<KhoAged> aged({String? warehouseId, String? kindId}) async =>
      KhoAged.fromJson(
        (await _api.get(
          '/kho/reports/aged',
          query: {'warehouse_id': ?warehouseId, 'kind_id': ?kindId},
        )).object,
      );

  /// Nhập–xuất–tồn (`GET /kho/reports/nxt`, KHO-7): kỳ × kho × loại, gom
  /// theo loại hoặc theo mã ([byItem]).
  Future<KhoNxt> nxt(KhoReportFilter f, {bool byItem = false}) async =>
      KhoNxt.fromJson(
        (await _api.get(
          '/kho/reports/nxt',
          query: {...f.query, if (byItem) 'group': 'item'},
        )).object,
      );

  /// Phiếu tạo nên một ô NXT (`GET /kho/reports/nxt/docs`), 50 phiếu mỗi
  /// trang; `meta.sum` khớp số trên ô.
  Future<KhoNxtDocsResult> nxtDocs(KhoNxtDocsQuery q, {int page = 1}) async {
    const perPage = 50;
    final res = await _api.get(
      '/kho/reports/nxt/docs',
      query: q.query(page: page, perPage: perPage),
    );
    final meta = res.raw['meta'] is Map
        ? (res.raw['meta'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final sum = meta.child('sum');
    final items = res.list.map(KhoNxtDoc.fromJson).toList();
    return KhoNxtDocsResult(
      items: items,
      total: meta.intOr('total', items.length),
      page: meta.intOr('page', page),
      perPage: meta.intOr('per_page', perPage),
      sumQty: sum.intOr('qty'),
      sumValue: sum.dbl('value'),
    );
  }

  /// Luồng hàng (`GET /kho/reports/flow`, KHO-7).
  Future<KhoFlow> flow(KhoReportFilter f) async => KhoFlow.fromJson(
    (await _api.get('/kho/reports/flow', query: f.query)).object,
  );

  /// Thẻ kho của MỘT cây hoặc MỘT mã hàng mới trong kỳ (báo cáo Thẻ kho,
  /// KHO-7): đúng một trong [unitId] / [itemId].
  Future<KhoCard> card({
    String? unitId,
    String? itemId,
    required KhoPeriod period,
    String? warehouseId,
  }) async => KhoCard.fromJson(
    (await _api.get(
      '/kho/reports/card',
      query: {
        'unit_id': ?unitId,
        'item_id': ?itemId,
        'from': period.from,
        'to': period.to,
        'warehouse_id': ?warehouseId,
      },
    )).object,
  );

  /// Tình trạng tân trang của mọi cây trong kho
  /// (`GET /kho/units/work-summary`) — bước Tân trang của Luồng hàng.
  Future<KhoWorkSummary> workSummary() async => khoWorkSummaryFromJson(
    (await _api.get('/kho/units/work-summary')).object,
  );

  // ---------------- Danh sách kho (KHO-7, `kho.settings` để ghi) ----------------

  /// Mọi kho kể cả đã ngừng (`GET /kho/warehouses`, `kho.read`).
  Future<List<KhoWarehouse>> warehouses() async => (await _api.get(
    '/kho/warehouses',
  )).list.map(KhoWarehouse.fromJson).toList();

  /// Thêm kho (`POST /kho/warehouses`): tên ≤ 60, duy nhất (422 `name`);
  /// địa chỉ ≤ 160.
  Future<KhoWarehouse> createWarehouse({
    required String name,
    String? addr,
  }) async => KhoWarehouse.fromJson(
    await _write('POST', '/kho/warehouses', {'name': name, 'addr': addr}),
  );

  /// Sửa tên / địa chỉ, ngừng / dùng lại (`PUT /kho/warehouses/{id}`): 422
  /// `off` khi kho mặc định hoặc còn hàng.
  Future<KhoWarehouse> updateWarehouse(
    String id,
    Map<String, Object?> changes,
  ) async => KhoWarehouse.fromJson(
    await _write('PUT', '/kho/warehouses/${_e(id)}', changes),
  );

  /// Xoá kho (`DELETE /kho/warehouses/{id}`): chỉ kho trống, không mặc định
  /// (422 `id`).
  Future<void> deleteWarehouse(String id) {
    final path = '/kho/warehouses/${_e(id)}';
    return _keys.run(
      IdempotencyKeys.signature('DELETE', path),
      (headers) => _api.send('DELETE', path, headers: headers),
    );
  }

  /// Cài đặt Kho (`GET /kho/settings`, `kho.settings`): kho người bán được
  /// bán (`seller_warehouses`: membership → id kho).
  Future<Map<String, List<String>>> sellerWarehouses() async {
    final o = (await _api.get('/kho/settings')).object;
    final raw = o['seller_warehouses'];
    return {
      if (raw is Map)
        for (final MapEntry(:key, :value) in raw.entries)
          '$key': [
            if (value is List)
              for (final v in value) '$v',
          ],
    };
  }

  /// Lưu kho người bán được bán (`PUT /kho/settings`).
  Future<void> saveSellerWarehouses(Map<String, List<String>> map) =>
      _write('PUT', '/kho/settings', {'seller_warehouses': map});

  /// Thẻ kho của một cây từ [from] (Y-m-d) tới hôm nay, mọi kho (chuyển kho
  /// thành một dòng xám).
  Future<KhoCard> unitCard(String unitId, {required String from}) async =>
      KhoCard.fromJson(
        (await _api.get(
          '/kho/reports/card',
          query: {'unit_id': unitId, 'from': from},
        )).object,
      );

  /// Mã + khách của đơn đang giữ cây (`GET /orders/{id}`) cho dòng "Giữ cho
  /// DH-…" của thẻ kho.
  Future<KhoHoldOrder> holdOrder(String orderId) async {
    final o = (await _api.get('/orders/${_e(orderId)}')).object;
    return (
      id: orderId,
      code: o.str('code') ?? '',
      customerName: o.str('customer_name'),
    );
  }

  // ---------------- chuyển kho / điều chỉnh một cây (treo C) ----------------

  /// Chuyển cây sang kho khác (`POST /kho/transfers`, quyền `kho.write`,
  /// `idempotency`). 422 mang câu của server (cây không trong kho, một kho,
  /// kho ngừng dùng…). Trả mã phiếu CK.
  Future<String?> transferUnits(
    List<String> unitIds,
    String toWarehouseId, {
    String? note,
  }) async {
    final n = note?.trim();
    final r = await transfer({
      'to_warehouse_id': toWarehouseId,
      'unit_ids': unitIds,
      'items': const <Object>[],
      'note': n == null || n.isEmpty ? null : n,
    });
    return r.code;
  }

  /// Phiếu chuyển kho đủ (KHO-5, web `MoveDialog`): thân [khoTransferBody] —
  /// cây + dòng hàng mới `{item_id, from_warehouse_id, qty}`. Trả mã phiếu và
  /// cây đang giữ cho đơn (`warnings` `reserved`).
  Future<KhoTransferResult> transfer(Map<String, Object?> body) {
    const path = '/kho/transfers';
    return _keys.run(IdempotencyKeys.signature('POST', path, body), (
      headers,
    ) async {
      final res = await _api.send('POST', path, body: body, headers: headers);
      final o = res.object;
      return (
        code: o.child('doc').str('code'),
        reservedUnitIds: [
          for (final w in o.mapList('warnings'))
            if (w.str('code') == 'reserved') ?w.str('unit_id'),
        ],
      );
    });
  }

  /// Phiếu chuyển kho mới nhất trước (`GET /kho/docs?type=CK`): một trang +
  /// tổng số khớp lọc. [from] / [to] `YYYY-MM-DD`, [q] mã phiếu / serial.
  Future<({List<KhoMoveDoc> items, int total})> moves({
    String? from,
    String? to,
    String? q,
    int page = 1,
    int perPage = maxPerPage,
  }) async {
    final res = await _api.get(
      '/kho/docs',
      query: {
        'type': 'CK',
        'from': from,
        'to': to,
        'q': _q(q),
        'page': page,
        'per_page': perPage,
      },
    );
    final items = res.list.map(KhoMoveDoc.fromJson).toList();
    return (items: items, total: _total(res.raw, items.length));
  }

  static int _total(Map<String, dynamic> raw, int fallback) {
    final meta = raw['meta'] is Map
        ? (raw['meta'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    return meta.intOr('total', fallback);
  }

  /// Lệnh ghi chứng từ có `Idempotency-Key` (KHO-5: mọi lệnh ghi của Chuyển
  /// kho, Kiểm kê, Điều chỉnh — một khoá cho một lượt gửi).
  Future<Map<String, dynamic>> _write(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) =>
      _keys.run(IdempotencyKeys.signature(method, path, body), (headers) async {
        final res = await _api.send(method, path, body: body, headers: headers);
        return res.raw['data'] is Map ? res.object : const <String, dynamic>{};
      });

  /// Danh sách tài khoản tiền rút gọn (`GET /kho/money-accounts`, Sổ quỹ
  /// API-2: id + tên, không số dư) cho ô "Tài khoản nhận" của thanh lý. Quyền
  /// `kho.adjust` / `kho.write` / `nk.write` / tài chính; không quyền → 403.
  Future<List<MoneyAccount>> moneyAccounts() async {
    final res = await _api.get('/kho/money-accounts');
    return res.list.map(MoneyAccount.fromJson).toList();
  }

  /// Lập phiếu điều chỉnh (`POST /kho/adjustments`, `kho.adjust`,
  /// `idempotency`): thân [khoAdjustBody]. Người có `kho.adjust.approve` →
  /// phiếu Đã ghi; người khác → Chờ duyệt (chưa đổi tồn). 422 theo ô:
  /// `unit_ids`, `items.N.qty`, `account_id`, `date` (tháng khoá sổ)…
  Future<KhoAdjustDoc> createAdjustment(Map<String, Object?> body) async =>
      KhoAdjustDoc.fromJson(await _write('POST', '/kho/adjustments', body));

  // ---------------- phiếu điều chỉnh: duyệt / từ chối / huỷ ----------------

  /// Phiếu điều chỉnh mới nhất trước (`GET /kho/docs?type=DC`): [status]
  /// `pending` · `posted` · null (mọi trạng thái); [reason] lọc ở máy chủ
  /// (API #278). Một trang [maxPerPage] phiếu + tổng số khớp lọc.
  Future<({List<KhoAdjustDoc> items, int total})> adjustments({
    String? status,
    String? reason,
    int perPage = maxPerPage,
  }) async {
    final res = await _api.get(
      '/kho/docs',
      query: {
        'type': 'DC',
        'status': status,
        'reason': reason,
        'per_page': perPage,
      },
    );
    final items = res.list.map(KhoAdjustDoc.fromJson).toList();
    return (items: items, total: _total(res.raw, items.length));
  }

  /// Khối tổng theo lý do của phiếu đã ghi (`GET /kho/docs/summary?type=DC
  /// &status=posted`, `by_reason`).
  Future<KhoAdjustSummary> adjustSummary({String? reason}) async =>
      KhoAdjustSummary.fromJson(
        (await _api.get(
          '/kho/docs/summary',
          query: {'type': 'DC', 'status': 'posted', 'reason': reason},
        )).object,
      );

  Future<KhoAdjustDoc> adjustment(String id) async =>
      KhoAdjustDoc.fromJson((await _api.get('/kho/docs/${_e(id)}')).object);

  /// Duyệt (`kho.adjust.approve`): hàng rời tồn, ghi sổ ngày phiếu. 422 `id`
  /// khi phiếu không còn chờ duyệt, cây không còn bán, tháng đã khoá sổ.
  Future<void> approveAdjustment(String id) =>
      _write('POST', '/kho/adjustments/${_e(id)}/approve', const {});

  /// Từ chối (`kho.adjust.approve`): hàng giữ nguyên. Lý do không bắt buộc.
  Future<void> rejectAdjustment(String id, {String? reason}) => _write(
    'POST',
    '/kho/adjustments/${_e(id)}/reject',
    {if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim()},
  );

  /// Huỷ phiếu Đã ghi (`POST /kho/adjustments/{id}/cancel`, `kho.adjust`):
  /// có `kho.close` → huỷ ngay (200, hàng quay lại tồn); không → gửi yêu cầu
  /// huỷ (202). Trả `true` khi chỉ là yêu cầu.
  Future<bool> cancelAdjustment(String id, {String? reason}) async {
    final o = await _write('POST', '/kho/adjustments/${_e(id)}/cancel', {
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });
    return o['requested'] == true;
  }

  /// Duyệt yêu cầu huỷ (`kho.close`, web #274): phiếu huỷ, hàng quay lại tồn.
  Future<void> approveCancelRequest(String id) => _write(
    'POST',
    '/kho/adjustments/${_e(id)}/cancel-request/approve',
    const {},
  );

  /// Bác yêu cầu huỷ (`kho.close`): phiếu giữ nguyên Đã ghi.
  Future<void> rejectCancelRequest(String id, {String? reason}) => _write(
    'POST',
    '/kho/adjustments/${_e(id)}/cancel-request/reject',
    {if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim()},
  );

  /// Sửa phiếu Đã ghi (Đợt 4 KH-33, `kho.adjust.approve`): [changes] gồm
  /// `date` · `note` · `buyer` · `amount` + `account_id`. 422 mang câu của
  /// server (kỳ khoá sổ, có tiền thiếu tài khoản, tiền / người mua cho phiếu
  /// không phải thanh lý).
  Future<KhoAdjustDoc> updateAdjustment(
    String id,
    Map<String, Object?> changes,
  ) async => KhoAdjustDoc.fromJson(
    await _write('PUT', '/kho/adjustments/${_e(id)}', changes),
  );

  /// Thay cả danh sách tệp của phiếu (`PUT /kho/adjustments/{id}/files`,
  /// `kho.adjust`); mọi trạng thái trừ đã huỷ (cả phiếu bị từ chối).
  Future<KhoAdjustDoc> saveAdjustmentFiles(
    String id,
    List<KhoFile> files,
  ) async => KhoAdjustDoc.fromJson(
    await _write('PUT', '/kho/adjustments/${_e(id)}/files', {
      'files': [for (final f in files) f.toJson()],
    }),
  );

  // ---------------- tệp đính kèm (Đợt 4) ----------------

  /// Tải một tệp (`POST /kho/files` multipart `file`, ≤ 10 MB; quyền
  /// `kho.write` | `kho.adjust` | `nk.write`). Trả tham chiếu để gắn vào
  /// chứng từ bằng lượt ghi của chứng từ đó.
  Future<KhoFile> uploadFile(String path, {String? filename}) async =>
      KhoFile.fromJson(
        (await _api.upload(
          '/kho/files',
          field: 'file',
          filePath: path,
          filename: filename,
        )).object,
      );

  /// Thay cả danh sách chứng từ của lô (`PUT /kho/lots/{id}/files`, quyền
  /// `kho.write` | `nk.write`; Nhập khẩu Đợt 4, NK-14).
  Future<KhoLot> saveLotFiles(String id, List<KhoFile> files) async =>
      KhoLot.fromJson(
        (await _api.put(
          '/kho/lots/${_e(id)}/files',
          body: {
            'files': [for (final f in files) f.toJson()],
          },
        )).object,
      );

  // ---------------- khách báo lỗi cây đàn điện (Đợt 3b DD-07) ----------------

  /// `POST /tasks/ep/defect {unit_id, note}`: ghi "Khách báo lỗi" vào KPI đội
  /// đàn điện tháng hiện tại, gắn việc Đàn điện đã duyệt gần nhất của cây.
  /// Không tạo việc. 404 cây lạ; 422 `not_electric` / `no_ep_task` /
  /// `no_team`; 409 kỳ KPI đã chốt.
  Future<void> customerDefect(String unitId, String note) => _api.post(
    '/tasks/ep/defect',
    body: {'unit_id': unitId, if (note.trim().isNotEmpty) 'note': note.trim()},
  );

  // ---------------- tân trang đàn điện từ trang cây (KHO-2) ----------------

  /// Đưa một cây vào tân trang đàn điện (`POST /tasks/ep/from-units`, quyền
  /// `tasks.write`; web `unit-refurb.tsx`): [request] `dung` · `k2` · `kall`.
  /// Không tạo được việc thì `meta` nói lý do (đã xong, đã giao, không tân
  /// trang, không phải đàn điện, đã có việc).
  Future<KhoRefurbResult> refurbFromUnit(String unitId, String request) async {
    final res = await _api.post(
      '/tasks/ep/from-units',
      body: {
        'unit_ids': [unitId],
        'requests': {unitId: request},
      },
    );
    final m = res.raw['meta'] is Map
        ? (res.raw['meta'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    bool has(String k) => m[k] is List && (m[k] as List).isNotEmpty;
    return KhoRefurbResult(
      created: m.intOr('created'),
      confirmed: has('confirmed'),
      notInStock: has('not_in_stock'),
      noRefurb: has('no_refurb'),
      notElectric: has('not_electric'),
    );
  }

  /// Mở lại việc Đàn điện đã duyệt (`POST /tasks/{id}/ep/reopen`); lý do không
  /// bắt buộc — trống thì không gửi.
  Future<void> refurbReopen(String taskId, String reason) => _api.post(
    '/tasks/${_e(taskId)}/ep/reopen',
    body: {if (reason.trim().isNotEmpty) 'reason': reason.trim()},
  );

  // ---------------- tạo việc lẻ gắn cây (KHO-2, parity 101) ----------------

  /// Kế hoạch hệ thống "Việc lẻ" (`GET /tasks/loose/project`) — id để tạo việc.
  Future<String> looseProjectId() async =>
      (await _api.get('/tasks/loose/project')).object.strOr('id', '');

  /// Tạo việc lẻ (`POST /tasks`, `tasks.write`; web `LooseTaskDialog`) rồi gắn
  /// cây (`PUT /tasks/{id}/subject {unit_id}`). Trả id việc; gắn cây lỗi thì
  /// ném lỗi của bước đó kèm id việc đã tạo ([KhoTaskSubjectError]).
  Future<String> createUnitTask({
    required String unitId,
    required String title,
    required String kind,
    String? dueDate,
    int? cost,
  }) async {
    final project = await looseProjectId();
    final task = (await _api.post(
      '/tasks',
      body: {
        'title': title.trim(),
        if (project.isNotEmpty) 'project_id': project,
        'loose_kind': kind,
        'cost': ?cost,
        'due_date': ?dueDate,
        'priority': 'med',
        'status': 'todo',
      },
    )).object;
    final id = task.strOr('id', '');
    try {
      await _api.put('/tasks/${_e(id)}/subject', body: {'unit_id': unitId});
    } catch (e) {
      throw KhoTaskSubjectError(id, e);
    }
    return id;
  }

  // ---------------- sửa thông tin một cây (treo D #50–#52) ----------------

  /// Sửa cây (`PUT /kho/units/{id}`, quyền `kho.adjust`): [changes] chỉ gồm
  /// trường đổi (`brand`, `model`, `serial`, `color`, `size`, `pedal`, `rt`,
  /// `ws`, `retail_only`, `note`, `received_at`, `cost` + `cost_note` — giá
  /// vốn cần `kho.cost`). 422 theo trường: serial trùng, cây đã giao đổi hãng
  /// / model / serial (`kho.unit_identity_locked`), giá vốn theo lô (`cost`),
  /// ngày về kho sau hôm nay / tháng đã khoá sổ (`received_at`), cây đang giữ
  /// đổi cờ Dành bán lẻ (`retail_only`) — hai lỗi sau từ API #199.
  Future<KhoUnit> updateUnit(String id, Map<String, Object?> changes) async =>
      KhoUnit.fromJson(
        (await _api.put('/kho/units/${_e(id)}', body: changes)).object,
      );

  /// Xoá cây (`DELETE /kho/units/{id}`, quyền `kho.adjust`, KH-21): chỉ cây
  /// nhập lẻ còn bán chưa qua phiếu nào khác; cây đã có sổ chuyển động → 422
  /// kèm câu của server.
  Future<void> deleteUnit(String id) => _api.delete('/kho/units/${_e(id)}');

  // ---------------- lô hàng (câu 25) ----------------

  /// Mọi lô (web `khoApi.lots({})`); màn tự chia theo chặng. [supplierId]:
  /// chỉ lô của một nhà cung cấp.
  Future<List<KhoLot>> lots({String? supplierId}) async {
    final res = await _api.get(
      '/kho/lots',
      query: {'supplier_id': ?supplierId},
    );
    return res.list.map(KhoLot.fromJson).toList();
  }

  Future<KhoLot> lot(String id) async =>
      KhoLot.fromJson((await _api.get('/kho/lots/${_e(id)}')).object);

  /// Chốt giá vốn (`kho.close` + `kho.cost`, `idempotency`). Lô còn nợ NCC /
  /// khoản Dự kiến / khoản ¥ đã trả chưa ghi ₫ cần [overrideReason] — thiếu
  /// thì API trả 422 trường `override_reason`.
  Future<KhoLot> closeLot(
    String id, {
    required double rate,
    String? overrideReason,
  }) {
    final path = '/kho/lots/${_e(id)}/close';
    final reason = overrideReason?.trim();
    final body = <String, Object?>{
      'rate': rate,
      if (reason != null && reason.isNotEmpty) 'override_reason': reason,
    };
    return _keys.run(IdempotencyKeys.signature('POST', path, body), (
      headers,
    ) async {
      final d = (await _api.send(
        'POST',
        path,
        body: body,
        headers: headers,
      )).object;
      return KhoLot.fromJson(d.child('lot'));
    });
  }

  // ---------------- nhà cung cấp ----------------

  /// `GET /kho/suppliers` (`kho.read`) — cả NCC ngừng giao dịch (`off`).
  Future<List<KhoSupplier>> suppliers() async {
    final res = await _api.get('/kho/suppliers');
    return res.list.map(KhoSupplier.fromJson).toList();
  }

  Future<KhoSupplier> supplier(String id) async =>
      KhoSupplier.fromJson((await _api.get('/kho/suppliers/${_e(id)}')).object);

  /// Thêm NCC (`POST /kho/suppliers`, `kho.write`, `idempotency`) — thân
  /// `KhoSupplierDraft.body`; mã trống thì server cấp `NCC…`. Tên / mã trùng
  /// → 422 `name` / `code`.
  Future<KhoSupplier> createSupplier(Map<String, Object?> body) =>
      _supplierWrite('POST', '/kho/suppliers', body);

  /// Sửa NCC (`PUT /kho/suppliers/{id}`, `kho.write`, `idempotency`): server
  /// gộp với hồ sơ đang có (`KhoSuppliers::update`), `accts` thay cả danh
  /// sách. `{off: true|false}` = Ngừng giao dịch / Giao dịch lại.
  Future<KhoSupplier> updateSupplier(String id, Map<String, Object?> changes) =>
      _supplierWrite('PUT', '/kho/suppliers/${_e(id)}', changes);

  /// Xoá NCC (`DELETE /kho/suppliers/{id}`, `kho.settings`, `idempotency`).
  /// NCC còn lô → 422 `errors.id` ("Nhà cung cấp còn N lô hàng…").
  Future<void> deleteSupplier(String id) {
    final path = '/kho/suppliers/${_e(id)}';
    return _keys.run(IdempotencyKeys.signature('DELETE', path), (
      headers,
    ) async {
      await _api.send('DELETE', path, headers: headers);
    });
  }

  Future<KhoSupplier> _supplierWrite(
    String method,
    String path,
    Map<String, Object?> body,
  ) =>
      _keys.run(IdempotencyKeys.signature(method, path, body), (headers) async {
        final res = await _api.send(method, path, body: body, headers: headers);
        return KhoSupplier.fromJson(res.object);
      });

  /// Lịch sử sửa của NCC (`GET /audit/logs`, quyền xem nhật ký) — mới nhất
  /// trước.
  Future<List<KhoAuditEntry>> supplierAudit(String id) async {
    final res = await _api.get(
      '/audit/logs',
      query: {'target_type': 'kho_supplier', 'target_id': id, 'per_page': 20},
    );
    return res.list.map(KhoAuditEntry.fromJson).toList();
  }

  // ---------------- hàng đã giao (web `/kho/out`) ----------------

  // ---------------- xuất hàng (KHO-6) ----------------

  static Map<String, dynamic> _metaOf(Map<String, dynamic> raw) =>
      raw['meta'] is Map
      ? (raw['meta'] as Map).cast<String, dynamic>()
      : const <String, dynamic>{};

  /// Một trang phiếu XK đã ghi của Hàng đã giao (`GET /kho/docs?type=XK
  /// &with_returned=1`, mới nhất trước): dòng phiếu + tổng số phiếu khớp
  /// lọc. Không cắt ở 100 phiếu — màn tải trang tiếp khi cuộn.
  Future<({List<KhoOutRow> rows, int docs, int total})> outDocs(
    KhoOutQuery q, {
    required String today,
    int page = 1,
    int perPage = maxPerPage,
  }) async {
    final res = await _api.get(
      '/kho/docs',
      query: {
        ...q.params(today),
        'q': _q(q.q),
        'with_returned': 1,
        'page': page,
        'per_page': perPage,
      },
    );
    final docs = res.list;
    return (
      rows: [for (final d in docs) ...KhoOutRow.ofDoc(d)],
      docs: docs.length,
      total: _metaOf(res.raw).intOr('total', docs.length),
    );
  }

  /// Ô tổng của Hàng đã giao trên MỌI phiếu của kỳ, trừ hàng khách đã trả
  /// (`exclude_returned=1`): giá bán gồm VAT, vốn, lãi, còn phải thu.
  Future<KhoOutSummary> outSummary(
    KhoOutQuery q, {
    required String today,
  }) async => KhoOutSummary.fromJson(
    (await _api.get(
      '/kho/docs/summary',
      query: {...q.params(today), 'exclude_returned': 1},
    )).object,
  );

  /// Lần giao để nhận hàng trả (web `ReturnDialog`): phiếu XK đã ghi, mới
  /// nhất trước, [q] số phiếu / serial / tên hàng. Kèm cây đã trả, số hàng
  /// mới đã trả, tiền đơn (`kho.cost`).
  Future<({List<KhoDelivery> items, int total})> deliveries({
    String? q,
    int perPage = 20,
  }) async {
    final res = await _api.get(
      '/kho/docs',
      query: {
        'type': 'XK',
        'status': 'posted',
        'q': _q(q),
        'per_page': perPage,
        'with_returned': 1,
      },
    );
    final items = res.list.map(KhoDelivery.fromJson).toList();
    return (items: items, total: _total(res.raw, items.length));
  }

  /// Phiếu khách trả TH, mới nhất trước (cả phiếu đã huỷ — viên xám).
  Future<({List<KhoReturnDoc> items, int total})> returns({
    String? q,
    int page = 1,
    int perPage = 20,
  }) async {
    final res = await _api.get(
      '/kho/docs',
      query: {'type': 'TH', 'q': _q(q), 'page': page, 'per_page': perPage},
    );
    final items = res.list.map(KhoReturnDoc.fromJson).toList();
    return (items: items, total: _total(res.raw, items.length));
  }

  /// Ô số của Khách trả hàng: mọi phiếu TH đã ghi.
  Future<KhoReturnsSummary> returnsSummary() async =>
      KhoReturnsSummary.fromJson(
        (await _api.get(
          '/kho/docs/summary',
          query: {'type': 'TH', 'status': 'posted'},
        )).object,
      );

  /// Trần hoàn tiền cho phần đang chọn (`POST /kho/returns/preview`, đợt W
  /// A3): cùng công thức với lúc ghi (gồm VAT) — app không tự tính. Không
  /// ghi gì nên không cần `Idempotency-Key`.
  Future<({int value, int refundMax})> returnPreview(
    Map<String, Object?> body,
  ) async {
    final o = (await _api.post('/kho/returns/preview', body: body)).object;
    return (
      value: o.dbl('value')?.round() ?? 0,
      refundMax: o.dbl('refund_max')?.round() ?? 0,
    );
  }

  /// Nhận hàng khách trả (`POST /kho/returns`, `kho.write`, `idempotency`):
  /// thân [khoReturnBody]. 422 theo ô: `refund` (vượt trần), `account_id`,
  /// `date` (tháng khoá sổ / sau hôm nay), `unit_ids`, `items.N.qty`.
  Future<KhoReturnDoc> createReturn(Map<String, Object?> body) async =>
      KhoReturnDoc.fromJson(await _write('POST', '/kho/returns', body));

  /// Huỷ phiếu khách trả (`POST /kho/returns/{id}/cancel`, `kho.close`,
  /// `idempotency`): hàng về lại Đã giao theo đơn, khoản hoàn gỡ khỏi đơn.
  Future<void> cancelReturn(String id) =>
      _write('POST', '/kho/returns/${_e(id)}/cancel', const {});

  /// Màn Xuất hóa đơn VAT (`GET /kho/invoices`, `kho.cost`): một trang cây +
  /// đếm tab, ô số trên mọi cây khớp lọc.
  Future<KhoInvoicePage> invoices(
    KhoInvoiceFilter f, {
    int page = 1,
    int perPage = 50,
  }) async {
    final res = await _api.get(
      '/kho/invoices',
      query: {...f.params, 'page': page, 'per_page': perPage},
    );
    return KhoInvoicePage.fromRaw(res.raw);
  }

  /// Sửa hóa đơn của một cây (`PUT /kho/units/{id}/invoice`, `idempotency`):
  /// [changes] chỉ gồm trường đã đổi ([khoInvoiceChanges]).
  Future<KhoInvoiceRow> updateInvoice(
    String unitId,
    Map<String, Object?> changes,
  ) async => KhoInvoiceRow.fromJson(
    await _write('PUT', '/kho/units/${_e(unitId)}/invoice', changes),
  );

  /// Đánh dấu đã xuất / bỏ đánh dấu nhiều cây (`POST /kho/units/invoice-mark`):
  /// cây thuộc tháng đã khoá sổ bị bỏ qua (`locked`).
  Future<({int updated, int locked})> markInvoices(
    List<String> ids, {
    required bool issued,
  }) async {
    final o = await _write('POST', '/kho/units/invoice-mark', {
      'ids': ids,
      'issued': issued,
    });
    return (updated: o.intOr('updated'), locked: o.intOr('locked'));
  }

  /// Điền tỉ giá xuất hóa đơn cho mọi cây đang lọc (`POST /kho/units/
  /// invoice-rate`); [rate] null = xoá, quay về tỉ lệ lô.
  Future<int> fillInvoiceRate(
    KhoInvoiceFilter f, {
    required double? rate,
    required bool onlyEmpty,
  }) async {
    final o = await _write('POST', '/kho/units/invoice-rate', {
      for (final e in f.params.entries)
        if (e.value != null) e.key: e.value,
      'rate': rate,
      if (onlyEmpty) 'only_empty': true,
    });
    return o.intOr('updated');
  }

  // ---------------- nhập hàng (KHO-4) ----------------

  /// Sổ Nhập kho (`GET /kho/docs?type=LO,PM,NL,NK,TH`, web `InboundPage`):
  /// một trang chứng từ mới nhất trước + tổng số khớp lọc.
  Future<({List<KhoInDoc> items, int total})> inboundDocs(
    KhoInQuery query, {
    int page = 1,
    int perPage = maxPerPage,
  }) async {
    final res = await _api.get(
      '/kho/docs',
      query: {...query.params, 'page': page, 'per_page': perPage},
    );
    final meta = res.raw['meta'] is Map
        ? (res.raw['meta'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final items = res.list.map(KhoInDoc.fromJson).toList();
    return (items: items, total: meta.intOr('total', items.length));
  }

  /// Ô số của sổ Nhập kho trên MỌI chứng từ khớp lọc, bỏ phiếu đã huỷ
  /// (`GET /kho/docs/summary`, parity 84).
  Future<KhoDocsSummary> inboundSummary(KhoInQuery query) async =>
      KhoDocsSummary.fromJson(
        (await _api.get(
          '/kho/docs/summary',
          query: {...query.params, 'status': 'posted'},
        )).object,
      );

  /// Phiếu mua trong nước / thu mua (`GET /kho/purchases`, `kho.read`):
  /// [source] `domestic` | `buyback` | null; `meta.summary` trên mọi phiếu.
  Future<KhoPurchaseList> purchases({
    String? source,
    String? q,
    int page = 1,
    int perPage = maxPerPage,
  }) async {
    final res = await _api.get(
      '/kho/purchases',
      query: {'source': source, 'q': _q(q), 'page': page, 'per_page': perPage},
    );
    final meta = res.raw['meta'] is Map
        ? (res.raw['meta'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final items = res.list.map(KhoPurchase.fromJson).toList();
    return (
      items: items,
      total: meta.intOr('total', items.length),
      summary: KhoPurchaseSummary.fromJson(meta.child('summary')),
    );
  }

  Future<KhoPurchase> purchase(String id) async =>
      KhoPurchase.fromJson((await _api.get('/kho/purchases/${_e(id)}')).object);

  /// Lập phiếu mua (`POST /kho/purchases`, `kho.write`, `idempotency`) —
  /// thân [khoPurchaseBody]. 422: `supplier_id` (NCC ngừng giao dịch),
  /// `seller.name`, `lines.N.*`, `date`, `pays`.
  Future<KhoPurchase> createPurchase(Map<String, Object?> body) {
    const path = '/kho/purchases';
    return _keys.run(IdempotencyKeys.signature('POST', path, body), (
      headers,
    ) async {
      final res = await _api.send('POST', path, body: body, headers: headers);
      return KhoPurchase.fromJson(res.object);
    });
  }

  /// Ghi trả tiền phiếu mua (`POST /kho/purchases/{id}/pays`, `kho.cost` +
  /// (`kho.write` | `finance.expenses`), `idempotency`): ≤ còn nợ, tháng
  /// khoá sổ → 422 `date`.
  Future<KhoPurchase> payPurchase(
    String id, {
    required int amount,
    required String method,
    required String date,
    String? accountId,
  }) {
    final path = '/kho/purchases/${_e(id)}/pays';
    final body = <String, Object?>{
      'amount': amount,
      'method': method,
      'date': date,
      'account_id': accountId,
    };
    return _keys.run(IdempotencyKeys.signature('POST', path, body), (
      headers,
    ) async {
      final res = await _api.send('POST', path, body: body, headers: headers);
      return KhoPurchase.fromJson(res.object);
    });
  }

  /// Xoá phiếu mua (`DELETE /kho/purchases/{id}`, `kho.close`,
  /// `idempotency`): chỉ khi mọi cây còn bán, chưa qua phiếu khác (422 `id`).
  Future<void> deletePurchase(String id) {
    final path = '/kho/purchases/${_e(id)}';
    return _keys.run(IdempotencyKeys.signature('DELETE', path), (
      headers,
    ) async {
      await _api.send('DELETE', path, headers: headers);
    });
  }

  /// Nhập lẻ một cây (`POST /kho/units`, `kho.adjust`, `idempotency`):
  /// phiếu NL. Không `kho.cost` thì không gửi `cost` (API 403
  /// `cost_forbidden`). 422 `received_at` khi ngày sau hôm nay.
  Future<KhoUnit> createUnit(Map<String, Object?> body) {
    const path = '/kho/units';
    return _keys.run(IdempotencyKeys.signature('POST', path, body), (
      headers,
    ) async {
      final res = await _api.send('POST', path, body: body, headers: headers);
      return KhoUnit.fromJson(res.object);
    });
  }

  // ---------------- nhập tồn từ Excel (KHO-4, KH-23) ----------------

  /// Định nghĩa cột của mẫu (`GET /kho/imports/template?format=json`).
  Future<KhoImportTemplate> importTemplate() async =>
      KhoImportTemplate.fromJson(
        (await _api.get(
          '/kho/imports/template',
          query: {'format': 'json'},
        )).object,
      );

  /// Xem trước (`POST /kho/imports/preview`): phân loại từng dòng, không ghi.
  /// Ô thuộc tính mới (`attr:<khoá>`) gửi thành `rows[].attrs` (Đợt 3c).
  Future<KhoImportPreview> importPreview(Map<String, Object?> body) async =>
      KhoImportPreview.fromJson(
        (await _api.post(
          '/kho/imports/preview',
          body: khoImportWireBody(body),
        )).object,
      );

  /// Nhập (`POST /kho/imports`, `idempotency`): thân xem trước +
  /// `client_batch_id` (một mã cho một bộ đầu vào) + `file_name`.
  Future<KhoImportResult> importCommit(Map<String, Object?> raw) {
    const path = '/kho/imports';
    final body = khoImportWireBody(raw);
    return _keys.run(IdempotencyKeys.signature('POST', path, body), (
      headers,
    ) async {
      final res = await _api.send('POST', path, body: body, headers: headers);
      return khoImportResultOf(res.object);
    });
  }

  /// 50 lượt nhập mới nhất (`GET /kho/imports`).
  Future<List<KhoImport>> imports() async =>
      (await _api.get('/kho/imports')).list.map(KhoImport.fromJson).toList();

  /// Một lượt kèm dòng không nhập (`GET /kho/imports/{id}`).
  Future<KhoImportResult> importOf(String id) async =>
      khoImportResultOf((await _api.get('/kho/imports/${_e(id)}')).object);

  /// Hoàn tác (`POST /kho/imports/{id}/undo`, `idempotency`). Vướng giao dịch
  /// → 422 kèm `blocked` ([ValidationException.data]).
  Future<KhoImport> undoImport(String id) {
    final path = '/kho/imports/${_e(id)}/undo';
    final body = <String, Object?>{};
    return _keys.run(IdempotencyKeys.signature('POST', path, body), (
      headers,
    ) async {
      final res = await _api.send('POST', path, body: body, headers: headers);
      return KhoImport.fromJson(res.object.child('import'));
    });
  }

  // ---------------- kiểm kê ----------------

  /// Phiếu kiểm kê mới nhất trước (`GET /kho/docs?type=KK`, bỏ phiếu huỷ như
  /// web `counts-page.tsx:116`).
  Future<List<KhoCount>> counts() async {
    final res = await _api.get(
      '/kho/docs',
      query: {'type': 'KK', 'page': 1, 'per_page': maxPerPage},
    );
    return [
      for (final d in res.list.map(KhoCount.fromJson))
        if (d.status != 'cancelled') d,
    ];
  }

  Future<KhoCount> count(String id) async =>
      KhoCount.fromJson((await _api.get('/kho/docs/${_e(id)}')).object);

  /// Mở phiếu kiểm cho một kho (null = kho mặc định). Mỗi kho một phiếu đang
  /// kiểm — API trả 422 `warehouse_id` nếu đã có.
  Future<KhoCount> openCount({String? warehouseId}) async => KhoCount.fromJson(
    await _write('POST', '/kho/counts', {'warehouse_id': warehouseId}),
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

  /// Đánh dấu tay cây (`r`: ok · miss · null) hoặc ghi số đếm hàng mới.
  Future<KhoCount> updateCount(
    String countId, {
    Map<String, KhoCountMark>? marks,
    Map<String, int?>? counted,
  }) async => KhoCount.fromJson(
    await _write('PUT', '/kho/counts/${_e(countId)}', {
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
    }),
  );

  /// Sửa serial theo thực tế (`POST /kho/counts/{id}/serial`, `kho.dot3a`):
  /// cây thành Có, sổ ghi serial mới. 422 `serial` (trùng, giống sổ) / `unit_id`.
  Future<KhoCount> fixCountSerial(
    String countId,
    String unitId,
    String serial,
  ) async => KhoCount.fromJson(
    await _write('POST', '/kho/counts/${_e(countId)}/serial', {
      'unit_id': unitId,
      'serial': serial.trim(),
    }),
  );

  /// Hoàn tất: cây chưa kiểm thành "Không thấy" (vẫn còn trong tồn), hàng
  /// mới đã đếm ghi chênh lệch vào sổ.
  Future<KhoCount> completeCount(String countId) async => KhoCount.fromJson(
    await _write('POST', '/kho/counts/${_e(countId)}/complete', const {}),
  );

  /// Bỏ phiếu kiểm kê (`DELETE /kho/counts/{id}`): kết quả đã quét mất.
  Future<void> deleteCount(String countId) =>
      _write('DELETE', '/kho/counts/${_e(countId)}');
}
