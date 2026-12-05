import '../../../core/utils/json.dart';

/// Quyền + cờ + khả năng API của app Nhập khẩu (API `modules/Kho` NK-1).
abstract final class NkPermissions {
  static const read = 'nk.read';
  static const write = 'nk.write';
  static const all = [read, write];

  /// Cờ công ty (Cài đặt → Ứng dụng và tính năng) và khả năng API.
  static const feature = 'nhap_khau';
  static const capability = 'nhap_khau';
}

/// Sáu chặng của một lô nhập (API `ImportRules::STAGES`). "Đã về kho" chỉ do
/// Nhận lô của Kho đặt — app không cho chọn.
enum NkStage {
  ordered('ordered', 'Đặt hàng', 'Đã đặt hàng'),
  departed('departed', 'Xuất cảng', 'Đã xuất cảng Nhật'),
  onBoard('on_board', 'Trên tàu', 'Đang trên tàu'),
  atPort('at_port', 'Về cảng', 'Đã về cảng'),
  clearing('clearing', 'Thông quan', 'Đang thông quan'),
  received('received', 'Về kho', 'Đã về kho');

  const NkStage(this.key, this.short, this.label);

  final String key;

  /// Nhãn ngắn (chip lọc, nhãn dòng) — giống web `stageShort`.
  final String short;

  /// Nhãn đầy đủ (khay lô) — giống web `stage`.
  final String label;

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
    this.costCount = 0,
    this.costOpen = 0,
  });

  factory NkLot.fromJson(Map<String, dynamic> j) {
    final ship = j['ship'] is Map
        ? Map<String, dynamic>.from(j['ship'] as Map)
        : const <String, dynamic>{};
    final totals = j['totals'] is Map
        ? Map<String, dynamic>.from(j['totals'] as Map)
        : const <String, dynamic>{};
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
      dueYen: totals.dbl('due_yen'),
      rate: j.dbl('applied_rate') ?? j.dbl('rate'),
      supplierId: j.str('supplier_id'),
      closed: j.flag('closed'),
      goodsYen: totals.dbl('goods_yen'),
      paidYen: totals.dbl('paid_yen'),
      deposits: j.mapList('deposits').map(NkDeposit.fromJson).toList(),
      customsStatus: j['customs'] is Map
          ? (j['customs'] as Map)['status'] as String?
          : null,
      costCount: j.mapList('costs').length,
      costOpen: j
          .mapList('costs')
          .where((c) => c.str('status') != 'paid')
          .length,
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

  /// Còn trả NCC (¥): > 0 còn nợ, < 0 trả trước (quyết định #10). Null khi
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

  /// Số khoản chi của lô / số khoản chưa trả (Dự kiến, Chưa trả).
  final int costCount;
  final int costOpen;

  /// Thấy được tiền của lô (API chỉ gửi khi có `kho.cost`).
  bool get hasMoney => dueYen != null;

  /// Về kho, chưa chốt giá vốn.
  bool get awaitingClose => stage == NkStage.received && !closed;

  /// Trễ hẹn: chưa về kho và ETA đã qua (giống web `isLate`).
  bool lateOn(String today) =>
      stage != NkStage.received && eta != null && eta!.compareTo(today) < 0;

  static String? _day(String? v) =>
      v == null || v.length < 10 ? v : v.substring(0, 10);
}

/// Một bước quy trình (`GET /nk/settings` → `process`).
class NkStep {
  const NkStep({required this.id, required this.stage, required this.name});

  factory NkStep.fromJson(Map<String, dynamic> j) => NkStep(
    id: j.strOr('id', ''),
    stage: NkStage.of(j.str('stage')),
    name: j.strOr('name', ''),
  );

  final String id;
  final NkStage stage;
  final String name;
}

/// Đại lý hải quan (`GET /nk/forwarders`). [off] = ngừng dùng: không chọn mới.
class NkForwarder {
  const NkForwarder({required this.id, required this.name, this.off = false});

  factory NkForwarder.fromJson(Map<String, dynamic> j) => NkForwarder(
    id: j.strOr('id', ''),
    name: j.str('short') ?? j.strOr('name', ''),
    off: j.flag('off'),
  );

  final String id;
  final String name;
  final bool off;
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
