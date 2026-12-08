import '../../../core/utils/formatters.dart';
import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/json.dart';
import 'order_list.dart';
import 'order_lines.dart';

/// Trạng thái một cây trong đơn — server tính (`GET /orders/{id}/units`,
/// TNP_DON_HANG_THEO_CAY §3), app chỉ gom và hiện. Thứ tự = thứ tự nhóm.
enum OrderUnitBucket {
  issue('Cần xem'),
  inShop('Ở xưởng'),
  ready('Sẵn sàng giao'),
  notInShop('Chưa vào xưởng'),
  delivered('Đã giao');

  const OrderUnitBucket(this.label);
  final String label;

  /// Nhóm lạ (server thêm nhóm mới) → "Chưa vào xưởng", không vỡ màn.
  static OrderUnitBucket parse(Object? raw) => switch (raw) {
    'issue' => issue,
    'in_shop' => inShop,
    'ready' => ready,
    'delivered' => delivered,
    _ => notInShop,
  };
}

/// Việc xưởng hiện trên dòng cây: việc mở mới nhất, không có thì việc xong.
class OrderUnitWork {
  const OrderUnitWork({
    required this.taskId,
    this.sectionName,
    this.assigneeNames = const [],
    this.dueDate,
    this.done = 0,
    this.total = 0,
    this.state = 'todo',
    this.completedAt,
  });

  static OrderUnitWork? parse(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final id = j.str('task_id');
    if (id == null) return null;
    return OrderUnitWork(
      taskId: id,
      sectionName: j.str('section_name') ?? j.str('step'),
      assigneeNames: j.strList('assignee_names'),
      dueDate: DateUtilsX.parse(j['due_date']),
      done: j.intOr('done'),
      total: j.intOr('total'),
      state: j.strOr('state', 'todo'),
      completedAt: DateUtilsX.parse(j['completed_at']),
    );
  }

  final String taskId;
  final String? sectionName;
  final List<String> assigneeNames;
  final DateTime? dueDate;
  final int done;
  final int total;
  final String state;
  final DateTime? completedAt;
}

/// Lời báo vấn đề trên cây. [taskId] là việc MANG cờ.
class OrderUnitIssue {
  const OrderUnitIssue({required this.note, this.taskId, this.byName});

  static OrderUnitIssue? parse(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final note = j['note'];
    if (note is! String) return null;
    return OrderUnitIssue(
      note: note,
      taskId: j.str('task_id'),
      byName: j.str('by_name'),
    );
  }

  final String note;
  final String? taskId;
  final String? byName;
}

/// Cờ Đàn điện đã xác nhận trên cây (`ep_fault {st, note, at, task_id}`):
/// dòng cây hiện "Lỗi: …" / "Không thấy: …" (thiết kế `pFault` / `rfS`).
class OrderUnitEpFault {
  const OrderUnitEpFault({required this.missing, this.note = '', this.taskId});

  static OrderUnitEpFault? parse(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final st = j.str('st');
    if (st != 'error' && st != 'missing') return null;
    return OrderUnitEpFault(
      missing: st == 'missing',
      note: j.strOr('note', '').trim(),
      taskId: j.str('task_id'),
    );
  }

  /// true = Không thấy, false = Lỗi.
  final bool missing;
  final String note;
  final String? taskId;

  String get label => missing ? 'Không thấy' : 'Lỗi';

  /// "Lỗi: loa rè" / "Không thấy".
  String get text => note.isEmpty ? label : '$label: $note';
}

/// "Yêu cầu với đàn điện" của đơn (`summary.ep`, DD-22).
/// Ba yêu cầu Đàn điện (`dung` | `k2` | `kall`, như API `OrderCost::EP_REQUESTS`)
/// và nhãn — ô "mặc định cả đơn" ở chi tiết đơn (DD-22).
const orderEpRequests = <(String, String)>[
  ('dung', 'Dựng đàn'),
  ('k2', 'Đóng kiện 2 đầu'),
  ('kall', 'Đóng kiện toàn bộ'),
];

/// `ep_request_default` của đơn → khoá hợp lệ hoặc null (chưa đặt / lạ).
String? parseOrderEpRequest(Object? raw) =>
    orderEpRequests.any((r) => r.$1 == raw) ? raw as String : null;

/// Nhãn của một yêu cầu; null → "Chưa chọn".
String orderEpRequestLabel(String? key) =>
    orderEpRequests.where((r) => r.$1 == key).firstOrNull?.$2 ?? 'Chưa chọn';

class OrderEpSummary {
  const OrderEpSummary({
    this.dung = 0,
    this.k2 = 0,
    this.kall = 0,
    this.none = 0,
  });

  static OrderEpSummary? parse(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    return OrderEpSummary(
      dung: j.intOr('dung'),
      k2: j.intOr('k2'),
      kall: j.intOr('kall'),
      none: j.intOr('none'),
    );
  }

