import '../../../core/utils/formatters.dart';
import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/json.dart';
import 'order_batches.dart';
import 'order_list.dart';
import 'order_lines.dart';
import 'order_merge.dart';
import 'order_prints.dart';
import 'payment_plan.dart';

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

/// Lựa chọn "yêu cầu xử lý" trên đơn (mã, nhãn) theo thứ tự hiển thị — ô "mặc
/// định cả đơn" ở chi tiết đơn (DD-22, Đợt 3a `03-YEU-CAU-XU-LY.md` §6).
///
/// Lấy từ `industry.catalogs.work_requests` của gói ngành công ty đang chọn
/// ([Vocab.catalogs]; chưa có bản khai báo → danh mục piano đóng sẵn). Danh
/// mục rỗng → `[]`: màn ẩn ô chọn. Nhãn rỗng → chữ piano đóng sẵn, không có
/// thì chính mã.
List<(String, String)> get orderWorkRequests => [
  for (final r in Vocab.catalogs.workRequests)
    (r.key, r.label ?? IndustryCatalogs.piano.workRequestLabel(r.key) ?? r.key),
];

/// Mã yêu cầu (`work_request.value`) → mã hợp lệ theo
/// [orderWorkRequests], hoặc null (chưa đặt / lạ).
String? parseOrderEpRequest(Object? raw) =>
    raw is String && orderWorkRequests.any((r) => r.$1 == raw) ? raw : null;

/// Đọc yêu cầu mặc định của đơn: `work_request_default {kind, value}` (Đợt
/// 3a); `ep_request_default` cũ không đọc nữa. Kết quả qua
/// [parseOrderEpRequest].
String? readOrderWorkRequestDefault(Map<String, dynamic> order) =>
    parseOrderEpRequest(switch (order['work_request_default']) {
      {'value': final String v} when v.isNotEmpty => v,
      _ => null,
    });

/// Nhãn của một yêu cầu; null → "Chưa chọn".
String orderEpRequestLabel(String? key) => key == null
    ? 'Chưa chọn'
    : orderWorkRequests.where((r) => r.$1 == key).firstOrNull?.$2 ??
          'Chưa chọn';

/// "Yêu cầu với đàn điện" của đơn: số cây theo mã yêu cầu
/// (`summary.work_request`, DD-22 / Đợt 3a) + `none`.
class OrderEpSummary {
  const OrderEpSummary({this.counts = const {}, this.none = 0});

  /// Đọc một khối tóm tắt (`{mã: số, …, none: số}`); không phải Map → null.
  static OrderEpSummary? parse(Object? raw) {
    if (raw is! Map) return null;
    final counts = <String, int>{};
    for (final MapEntry(:key, :value) in raw.entries) {
      if (key is! String || key == 'none' || value is! num) continue;
      counts[key] = value.toInt();
    }
    final none = raw['none'];
    return OrderEpSummary(
      counts: Map.unmodifiable(counts),
      none: none is num ? none.toInt() : 0,
    );
  }

  /// `summary.work_request` của `GET /orders/{id}/units` (Đợt 3a); `summary.ep`
  /// cũ không đọc nữa.
  static OrderEpSummary? fromSummary(Object? summary) {
    if (summary is! Map) return null;
    return parse(summary['work_request']);
  }

  /// Số cây theo mã (mã ngoài danh mục — công ty đổi gói — vẫn được đếm).
  final Map<String, int> counts;
  final int none;

  int get total => counts.values.fold(0, (a, b) => a + b) + none;

  /// "2 dựng đàn · 1 chưa chọn" (thiết kế D:667); rỗng khi đơn không có đàn
  /// điện. Thứ tự theo [orderWorkRequests], mã ngoài danh mục xếp sau.
  String get text {
    final options = orderWorkRequests;
    final keys = [
      for (final (k, _) in options)
        if (counts.containsKey(k)) k,
      for (final k in counts.keys)
        if (!options.any((o) => o.$1 == k)) k,
    ];
    String label(String k) => _lowerFirst(
      options.where((o) => o.$1 == k).firstOrNull?.$2 ??
          IndustryCatalogs.piano.workRequestLabel(k) ??
          k,
    );
    return [
      for (final k in keys)
        if ((counts[k] ?? 0) > 0) '${counts[k]} ${label(k)}',
      if (none > 0) '$none chưa chọn',
    ].join(' · ');
  }

