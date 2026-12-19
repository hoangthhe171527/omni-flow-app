import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/core/module/module_route.dart';
import 'package:omni_app/modules/import/data/nk_api.dart';
import 'package:omni_app/modules/import/domain/nk_costs.dart';
import 'package:omni_app/modules/import/domain/nk_customs.dart';
import 'package:omni_app/modules/import/domain/nk_forwarders.dart';
import 'package:omni_app/modules/import/domain/nk_lot_ops.dart';
import 'package:omni_app/modules/import/import_module.dart';
import 'package:omni_app/modules/import/domain/nk_history.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/domain/nk_pay.dart';
import 'package:omni_app/modules/import/domain/nk_reports.dart';
import 'package:omni_app/modules/import/domain/nk_lot_grid.dart';
import 'package:omni_app/modules/import/presentation/customs_form_page.dart';
import 'package:omni_app/modules/import/presentation/customs_page.dart';
import 'package:omni_app/modules/import/presentation/lot_form_page.dart';
import 'package:omni_app/modules/import/presentation/lot_items_page.dart';
import 'package:omni_app/modules/import/presentation/lots_page.dart';
import 'package:omni_app/modules/import/presentation/nk_hub_pages.dart';
import 'package:omni_app/modules/import/presentation/process_edit_page.dart';
import 'package:omni_app/modules/import/presentation/process_page.dart';
import 'package:omni_app/modules/import/presentation/track_page.dart';
import 'package:omni_app/modules/import/routes.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/inventory_module.dart';
import 'package:omni_app/modules/orders/routes.dart';

/// Đồ dùng chung của test Nhập khẩu (không phải file test): API giả có trạng
/// thái, lô mẫu, dựng màn qua GoRouter thật.

/// API Nhập khẩu giả: lô trong bộ nhớ, mỗi lần ghi sửa lô rồi trả lô mới —
/// đọc lại (`lot(id)`) thấy đúng điều đã ghi, như máy chủ.
class FakeNkApi extends NkApi {
  FakeNkApi(List<NkLot> lots, {this.failProc = false})
    : byId = {for (final l in lots) l.id: l},
      super(ApiClient(Dio()));

  final Map<String, NkLot> byId;
  final bool failProc;
  final ships = <(String, Map<String, Object?>)>[];
  final procs = <(String, String, bool)>[];
  final created = <Map<String, Object?>>[];
  final lotUpdates = <(String, Map<String, Object?>)>[];
  final lotDeletes = <(String, String)>[];

  /// Lô dạng Kho (form lô, Hàng của lô) — `FakeKhoApi` đọc cùng bản đồ.
  final khoLots = <String, KhoLot>{...fakeKhoLots};
  final deposits = <(String, int, String, String?, String?)>[];
  final returns = <(String, int, String, String?, String?)>[];
  final deleted = <String>[];
  final costAdds = <(String, Map<String, Object?>)>[];
  final costEdits = <(String, String, Map<String, Object?>)>[];
  final costDeletes = <String>[];
  final grids = <(String, List<String>, List<String>?, bool, int?)>[];

  /// Lỗi ném ra ở lần ghi tiền kế tiếp (422 theo ô, lỗi mạng…).
  Object? failNext;
  List<NkAuditEntry> audit = const [];

  void _maybeFail() {
    final e = failNext;
    if (e != null) {
      failNext = null;
      throw e;
    }
  }

  @override
  Future<List<NkLot>> listLots() async => byId.values.toList();

  @override
  Future<NkLotsPageData> listLotsPage({
    int page = 1,
    int perPage = 100,
    String? status,
    String? supplierId,
    String? q,
  }) async {
    final lots = await listLots();
    return NkLotsPageData(
      lots: lots,
      total: lots.length,
      page: page,
      perPage: perPage,
      lastPage: 1,
    );
  }

  /// Cược của mọi lô (tab Chi phí lô › Cược đang giữ).
  NkDepositsPage depositsPage = const NkDepositsPage();
  int depositsCalls = 0;

  @override
  Future<NkDepositsPage> listDeposits() async {
    depositsCalls++;
    return depositsPage;
  }

  @override
  Future<NkLot> lot(String id) async => byId[id]!;

  /// Cài đặt Nhập khẩu (NK-8: quy trình + VAT) — `saveSettings` ghi lại.
  NkSettings settingsData = const NkSettings(
    steps: fakeSteps,
    payTemplate: fakeTemplate,
  );
  final settingsSaves = <Map<String, Object?>>[];

  @override
  Future<NkSettings> settings() async => settingsData;

  @override
  Future<NkSettings> saveSettings(Map<String, Object?> body) async {
    settingsSaves.add(body);
    _maybeFail();
    final raw = body['process'];
    settingsData = NkSettings(
      steps: raw == null
          ? fakeSteps
          : [
              for (final s in raw as List)
                NkStep.fromJson(Map<String, dynamic>.from(s as Map)),
            ],
      payTemplate: settingsData.payTemplate,
    );
    return settingsData;
  }

  /// Danh bạ đại lý (NK-6) — test ghi đè để có hồ sơ đủ ô.
  List<NkForwarder> fwds = const [
    NkForwarder(
      id: 'f1',
      name: 'Sao Mai',
      feeByLot: {'l64': NkServiceFee(vnd: 5000000, status: 'paid')},
    ),
    NkForwarder(id: 'f2', name: 'Cũ', off: true),
  ];
  NkFwdSummary fwdSummary = const NkFwdSummary();
  final fwdSaves = <(String?, Map<String, Object?>)>[];
  final fwdDeletes = <String>[];
  final billSaves = <(String, Map<String, Object?>)>[];
  final billPays = <(String, String, String, List<NkBillPay>)>[];
  final billDeletes = <(String, String)>[];

  @override
  Future<NkFwdPage> forwardersPage() async => (rows: fwds, summary: fwdSummary);

