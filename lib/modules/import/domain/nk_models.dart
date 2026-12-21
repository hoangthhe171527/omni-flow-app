import 'package:flutter/foundation.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/utils/json.dart';
import '../../inventory/inventory_domain.dart';
import 'nk_customs.dart';
import 'nk_pay_sources.dart';

export 'nk_forwarders.dart' show NkForwarder, NkServiceFee;

/// Quyền + cờ + khả năng API của app Nhập khẩu (API `modules/Kho` NK-1).
abstract final class NkPermissions {
  static const read = 'nk.read';
  static const write = 'nk.write';

  /// Cài đặt Nhập khẩu: quy trình, xoá đại lý hải quan (`routes.php`).
  static const settings = 'nk.settings';
  static const all = [read, write];

  /// Cờ công ty (Cài đặt → Ứng dụng và tính năng) và khả năng API.
  static const feature = 'nhap_khau';
  static const capability = 'nhap_khau';
}

/// Sáu chặng của một lô nhập (API `ImportRules::STAGES`). "Đã về kho" chỉ do
/// Nhận lô của Kho đặt — app không cho chọn.
///
/// Nhãn lấy từ Gói ngành (`industry.catalogs.import_stages`, Đợt 2):
/// [label] = `long ?? label`, [short] = `short`. Thiếu thì chữ viết ở đây
/// (đúng gói `piano`).
enum NkStage {
  ordered('ordered', 'Đặt hàng', 'Đã đặt hàng'),
  departed('departed', 'Xuất cảng', 'Đã xuất cảng Nhật'),
  onBoard('on_board', 'Trên tàu', 'Đang trên tàu'),
  atPort('at_port', 'Về cảng', 'Đã về cảng'),
  clearing('clearing', 'Thông quan', 'Đang thông quan'),
  received('received', 'Về kho', 'Đã về kho');

  const NkStage(this.key, this._short, this._label);

  final String key;

  /// Chữ dự phòng khi gói ngành không gửi nhãn (API cũ).
  final String _short;
  final String _label;

  /// Nhãn ngắn (chip lọc, nhãn dòng) — giống web `stageShort`.
  String get short => Vocab.catalogs.stageShort(key) ?? _short;

  /// Nhãn đầy đủ (khay lô) — giống web `stage`; chặng có `long` dùng `long`.
  String get label => Vocab.catalogs.stageLong(key) ?? _label;

  /// [label] theo nguồn gốc lô (API `origin_jp`, PR #294): `false` → bỏ chữ
  /// "Nhật" ("Đã xuất cảng"); `true` / thiếu (API cũ) → [label] như cũ.
  String labelFor(bool? originJp) =>
      originJp == false ? khoNeutralOrigin(label) : label;

  static NkStage of(String? key) => NkStage.values.firstWhere(
    (s) => s.key == key,
    orElse: () => NkStage.ordered,
  );
}

/// Một việc của quy trình trên một lô (`lot.proc.items`). [auto] = API tự
/// đánh dấu từ dữ liệu lô (ETD, B/L…): app không cho bấm.
class NkProcItem {
  const NkProcItem({
    required this.key,
    required this.stepId,
    required this.doc,
    required this.done,
    required this.auto,
    this.source,
    this.at,
  });

  factory NkProcItem.fromJson(Map<String, dynamic> j) => NkProcItem(
    key: j.strOr('key', ''),
    stepId: j.strOr('step_id', ''),
    doc: j.strOr('doc', ''),
    done: j.flag('done'),
    auto: j.flag('auto'),
    source: j.str('source'),
    at: j.str('at'),
  );

  final String key;
  final String stepId;
  final String doc;
  final bool done;
  final bool auto;

  /// `auto` | `manual` | null.
  final String? source;

  /// Ngày đánh dấu `YYYY-MM-DD`.
  final String? at;
}