  final int dung;
  final int k2;
  final int kall;
  final int none;

  int get total => dung + k2 + kall + none;

  /// "2 dựng đàn · 1 chưa chọn" (thiết kế D:667); rỗng khi đơn không có đàn
  /// điện.
  String get text => [
    if (dung > 0) '$dung dựng đàn',
    if (k2 > 0) '$k2 đóng kiện 2 đầu',
    if (kall > 0) '$kall đóng kiện toàn bộ',
    if (none > 0) '$none chưa chọn',
  ].join(' · ');
}

class OrderUnit {
  const OrderUnit({
    required this.id,
    required this.label,
    required this.bucket,
    this.serial,
    this.lotCode,
    this.condition,
    this.location,
    this.price,
    this.deliveredAt,
    this.work,
    this.issue,
    this.epFault,
  });

  factory OrderUnit.fromJson(Map<String, dynamic> j) => OrderUnit(
    id: j.strOr('id', ''),
    label:
        j.str('label') ??
        '${j.strOr('maker', '')} ${j.strOr('model', '')}'.trim(),
    bucket: OrderUnitBucket.parse(j['bucket']),
    serial: j.str('serial'),
    lotCode: j.str('lot_code'),
    condition: j.str('condition'),
    location: j.str('location'),
    price: j.dbl('price'),
    deliveredAt: DateUtilsX.parse(j['delivered_at']),
    work: OrderUnitWork.parse(j['work']),
    issue: OrderUnitIssue.parse(j['issue']),
    epFault: OrderUnitEpFault.parse(j['ep_fault']),
  );

  final String id;
  final String label;
  final OrderUnitBucket bucket;
  final String? serial;
  final String? lotCode;
  final String? condition;
  final String? location;

  /// Chỉ khi người xem có quyền giá đơn (`orders.cost`).
  final double? price;
  final DateTime? deliveredAt;
  final OrderUnitWork? work;
  final OrderUnitIssue? issue;

  /// Lỗi / Không thấy ở Đàn điện đã được admin xác nhận (Đợt 3b DD-23).
  final OrderUnitEpFault? epFault;

  /// Việc để mở khi chạm dòng: việc mang cờ, không thì việc xưởng.
  String? get taskId => issue?.taskId ?? epFault?.taskId ?? work?.taskId;
}

/// Loại dòng chờ (`pending_lines[].kind`, Đợt 5 câu 38 + treo A1).
enum OrderPendingKind {
  /// Cây đặt trước theo lô chưa về.
  lot,

  /// Hàng mới chờ lô (có số lượng).
  lotItem,

  /// Dòng "chưa chọn cây" của hộp Đã chốt — tạo đơn.
  pick;

  /// Nhãn — getter vì có từ vựng ngành (Vocab), không để trong đối số hằng.
  String get label => switch (this) {
    lot => 'Đặt trước theo lô',
    lotItem => 'Hàng mới chờ lô',
    pick => 'Chưa chọn ${Vocab.unit}',
  };

  static OrderPendingKind parse(Object? raw) => switch (raw) {
    'lot' => lot,
    'lot_item' => lotItem,
    _ => pick,
  };
}

/// Một dòng chưa có cây của đơn (`pending_lines[]`): chặn "Sẵn sàng giao",
/// gỡ được bằng `DELETE /orders/{id}/lines/{lineId}`.
class OrderPendingLine {
  const OrderPendingLine({
    required this.lineId,
    required this.name,
    required this.kind,
    this.qty = 1,
    this.amount,
  });

  /// [amounts]: id dòng → thành tiền, từ `cost.lines` (chỉ người có quyền
  /// giá đơn); không có thì dòng không ghi tiền.
  factory OrderPendingLine.fromJson(
    Map<String, dynamic> j, {
    Map<String, double> amounts = const {},
  }) {
    final id = j.strOr('line_id', '');
    return OrderPendingLine(
      lineId: id,
      name: j.strOr('name', ''),
      kind: OrderPendingKind.parse(j['kind']),
      qty: (j.dbl('qty') ?? 1).round(),
      amount: amounts[id],
    );
  }

  final String lineId;
  final String name;
  final OrderPendingKind kind;
  final int qty;

  /// Thành tiền dòng; null = người xem không có quyền giá đơn.
  final double? amount;
}

/// Đơn + cây của đơn: đủ cho màn Chi tiết đơn (bản mẫu 7LZPEX "App · Đơn hàng").
class OrderUnits {
  const OrderUnits({
    required this.code,
    required this.customerName,
    required this.units,
    this.value = 0,
    this.paid = 0,
    this.payments = const [],
    this.status = OrderStatus.newOrder,
    this.payStatus = OrderPayStatus.unpaid,
    this.deliverOn,
    this.deliveredOn,
    this.ownerName,
    this.kept = 0,
    this.customerPhone,
    this.holdUntil,
    this.hasDeposit = false,
    this.holdsStock = false,
    this.pending = const [],
    this.lines = const [],
    this.inShopSummary,
    this.epSummary,
    this.epRequestDefault,
  });