  @override
  Future<NkForwarder> saveForwarder(
    String? id,
    Map<String, Object?> body,
  ) async {
    _maybeFail();
    fwdSaves.add((id, body));
    final saved = NkForwarder(
      id: id ?? 'fw-new',
      name: (body['short'] as String?) ?? (body['name'] as String?) ?? '',
    );
    if (id == null) fwds = [...fwds, saved];
    return fwds.firstWhere((f) => f.id == saved.id);
  }

  @override
  Future<void> deleteForwarder(String id) async {
    _maybeFail();
    fwdDeletes.add(id);
    fwds = [
      for (final f in fwds)
        if (f.id != id) f,
    ];
  }

  @override
  Future<NkForwarder> saveBill(String fid, Map<String, Object?> body) async {
    _maybeFail();
    billSaves.add((fid, body));
    return fwds.firstWhere((f) => f.id == fid);
  }

  @override
  Future<NkForwarder> payBill(
    String fid,
    String billId, {
    required String paidAt,
    required List<NkBillPay> pays,
  }) async {
    _maybeFail();
    billPays.add((fid, billId, paidAt, pays));
    return fwds.firstWhere((f) => f.id == fid);
  }

  @override
  Future<NkForwarder> deleteBill(String fid, String billId) async {
    _maybeFail();
    billDeletes.add((fid, billId));
    return fwds.firstWhere((f) => f.id == fid);
  }

  @override
  Future<double?> lastFxRate({String? currency}) async => null;

  /// Báo cáo (NK-9) — test ghi đè số; [reportError] ném ở lần đọc báo cáo
  /// kế tiếp (lỗi mạng, 403).
  NkShipping shippingData = fakeShipping;
  List<NkFxMonth> fxMonthsData = fakeFxMonths;
  NkFxPayments fxPaymentsData = fakeFxPayments;
  List<NkSupplierStat> supplierData = fakeSupplierStats;
  final supplierYears = <int?>[];
  Object? reportError;
  int fxPaymentReads = 0;

  void _reportFail() {
    final e = reportError;
    if (e != null) {
      reportError = null;
      throw e;
    }
  }

  @override
  Future<NkShipping> shipping() async {
    _reportFail();
    return shippingData;
  }

  /// `currencies` của API (null = API chưa trả); lần đọc theo mã ghi ở
  /// [fxReads].
  List<String>? fxCurrenciesData;
  final fxReads = <String?>[];

  /// Dữ liệu theo mã khi đọc `?currency=` khác mặc định.
  final fxByCurrency = <String, (List<NkFxMonth>, NkFxPayments)>{};

  @override
  Future<NkFxMonthsPage> fxMonths({String? currency}) async {
    _reportFail();
    fxReads.add(currency);
    final by = currency == null ? null : fxByCurrency[currency];
    return (months: by?.$1 ?? fxMonthsData, currencies: fxCurrenciesData);
  }

  @override
  Future<NkFxPayments> fxPayments({String? currency}) async {
    fxPaymentReads++;
    final by = currency == null ? null : fxByCurrency[currency];
    return by?.$2 ?? fxPaymentsData;
  }

  @override
  Future<List<NkSupplierStat>> supplierReport(int? year) async {
    supplierYears.add(year);
    _reportFail();
    return [
      for (final s in supplierData)
        if (year == null || year == 2026) s,
    ];
  }

  @override
  Future<List<NkAuditEntry>> lotAudit(String lotId) async => audit;

  @override
  Future<NkLot> updateShip(String id, Map<String, Object?> changes) async {
    ships.add((id, changes));
    final l = byId[id]!;
    return byId[id] = copyLot(
      l,
      stage: changes.containsKey('stage')
          ? NkStage.values.firstWhere((s) => s.key == changes['stage'])
          : null,
      seal: changes['seal'] as String?,
      note: changes['note'] as String?,
      forwarderId: changes['forwarder_id'] as String?,
    );
  }

  @override
  Future<NkLot> markProc(String id, String key, bool done) async {
    if (failProc) throw StateError('x');
    procs.add((id, key, done));
    return byId[id]!;
  }

  @override
  Future<KhoLot> createLotFull(Map<String, Object?> body) async {
    _maybeFail();
    created.add(body);
    final code = body['code']! as String;
    byId['new'] = NkLot(
      id: 'new',
      code: code,
      stage: NkStage.ordered,
      supplierId: body['supplier_id'] as String?,
      supplierName: 'Tokyo Gakki',
    );
    return khoLots['new'] = KhoLot(
      id: 'new',
      code: code,
      supplierId: body['supplier_id'] as String?,
      supplierName: 'Tokyo Gakki',
    );
  }

  @override
  Future<KhoLot> updateLot(String id, Map<String, Object?> body) async {
    _maybeFail();
    lotUpdates.add((id, body));
    return khoLots[id]!;
  }

  @override
  Future<void> deleteLot(String id, String confirmCode) async {
    _maybeFail();
    lotDeletes.add((id, confirmCode));
  }

  @override
  Future<List<NkCatalogRef>> catalog() async => const [
    (
      kindId: 'k-up',
      brand: 'YAMAHA',
      model: 'U3H',
      size: '131',
      pedal: '3',
      ws: 32000000,
      rt: 35500000,
    ),
  ];

  @override
  Future<NkLot> addDeposit(
    String lotId, {
    required int amount,
    required String date,
    String? holder,
    String? accountId,
    String? note,
    List<Map<String, Object?>>? pays,
  }) async {
    _maybeFail();
    deposits.add((lotId, amount, date, holder, accountId));
    final l = byId[lotId]!;
    return byId[lotId] = copyLot(
      l,
      deposits: [
        ...l.deposits,
        NkDeposit(
          id: 'd${l.deposits.length + 1}',
          amount: amount,
          date: date,
          held: true,
          holder: holder,
        ),
      ],
    );
  }

