import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../inventory/inventory_domain.dart';
import '../domain/nk_costs.dart';
import '../domain/nk_forwarders.dart';
import '../domain/nk_history.dart';
import '../domain/nk_lot_grid.dart';
import '../domain/nk_lot_ops.dart';
import '../domain/nk_models.dart';
import '../domain/nk_pay.dart';
import '../domain/nk_reports.dart';

final nkApiProvider = Provider<NkApi>((ref) {
  return NkApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  );
});

/// Cài đặt Nhập khẩu (`GET /nk/settings`): các bước quy trình + mẫu dòng
/// Thanh toán lô.
class NkSettings {
  const NkSettings({this.steps = const [], this.payTemplate});

  final List<NkStep> steps;
  final NkPayTemplate? payTemplate;
}

/// Kết quả lưu tờ khai: lô sau khi lưu + các câu báo của API (khoản đã tách,
/// đã có, đã sửa theo số mới…).
typedef NkCustomsSaved = ({NkLot lot, List<String> notes});

/// Client app Nhập khẩu: lô đọc từ `GET /kho/lots` (cùng lô với Kho), sửa hành
/// trình + đánh dấu việc qua `/nk/lots/{id}/*`. Đường dẫn tương đối với
/// `/api/v1`; tên khoá đúng `NkShipRequest` / `NkProcRequest`.
///
/// MỌI lệnh ghi gửi `Idempotency-Key` ([IdempotencyKeys]): route tiền / chứng
/// từ của API có middleware `idempotency` (`Kho/Interfaces/routes.php`); route
/// không có thì máy chủ bỏ qua header.
class NkApi {
  NkApi(this._api, [IdempotencyKeys? keys]) : _keys = keys ?? IdempotencyKeys();

  final ApiClient _api;
  final IdempotencyKeys _keys;

  static String _e(String id) => Uri.encodeComponent(id);

  /// Một lệnh ghi có khoá chống gửi lặp.
  Future<NkLot> _write(String method, String path, [Object? body]) =>
      _keys.run(IdempotencyKeys.signature(method, path, body), (headers) async {
        final res = await _api.send(method, path, body: body, headers: headers);
        return NkLot.fromJson(res.object);
      });

  Future<NkLotsPageData> listLotsPage({
    int page = 1,
    int perPage = 100,
    String? status,
    String? supplierId,
    String? q,
  }) async {
    final res = await _api.get(
      '/kho/lots',
      query: {
        'page': page,
        'per_page': perPage.clamp(1, 100),
        if (status != null && status.isNotEmpty) 'status': status,
        if (supplierId != null && supplierId.isNotEmpty)
          'supplier_id': supplierId,
        if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      },
    );
    return NkLotsPageData.fromResponse(res.list, res.raw['meta']);
  }

  Future<List<NkLot>> listLots() async => (await listLotsPage()).lots;

  /// Một lô đủ dữ liệu (cược, tờ khai, khoản chi) — `GET /kho/lots/{id}`.
  Future<NkLot> lot(String id) async {
    final res = await _api.get('/kho/lots/${_e(id)}');
    return NkLot.fromJson(res.object);
  }

  /// Lô mới đủ ô (`POST /kho/lots`, `kho.write`, middleware `idempotency`) —
  /// thân dựng bởi `nkLotBody`. Trả lô Kho đủ cây.
  Future<KhoLot> createLotFull(Map<String, Object?> body) => _keys.run(
    IdempotencyKeys.signature('POST', '/kho/lots', body),
    (headers) async {
      final res = await _api.send(
        'POST',
        '/kho/lots',
        body: body,
        headers: headers,
      );
      return KhoLot.fromJson(res.object);
    },
  );

