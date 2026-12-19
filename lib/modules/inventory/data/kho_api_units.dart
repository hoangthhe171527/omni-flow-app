part of 'kho_api.dart';

mixin _KhoUnitCalls on _KhoApiBase {
  /// Lập phiếu điều chỉnh (`POST /kho/adjustments`, `kho.adjust`,
  /// `idempotency`): thân [khoAdjustBody]. Người có `kho.adjust.approve` →
  /// phiếu Đã ghi; người khác → Chờ duyệt (chưa đổi tồn). 422 theo ô:
  /// `unit_ids`, `items.N.qty`, `account_id`, `date` (tháng khoá sổ)…
  Future<KhoAdjustDoc> createAdjustment(Map<String, Object?> body) async =>
      KhoAdjustDoc.fromJson(await _write('POST', '/kho/adjustments', body));

  // ---------------- phiếu điều chỉnh: duyệt / từ chối / huỷ ----------------

  /// Phiếu điều chỉnh mới nhất trước (`GET /kho/docs?type=DC`): [status]
  /// `pending` · `posted` · null (mọi trạng thái); [reason] lọc ở máy chủ
  /// (API #278). Một trang [KhoApi.maxPerPage] phiếu + tổng số khớp lọc.
  Future<({List<KhoAdjustDoc> items, int total})> adjustments({
    String? status,
    String? reason,
    int perPage = KhoApi.maxPerPage,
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

  /// Đưa nhiều cây vào tân trang hàng loạt (`POST /tasks/refurb/batch`, Wave 2).
  Future<({int created, int skipped})> batchRefurb({
    required List<String> unitIds,
    String? request,
    String? assigneeId,
    String? dueDate,
    String? note,
  }) async {
    final o = await _write('POST', '/tasks/refurb/batch', {
      'unit_ids': unitIds,
      if (request != null && request.isNotEmpty) 'request': request,
      if (assigneeId != null && assigneeId.isNotEmpty)
        'assignee_id': assigneeId,
      if (dueDate != null && dueDate.isNotEmpty) 'due_date': dueDate,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
    return (created: o.intOr('created'), skipped: o.intOr('skipped'));
  }

  /// Mở / đổi chế độ bán trước hàng loạt nhiều lô (`POST /kho/lots/presale-batch`, Wave 2).
  Future<int> presaleBatch({
    required List<String> lotIds,
    required String presaleMode,
    List<String>? presaleSales,
  }) async {
    final o = await _write('POST', '/kho/lots/presale-batch', {
      'lot_ids': lotIds,
      'presale_mode': presaleMode,
      'presale_sales': ?presaleSales,
    });
    return o.intOr('updated', lotIds.length);
  }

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
}