  /// "Dựng đàn" → "dựng đàn"; giữ nguyên chữ viết tắt ("TV …").
  static String _lowerFirst(String s) {
    if (s.isEmpty) return s;
    final first = String.fromCharCode(s.runes.first);
    final rest = s.substring(first.length);
    if (rest.isNotEmpty && rest[0] != rest[0].toLowerCase()) return s;
    return first.toLowerCase() + rest;
  }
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
    this.intact = false,
    this.request,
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
    intact: j['intact'] == true,
    request: parseOrderEpRequest(j.child('work_request')['value']),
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

  /// Nguyên kiện (Tạo đơn 9): giao ngay, không vào xưởng.
  final bool intact;

  /// Yêu cầu xử lý của cây (in trên phiếu xuất kho); null = chưa chọn.
  final String? request;

  /// Việc để mở khi chạm dòng: việc mang cờ, không thì việc xưởng.
  String? get taskId => issue?.taskId ?? epFault?.taskId ?? work?.taskId;
}

/// Loại dòng chờ (`pending_lines[].kind`, Đợt 5 câu 38 + treo A1).
enum OrderPendingKind {
  /// Cây đặt trước theo lô chưa về.
  lot,

  /// Hàng mới chờ lô (có số lượng).
  lotItem,

  /// Dòng "chưa chọn cây" của hộp tạo đơn.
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

/// Địa chỉ giao hàng riêng trên đơn (`ship_to`).
class OrderShipTo {
  const OrderShipTo({this.name = '', this.phone = '', this.address = ''});

  static OrderShipTo? parse(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final s = OrderShipTo(
      name: j.strOr('name', '').trim(),
      phone: j.strOr('phone', '').trim(),
      address: j.strOr('address', '').trim(),
    );
    return s.isEmpty ? null : s;
  }

  final String name;
  final String phone;
  final String address;

  bool get isEmpty => name.isEmpty && phone.isEmpty && address.isEmpty;

  String get summary => [
    if (name.isNotEmpty) name,
    if (phone.isNotEmpty) phone,
    if (address.isNotEmpty) address,
  ].join(' · ');

  Map<String, String> toJson() => {
    if (name.isNotEmpty) 'name': name,
    if (phone.isNotEmpty) 'phone': phone,
    if (address.isNotEmpty) 'address': address,
  };
}

/// Đơn + cây của đơn: đủ cho màn Chi tiết đơn (bản mẫu 7LZPEX "App · Đơn hàng").
class OrderUnits {
  const OrderUnits({
    required this.code,
    required this.customerName,
    required this.units,
    this.value = 0,
    this.vat = 0,
    this.vatMode = 'none',
    this.vatRate,
    this.paid = 0,
    this.payments = const [],
    this.status = OrderStatus.newOrder,
    this.payStatus = OrderPayStatus.unpaid,
    this.deliverOn,
    this.deliveredOn,
    this.ownerId,
    this.ownerName,
    this.shipTo,
    this.settlement,
    this.plan = const [],
    this.unplanned = 0,
    this.mergedInto,
    this.mergedSnapshot,
    this.mergedFrom = const [],
    this.customerPhone,
    this.holdUntil,
    this.hasDeposit = false,
    this.holdsStock = false,
    this.pending = const [],
    this.lines = const [],
    this.batches = const [],
    this.prints = const {},
    this.costChanges = const [],
    this.note,
    this.orderedOn,
    this.inShopSummary,
    this.epSummary,
    this.epRequestDefault,
    this.flags = const [],
    this.cancellation,
    this.approvedByName,
    this.customerId,
    this.priceMode,
  });

  final String code;
  final String customerName;

  /// Cờ cảnh báo (Bản Chính đợt 2): hiện khi đơn còn chờ duyệt.
  final List<OrderFlag> flags;

  /// Lý do huỷ / từ chối và người làm.
  final OrderCancellation? cancellation;