  /// Sửa lô (`PUT /kho/lots/{id}`, `kho.write`, `idempotency`): đầu lô và /
  /// hoặc `items` + `news` (lô đã về kho → 422 `items`).
  Future<KhoLot> updateLot(String id, Map<String, Object?> body) {
    final path = '/kho/lots/${_e(id)}';
    return _keys.run(IdempotencyKeys.signature('PUT', path, body), (
      headers,
    ) async {
      final res = await _api.send('PUT', path, body: body, headers: headers);
      return KhoLot.fromJson(res.object);
    });
  }

  /// Xoá lô (`DELETE /kho/lots/{id}`, `kho.settings`, `idempotency`). Còn lý
  /// do chặn → 422 `errors.id` là danh sách lý do. [confirmCode]: mã lô người
  /// dùng gõ lại, sai → 422 `confirm_code`.
  Future<void> deleteLot(String id, String confirmCode) {
    final path = '/kho/lots/${_e(id)}';
    final body = {'confirm_code': confirmCode};
    return _keys.run(IdempotencyKeys.signature('DELETE', path, body), (
      headers,
    ) async {
      await _api.send('DELETE', path, body: body, headers: headers);
    });
  }

  /// Lệnh ghi lô Kho có khoá chống gửi lặp; [parse] đọc `data`.
  Future<T> _khoWrite<T>(
    String method,
    String path,
    Object? body,
    T Function(Map<String, dynamic> data) parse,
  ) =>
      _keys.run(IdempotencyKeys.signature(method, path, body), (headers) async {
        final res = await _api.send(method, path, body: body, headers: headers);
        return parse(res.object);
      });

  // ---------------- nhận hàng, ngày nhận, mở chốt, chốt (NK-3) ----------------

  /// Nhập kho (`POST /kho/lots/{id}/receive`, `kho.write`, `idempotency`):
  /// thân dựng bởi `nkReceiveBody`. Bản Chính đợt 5: nhập đủ cả lô — gửi
  /// `items` thì phải đủ mọi cây còn mở. 422 `date` (sau hôm nay / tháng khoá
  /// sổ), `items` (thiếu cây, không có gì để nhận).
  Future<NkReceiveResult> receive(String id, Map<String, Object?> body) =>
      _khoWrite('POST', '/kho/lots/${_e(id)}/receive', body, (d) {
        final doc = d['doc'] is Map ? d.child('doc') : null;
        return (
          lot: KhoLot.fromJson(d.child('lot')),
          docCode: doc?.str('code'),
          skipped: [
            for (final s in d.mapList('skipped')) s.strOr('serial', ''),
          ],
        );
      });

  /// Bỏ cây không có trong container khỏi lô (`POST /kho/lots/{id}/drop`,
  /// `kho.write` + `kho.cost`, idempotency): đơn đặt trước cây đó mất dòng
  /// giữ, sale nhận chuông. Gọi lại với cây đã bỏ là an toàn.
  Future<KhoLot> dropRows(String id, List<String> iids) => _khoWrite(
    'POST',
    '/kho/lots/${_e(id)}/drop',
    {'items': iids},
    KhoLot.fromJson,
  );

  /// Kho báo cây không về (`POST /kho/lots/{id}/report-missing`, `kho.write`):
  /// chuông cho người sửa được lô, lô không đổi.
  Future<void> reportMissing(String id, List<String> iids, String? note) =>
      _khoWrite('POST', '/kho/lots/${_e(id)}/report-missing', {
        'items': iids,
        'note': ?note,
      }, (_) {});

  /// Xem trước chốt giá vốn (`GET /kho/lots/{id}/close-preview`, chỉ đọc):
  /// [rate] vắng = tỉ lệ gợi ý.
  Future<NkClosePreview> closePreview(String id, double? rate) async {
    final q = rate != null && rate > 0 ? '?rate=$rate' : '';
    final res = await _api.get('/kho/lots/${_e(id)}/close-preview$q');
    return NkClosePreview.fromJson(res.object);
  }