/// Tiến độ quy trình của lô — API tính (`ImportRules::procStatus`), app chỉ đọc.
class NkProc {
  const NkProc({
    this.done = 0,
    this.total = 0,
    this.currentStep,
    this.missing = const [],
    this.items = const [],
  });

  factory NkProc.fromJson(Map<String, dynamic> j) => NkProc(
    done: j.intOr('done'),
    total: j.intOr('total'),
    currentStep: j.str('current_step'),
    missing: j.strList('missing'),
    items: j.mapList('items').map(NkProcItem.fromJson).toList(),
  );

  final int done;
  final int total;
  final String? currentStep;
  final List<String> missing;
  final List<NkProcItem> items;
}

/// Lô về gần nhất từ `meta.summary.latest_received_lot` (`GET /kho/lots`).
@immutable
class NkLatestReceivedLot {
  const NkLatestReceivedLot({
    required this.id,
    required this.code,
    this.receivedAt,
    this.units,
  });

  factory NkLatestReceivedLot.fromJson(Map<String, dynamic> j) {
    final raw = j.str('received_at');
    return NkLatestReceivedLot(
      id: j.strOr('id', ''),
      code: j.strOr('code', ''),
      receivedAt: raw == null || raw.length < 10 ? raw : raw.substring(0, 10),
      units: j['units'] is num ? (j['units'] as num).toInt() : null,
    );
  }

  final String id;
  final String code;
  final String? receivedAt;
  final int? units;
}

/// Trang danh sách lô (`GET /kho/lots?page=&per_page=`, Wave 2).
@immutable
class NkLotsPageData {
  const NkLotsPageData({
    this.lots = const [],
    this.total = 0,
    this.page = 1,
    this.perPage = 100,
    this.lastPage = 1,
    this.latestReceived,
  });

  factory NkLotsPageData.fromResponse(
    List<Map<String, dynamic>> list,
    Object? meta,
  ) {
    final lots = list.map(NkLot.fromJson).toList();
    final m = meta is Map
        ? Map<String, dynamic>.from(meta)
        : const <String, dynamic>{};
    final sum = m['summary'] is Map
        ? Map<String, dynamic>.from(m['summary'] as Map)
        : const <String, dynamic>{};
    final latestRaw = sum['latest_received_lot'];
    return NkLotsPageData(
      lots: lots,
      total: m['total'] is num ? (m['total'] as num).toInt() : lots.length,
      page: m['page'] is num ? (m['page'] as num).toInt() : 1,
      perPage: m['per_page'] is num ? (m['per_page'] as num).toInt() : 100,
      lastPage: m['last_page'] is num ? (m['last_page'] as num).toInt() : 1,
      latestReceived: latestRaw is Map
          ? NkLatestReceivedLot.fromJson(Map<String, dynamic>.from(latestRaw))
          : null,
    );
  }

  final List<NkLot> lots;
  final int total;
  final int page;
  final int perPage;
  final int lastPage;
  final NkLatestReceivedLot? latestReceived;
}

/// Lô theo góc nhìn Nhập khẩu: phần hành trình của `GET /kho/lots`.
class NkLot {
  const NkLot({
    required this.id,
    required this.code,
    required this.stage,
    this.supplierName,
    this.eta,
    this.etd,
    this.ata,
    this.vessel,
    this.bl,
    this.port,
    this.container,
    this.seal,
    this.forwarderId,
    this.receivedAt,
    this.units = 0,
    this.proc = const NkProc(),
    this.dueYen,
    this.rate,
    this.supplierId,
    this.closed = false,
    this.goodsYen,
    this.paidYen,
    this.deposits = const [],
    this.customsStatus,
    this.customs,
    this.itemsYen = 0,
    this.costs = const [],
    this.note,
    this.shipLog = const [],
    this.orderedAt,
    this.invoiceDate,
    this.reclose,
    this.invoiceYen,
    this.payRows = const [],
    this.inco,
    this.forwarderName,
    this.newsQty = 0,
    this.preCount = 0,
    this.fxCurrency = FxMoney.legacy,
    this.fxExponent = 0,
    this.originJp,
  });