  @override
  Future<NkLot> returnDeposit(
    String lotId,
    String depositId, {
    required int returned,
    required String date,
    String? accountId,
    String? reason,
    List<Map<String, Object?>>? pays,
  }) async {
    _maybeFail();
    returns.add((depositId, returned, date, accountId, reason));
    final l = byId[lotId]!;
    return byId[lotId] = copyLot(
      l,
      deposits: [
        for (final d in l.deposits)
          d.id == depositId
              ? NkDeposit(
                  id: d.id,
                  amount: d.amount,
                  date: d.date,
                  held: false,
                  holder: d.holder,
                  returned: returned,
                  returnedAt: date,
                  reason: reason,
                )
              : d,
      ],
    );
  }

  @override
  Future<NkLot> deleteDeposit(String lotId, String depositId) async {
    deleted.add(depositId);
    final l = byId[lotId]!;
    return byId[lotId] = copyLot(
      l,
      deposits: [
        for (final d in l.deposits)
          if (d.id != depositId) d,
      ],
    );
  }

  @override
  Future<NkLot> addCost(String lotId, Map<String, Object?> body) async {
    _maybeFail();
    costAdds.add((lotId, body));
    final l = byId[lotId]!;
    return byId[lotId] = copyLot(
      l,
      costs: [
        ...l.costs,
        NkCost(
          cid: 'new',
          name: body['name']! as String,
          jpy: (body['fx'] as int?) ?? 0,
          vnd: (body['vnd'] as int?) ?? 0,
          cat: body['cat'] as String?,
        ),
      ],
    );
  }

  @override
  Future<NkLot> updateCost(
    String lotId,
    String cid,
    Map<String, Object?> changes,
  ) async {
    _maybeFail();
    costEdits.add((lotId, cid, changes));
    final l = byId[lotId]!;
    return byId[lotId] = copyLot(
      l,
      costs: [
        for (final c in l.costs)
          c.cid != cid
              ? c
              : NkCost(
                  cid: c.cid,
                  name: (changes['name'] as String?) ?? c.name,
                  jpy: c.jpy,
                  vnd: (changes['vnd'] as int?) ?? c.vnd,
                  status: changes['status'] == 'paid'
                      ? NkCostStatus.paid
                      : c.status,
                  date: (changes['date'] as String?) ?? c.date,
                  dueDate: c.dueDate,
                  cat: c.cat,
                ),
      ],
    );
  }

  @override
  Future<NkLot> deleteCost(String lotId, String cid) async {
    _maybeFail();
    costDeletes.add(cid);
    final l = byId[lotId]!;
    return byId[lotId] = copyLot(
      l,
      costs: [
        for (final c in l.costs)
          if (c.cid != cid) c,
      ],
    );
  }

  @override
  Future<NkLot> saveCostGrid(
    String lotId, {
    required List<String> cids,
    List<({String name, bool yen})>? payRows,
    bool setInvoice = false,
    int? invoiceYen,
  }) async {
    _maybeFail();
    grids.add((
      lotId,
      cids,
      payRows?.map((r) => r.name).toList(),
      setInvoice,
      invoiceYen,
    ));
    final l = byId[lotId]!;
    return byId[lotId] = copyLot(
      l,
      costs: [for (final id in cids) ...l.costs.where((c) => c.cid == id)],
      payRows: payRows,
      invoiceYen: setInvoice ? invoiceYen : l.invoiceYen,
      clearInvoice: setInvoice && invoiceYen == null,
    );
  }

  // ---------------- NK-5: khoản chia nhiều lô ----------------
  List<NkCostSplit> splits = const [];
  final splitSaves = <(String?, Map<String, Object?>)>[];
  final splitDeletes = <String>[];

  @override
  Future<List<NkCostSplit>> costSplits() async => splits;

  @override
  Future<NkCostSplit> saveCostSplit(
    String? sid,
    Map<String, Object?> body,
  ) async {
    _maybeFail();
    splitSaves.add((sid, body));
    return NkCostSplit(id: sid ?? 'sp-new', name: body['name']! as String);
  }

  @override
  Future<void> deleteCostSplit(String sid) async {
    _maybeFail();
    splitDeletes.add(sid);
    splits = [
      for (final s in splits)
        if (s.id != sid) s,
    ];
  }

  // ---------------- NK-3 ----------------
  final receives = <(String, Map<String, Object?>)>[];
  final receivedAts = <(String, String)>[];
  final unreceives = <(String, String)>[];
  final reopens = <(String, String, String?)>[];
  final closes = <(String, double, String?)>[];
  final closeConfirms = <bool>[];
  final drops = <(String, List<String>)>[];
  final reports = <(String, List<String>, String?)>[];

  /// Xem trước chốt trả về (null = tính từ tổng của lô: tỉ lệ gợi ý, tỉ lệ
  /// đang dùng = tỉ lệ đã áp, điều kiện còn nợ / khoản chưa trả).
  NkClosePreview? previewResult;
  final fileSaves = <(String, List<KhoFile>)>[];
  final reprices = <(String, String, int, String?)>[];
  final preReleases = <String>[];
  NkPreOrder? preOrderResult = fakePreOrder;

  KhoLot _kho(String id) => khoLots[id]!;

  @override
  Future<NkReceiveResult> receive(String id, Map<String, Object?> body) async {
    _maybeFail();
    receives.add((id, body));
    return (lot: _kho(id), docCode: 'LO-0001', skipped: const <String>[]);
  }

  @override
  Future<KhoLot> setReceivedAt(String id, String date) async {
    _maybeFail();
    receivedAts.add((id, date));
    return _kho(id);
  }

  @override
  Future<KhoLot> unreceive(String id, String confirmCode) async {
    _maybeFail();
    unreceives.add((id, confirmCode));
    return _kho(id);
  }