  /// Sửa ngày nhận (`PUT /kho/lots/{id}/received-at`, `kho.close`): 422
  /// `date` khi sau hôm nay hoặc tháng cũ / mới đã khoá sổ.
  Future<KhoLot> setReceivedAt(String id, String date) => _khoWrite(
    'PUT',
    '/kho/lots/${_e(id)}/received-at',
    {'date': date},
    KhoLot.fromJson,
  );

  /// Bỏ nhập kho (`POST /kho/lots/{id}/unreceive`, `kho.close`): cây rời tồn
  /// kho, phiếu nhận + phiếu chốt bị huỷ. Hàng mới đang giữ cho đơn → 422.
  /// [confirmCode]: mã lô người dùng gõ lại; API so lại, sai → 422
  /// `confirm_code` (như web).
  Future<KhoLot> unreceive(String id, String confirmCode) => _khoWrite(
    'POST',
    '/kho/lots/${_e(id)}/unreceive',
    {'confirm_code': confirmCode},
    KhoLot.fromJson,
  );

  /// Mở chốt giá vốn (`POST /kho/lots/{id}/reopen`, `kho.close` + `kho.cost`):
  /// [reason] một mã của [nkReopenReasons]; [note] ≤ 300 ký tự (bắt buộc khi
  /// `manual`).
  Future<KhoLot> reopen(String id, String reason, String? note) => _khoWrite(
    'POST',
    '/kho/lots/${_e(id)}/reopen',
    {'reason': reason, 'note': note},
    KhoLot.fromJson,
  );

  /// Chốt giá vốn (`POST /kho/lots/{id}/close`, `kho.close` + `kho.cost`):
  /// lô còn nợ / khoản chưa trả cần [overrideReason] (422 `override_reason`);
  /// lệch ≥ 5% so với tỉ lệ đang dùng cần [confirmRateChange] (422 `rate`);
  /// lô chưa về kho → 422 `rate`.
  Future<KhoLot> close(
    String id, {
    required double rate,
    String? overrideReason,
    bool confirmRateChange = false,
  }) {
    final reason = overrideReason?.trim();
    return _khoWrite('POST', '/kho/lots/${_e(id)}/close', {
      'rate': rate,
      if (reason != null && reason.isNotEmpty) 'override_reason': reason,
      if (confirmRateChange) 'confirm_rate_change': true,
    }, (d) => KhoLot.fromJson(d.child('lot')));
  }

  /// Thay cả danh sách tệp của lô (`PUT /kho/lots/{id}/files`, `kho.write` |
  /// `nk.write`; ≤ 20 tệp).
  Future<KhoLot> saveFiles(String id, List<KhoFile> files) =>
      _khoWrite('PUT', '/kho/lots/${_e(id)}/files', {
        'files': [for (final f in files) f.toJson()],
      }, KhoLot.fromJson);

  // ---------------- đặt trước (NK-3) ----------------

  /// Đơn của một cây đặt trước (`GET /orders/{id}`): mã, khách, dòng chờ.
  Future<NkPreOrder> preOrder(String orderId) async =>
      NkPreOrder.fromJson((await _api.get('/orders/${_e(orderId)}')).object);

  /// Sửa giá cây đặt trước (`PATCH /orders/{id}/lines/{lineId}/price`,
  /// `orders.write` + `inventory.reserve`): `unit_price` ≥ 1, ghi chú ≤ 200.
  Future<void> repricePre(
    String orderId,
    String lineId, {
    required int price,
    String? note,
  }) async {
    final path = '/orders/${_e(orderId)}/lines/${_e(lineId)}/price';
    final body = {'unit_price': price, 'note': note};
    await _keys.run(IdempotencyKeys.signature('PATCH', path, body), (
      headers,
    ) async {
      await _api.send('PATCH', path, body: body, headers: headers);
    });
  }

  /// Bỏ đặt trước khi đơn còn mở: gỡ dòng chờ khỏi đơn (`DELETE
  /// /orders/{id}/lines/{lineId}`) — cây mở bán lại trong lô.
  Future<void> removePreLine(String orderId, String lineId) async {
    final path = '/orders/${_e(orderId)}/lines/${_e(lineId)}';
    await _keys.run(IdempotencyKeys.signature('DELETE', path), (headers) async {
      await _api.send('DELETE', path, headers: headers);
    });
  }