  factory NkLot.fromJson(Map<String, dynamic> j) {
    final ship = j['ship'] is Map
        ? Map<String, dynamic>.from(j['ship'] as Map)
        : const <String, dynamic>{};
    final totals = j['totals'] is Map
        ? Map<String, dynamic>.from(j['totals'] as Map)
        : const <String, dynamic>{};
    // Đa ngành Đợt 4: ngoại tệ của lô (thiếu = JPY); chỉ đọc khoá chung
    // `*_fx` (số đơn vị nhỏ), không đọc khoá ¥ cũ.
    final cur = FxMoney.code(j['fx_currency'] ?? totals['fx_currency']);
    final exp = FxMoney.exponent(
      cur,
      totals['fx_exponent'] is num
          ? (totals['fx_exponent'] as num).toInt()
          : null,
    );
    return NkLot(
      id: j.strOr('id', ''),
      code: j.strOr('code', ''),
      stage: NkStage.of(j.str('stage')),
      supplierName: j.str('supplier_name'),
      eta: _day(j.str('eta')),
      etd: _day(ship.str('etd')),
      ata: _day(ship.str('ata')),
      vessel: ship.str('vessel'),
      bl: ship.str('bl'),
      port: ship.str('port'),
      container: j.str('container'),
      seal: j.str('seal'),
      forwarderId: ship.str('forwarder_id'),
      receivedAt: _day(j.str('received_at')),
      units: totals.intOr('units'),
      proc: j['proc'] is Map
          ? NkProc.fromJson(Map<String, dynamic>.from(j['proc'] as Map))
          : const NkProc(),
      dueYen: totals.dbl('due_fx'),
      rate: j.dbl('applied_rate') ?? j.dbl('rate'),
      supplierId: j.str('supplier_id'),
      closed: j.flag('closed'),
      goodsYen: totals.dbl('goods_fx'),
      paidYen: totals.dbl('paid_fx'),
      deposits: j.mapList('deposits').map(NkDeposit.fromJson).toList(),
      customsStatus: j['customs'] is Map
          ? (j['customs'] as Map)['status'] as String?
          : null,
      customs: j['customs'] is Map
          ? NkCustoms.fromJson(Map<String, dynamic>.from(j['customs'] as Map))
          : null,
      itemsYen: _itemsYen(j),
      costs: [
        for (final c in j.mapList('costs')) NkCost.fromJson(c, fxExponent: exp),
      ],
      note: ship.str('note'),
      shipLog: [
        for (final e in ship.mapList('log'))
          if (e.str('stage') case final st?)
            (stage: NkStage.of(st), at: e.strOr('at', '')),
      ],
      orderedAt: _day(j.str('ordered_at')),
      invoiceDate: _day(j.str('invoice_date')),
      reclose: j['reclose'] is Map
          ? NkReclose.fromJson(Map<String, dynamic>.from(j['reclose'] as Map))
          : null,
      invoiceYen: j['invoice_fx'] is num
          ? (j['invoice_fx'] as num).round()
          : null,
      payRows: [
        for (final r in j.mapList('pay_rows'))
          if (r.str('name') case final n?) (name: n, yen: r.flag('fx')),
      ],
      inco: j.str('inco'),
      forwarderName: ship.str('forwarder_name'),
      newsQty: totals.intOr('news_qty'),
      preCount: totals.intOr('pre'),
      fxCurrency: cur,
      fxExponent: exp,
      originJp: j['origin_jp'] is bool ? j['origin_jp'] as bool : null,
    );
  }

  final String id;
  final String code;
  final NkStage stage;
  final String? supplierName;

  /// Ngày `YYYY-MM-DD`.
  final String? eta;
  final String? etd;
  final String? ata;
  final String? vessel;
  final String? bl;
  final String? port;
  final String? container;
  final String? seal;
  final String? forwarderId;
  final String? receivedAt;
  final int units;
  final NkProc proc;