  @override
  Future<KhoLot> dropRows(String id, List<String> iids) async {
    _maybeFail();
    drops.add((id, iids));
    final l = _kho(id);
    return khoLots[id] = KhoLot(
      id: l.id,
      code: l.code,
      supplierName: l.supplierName,
      status: l.status,
      stageWire: l.stageWire,
      etd: l.etd,
      items: [
        for (final i in l.items)
          if (!iids.contains(i.iid)) i,
      ],
      totals: l.totals,
    );
  }

  @override
  Future<void> reportMissing(String id, List<String> iids, String? note) async {
    _maybeFail();
    reports.add((id, iids, note));
  }

  @override
  Future<NkClosePreview> closePreview(String id, double? rate) async {
    _maybeFail();
    if (previewResult case final p?) return p;
    final t = _kho(id).totals;
    final base = _kho(id).appliedRate ?? t.suggestedRate ?? 0;
    final r = rate ?? t.suggestedRate ?? base;
    final yen = t.receivedYen ?? 0;
    final pct = base > 0 ? ((r - base) / base * 1000).round() / 10 : null;
    return NkClosePreview(
      rate: r,
      suggestedRate: t.suggestedRate,
      baseRate: base > 0 ? base : null,
      changePct: pct,
      needsConfirm: pct != null && pct.abs() >= 5,
      conditions: [
        NkCloseCond(
          key: 'due',
          ok: (t.dueYen ?? 0) == 0,
          text: 'còn nợ NCC ${(t.dueYen ?? 0).round()} ¥',
        ),
      ],
      totalBefore: (yen * base).round(),
      totalAfter: (yen * r).round(),
    );
  }

  @override
  Future<KhoLot> reopen(String id, String reason, String? note) async {
    _maybeFail();
    reopens.add((id, reason, note));
    if (byId[id] case final l?) byId[id] = copyLot(l, closed: false);
    return _kho(id);
  }

  // ---------------- NK-7: tờ khai hải quan ----------------
  final customsSaves = <(String, Map<String, Object?>)>[];

  /// Câu báo API trả kèm lần lưu tờ khai.
  List<String> customsNotes = const [];

  @override
  Future<NkCustomsSaved> saveCustoms(
    String lotId,
    Map<String, Object?> body,
  ) async {
    _maybeFail();
    customsSaves.add((lotId, body));
    final l = byId[lotId]!;
    final c = NkCustoms.fromJson({
      ...body,
      'cost_added':
          body['add_to_costs'] == true || (l.customs?.costAdded ?? false),
    });
    return (lot: byId[lotId] = copyLot(l, customs: c), notes: customsNotes);
  }

  @override
  Future<KhoLot> close(
    String id, {
    required double rate,
    String? overrideReason,
    bool confirmRateChange = false,
  }) async {
    _maybeFail();
    closes.add((id, rate, overrideReason));
    closeConfirms.add(confirmRateChange);
    return _kho(id);
  }

  @override
  Future<KhoLot> saveFiles(String id, List<KhoFile> files) async {
    _maybeFail();
    fileSaves.add((id, files));
    return khoLots[id] = copyKhoFiles(_kho(id), files);
  }

  @override
  Future<NkPreOrder> preOrder(String orderId) async => preOrderResult!;

  @override
  Future<void> repricePre(
    String orderId,
    String lineId, {
    required int price,
    String? note,
  }) async {
    _maybeFail();
    reprices.add((orderId, lineId, price, note));
  }

  @override
  Future<void> removePreLine(String orderId, String lineId) async {
    _maybeFail();
    preReleases.add('line:$lineId');
  }

  @override
  Future<KhoLot> releasePre(String lotId, String iid) async {
    _maybeFail();
    preReleases.add('orphan:$iid');
    return _kho(lotId);
  }
}

/// Lô Kho với danh sách tệp mới.
KhoLot copyKhoFiles(KhoLot l, List<KhoFile> files) => KhoLot(
  id: l.id,
  code: l.code,
  supplierName: l.supplierName,
  status: l.status,
  stageWire: l.stageWire,
  receivedAt: l.receivedAt,
  items: l.items,
  news: l.news,
  totals: l.totals,
  files: files,
  presaleMode: l.presaleMode,
);

/// Đơn của cây đặt trước i1 (lô EP 66).
const fakePreOrder = NkPreOrder(
  id: 'o148',
  code: 'DH-2026-0148',
  customerName: 'Nguyễn Văn An',
  ownerName: 'Trần Minh',
  status: 'confirmed',
  lines: [(lineId: 'ln1', kind: 'lot', lotId: 'l66', iid: 'i1')],
);

NkLot copyLot(
  NkLot l, {
  NkCustoms? customs,
  bool? closed,
  NkStage? stage,
  String? seal,
  String? note,
  String? forwarderId,
  List<NkDeposit>? deposits,
  List<NkCost>? costs,
  List<({String name, bool yen})>? payRows,
  int? invoiceYen,
  bool clearInvoice = false,
  double? dueYen,
}) => NkLot(
  id: l.id,
  code: l.code,
  stage: stage ?? l.stage,
  supplierName: l.supplierName,
  eta: l.eta,
  etd: l.etd,
  ata: l.ata,
  vessel: l.vessel,
  bl: l.bl,
  port: l.port,
  container: l.container,
  seal: seal ?? l.seal,
  forwarderId: forwarderId ?? l.forwarderId,
  receivedAt: l.receivedAt,
  units: l.units,
  proc: l.proc,
  dueYen: dueYen ?? l.dueYen,
  rate: l.rate,
  supplierId: l.supplierId,
  closed: closed ?? l.closed,
  goodsYen: l.goodsYen,
  paidYen: l.paidYen,
  deposits: deposits ?? l.deposits,
  customsStatus: l.customsStatus,
  customs: customs ?? l.customs,
  itemsYen: l.itemsYen,
  costs: costs ?? l.costs,
  note: note ?? l.note,
  shipLog: l.shipLog,
  orderedAt: l.orderedAt,
  reclose: l.reclose,
  invoiceYen: clearInvoice ? null : (invoiceYen ?? l.invoiceYen),
  payRows: payRows ?? l.payRows,
  inco: l.inco,
  forwarderName: l.forwarderName,
  newsQty: l.newsQty,
  preCount: l.preCount,
);