  final String code;
  final String customerName;
  final double value;
  final double paid;
  final List<OrderUnit> units;

  /// `summary.in_shop` của `GET /orders/{id}/units`; null khi API không gửi.
  final int? inShopSummary;

  /// "Yêu cầu với đàn điện" (`summary.ep`, Đợt 3b DD-22): số cây đàn điện theo
  /// yêu cầu hiệu lực, kể cả dòng lô chưa về. null = API cũ.
  final OrderEpSummary? epSummary;

  /// Yêu cầu Đàn điện mặc định cả đơn (`ep_request_default`, DD-22): cây
  /// không đặt riêng đi theo. null = chưa chọn.
  final String? epRequestDefault;

  /// Số cây còn ở xưởng (chưa tân trang xong): sheet Giao hàng cảnh báo
  /// "N cây chưa tân trang xong" + nút "Vẫn giao hàng" (KH-17, D:671-673).
  /// Không có `summary` thì đếm theo nhóm cây.
  int get inShop => inShopSummary ?? count(OrderUnitBucket.inShop);

  /// Sổ thu, mới nhất cuối (như API). Người không có quyền tiền đơn: rỗng.
  final List<OrderPayment> payments;

  /// Trạng thái đơn một trục (Mới → Đã chốt → Đã giao → Hoàn tất | Đã huỷ).
  final OrderStatus status;

  /// Trục thu riêng (`pay_status`): Chưa thu / Thu một phần / Đã thu đủ.
  final OrderPayStatus payStatus;

  /// Hẹn giao / ngày đã giao (câu 15).
  final DateTime? deliverOn;
  final DateTime? deliveredOn;

  /// Sale phụ trách (`owner_name`).
  final String? ownerName;

  /// Tiền giữ lại khi huỷ (`cancel_settlement.kept`).
  final double kept;

  /// SĐT chính của khách (`customer_phone`, treo A1): null khi người xem
  /// không đọc được khách đó.
  final String? customerPhone;

  /// Giữ hàng đến (`hold_until`, Đợt 5 câu 37). Đơn chưa cọc mà giữ hàng
  /// luôn có; có cọc thì giữ tới khi lô về (thường null).
  final DateTime? holdUntil;

  /// Đơn đã có cọc (đã thu hoặc cọc ghi trên đơn).
  final bool hasDeposit;

  /// Đơn có dòng giữ hàng (cây, hàng mới, đặt trước theo lô).
  final bool holdsStock;

  /// Dòng chưa có cây (`pending_lines`).
  final List<OrderPendingLine> pending;

  /// Mọi dòng đơn, gọn (`lines[]`, treo D #46): khay Tách đơn, phiếu in.
  /// API cũ không gửi → rỗng (ẩn Tách đơn; phiếu in dựng từ cây + dòng chờ).
  final List<OrderLine> lines;

  /// Chưa cọc mà giữ hàng: "Giữ đến" bắt buộc, không gỡ được (API 422).
  bool get holdRequired => holdsStock && !hasDeposit;

  bool get cancelled => status == OrderStatus.cancelled;

  /// Sẵn sàng giao (suy, như web): Đã chốt + mọi cây đã xong. Đơn không có
  /// cây (chỉ hàng mới / dịch vụ) cũng sẵn sàng (Kho Đợt 3a KH-10, thiết kế
  /// D:644/648 `r===n`). Còn dòng chờ (đặt trước theo lô, chưa chọn cây) thì
  /// chưa sẵn sàng (câu 38 — API chặn bước Đã giao).
  bool get ready =>
      status == OrderStatus.processing && done >= total && pending.isEmpty;

  OrderStage get stage => OrderStage.of(status, ready: ready);

  int get total => units.length;

  /// Xong = sẵn sàng giao + đã giao (§3).
  int get done => units
      .where(
        (u) =>
            u.bucket == OrderUnitBucket.ready ||
            u.bucket == OrderUnitBucket.delivered,
      )
      .length;

  double get remaining => (value - paid) < 0 ? 0 : value - paid;

  int count(OrderUnitBucket b) => units.where((u) => u.bucket == b).length;

  /// Nhóm theo thứ tự màn, bỏ nhóm rỗng.
  List<(OrderUnitBucket, List<OrderUnit>)> get groups => [
    for (final b in OrderUnitBucket.values)
      if (units.where((u) => u.bucket == b).toList() case final list
          when list.isNotEmpty)
        (b, list),
  ];
}