  /// Còn trả NCC (đơn vị nhỏ của [fxCurrency]; lô JPY = ¥): > 0 còn nợ, < 0
  /// trả trước (quyết định #10). Null khi
  /// thiếu `kho.cost` (API bỏ tiền của lô).
  final double? dueYen;

  /// Tỉ lệ tạm ₫/¥ của lô — null khi thiếu `kho.cost`.
  final double? rate;

  final String? supplierId;

  /// Đã chốt giá vốn. Lô về kho chưa chốt = "Chờ chốt".
  final bool closed;

  /// Tiền hàng ¥ theo danh sách đặt / đã trả NCC ¥ — null khi thiếu `kho.cost`.
  final double? goodsYen;
  final double? paidYen;

  /// Cược vỏ container (`lot.deposits`) — rỗng khi thiếu `kho.cost`.
  final List<NkDeposit> deposits;

  /// Tờ khai: `none` | `declared` | `cleared` | null (chưa có tờ khai).
  final String? customsStatus;

  /// Tờ khai đủ ô (NK-7) — null khi lô chưa có tờ khai.
  final NkCustoms? customs;

  /// Giá invoice ¥ từng cây (không có thì giá ¥) + hàng mới × giá ¥ (web
  /// `invoiceYen` của màn Hải quan) — 0 khi thiếu `kho.cost`.
  final int itemsYen;

  /// Khoản chi + tiền hàng của lô (`lot.costs`) — rỗng khi thiếu `kho.cost`.
  final List<NkCost> costs;

  /// Ghi chú hành trình (`ship.note`, ≤ 1000 ký tự — `NkShipRequest`).
  final String? note;

  /// Các lần đổi chặng (`ship.log`) — mốc của Lịch sử lô.
  final List<({NkStage stage, String at})> shipLog;

  /// Ngày đặt hàng `YYYY-MM-DD`.
  final String? orderedAt;

  /// Ngày invoice `YYYY-MM-DD` (Wave 2).
  final String? invoiceDate;

  /// "Lô cần chốt lại giá vốn" (API NK-08): lô đã chốt bị mở chốt.
  final NkReclose? reclose;

  /// Giá trên invoice ¥ của cả lô (NK-22) — null khi chưa nhập / thiếu
  /// `kho.cost`.
  final int? invoiceYen;

  /// Thứ tự dòng của Thanh toán lô, lưu theo lô (`pay_rows`, NK-16).
  final List<({String name, bool yen})> payRows;

  /// Điều kiện giao (EXW, FCA, FOB, CFR…) — quyết định dòng thêm ở Thanh toán.
  final String? inco;

  /// Tên đại lý hải quan (chỉ ở `GET /kho/lots`).
  final String? forwarderName;

  /// Số chiếc hàng mới đi chung lô / số cây khách đã đặt trước.
  final int newsQty;
  final int preCount;

  /// Ngoại tệ của lô (đa ngành Đợt 4; thiếu = JPY). Mọi số "yen" / "jpy" của
  /// lô ([dueYen], [goodsYen], [invoiceYen], [NkCost.jpy]…) là đơn vị nhỏ của
  /// mã này.
  final String fxCurrency;

  /// Số chữ số lẻ của đơn vị nhỏ (`totals.fx_exponent`, thiếu thì theo mã).
  final int fxExponent;

  /// Lô nhập từ Nhật (`origin_jp` của `GET /kho/lots/{id}`, PR #294: quốc gia
  /// NCC, không có thì JPY). null = API cũ / danh sách → chữ như cũ.
  final bool? originJp;

  /// Nhãn đầy đủ của chặng hiện tại theo nguồn gốc lô ([NkStage.labelFor]).
  String get stageLabel => stage.labelFor(originJp);

  /// Số khoản chi của lô / số khoản chưa trả (Dự kiến, Chưa trả).
  int get costCount => costs.length;
  int get costOpen => costs.where((c) => c.open).length;