/// Tài khoản tiền giả cho Ghi cược / Hoàn cược / Sửa khoản.
class FakeKhoApi extends KhoApi {
  FakeKhoApi({this.accounts = twoAccounts, Map<String, KhoLot>? lots})
    : lotMap = lots ?? {...fakeKhoLots},
      super(ApiClient(Dio()));

  final List<MoneyAccount> accounts;
  final Map<String, KhoLot> lotMap;

  @override
  Future<List<KhoLot>> lots({String? supplierId}) async =>
      lotMap.values.toList();

  @override
  Future<KhoLot> lot(String id) async => lotMap[id]!;

  @override
  Future<KhoMeta> meta() async => const KhoMeta(kinds: fakeKinds);

  static const twoAccounts = [
    MoneyAccount(id: 'a1', name: 'Vietcombank'),
    MoneyAccount(id: 'a2', name: 'Tiền mặt'),
  ];

  @override
  Future<List<MoneyAccount>> moneyAccounts() async => accounts;
}

/// Báo cáo Vận chuyển mẫu (artifact nk-shipping · nk-ship-lots).
const fakeShipping = NkShipping(
  forwarders: [
    NkShipForwarder(
      id: 'f1',
      name: 'Sao Mai Logistics',
      lots: 9,
      units: 312,
      total: 253350000,
      perLot: 28150000,
      perUnit: 812019,
    ),
    NkShipForwarder(lots: 1, units: 12, total: 12240000, perLot: 12240000),
  ],
  lots: [
    NkShipLot(
      lotId: 'l64',
      code: 'NK43795',
      forwarder: 'Sao Mai',
      eta: '2026-11-20',
      units: 26,
      byCat: {
        'sea': 10200000,
        'truck': 3200000,
        'port': 2400000,
        'customs_fee': 1400000,
        'service': 9200000,
      },
      total: 26400000,
      perUnit: 1015385,
    ),
    NkShipLot(lotId: 'l63b', code: 'NK43760', units: 12),
  ],
);

/// Tỉ giá theo tháng (mới nhất trước) + từng lần trả (artifact nk-fx).
const fakeFxMonths = [
  NkFxMonth(
    month: '2026-11',
    count: 5,
    jpy: 9120000,
    vnd: 1532616000,
    rate: 168.05,
    change: 0.8,
  ),
  NkFxMonth(
    month: '2026-10',
    count: 4,
    jpy: 6300000,
    vnd: 1050336000,
    rate: 166.72,
    change: -0.4,
  ),
  NkFxMonth(
    month: '2026-09',
    count: 6,
    jpy: 8450000,
    vnd: 1414530000,
    rate: 167.4,
  ),
];

const fakeFxPayments = NkFxPayments(
  count: 38,
  average: 167.42,
  last: NkFxPayment(
    date: '2026-11-26',
    lotId: 'l64',
    lotCode: 'NK43827',
    jpy: 2110000,
    vnd: 354691000,
    rate: 168.1,
    accountId: 'a1',
  ),
  payments: [
    NkFxPayment(
      date: '2026-11-26',
      lotId: 'l64',
      lotCode: 'NK43827',
      jpy: 2110000,
      vnd: 354691000,
      rate: 168.1,
      accountId: 'a1',
    ),
    NkFxPayment(
      date: '2025-10-30',
      lotId: 'l63b',
      lotCode: 'NK43811',
      jpy: 1440000,
      vnd: 240192000,
      rate: 166.8,
      accountId: 'a2',
    ),
  ],
);

/// Phân tích NCC mẫu (artifact nk-supplier-report).
const fakeSupplierStats = [
  NkSupplierStat(
    supplierId: 's1',
    name: 'Tanaka Gakki',
    lots: 12,
    units: 296,
    missing: 3,
    missingPct: 1.0,
    avgYen: 142000,
    avgCost: 29820000,
    bad: 12,
    badPct: 4.1,
    newsQty: 46,
    newsYen: 207000,
    leadDays: 31,
    topModels: [(model: 'Yamaha U1H', count: 84, avgYen: 126000)],
  ),
  NkSupplierStat(
    supplierId: 's2',
    name: 'Kyushu Musical',
    lots: 5,
    units: 112,
    avgYen: 128500,
    bad: 13,
    badPct: 12,
    leadDays: 36,
  ),
];

const fakeSteps = [
  NkStep(id: 's1', stage: NkStage.ordered, name: 'Đặt hàng'),
  NkStep(id: 's3', stage: NkStage.departed, name: 'Xuất cảng Nhật'),
];

const fakeTemplate = NkPayTemplate(
  rows: [
    NkTplRow(name: 'Tiền hàng theo invoice', yen: true, cat: 'goods'),
    NkTplRow(
      name: 'Tiền hàng thanh toán ngoài · lần 1',
      yen: true,
      cat: 'goods',
    ),
    NkTplRow(
      name: 'Tiền hàng thanh toán ngoài · lần 2',
      yen: true,
      cat: 'goods',
    ),
    NkTplRow(
      name: 'Phí thanh toán tiền hàng theo invoice',
      yen: false,
      cat: 'goods',
    ),
    NkTplRow(name: 'Thuế nhập khẩu', yen: false, cat: 'duty'),
    NkTplRow(name: 'VAT nhập khẩu', yen: false, cat: 'vat'),
    NkTplRow(name: 'Phí LCC', yen: false, cat: 'other'),
    NkTplRow(name: 'Phí dịch vụ hải quan', yen: false, cat: 'service'),
    NkTplRow(name: 'Chi phí Hải quan', yen: false, cat: 'customs_fee'),
    NkTplRow(name: 'Chi phí dỡ hàng', yen: false, cat: 'other'),
  ],
  incoRows: {
    'FOB': [
      NkTplRow(name: 'Cước biển quốc tế', yen: false, cat: 'sea'),
      NkTplRow(name: 'Bảo hiểm hàng hóa', yen: false, cat: 'other'),
    ],
  },
);