  /// Người đã duyệt đơn.
  final String? approvedByName;
  final String? customerId;

  /// Bảng giá của đơn: `wholesale` | `retail` | `custom`.
  final String? priceMode;

  /// Các lần giá vốn tính lại; rỗng khi người xem không được xem giá vốn.
  final List<OrderCostChange> costChanges;

  bool get waiting => status == OrderStatus.newOrder;

  ApprovableOrder approvable(String id) => ApprovableOrder(
    id: id,
    code: code,
    customerName: customerName,
    total: grandTotal,
    paid: paid,
    flags: flags,
  );

  /// Tiền hàng, chưa VAT.
  final double value;
  final double vat;

  /// Cách tính VAT của đơn: `none` | `0`/`5`/`8`/`10`/… | `incl` | `custom`.
  final String vatMode;
  final int? vatRate;
  final double paid;

  String get vatLabel {
    if (vatMode == 'none') return 'Không xuất';
    if (vatMode == 'incl') {
      return vatRate != null ? 'Đã gồm VAT $vatRate%' : 'Đã gồm VAT';
    }
    if (vatMode == 'custom') return 'Tự nhập';
    if (RegExp(r'^\d+$').hasMatch(vatMode)) return 'VAT $vatMode%';
    return vat > 0 ? 'VAT' : 'Không xuất';
  }

  /// Tổng khách phải trả: tiền hàng + VAT.
  double get grandTotal => value + vat;

  /// Tổng đơn khi tiền hàng còn [goods]: VAT giảm theo tỉ lệ.
  double totalAt(double goods) =>
      value <= 0 ? goods : goods + (vat * goods / value).roundToDouble();

  final List<OrderUnit> units;

  /// `summary.in_shop` của `GET /orders/{id}/units`; null khi API không gửi.
  final int? inShopSummary;

  /// "Yêu cầu với đàn điện" (`summary.work_request`, Đợt 3b DD-22 / Đợt 3a):
  /// số cây theo yêu cầu hiệu lực, kể cả dòng lô chưa về. null = phản hồi
  /// không có `summary.work_request`.
  final OrderEpSummary? epSummary;

  /// Yêu cầu mặc định cả đơn (`work_request_default.value`, DD-22 / Đợt 3a):
  /// cây không đặt riêng đi theo.
  /// null = chưa chọn.
  final String? epRequestDefault;

  /// Số cây còn ở xưởng (chưa tân trang xong): sheet Giao hàng cảnh báo
  /// "N cây chưa tân trang xong" + nút "Vẫn giao hàng" (KH-17, D:671-673).
  /// Không có `summary` thì đếm theo nhóm cây.
  int get inShop => inShopSummary ?? count(OrderUnitBucket.inShop);

  /// Sổ thu, mới nhất cuối (như API). Người không có quyền tiền đơn: rỗng.
  final List<OrderPayment> payments;

  /// Trạng thái đơn một trục (Chờ duyệt → Đã xác nhận → Đã giao → Hoàn tất
  /// | Đã huỷ).
  final OrderStatus status;

  /// Trục thu riêng (`pay_status`): Chưa thu / Thu một phần / Đã thu đủ.
  final OrderPayStatus payStatus;

  /// Hẹn giao / ngày đã giao (câu 15).
  final DateTime? deliverOn;
  final DateTime? deliveredOn;

  /// Sale phụ trách (`owner_id` / `owner_name`).
  final String? ownerId;
  final String? ownerName;

  /// Địa chỉ giao hàng riêng (`ship_to`); null = dùng địa chỉ khách.
  final OrderShipTo? shipTo;

  /// Quyết toán khi huỷ đơn đã thu (`cancel_settlement`).
  final CancelSettlement? settlement;

  /// Lịch thu (`payment_plan`), xếp theo hạn; rỗng = chưa lập.
  final List<PlanItem> plan;

  /// Phần tổng đơn chưa xếp vào đợt nào (0 khi chưa có lịch).
  final int unplanned;

  /// Đơn mới chứa hàng và tiền của đơn này (trạng thái Đã gộp).
  final OrderRef? mergedInto;

