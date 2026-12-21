part of 'kho_api.dart';

mixin _KhoReportCalls on _KhoApiBase {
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
  /// địa chỉ ≤ 160; loại kho `physical|showroom|workshop|consignment`.
  Future<KhoWarehouse> createWarehouse({
    required String name,
    String? addr,
    String warehouseType = 'physical',
  }) async => KhoWarehouse.fromJson(
    await _write('POST', '/kho/warehouses', {
      'name': name,
      'addr': addr,
      'warehouse_type': warehouseType,
    }),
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

  /// Cài đặt Kho đầy đủ (`GET /kho/settings`, `kho.settings`).
  Future<KhoSettings> settings() async =>
      KhoSettings.fromJson((await _api.get('/kho/settings')).object);

  /// Lưu cài đặt Kho (`PUT /kho/settings`).
  Future<void> saveSettings(Map<String, Object?> changes) =>
      _write('PUT', '/kho/settings', changes);

  /// Cài đặt Kho (`GET /kho/settings`, `kho.settings`): kho người bán được
  /// bán (`seller_warehouses`: membership → id kho).
  Future<Map<String, List<String>>> sellerWarehouses() async =>
      (await settings()).sellerWarehouses;

  /// Chuyển kho cần kho đến bấm Nhận hàng (`transfer_confirm`, Bản Chính
  /// 5B-2). API cũ không có → tắt.
  Future<bool> transferConfirm() async => (await settings()).transferConfirm;

  Future<void> saveTransferConfirm(bool on) =>
      _write('PUT', '/kho/settings', {'transfer_confirm': on});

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
    String? status,
    int page = 1,
    int perPage = KhoApi.maxPerPage,
  }) async {
    final res = await _api.get(
      '/kho/docs',
      query: {
        'type': 'CK',
        'from': from,
        'to': to,
        'q': _q(q),
        'status': status,
        'page': page,
        'per_page': perPage,
      },
    );
    final items = res.list.map(KhoMoveDoc.fromJson).toList();
    return (items: items, total: _total(res.raw, items.length));
  }

  /// Danh sách tài khoản tiền rút gọn (`GET /kho/money-accounts`, Sổ quỹ
  /// API-2: id + tên, không số dư) cho ô "Tài khoản nhận" của thanh lý. Quyền
  /// `kho.adjust` / `kho.write` / `nk.write` / tài chính; không quyền → 403.
  Future<List<MoneyAccount>> moneyAccounts() async {
    final res = await _api.get('/kho/money-accounts');
    return res.list.map(MoneyAccount.fromJson).toList();
  }
}