const fakeProc = NkProc(
  done: 2,
  total: 3,
  currentStep: 's3',
  missing: ['s1|Sale Contract'],
  items: [
    NkProcItem(
      key: 's1|Tạo lô trên phần mềm',
      stepId: 's1',
      doc: 'Tạo lô trên phần mềm',
      done: true,
      auto: true,
      source: 'auto',
      at: '2026-11-20',
    ),
    NkProcItem(
      key: 's1|Sale Contract',
      stepId: 's1',
      doc: 'Sale Contract',
      done: false,
      auto: false,
    ),
    NkProcItem(
      key: 's3|Ngày xuất cảng (ETD)',
      stepId: 's3',
      doc: 'Ngày xuất cảng (ETD)',
      done: true,
      auto: true,
      source: 'auto',
      at: '2026-11-24',
    ),
  ],
);

final fakeLots = [
  const NkLot(
    id: 'l63b',
    code: 'EP 63B',
    stage: NkStage.atPort,
    supplierName: 'Kyushu Musical',
    eta: '2026-11-28',
    port: 'Cát Lái',
    units: 12,
    proc: fakeProc,
    forwarderId: 'f1',
    forwarderName: 'Sao Mai',
  ),
  const NkLot(
    id: 'l64',
    code: 'EP 64',
    stage: NkStage.onBoard,
    supplierName: 'Tokyo Gakki',
    eta: '2026-12-06',
    etd: '2026-11-24',
    vessel: 'WAN HAI 316',
    container: 'TGHU 812 004 1',
    units: 54,
    preCount: 3,
    proc: fakeProc,
    dueYen: 1250000,
    rate: 186,
    goodsYen: 4200000,
    paidYen: 2950000,
    inco: 'FOB',
    forwarderId: 'f1',
    orderedAt: '2026-10-20',
    shipLog: [
      (stage: NkStage.ordered, at: '2026-10-20'),
      (stage: NkStage.departed, at: '2026-11-24'),
      (stage: NkStage.onBoard, at: '2026-11-25'),
    ],
    costs: [
      NkCost(
        cid: 'k1',
        name: 'Tiền hàng thanh toán ngoài · lần 1',
        jpy: 1440000,
        vnd: 233856000,
        status: NkCostStatus.paid,
        date: '2026-10-30',
        cat: 'goods',
      ),
      NkCost(
        cid: 'k2',
        name: 'Tiền hàng thanh toán ngoài · lần 2',
        jpy: 1250000,
        dueDate: '2026-12-08',
        cat: 'goods',
      ),
      NkCost(
        cid: 'k3',
        name: 'Phí dịch vụ hải quan BK-1',
        vnd: 5000000,
        status: NkCostStatus.paid,
        date: '2026-11-28',
        cat: 'service',
        lock: NkCostLock.bill,
      ),
      NkCost(
        cid: 'k4',
        name: 'Phí thanh toán tiền hàng theo invoice',
        vnd: 850000,
        status: NkCostStatus.paid,
        date: '2026-11-26',
        cat: 'goods',
      ),
    ],
    customsStatus: 'declared',
    deposits: [
      NkDeposit(
        id: 'd1',
        amount: 5000000,
        date: '2026-11-25',
        held: true,
        holder: 'Sao Mai',
      ),
    ],
  ),
  const NkLot(
    id: 'l66',
    code: 'EP 66',
    stage: NkStage.ordered,
    supplierName: 'Tokyo Gakki',
  ),
  const NkLot(
    id: 'l63',
    code: 'EP 63',
    stage: NkStage.received,
    supplierName: 'Tokyo Gakki',
    receivedAt: '2026-11-20',
    reclose: NkReclose(reason: 'deposit', at: '2026-12-02'),
  ),
  const NkLot(
    id: 'l50',
    code: 'EP 50',
    stage: NkStage.received,
    supplierName: 'Osaka Piano',
    receivedAt: '2026-09-01',
    closed: true,
  ),
];

const fullNkPerms = NkPerms(
  read: true,
  write: true,
  money: true,
  createLot: true,
  payEdit: true,
  files: true,
  cost: true,
  payGrid: true,
  lotsRead: true,
  settings: true,
  invoiceYen: true,
  close: true,
  preEdit: true,
  lotFiles: true,
  deposit: true,
);

/// Người kho: nhập kho được, không xem giá vốn (Bản Chính đợt 5: cây không
/// về chỉ báo thiếu).
const noCostNkPerms = NkPerms(
  read: true,
  write: true,
  createLot: true,
  files: true,
  lotsRead: true,
);

const fakeKinds = [
  KhoKind(id: 'k-up', name: 'Piano Upright cũ'),
  KhoKind(id: 'k-ep', name: 'Piano điện cũ'),
  KhoKind(id: 'k-acc', name: 'Phụ kiện', byQty: true),
];