  /// Thấy được tiền của lô (API chỉ gửi khi có `kho.cost`).
  bool get hasMoney => dueYen != null;

  /// Về kho, chưa chốt giá vốn.
  bool get awaitingClose => stage == NkStage.received && !closed;

  /// Trễ hẹn: chưa về kho và ETA đã qua (giống web `isLate`).
  bool lateOn(String today) =>
      stage != NkStage.received && eta != null && eta!.compareTo(today) < 0;

  /// Số ngày trễ so với ETA (web `lateDays`); 0 = không trễ.
  int lateDays(String today) {
    if (!lateOn(today)) return 0;
    final a = DateTime.tryParse(eta!);
    final b = DateTime.tryParse(today);
    if (a == null || b == null) return 0;
    return DateTime.utc(
      b.year,
      b.month,
      b.day,
    ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
  }

  /// Nhận hàng vào kho chỉ từ chặng "Đang thông quan" (Bản Chính, câu chốt
  /// 3; API #326 trả 422 ở chặng trước).
  bool get toReceive => stage == NkStage.clearing;

  static int _itemsYen(Map<String, dynamic> j) {
    num units = 0;
    for (final i in j.mapList('items')) {
      units += i.dbl('invoice_fx') ?? i.dbl('fx') ?? 0;
    }
    for (final n in j.mapList('news')) {
      units += (n.dbl('qty') ?? 0) * (n.dbl('fx') ?? 0);
    }
    return units.round();
  }

  static String? _day(String? v) =>
      v == null || v.length < 10 ? v : v.substring(0, 10);
}

/// "Lô cần chốt lại giá vốn" (`lot.reclose`). [reason] ∈ cost, deposit, bill,
/// split, receive, manual, regroup — nhãn theo web `kho.json reclose.reason`.
class NkReclose {
  const NkReclose({required this.reason, this.note, this.at, this.closedRate});

  factory NkReclose.fromJson(Map<String, dynamic> j) => NkReclose(
    reason: j.strOr('reason', 'manual'),
    note: j.str('note'),
    at: j.str('at'),
    closedRate: j.dbl('closed_rate'),
  );

  final String reason;
  final String? note;
  final String? at;
  final double? closedRate;

  static Map<String, String> get _labels => {
    'cost': 'Khoản chi của lô vừa đổi',
    'deposit': 'Hoàn cược vỏ container bị trừ',
    'bill': 'Bảng kê phí đại lý vừa đổi',
    'split': 'Khoản chi chia nhiều lô vừa đổi',
    'receive': 'Vừa nhận bổ sung ${Vocab.unit}',
    'manual': 'Đã mở chốt giá vốn',
    'regroup': 'Khoản chi vừa được xếp lại nhóm (thuế NK / VAT)',
  };

  String get reasonLabel => _labels[reason] ?? _labels['manual']!;
}

/// Một bước quy trình (`GET /nk/settings` → `process`).
class NkStep {
  const NkStep({
    required this.id,
    required this.stage,
    required this.name,
    this.who = '',
    this.days = 0,
    this.desc = '',
    this.docs = const [],
  });

  factory NkStep.fromJson(Map<String, dynamic> j) => NkStep(
    id: j.strOr('id', ''),
    stage: NkStage.of(j.str('stage')),
    name: j.strOr('name', ''),
    who: j.strOr('who', ''),
    days: j.intOr('days'),
    desc: j.strOr('desc', ''),
    docs: j.strList('docs'),
  );

  final String id;
  final NkStage stage;
  final String name;

  /// Người phụ trách (chữ tự do, có thể trống).
  final String who;

  /// Số ngày dự kiến của bước.
  final int days;

  /// Mô tả bước.
  final String desc;

