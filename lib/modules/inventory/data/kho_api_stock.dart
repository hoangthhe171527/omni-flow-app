part of 'kho_api.dart';

mixin _KhoStockCalls on _KhoApiBase {
  /// Một trang cây theo phân đoạn (`tab`: available · reserved · …).
  Future<KhoUnitPage> units({
    required String tab,
    String? q,
    String? kindId,
    KhoWork? work,
    String? supplierId,
    String? warehouseId,
    int page = 1,
    int perPage = KhoApi.maxPerPage,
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

  /// "Thêm nhiều cây" của tấm Bán: cây khớp các serial dán vào, mọi trạng
  /// thái trong kho (tấm tự báo cây đã giữ). Tối đa 100 serial một lượt.
  Future<List<KhoUnit>> unitsBySerials(List<String> serials) async {
    if (serials.isEmpty) return const [];
    final res = await _api.get(
      '/kho/units',
      query: {
        'tab': 'all',
        'serials': serials.join(','),
        'page': 1,
        'per_page': 100,
      },
    );
    return res.list.map(KhoUnit.fromJson).toList();
  }

  // ---------------- Tồn kho (KHO-1) ----------------

  /// Một trang cây của màn Tồn kho theo [query] (phân đoạn, lọc, sắp xếp —
  /// `KhoStockController::units`).
  Future<KhoUnitPage> stockUnits(
    KhoStockQuery query, {
    int page = 1,
    int perPage = KhoApi.maxPerPage,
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

  /// Cây cần gấp (`GET /kho/units/urgent`, Wave 2): đã giữ cho đơn sắp giao
  /// nhưng chưa tân trang xong. Trả rỗng nếu API cũ chưa hỗ trợ.
  /// Server trả `{"data": {"due_soon_unready": [...]}}` (cũng nhận list trực tiếp).
  Future<List<KhoUrgentUnit>> urgentUnits() async {
    try {
      final res = await _api.get('/kho/units/urgent');
      final raw = res.raw['data'];
      if (raw is Map) {
        final dueSoon = raw['due_soon_unready'];
        if (dueSoon is List) {
          return dueSoon
              .whereType<Map>()
              .map((e) => KhoUrgentUnit.fromJson(e.cast<String, dynamic>()))
              .toList();
        }
      }
      return res.list.map(KhoUrgentUnit.fromJson).toList();
    } on Object {
      return const [];
    }
  }

  /// Gom theo mã phía server (`GET /kho/units/grouped`, Wave 2 G-K11).
  /// Trả `null` nếu API cũ chưa hỗ trợ để UI tự gom trang hiện tại.
  Future<({List<KhoStockGroup> items, int total})?> stockUnitsGrouped(
    KhoStockQuery query, {
    int page = 1,
    int perPage = 50,
  }) async {
    try {
      final res = await _api.get(
        '/kho/units/grouped',
        query: {
          'tab': query.tab.wire,
          ...query.filterParams(),
          'page': page,
          'per_page': perPage,
        },
      );
      if (res.raw['data'] is! List) return null;
      final items = res.list.map(KhoStockGroup.fromServerJson).toList();
      return (items: items, total: _total(res.raw, items.length));
    } on Object {
      return null;
    }
  }
}