/// Lô dạng Kho của form lô / Hàng của lô.
final fakeKhoLots = <String, KhoLot>{
  'l66': const KhoLot(
    id: 'l66',
    code: 'EP 66',
    supplierId: 's1',
    supplierName: 'Tokyo Gakki',
    invoice: 'TG-1',
    orderedAt: '2026-11-20',
    presaleMode: 'none',
    rate: 186,
    items: [
      KhoLotItem(
        iid: 'i1',
        kindId: 'k-up',
        brand: 'YAMAHA',
        model: 'U1H',
        serial: '4410031',
        color: 'Đen',
        yen: 126000,
        rt: 28900000,
        ws: 27500000,
        hasPre: true,
        preOrderId: 'o148',
        prePrice: 28900000,
      ),
      KhoLotItem(
        iid: 'i2',
        kindId: 'k-up',
        brand: 'YAMAHA',
        model: 'U3H',
        serial: '2076971',
        yen: 168000,
      ),
      KhoLotItem(
        iid: 'i3',
        kindId: 'k-up',
        brand: 'KAWAI',
        model: 'KS-2F',
        yen: 98000,
      ),
    ],
    news: [
      KhoLotNews(
        nid: 'n1',
        kindId: 'k-acc',
        brand: 'Yamaha',
        model: 'Ghế piano',
        color: 'Đen',
        qty: 10,
        yen: 4500,
      ),
    ],
    totals: KhoLotTotals(
      units: 3,
      newsQty: 10,
      goodsYen: 437000,
      dueYen: 437000,
    ),
  ),
  'l64': const KhoLot(
    id: 'l64',
    code: 'EP 64',
    supplierId: 's1',
    supplierName: 'Tokyo Gakki',
    status: 'in_transit',
    stageWire: 'on_board',
    eta: '2026-12-06',
    orderedAt: '2026-10-20',
    totals: KhoLotTotals(units: 54, pre: 3, dueYen: 1250000),
  ),
  'l63': const KhoLot(
    id: 'l63',
    code: 'EP 63',
    supplierId: 's2',
    supplierName: 'Osaka Piano',
    invoice: 'OP-11',
    status: 'received',
    receivedAt: '2026-11-20',
    rate: 186,
    appliedRate: 210,
    items: [
      KhoLotItem(
        iid: 'r1',
        kindId: 'k-up',
        brand: 'YAMAHA',
        model: 'U1H',
        serial: '4402211',
        yen: 200000,
        status: KhoLotItemStatus.received,
      ),
      KhoLotItem(
        iid: 'r2',
        kindId: 'k-up',
        brand: 'KAWAI',
        model: 'K-300',
        serial: 'F118421',
        yen: 120000,
        status: KhoLotItemStatus.received,
        actualSerial: 'F118424',
      ),
      KhoLotItem(
        iid: 'r3',
        kindId: 'k-up',
        brand: 'YAMAHA',
        model: 'U1H',
        serial: '4402290',
        yen: 100000,
        status: KhoLotItemStatus.missing,
      ),
    ],
    files: [
      KhoFile(
        id: 'f1',
        name: 'Contract OP.pdf',
        url: 'https://x/f1',
        size: 1200000,
        type: KhoLotFileType.contract,
      ),
    ],
    totals: KhoLotTotals(
      units: 3,
      received: 2,
      missing: 1,
      dueYen: 0,
      receivedYen: 320000,
      costBasisVnd: 68000000,
      suggestedRate: 212.5,
    ),
  ),
  // Lô ở cảng (Nhập kho): hai cây + một hàng mới.
  'l63b': const KhoLot(
    id: 'l63b',
    code: 'EP 63B',
    supplierName: 'Kyushu Musical',
    status: 'in_transit',
    stageWire: 'at_port',
    etd: '2026-11-14',
    items: [
      KhoLotItem(
        iid: 'b1',
        kindId: 'k-up',
        brand: 'YAMAHA',
        model: 'U1H',
        serial: '4410031',
        yen: 126000,
      ),
      KhoLotItem(
        iid: 'b2',
        kindId: 'k-up',
        brand: 'KAWAI',
        model: 'KS-2F',
        yen: 98000,
      ),
    ],
    totals: KhoLotTotals(units: 2),
  ),
  'l50': const KhoLot(
    id: 'l50',
    code: 'EP 50',
    supplierName: 'Osaka Piano',
    status: 'received',
    receivedAt: '2026-09-01',
    closed: true,
    closedRate: 209.8,
    items: [
      KhoLotItem(
        iid: 'c1',
        model: 'U1H',
        serial: '1',
        status: KhoLotItemStatus.received,
      ),
    ],
    totals: KhoLotTotals(units: 1, received: 1, dueYen: 0),
  ),
};

/// NCC của form lô mặc định (gói piano: chỉ ¥).
const fakeNkSuppliers = [
  KhoSupplier(
    id: 's1',
    name: 'Tokyo Gakki',
    rate0: 210,
    inco0: 'FOB',
    iplace0: 'Osaka',
  ),
  KhoSupplier(id: 's2', name: 'Ngừng', off: true),
];

/// Router của lần [pumpNk] gần nhất (test đọc vị trí đang đứng).
late GoRouter lastRouter;