  /// Việc cần làm của bước (mỗi việc một dòng; khoá việc trên lô =
  /// `<id>|<việc>`).
  final List<String> docs;
}

/// Cược vỏ container của lô (`lot.deposits[]`, ₫). Hoàn cược: số hoàn ≤ số
/// cược; phần trừ API ghi thành khoản chi của lô.
class NkDeposit {
  const NkDeposit({
    required this.id,
    required this.amount,
    required this.date,
    required this.held,
    this.holder,
    this.note,
    this.accountId,
    this.returned,
    this.returnedAt,
    this.reason,
  });

  factory NkDeposit.fromJson(Map<String, dynamic> j) => NkDeposit(
    id: j.strOr('id', ''),
    amount: j.intOr('amount'),
    date: j.strOr('date', ''),
    held: j.str('status') != 'returned',
    holder: j.str('holder'),
    note: j.str('note'),
    accountId: j.str('account_id'),
    returned: j['returned'] is num ? (j['returned'] as num).round() : null,
    returnedAt: j.str('returned_at'),
    reason: j.str('reason'),
  );

  final String id;
  final int amount;

  /// Ngày đặt cược `YYYY-MM-DD`.
  final String date;

  /// Còn giữ (chưa hoàn).
  final bool held;
  final String? holder;
  final String? note;
  final String? accountId;
  final int? returned;
  final String? returnedAt;
  final String? reason;

  /// Phần bị trừ khi hoàn (thành khoản chi của lô).
  int get deducted => held ? 0 : amount - (returned ?? amount);
}

/// Trạng thái một khoản của lô (API `planned | unpaid | paid`). App chỉ đặt
/// Dự kiến (`planned`, như web) hoặc Đã trả.
enum NkCostStatus {
  planned('planned'),
  unpaid('unpaid'),
  paid('paid');

  const NkCostStatus(this.wire);
  final String wire;

  static NkCostStatus parse(Object? raw) =>
      values.where((s) => s.wire == raw).firstOrNull ?? planned;
}

/// Khoản bị khoá trên trang thanh toán (web `lockOf`): sửa ở chỗ sinh ra nó.
enum NkCostLock {
  bill(
    'Theo bảng kê phí của đại lý',
    'Theo bảng kê phí của đại lý. Sửa, ghi trả hoặc xoá ở hồ sơ đại lý.',
  ),
  deposit(
    'Trừ từ tiền cược container',
    'Trừ từ tiền cược container. Sửa ở mục Cược của lô.',
  ),
  split(
    'Phần của khoản chia nhiều lô',
    'Khoản chia nhiều lô. Sửa cả nhóm ở trang lô.',
  );

  const NkCostLock(this.label, this.hint);

  /// Dòng nhỏ dưới tên khoản.
  final String label;

  /// Câu báo khi chạm khoản khoá.
  final String hint;
}

/// Một khoản của lô (`lot.costs[]`): tiền hàng NCC (¥, kèm số ₫ đã trả) hoặc
/// chi phí (₫). Thứ tự giữ như API trả.
class NkCost {
  const NkCost({
    required this.cid,
    required this.name,
    this.jpy = 0,
    this.vnd = 0,
    this.status = NkCostStatus.planned,
    this.date,
    this.dueDate,
    this.accountId,
    this.refund = false,
    this.note,
    this.cat,
    this.src,
    this.lock,
    this.files = const [],
    this.vi = 0,
    this.remindDays,
    this.alloc = 'yen',
    this.fxExponent = 0,
    this.pays = const [],
    this.goodsKind,
  });

