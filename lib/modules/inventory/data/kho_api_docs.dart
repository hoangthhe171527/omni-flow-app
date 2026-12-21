part of 'kho_api.dart';

mixin _KhoDocCalls on _KhoApiBase {
  // ---------------- hàng đã giao (web `/kho/out`) ----------------

  // ---------------- xuất hàng (KHO-6) ----------------

  /// Một trang phiếu XK đã ghi của Hàng đã giao (`GET /kho/docs?type=XK
  /// &with_returned=1`, mới nhất trước): dòng phiếu + tổng số phiếu khớp
  /// lọc. Không cắt ở 100 phiếu — màn tải trang tiếp khi cuộn.
  Future<({List<KhoOutRow> rows, int docs, int total})> outDocs(
    KhoOutQuery q, {
    required String today,
    int page = 1,
    int perPage = KhoApi.maxPerPage,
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

  /// Huỷ phiếu kho hoặc xin huỷ (Bản Chính 5B-2, `POST
  /// /kho/docs/{id}/void-request`, `kho.write` hoặc `kho.adjust`,
  /// `idempotency`): NK, NL, PM, CK, DC, TH. Có `kho.close` → huỷ ngay (200);
  /// không → yêu cầu chờ duyệt (202, trả `true`). [reason] 3–500 ký tự.
  Future<bool> voidDoc(String id, String reason) async {
    final o = await _write('POST', '/kho/docs/${_e(id)}/void-request', {
      'reason': reason.trim(),
    });
    return o['requested'] == true;
  }

  /// Duyệt yêu cầu huỷ (`kho.close`): phiếu huỷ, hàng về như trước khi ghi.
  Future<void> approveVoid(String id) =>
      _write('POST', '/kho/docs/${_e(id)}/void-request/approve', const {});

  /// Không cho huỷ (`kho.close`): phiếu giữ nguyên, [note] không bắt buộc.
  Future<void> rejectVoid(String id, {String? note}) => _write(
    'POST',
    '/kho/docs/${_e(id)}/void-request/reject',
    {'note': (note?.trim().isEmpty ?? true) ? null : note!.trim()},
  );

  /// Điền giá phiếu NK / PM đang chờ giá (Bản Chính 5B-3, `PUT
  /// /kho/docs/{id}/prices`, `kho.cost`, `idempotency`): [prices] theo thứ
  /// tự dòng (`KhoInDoc.priceLines`), mỗi số ≥ 1đ. Phiếu ghi sổ, cây bán
  /// được. 422 `id` (không còn chờ giá), `prices` (lệch số dòng).
  Future<void> fillDocPrices(String id, List<int> prices) =>
      _write('PUT', '/kho/docs/${_e(id)}/prices', {'prices': prices});

  /// Kho đến nhận phiếu chuyển đang chở (`POST /kho/docs/{id}/receive`,
  /// `kho.write`, `idempotency`): món không về ở lại kho gửi.
  Future<void> receiveTransfer(
    String id, {
    List<String> missingUnitIds = const [],
    List<String> missingItemIds = const [],
    String? note,
  }) => _write('POST', '/kho/docs/${_e(id)}/receive', {
    'missing_unit_ids': missingUnitIds,
    'missing_item_ids': missingItemIds,
    'note': (note?.trim().isEmpty ?? true) ? null : note!.trim(),
  });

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

  // ---------------- Phiếu kho chung (Bản Chính 6E) ----------------

  /// Trang Phiếu kho (`GET /kho/docs`, API #353): mọi phiếu trừ kiểm kê, mới
  /// nhất trước. [todo]: chỉ phiếu cần xử lý (chờ nhận, chờ duyệt, chờ giá,
  /// có yêu cầu huỷ chờ duyệt).
  Future<({List<KhoDocRow> items, int total})> docList(
    KhoDocsQuery query, {
    bool todo = false,
    int page = 1,
    int perPage = 20,
  }) async {
    final res = await _api.get(
      '/kho/docs',
      query: {
        ...query.params,
        'todo': todo ? 1 : null,
        'page': page,
        'per_page': perPage,
      },
    );
    final meta = res.raw['meta'] is Map
        ? (res.raw['meta'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final items = res.list.map(KhoDocRow.fromJson).toList();
    return (items: items, total: meta.intOr('total', items.length));
  }

  // ---------------- nhập hàng (KHO-4) ----------------

  /// Sổ Nhập kho (`GET /kho/docs?type=LO,PM,NL,NK,TH`, web `InboundPage`):
  /// một trang chứng từ mới nhất trước + tổng số khớp lọc.
  Future<({List<KhoInDoc> items, int total})> inboundDocs(
    KhoInQuery query, {
    int page = 1,
    int perPage = KhoApi.maxPerPage,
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
    int perPage = KhoApi.maxPerPage,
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
      query: {'type': 'KK', 'page': 1, 'per_page': KhoApi.maxPerPage},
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
                // Sai serial chỉ ghi qua `POST /kho/counts/{id}/serial`.
                KhoCountMark.wrong => 'wrong',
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

  /// Ghi Sai serial (`POST /kho/counts/{id}/serial`, `kho.dot3a`; Bản Chính
  /// 5B): dòng thành Sai serial, `serial_found` = serial trên đàn; sổ chỉ đổi
  /// lúc hoàn tất. 422 `serial` (trùng, giống sổ, cây đã khoá) / `unit_id`.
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

  /// Hoàn tất (Bản Chính 5B): không ghi sổ — cây Không thấy + hàng mới lệch
  /// thành một phiếu điều chỉnh chờ duyệt (`meta.adjust_code`); cây chưa kiểm
  /// giữ nguyên. [fixSerials] = sửa serial trong sổ theo các dòng Sai serial
  /// (422 `fix_serials` khi serial trùng / cây đã khoá).
  Future<KhoCount> completeCount(
    String countId, {
    required bool fixSerials,
  }) async => KhoCount.fromJson(
    await _write('POST', '/kho/counts/${_e(countId)}/complete', {
      'fix_serials': fixSerials,
    }),
  );

  /// Bỏ phiếu kiểm kê (`DELETE /kho/counts/{id}`): kết quả đã quét mất.
  Future<void> deleteCount(String countId) =>
      _write('DELETE', '/kho/counts/${_e(countId)}');

  // ---------------- Ký gửi (KG) & Trả hàng NCC (RTV) ----------------

  /// Xuất ký gửi / cho mượn (`POST /kho/consignments/send`, `kho.write`).
  Future<KhoDocRow> sendConsignment(Map<String, Object?> body) async =>
      KhoDocRow.fromJson(await _write('POST', '/kho/consignments/send', body));

  /// Nhận lại hàng ký gửi (`POST /kho/consignments/return`, `kho.write`).
  Future<KhoDocRow> returnConsignment(Map<String, Object?> body) async =>
      KhoDocRow.fromJson(
        await _write('POST', '/kho/consignments/return', body),
      );

  /// Trả hàng lại NCC (`POST /kho/vendor-returns`, `kho.write`).
  Future<KhoDocRow> createVendorReturn(Map<String, Object?> body) async =>
      KhoDocRow.fromJson(await _write('POST', '/kho/vendor-returns', body));
}