/// Dựng màn Nhập khẩu với router thật (Theo dõi › Lô › Thanh toán › Sửa
/// khoản / Lịch sử) + một màn lô Kho giả.
Future<FakeNkApi> pumpNk(
  WidgetTester t, {
  NkPerms perms = fullNkPerms,
  bool failProc = false,
  String initialLocation = '/t',
  String? lockedThrough,
  List<MoneyAccount> accounts = FakeKhoApi.twoAccounts,
  void Function(FakeNkApi api)? setup,
  List<Override> overrides = const [],
  List<KhoSupplier> suppliers = fakeNkSuppliers,
}) async {
  t.view.physicalSize = const Size(390, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final api = FakeNkApi(fakeLots, failProc: failProc);
  setup?.call(api);
  // Cây Chi tiết lô thật của module (Theo dõi + bản dưới Lô hàng), bỏ cổng
  // quyền — quyền giả qua [nkPermsProvider].
  GoRoute go(ModuleRoute r) => GoRoute(
    path: r.path,
    name: r.name,
    builder: r.builder,
    routes: [for (final c in r.children) go(c)],
  );
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/t',
        name: ImportRoutes.track,
        builder: (_, s) => const TrackPage(),
        routes: [go(ImportModule.lotTree())],
      ),
      GoRoute(
        path: ImportRoutes.lotNewPath,
        name: ImportRoutes.lotNew,
        builder: (_, s) => NkLotFormPage(
          supplierId: s.uri.queryParameters[ImportRoutes.lotNewSupplier],
        ),
      ),
      GoRoute(
        path: ImportRoutes.lotEditPath,
        name: ImportRoutes.lotEdit,
        builder: (_, s) => NkLotFormPage(lotId: s.pathParameters['lotId']),
      ),
      GoRoute(
        path: ImportRoutes.lotItemsPath,
        name: ImportRoutes.lotItems,
        builder: (_, s) => NkLotItemsPage(lotId: s.pathParameters['lotId']!),
      ),
      GoRoute(
        path: ImportRoutes.lotsPath,
        name: ImportRoutes.lots,
        builder: (_, s) => const NkLotsPage(),
        routes: [go(ImportModule.lotTree(ImportRoutes.lotsBranch))],
      ),
      // Menu Bản Chính: Lô hàng · Chi phí lô có thẻ (`?seg=`).
      GoRoute(
        path: '/hub-lots',
        name: 'import.hubLots',
        builder: (_, s) => NkLotsHubPage(seg: s.uri.queryParameters['seg']),
        routes: [go(ImportModule.lotTree('import.hubLots.'))],
      ),
      GoRoute(
        path: '/hub-costs',
        name: 'import.hubCosts',
        builder: (_, s) => NkCostsHubPage(seg: s.uri.queryParameters['seg']),
        routes: [go(ImportModule.lotTree('import.hubCosts.'))],
      ),
      // Quy trình (NK-8): Sửa quy trình ở gốc (khai trước), Chi tiết lô dưới.
      GoRoute(
        path: ImportRoutes.processEditPath,
        name: ImportRoutes.processEdit,
        builder: (_, s) => const NkProcessEditPage(),
      ),
      GoRoute(
        path: ImportRoutes.processPath,
        name: ImportRoutes.process,
        builder: (_, s) => const NkProcessPage(),
        routes: [go(ImportModule.lotTree(ImportRoutes.processBranch))],
      ),
      // Báo cáo (NK-9): route thật của module (cây lô / hồ sơ NCC dưới).
      for (final name in const [
        ImportRoutes.shipping,
        ImportRoutes.fx,
        ImportRoutes.supplierReport,
      ])
        go(const ImportModule().routes().singleWhere((r) => r.name == name)),
      // Hải quan (NK-7) + Tờ khai của lô ngay dưới.
      GoRoute(
        path: ImportRoutes.customsPath,
        name: ImportRoutes.customs,
        builder: (_, s) => const NkCustomsPage(),
        routes: [
          GoRoute(
            path: ImportRoutes.customsFormPath,
            name: ImportRoutes.customsForm,
            builder: (_, s) =>
                NkCustomsFormPage(lotId: s.pathParameters['lotId']!),
          ),
        ],
      ),
      GoRoute(
        path: '/kho/:lotId',
        name: InventoryRoutes.khoLot,
        builder: (_, s) =>
            Scaffold(body: Text('Lô Kho ${s.pathParameters['lotId']}')),
      ),
      GoRoute(
        path: '/kho-stock/lot/:lotId',
        name: InventoryRoutes.khoStockLot,
        builder: (_, s) =>
            Scaffold(body: Text('Tồn kho lô ${s.pathParameters['lotId']}')),
      ),
      GoRoute(
        path: '/kho/:lotId/:part',
        name: InventoryRoutes.khoLotPart,
        builder: (_, s) => Scaffold(
          body: Text(
            'Cây lô ${s.pathParameters['lotId']} ${s.pathParameters['part']}',
          ),
        ),
      ),
      GoRoute(
        path: '/orders/:orderId',
        name: OrdersRoutes.detail,
        builder: (_, s) =>
            Scaffold(body: Text('Đơn ${s.pathParameters['orderId']}')),
      ),
    ],
  );
  lastRouter = router;
  addTearDown(router.dispose);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        ...overrides,
        nkApiProvider.overrideWithValue(api),
        nkPermsProvider.overrideWithValue(perms),
        nkTodayProvider.overrideWithValue('2026-11-30'),
        nkLockedThroughProvider.overrideWithValue(lockedThrough),
        nkPresaleSalesProvider.overrideWith(
          (ref) async => const [
            (id: 'm1', name: 'Lê Thu Hoa'),
            (id: 'm2', name: 'Phạm Quân'),
            (id: 'm3', name: 'Trần Minh'),
          ],
        ),
        khoApiProvider.overrideWithValue(
          FakeKhoApi(accounts: accounts, lots: api.khoLots),
        ),
        nkSuppliersProvider.overrideWith((ref) async => suppliers),
        khoSuppliersProvider.overrideWith(
          (ref) async => const [
            KhoSupplier(id: 's1', name: 'Tokyo Gakki'),
            KhoSupplier(id: 's2', name: 'Ngừng', off: true),
          ],
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

Future<void> tapKey(WidgetTester t, String key) async {
  final f = find.byKey(ValueKey(key));
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

/// Gõ số trên bàn phím tiền (xoá số cũ trước).
Future<void> typeMoney(WidgetTester t, String digits, {int clear = 0}) async {
  for (var i = 0; i < clear; i++) {
    await t.tap(find.byKey(const ValueKey('inv-key-del')));
  }
  for (final d in digits.split('')) {
    await t.tap(find.byKey(ValueKey('inv-key-$d')));
  }
  await t.pump();
  await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
  await t.pumpAndSettle();
}

Future<void> tapSegment(WidgetTester t, String key, String label) async {
  await t.tap(
    find.descendant(of: find.byKey(ValueKey(key)), matching: find.text(label)),
  );
  await t.pumpAndSettle();
}

/// Nút chính (FilledButton) theo khoá.
FilledButton filled(WidgetTester t, String key) =>
    t.widget<FilledButton>(find.byKey(ValueKey(key)));