  /// Hàng và tiền của đơn này lúc gộp.
  final MergedSnapshot? mergedSnapshot;

  /// Các đơn cũ đã gộp thành đơn này.
  final List<OrderRef> mergedFrom;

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

  /// Mọi dòng đơn, gọn (`lines[]`, treo D #46): chia đợt giao, phiếu in.
  final List<OrderLine> lines;

  /// Các đợt giao (Bản Chính đợt 3); rỗng = đơn giao một lần.
  final List<OrderBatch> batches;

  /// Số lần đã in từng chứng từ.
  final OrderPrints prints;

  /// Ghi chú của đơn (in trên phiếu xuất kho).
  final String? note;

  /// Ngày chốt đơn (ngày trên hoá đơn).
  final DateTime? orderedOn;

  /// Dòng thuộc đợt [no]; null = cả đơn. Món khách đã trả hết không tính.
  List<OrderLine> linesOf(int? no) => [
    for (final l in lines)
      if (l.left > 0 && (no == null || l.batchNo == no)) l,
  ];

  /// Đợt giao tiếp theo (nút đáy): đợt đầu tiên giao được ngay.
  OrderBatch? get nextBatch => batches.where((b) => b.canDeliver).firstOrNull;

  /// Cây còn ở xưởng trong số hàng sắp giao của đợt [no] (null = cả đơn).
  List<OrderUnit> inShopOf(int? no) {
    final ids = no == null ? null : {for (final l in linesOf(no)) l.unitId};
    return [
      for (final u in units)
        if (u.bucket == OrderUnitBucket.inShop &&
            (ids == null || ids.contains(u.id)))
          u,
    ];
  }

  /// "Dòng khác" (Tạo đơn 9): phí, phụ kiện gõ tay — không chạm kho.
  List<OrderLine> get extras => [
    for (final l in lines)
      if (l.kind == OrderLineKind.free) l,
  ];

  /// Chưa cọc mà giữ hàng: "Giữ đến" bắt buộc, không gỡ được (API 422).
  bool get holdRequired => holdsStock && !hasDeposit;

  /// Đã huỷ hoặc đã gộp ([OrderStatus.dead]): chỉ để xem.
  bool get dead => status.dead;

  /// Sẵn sàng giao (suy, như web): Đã xác nhận + mọi cây đã xong. Đơn không có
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

  double get remaining => grandTotal <= paid ? 0 : grandTotal - paid;

  /// Số tiền hay thu, số đầu điền sẵn khi mở Ghi thu.
  List<PaySuggestion> get suggestions => paySuggestions(
    plan: plan,
    batch: switch (batches.where((b) => b.due > 0).firstOrNull) {
      final b? => (no: b.no, due: b.due.round()),
      null => null,
    },
    remaining: remaining.round(),
  );

  int count(OrderUnitBucket b) => units.where((u) => u.bucket == b).length;

  /// Nhóm theo thứ tự màn, bỏ nhóm rỗng.
  List<(OrderUnitBucket, List<OrderUnit>)> get groups => [
    for (final b in OrderUnitBucket.values)
      if (units.where((u) => u.bucket == b).toList() case final list
          when list.isNotEmpty)
        (b, list),
  ];
}

/// Một lần giá vốn của lô tính lại làm đổi lợi nhuận đơn (`cost_changes`).
class OrderCostChange {
  const OrderCostChange({
    required this.lotCode,
    required this.profitBefore,
    required this.profitAfter,
    this.at,
  });

  /// Dòng không có lợi nhuận (người xem thiếu `orders.cost`) bị bỏ.
  static List<OrderCostChange> listOf(Map<String, dynamic> order) => [
    for (final j in order.mapList('cost_changes'))
      if ((j.dbl('profit_before'), j.dbl('profit_after')) case (
        final before?,
        final after?,
      ))
        OrderCostChange(
          lotCode: j.strOr('lot_code', '—'),
          profitBefore: before,
          profitAfter: after,
          at: DateUtilsX.parse(j['at']),
        ),
  ];

  final String lotCode;
  final double profitBefore;
  final double profitAfter;
  final DateTime? at;
}