  /// Bỏ đặt trước mồ côi (đơn đã huỷ / không còn): `DELETE
  /// /kho/lots/{id}/items/{iid}/pre` (`kho.write`).
  Future<KhoLot> releasePre(String lotId, String iid) => _khoWrite(
    'DELETE',
    '/kho/lots/${_e(lotId)}/items/${_e(iid)}/pre',
    null,
    KhoLot.fromJson,
  );

  /// Danh mục hàng (`GET /kho/catalog`, `kho.read`) — "Điền theo danh mục".
  Future<List<NkCatalogRef>> catalog() async {
    final res = await _api.get('/kho/catalog');
    int? n(Object? v) => v is num ? v.round() : null;
    return [
      for (final c in res.list)
        (
          kindId: c.str('kind_id'),
          brand: c.str('brand'),
          model: c.str('model'),
          size: c['size']?.toString(),
          pedal: c['pedal']?.toString(),
          ws: n(c['ws']),
          rt: n(c['rt']),
        ),
    ];
  }

  /// Lưu tờ khai hải quan (`PUT /nk/lots/{id}/customs`, `nk.write` +
  /// `kho.cost`, middleware `idempotency`) — thân dựng bởi
  /// `NkCustomsDraft.body`. 422: ô của `NkCustomsRequest`; `add_to_costs`
  /// (`nk_lot_closed`) / `duty|vat|fee` (`nk_cus_lot_closed`) khi lô đã chốt
  /// giá vốn; khoản đã trả trong tháng khoá sổ.
  Future<NkCustomsSaved> saveCustoms(String lotId, Map<String, Object?> body) {
    final path = '/nk/lots/${_e(lotId)}/customs';
    return _keys.run(IdempotencyKeys.signature('PUT', path, body), (
      headers,
    ) async {
      final res = await _api.send('PUT', path, body: body, headers: headers);
      final notes = res.raw['notes'];
      return (
        lot: NkLot.fromJson(res.object),
        notes: [
          if (notes is List)
            for (final n in notes)
              if (n is String && n.trim().isNotEmpty) n,
        ],
      );
    });
  }

  /// Ghi cược vỏ (`POST /nk/lots/{id}/deposits`, `nk.write` + `kho.cost`).
  Future<NkLot> addDeposit(
    String lotId, {
    required int amount,
    required String date,
    String? holder,
    String? accountId,
    String? note,
    List<Map<String, Object?>>? pays,
  }) => _write('POST', '/nk/lots/${_e(lotId)}/deposits', {
    'amount': amount,
    'date': date,
    'holder': ?holder,
    'account_id': ?accountId,
    'note': ?note,
    'pays': ?pays,
  });

  /// Hoàn cược: [returned] ≤ số cược, phần trừ thành khoản chi của lô.
  Future<NkLot> returnDeposit(
    String lotId,
    String depositId, {
    required int returned,
    required String date,
    String? accountId,
    String? reason,
    List<Map<String, Object?>>? pays,
  }) =>
      _write('POST', '/nk/lots/${_e(lotId)}/deposits/${_e(depositId)}/return', {
        'returned': returned,
        'date': date,
        'account_id': ?accountId,
        'reason': ?reason,
        'pays': ?pays,
      });

  Future<NkLot> deleteDeposit(String lotId, String depositId) =>
      _write('DELETE', '/nk/lots/${_e(lotId)}/deposits/${_e(depositId)}');

  /// Thêm khoản của lô (`POST /kho/lots/{id}/costs`; `kho.cost` + `kho.write`
  /// hoặc `finance.expenses`).
  Future<NkLot> addCost(String lotId, Map<String, Object?> body) =>
      _write('POST', '/kho/lots/${_e(lotId)}/costs', body);