  /// [fxExponent] = exponent ngoại tệ của lô chứa khoản (JPY 0).
  factory NkCost.fromJson(Map<String, dynamic> j, {int fxExponent = 0}) =>
      NkCost(
        cid: j.strOr('cid', ''),
        name: j.strOr('name', ''),
        // Đa ngành Đợt 4: chỉ đọc `fx` (số đơn vị nhỏ), không đọc `jpy` cũ.
        jpy: j.dbl('fx')?.round() ?? 0,
        vnd: j.dbl('vnd')?.round() ?? 0,
        status: NkCostStatus.parse(j['status']),
        date: j.str('date'),
        dueDate: j.str('due_date'),
        accountId: j.str('account_id'),
        refund: j.flag('refund'),
        note: j.str('note'),
        cat: j.str('cat'),
        src: j.str('src'),
        lock: (j.str('bill_id') ?? '').isNotEmpty
            ? NkCostLock.bill
            : (j.str('dep_id') ?? '').isNotEmpty
            ? NkCostLock.deposit
            : j['split'] != null && j['split'] != false
            ? NkCostLock.split
            : null,
        files: j.mapList('files').map(KhoFile.fromJson).toList(),
        vi: j.dbl('vi')?.round() ?? 0,
        remindDays: j['remind_days'] is num
            ? (j['remind_days'] as num).toInt()
            : null,
        alloc: switch (j.str('alloc')) {
          'per_unit' => 'per_unit',
          'cbm' => 'cbm',
          _ => 'yen',
        },
        fxExponent: fxExponent,
        pays: j.mapList('pays').map(NkPaySrc.fromJson).toList(),
        goodsKind:
            j.str('goods_kind') == 'invoice' || j.str('goods_kind') == 'outside'
            ? j.str('goods_kind')
            : null,
      );

  final String cid;
  final String name;

  /// Số ngoại tệ của lô (tiền hàng NCC, đơn vị nhỏ; lô JPY = ¥); 0 = khoản ₫.
  final int jpy;

  /// Exponent ngoại tệ của lô (JPY 0, USD 2).
  final int fxExponent;

  /// Số ₫: chi phí, hoặc số ₫ đã trả cho khoản ¥.
  final int vnd;
  final NkCostStatus status;

  /// Ngày trả (khoản Đã trả), `YYYY-MM-DD`.
  final String? date;

  /// Hạn trả (khoản chưa trả).
  final String? dueDate;
  final String? accountId;

  /// Giảm giá / hoàn tiền của NCC (số âm khi cộng).
  final bool refund;
  final String? note;
  final String? cat;

  /// Nguồn sinh khoản (`customs:duty`… = từ tờ khai).
  final String? src;
  final NkCostLock? lock;
  final List<KhoFile> files;

  /// VAT đầu vào gồm trong số ₫ (NK-14) — > 0 thì vào Hóa đơn đầu vào.
  final int vi;

  /// Nhắc trước hạn N ngày (null = mặc định 2 của API).
  final int? remindDays;

  /// Cách chia vào giá vốn cây: `yen` (theo giá ¥) | `per_unit` (đều theo cây).
  final String alloc;

  /// Các lần trả (Bản Chính đợt 5): > 1 = trả từ nhiều tài khoản.
  final List<NkPaySrc> pays;

  /// Loại tiền hàng NCC (`invoice` = theo invoice | `outside` = ngoài invoice, Wave 2).
  final String? goodsKind;

  bool get yen => jpy > 0 || cat == 'goods';
  bool get paid => status == NkCostStatus.paid;
  bool get open => !paid;
  bool get fromCustoms => src?.startsWith('customs') ?? false;

  /// Tỉ lệ thực trả ₫ / đơn vị lớn (lô JPY = ₫/¥) của khoản ngoại tệ đã trả.
  double? get rate => yen && paid && jpy > 0 && vnd > 0
      ? FxMoney.perMajor(vnd, jpy, exponent: fxExponent)
      : null;

  /// Đã trả trong tháng đã khoá sổ (`/kho/meta` `locked_through` = `YYYY-MM`):
  /// chỉ xem — API chặn sửa / xoá (web `inLockedMonth`).
  bool lockedBy(String? lockedThrough) =>
      lockedThrough != null &&
      lockedThrough.isNotEmpty &&
      paid &&
      (date ?? '').length >= 7 &&
      date!.substring(0, 7).compareTo(lockedThrough) <= 0;
}