  /// Sửa một khoản: chỉ gửi trường đổi; `files` thay cả danh sách.
  Future<NkLot> updateCost(
    String lotId,
    String cid,
    Map<String, Object?> changes,
  ) => _write('PUT', '/kho/lots/${_e(lotId)}/costs/${_e(cid)}', changes);

  Future<NkLot> deleteCost(String lotId, String cid) =>
      _write('DELETE', '/kho/lots/${_e(lotId)}/costs/${_e(cid)}');

  /// Lưu cả lưới (`PUT /kho/lots/{id}/costs`, NK-16) KHÔNG đổi khoản nào:
  /// [cids] là MỌI khoản của lô theo thứ tự (chỉ `cid` = giữ nguyên — API
  /// `costEdited`), kèm thứ tự dòng [payRows] và / hoặc Giá trên invoice.
  Future<NkLot> saveCostGrid(
    String lotId, {
    required List<String> cids,
    List<({String name, bool yen})>? payRows,
    bool setInvoice = false,
    int? invoiceYen,
  }) => _write('PUT', '/kho/lots/${_e(lotId)}/costs', {
    'costs': [
      for (final c in cids) {'cid': c},
    ],
    if (payRows != null)
      'pay_rows': [
        // Đa ngành Đợt 4: chỉ cờ chung `fx`, không gửi `yen` cũ.
        for (final r in payRows) {'name': r.name, 'fx': r.yen},
      ],
    if (setInvoice) 'invoice_fx': invoiceYen,
  });

  // ---------------- chia khoản chi nhiều lô (NK-5) ----------------

  /// Các khoản chia nhiều lô (`GET /kho/cost-splits`, `kho.write` |
  /// `finance.expenses` + `kho.cost`), mới nhất trước.
  Future<List<NkCostSplit>> costSplits() async {
    final res = await _api.get('/kho/cost-splits');
    return res.list.map(NkCostSplit.fromJson).toList();
  }

  /// Tạo ([sid] null, `POST`) hoặc sửa cả nhóm (`PUT /kho/cost-splits/{sid}`),
  /// middleware `idempotency`. 422: `name`, `amount`, `date` (ngày tương lai /
  /// tháng khoá sổ), `lots` (tổng tự nhập lệch, không có nền, lô đã có phí dịch
  /// vụ hải quan).
  Future<NkCostSplit> saveCostSplit(String? sid, Map<String, Object?> body) =>
      _khoWrite(
        sid == null ? 'POST' : 'PUT',
        sid == null ? '/kho/cost-splits' : '/kho/cost-splits/${_e(sid)}',
        body,
        NkCostSplit.fromJson,
      );

  /// Xoá cả nhóm khỏi mọi lô (`DELETE /kho/cost-splits/{sid}`, idempotency).
  Future<void> deleteCostSplit(String sid) {
    final path = '/kho/cost-splits/${_e(sid)}';
    return _keys.run(IdempotencyKeys.signature('DELETE', path), (
      headers,
    ) async {
      await _api.send('DELETE', path, headers: headers);
    });
  }

  Future<NkSettings> settings() async =>
      _settingsOf((await _api.get('/nk/settings')).object);

  /// Lưu cài đặt Nhập khẩu (`PUT /nk/settings`, `nk.settings`) — thân dựng bởi
  /// `NkProcessDraft.body` / `resetBody` (chỉ `process`;
  /// `process: null` = về quy trình mẫu). Route KHÔNG có middleware
  /// `idempotency` (lưu cả danh sách, gửi lại vẫn ra cùng kết quả) nên không
  /// gửi khoá. 422: `process` (trống / quá 30 bước), `process.N.name|days|docs`.
  Future<NkSettings> saveSettings(Map<String, Object?> body) async {
    final res = await _api.put('/nk/settings', body: body);
    return _settingsOf(res.object);
  }

  static NkSettings _settingsOf(Map<String, dynamic> o) {
    return NkSettings(
      steps: o.mapList('process').map(NkStep.fromJson).toList(),
      payTemplate: o['pay_template'] is Map
          ? NkPayTemplate.fromJson(
              Map<String, dynamic>.from(o['pay_template'] as Map),
            )
          : null,
    );
  }

  Future<List<NkStep>> process() async => (await settings()).steps;

  Future<List<NkForwarder>> forwarders() async => (await forwardersPage()).rows;

  // ---------------- đại lý hải quan + bảng kê (NK-6) ----------------

  /// Danh bạ đại lý + 4 thẻ (`GET /nk/forwarders` → `data`, `meta.summary`;
  /// `nk.read`). Tiền (chi phí logistics, phí theo lô) chỉ khi `kho.cost`.
  Future<NkFwdPage> forwardersPage() async {
    final res = await _api.get('/nk/forwarders');
    final meta = res.raw['meta'];
    final summary = meta is Map && meta['summary'] is Map
        ? NkFwdSummary.fromJson(
            Map<String, dynamic>.from(meta['summary'] as Map),
          )
        : const NkFwdSummary();
    return (
      rows: res.list.map(NkForwarder.fromJson).toList(),
      summary: summary,
    );
  }

  /// Thêm ([id] null, `POST`) / sửa (`PUT /nk/forwarders/{id}`; cả `quotes`)
  /// đại lý — `nk.write`. 422: `name` (trống / trùng), `email`, `accts.N.*`.
  Future<NkForwarder> saveForwarder(String? id, Map<String, Object?> body) =>
      _khoWrite(
        id == null ? 'POST' : 'PUT',
        id == null ? '/nk/forwarders' : '/nk/forwarders/${_e(id)}',
        body,
        NkForwarder.fromJson,
      );

  /// Xoá đại lý (`DELETE /nk/forwarders/{id}`, `nk.settings`): còn lô gắn /
  /// có bảng kê → 422 `id`.
  Future<void> deleteForwarder(String id) {
    final path = '/nk/forwarders/${_e(id)}';
    return _keys.run(IdempotencyKeys.signature('DELETE', path), (
      headers,
    ) async {
      await _api.send('DELETE', path, headers: headers);
    });
  }

  /// Nhập / bỏ ghi trả bảng kê (`PUT /nk/forwarders/{id}/bills`, `nk.write` +
  /// `kho.cost`, `idempotency`). 422 `split` (lô đại lý khác, lô đã có bảng
  /// kê, tổng lệch), `date` (tháng khoá sổ). Trả đại lý sau khi lưu.
  Future<NkForwarder> saveBill(String fid, Map<String, Object?> body) =>
      _khoWrite(
        'PUT',
        '/nk/forwarders/${_e(fid)}/bills',
        body,
        NkForwarder.fromJson,
      );

  /// Ghi đã trả / sửa thanh toán (`POST …/bills/{bill}/pay`, idempotency):
  /// `paid_at` ≤ hôm nay, `pays` 1–10 dòng, tổng = bảng kê.
  Future<NkForwarder> payBill(
    String fid,
    String billId, {
    required String paidAt,
    required List<NkBillPay> pays,
  }) => _khoWrite('POST', '/nk/forwarders/${_e(fid)}/bills/${_e(billId)}/pay', {
    'paid_at': paidAt,
    'pays': [
      for (final p in pays) {'account_id': p.accountId, 'amount': p.amount},
    ],
  }, NkForwarder.fromJson);

  /// Xoá bảng kê (`DELETE …/bills/{bill}`, idempotency): khoản ước tính bị
  /// thay được trả lại lô.
  Future<NkForwarder> deleteBill(String fid, String billId) => _khoWrite(
    'DELETE',
    '/nk/forwarders/${_e(fid)}/bills/${_e(billId)}',
    null,
    NkForwarder.fromJson,
  );

  /// Tỉ giá lần trả ¥ gần nhất của mọi lô (`GET /nk/reports/fx/payments` →
  /// `summary.last.rate`, D4). Null khi chưa có lần trả nào. Đa ngành Đợt 4:
  /// [currency] = ngoại tệ của lô (`?currency=`, chỉ tính lô cùng mã; ₫ / 1
  /// đơn vị lớn). Null = ngoại tệ của gói (API cũ: ¥).
  Future<double?> lastFxRate({String? currency}) async {
    final res = await _api.get(
      '/nk/reports/fx/payments',
      query: currency == null ? null : {'currency': currency},
    );
    return res.object.child('summary').child('last').dbl('rate');
  }

  // ---------------- báo cáo (NK-9): `nk.read` + `kho.cost` ----------------

  /// Vận chuyển (`GET /nk/reports/shipping`): so sánh công ty + từng lô.
  Future<NkShipping> shipping() async {
    final res = await _api.get('/nk/reports/shipping');
    return NkShipping.fromJson(res.object);
  }

  /// Tỉ giá bình quân theo tháng (`GET /nk/reports/fx`, mới nhất trước).
  /// Đa ngành Đợt 4: [currency] = `?currency=` (null = ngoại tệ của gói);
  /// `currencies` (mã đang có) đọc ở `meta.currencies` hoặc gốc phản hồi khi
  /// API trả.
  Future<NkFxMonthsPage> fxMonths({String? currency}) async {
    final res = await _api.get(
      '/nk/reports/fx',
      query: currency == null ? null : {'currency': currency},
    );
    final meta = res.raw['meta'];
    return (
      months: res.list.map(NkFxMonth.fromJson).toList(),
      currencies: nkFxCodes(
        res.raw['currencies'] ?? (meta is Map ? meta['currencies'] : null),
      ),
    );
  }

  /// Từng lần trả tiền yên + thẻ (`GET /nk/reports/fx/payments`, khả năng
  /// `nk.dot4`; ≤ 200 dòng). [currency] như [fxMonths].
  Future<NkFxPayments> fxPayments({String? currency}) async {
    final res = await _api.get(
      '/nk/reports/fx/payments',
      query: currency == null ? null : {'currency': currency},
    );
    return NkFxPayments.fromJson(res.object);
  }

  /// Cược vỏ container của mọi lô (`GET /nk/deposits`, API #326 — `nk.read`
  /// + `kho.cost`): đang giữ trước, một trang ≤ 100 dòng + thẻ tổng.
  Future<NkDepositsPage> listDeposits() async {
    final res = await _api.get(
      '/nk/deposits',
      query: const {'status': 'all', 'per_page': 100},
    );
    return NkDepositsPage.fromRaw(res.raw);
  }

  /// Phân tích nhà cung cấp (`GET /nk/reports/suppliers?year=`); [year] null
  /// = mọi lô.
  Future<List<NkSupplierStat>> supplierReport(int? year) async {
    final res = await _api.get(
      '/nk/reports/suppliers',
      query: year == null ? null : {'year': year},
    );
    return res.list.map(NkSupplierStat.fromJson).toList();
  }

  /// Nhật ký hệ thống của một lô (`GET /audit/logs`, quyền xem nhật ký).
  Future<List<NkAuditEntry>> lotAudit(String lotId) async {
    final res = await _api.get(
      '/audit/logs',
      query: {'target_type': 'kho_lot', 'target_id': lotId, 'per_page': 50},
    );
    return res.list.map(NkAuditEntry.fromJson).toList();
  }

  /// `PUT /nk/lots/{id}/ship` — chỉ gửi khoá đã đổi; null = xoá giá trị.
  Future<NkLot> updateShip(String id, Map<String, Object?> changes) =>
      _write('PUT', '/nk/lots/${_e(id)}/ship', changes);

  /// `PUT /nk/lots/{id}/proc` `{key, done}` — đánh dấu / bỏ một việc tay.
  Future<NkLot> markProc(String id, String key, bool done) =>
      _write('PUT', '/nk/lots/${_e(id)}/proc', {'key': key, 'done': done});
}
