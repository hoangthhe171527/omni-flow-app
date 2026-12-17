import 'dart:math' as math;

import '../../../core/utils/json.dart';
import 'order_lines.dart';

/// Vì sao đợt chưa giao được (`batches[].blocked_reason`).
enum OrderBatchBlock {
  delivered,
  waitingApproval,
  linesPending,
  orderClosed;

  static OrderBatchBlock? parse(Object? raw) => switch (raw) {
    'delivered' => delivered,
    'waiting_approval' => waitingApproval,
    'lines_pending' => linesPending,
    'order_closed' => orderClosed,
    _ => null,
  };
}

/// Một đợt giao của đơn (`GET /orders/{id}` `batches[]`, Bản Chính đợt 3). Tiền
/// do API chia: [total] gồm VAT, [due] là số phải thu khi giao đợt này.
class OrderBatch {
  const OrderBatch({
    required this.no,
    this.dueOn,
    this.deliveredOn,
    this.docCode,
    this.total = 0,
    this.paid = 0,
    this.due = 0,
    this.canDeliver = false,
    this.block,
  });

  factory OrderBatch.fromJson(Map<String, dynamic> j) => OrderBatch(
    no: j.intOr('no'),
    dueOn: j.day('due_on'),
    deliveredOn: j.day('delivered_on'),
    docCode: j.str('doc_code'),
    total: j.dbl('total') ?? 0,
    paid: j.dbl('paid') ?? 0,
    due: j.dbl('due') ?? 0,
    canDeliver: j['can_deliver'] == true,
    block: OrderBatchBlock.parse(j['blocked_reason']),
  );

  final int no;
  final DateTime? dueOn;
  final DateTime? deliveredOn;

  /// Mã phiếu xuất kho của đợt; null khi đợt không có hàng trong kho.
  final String? docCode;
  final double total;
  final double paid;
  final double due;
  final bool canDeliver;
  final OrderBatchBlock? block;

  String get name => 'Đợt $no';
  bool get delivered => deliveredOn != null;
}

/// Đợt bỏ giao được: đợt giao gần nhất (luật API), cùng ngày thì số lớn hơn.
OrderBatch? lastDeliveredBatch(List<OrderBatch> batches) {
  OrderBatch? last;
  for (final b in batches) {
    final on = b.deliveredOn;
    if (on == null) continue;
    final cur = last?.deliveredOn;
    if (cur == null ||
        on.isAfter(cur) ||
        (on.isAtSameMomentAs(cur) && b.no > last!.no)) {
      last = b;
    }
  }
  return last;
}

// --------------------------------------------------------------- chia đợt giao

/// Một đợt đang soạn trong tấm "Chia đợt giao".
class BatchDraft {
  const BatchDraft({required this.key, this.no, this.dueOn, this.deliveredOn});

  final String key;

  /// Số đợt đang có trên đơn; null = đợt mới thêm.
  final int? no;
  final DateTime? dueOn;
  final DateTime? deliveredOn;

  bool get open => deliveredOn == null;
}

/// Một phần hàng nằm ở một đợt; dòng chia hai đợt thành hai phần cùng
/// [lineId].
class BatchPart {
  const BatchPart({
    required this.key,
    required this.line,
    required this.qty,
    required this.batchKey,
    this.locked = false,
  });

  final String key;
  final OrderLine line;
  final double qty;
  final String batchKey;

  /// Đã giao: không đổi đợt, không tách.
  final bool locked;

  String get lineId => line.id;

  BatchPart copyWith({String? key, double? qty, String? batchKey}) => BatchPart(
    key: key ?? this.key,
    line: line,
    qty: qty ?? this.qty,
    batchKey: batchKey ?? this.batchKey,
    locked: locked,
  );
}

/// Bản nháp chia đợt — bất biến, cùng luật với hộp trên web
/// (`order-batches.ts`). Luật gốc ở API (`OrderBatches::plan`); ở đây chặn sớm
/// lỗi thấy được ngay và tính tiền xem trước cùng công thức.
class OrderBatchPlan {
  const OrderBatchPlan({
    required this.batches,
    required this.parts,
    this.seq = 0,
  });

  static const minBatches = 2;
  static const maxBatches = 20;

  final List<BatchDraft> batches;
  final List<BatchPart> parts;

  /// Đếm để sinh khoá không trùng.
  final int seq;

  /// Chia được: có từ hai món hàng trở lên (dòng khác như phí vận chuyển
  /// không tính), hoặc đã chia rồi.
  static bool possible(List<OrderLine> lines, List<OrderBatch> batches) {
    if (lines.isEmpty) return false;
    if (batches.isNotEmpty) return true;
    final count = lines
        .where((l) => l.kind != OrderLineKind.free)
        .fold<double>(0, (n, l) => n + (l.kind.countable ? l.quantity : 1));
    return count > 1;
  }

  /// Mở tấm: đơn đã chia thì đúng như đang lưu; chưa chia thì hai đợt, hàng có
  /// sẵn đi trước, hàng chờ lô đi sau.
  factory OrderBatchPlan.start({
    required List<OrderLine> lines,
    required List<OrderBatch> batches,
    required DateTime today,
    DateTime? deliverOn,
  }) {
    BatchPart part(OrderLine l, String batchKey, {bool locked = false}) =>
        BatchPart(
          key: l.id,
          line: l,
          qty: l.quantity,
          batchKey: batchKey,
          locked: locked,
        );
    if (batches.isNotEmpty) {
      final drafts = [
        for (final b in batches)
          BatchDraft(
            key: 'b${b.no}',
            no: b.no,
            dueOn: b.dueOn,
            deliveredOn: b.deliveredOn,
          ),
      ];
      final keys = {for (final b in drafts) b.key};
      final fallback = drafts.firstWhere(
        (b) => b.open,
        orElse: () => drafts.first,
      );
      return OrderBatchPlan(
        batches: drafts,
        parts: [
          for (final l in lines)
            part(
              l,
              keys.contains('b${l.batchNo}') ? 'b${l.batchNo}' : fallback.key,
              locked: l.deliveredOn != null,
            ),
        ],
      );
    }
    final day = _day(today);
    final first = deliverOn != null && deliverOn.isAfter(day)
        ? _day(deliverOn)
        : _plus(day, 2);
    final goods = [
      for (final l in lines)
        if (l.kind != OrderLineKind.free) l,
    ];
    final mixed =
        goods.any((l) => l.kind.waiting) && goods.any((l) => !l.kind.waiting);
    bool toFirst(OrderLine l) =>
        l.kind == OrderLineKind.free ||
        (mixed ? !l.kind.waiting : l.id == goods.first.id);
    final plan = OrderBatchPlan(
      batches: [
        BatchDraft(key: 'n0', dueOn: first),
        BatchDraft(key: 'n1', dueOn: _plus(first, 7)),
      ],
      parts: [for (final l in lines) part(l, toFirst(l) ? 'n0' : 'n1')],
      seq: 2,
    );
    // Một dòng nhiều món (5 ghế): đợt sau trống thì tách sẵn, một món đi trước.
    return goods.length == 1
        ? plan.split(goods.first.id, goods.first.quantity - 1)
        : plan;
  }

  List<BatchDraft> get open => [
    for (final b in batches)
      if (b.open) b,
  ];

  /// Số đợt hiện trên màn: đợt đã giao giữ số, đợt còn lại lấy số trống nhỏ
  /// nhất theo thứ tự (như API đánh số khi lưu).
  Map<String, int> get numbers {
    final taken = {
      for (final b in batches)
        if (!b.open) b.no ?? 0,
    };
    final out = <String, int>{};
    for (final b in batches) {
      if (!b.open) {
        out[b.key] = b.no ?? 0;
        continue;
      }
      var n = 1;
      while (taken.contains(n)) {
        n++;
      }
      taken.add(n);
      out[b.key] = n;
    }
    return out;
  }

  OrderBatchPlan _with({
    List<BatchDraft>? batches,
    List<BatchPart>? parts,
    int? seq,
  }) => OrderBatchPlan(
    batches: batches ?? this.batches,
    parts: parts == null ? this.parts : _merged(parts),
    seq: seq ?? this.seq,
  );

  /// Hai phần của cùng một dòng nằm chung đợt thì gộp lại thành một.
  static List<BatchPart> _merged(List<BatchPart> parts) {
    final out = <BatchPart>[];
    for (final p in parts) {
      final at = out.indexWhere(
        (x) => !x.locked && x.lineId == p.lineId && x.batchKey == p.batchKey,
      );
      if (at < 0) {
        out.add(p);
      } else {
        out[at] = out[at].copyWith(qty: out[at].qty + p.qty);
      }
    }
    return out;
  }

  OrderBatchPlan move(String partKey, String batchKey) => _with(
    parts: [
      for (final p in parts)
        p.key == partKey && !p.locked ? p.copyWith(batchKey: batchKey) : p,
    ],
  );

  bool canSplit(BatchPart p) =>
      !p.locked && p.line.kind.countable && p.qty > 1 && open.length > 1;

  /// Tách [qty] món sang đợt kế (đợt cuối thì về đợt trước).
  OrderBatchPlan split(String partKey, double qty) {
    final p = parts.where((x) => x.key == partKey).firstOrNull;
    if (p == null || !canSplit(p)) return this;
    final moved = math.max(1, math.min(p.qty - 1, qty.floorToDouble()));
    final list = open;
    final at = list.indexWhere((b) => b.key == p.batchKey);
    final target = at + 1 < list.length ? list[at + 1] : list[at - 1];
    return _with(
      seq: seq + 1,
      parts: [
        for (final x in parts)
          if (x.key == partKey) ...[
            x.copyWith(qty: x.qty - moved),
            x.copyWith(
              key: '${x.lineId}~$seq',
              qty: moved.toDouble(),
              batchKey: target.key,
            ),
          ] else
            x,
      ],
    );
  }

  OrderBatchPlan withDue(String batchKey, DateTime dueOn) => _with(
    batches: [
      for (final b in batches)
        b.key == batchKey
            ? BatchDraft(
                key: b.key,
                no: b.no,
                dueOn: _day(dueOn),
                deliveredOn: b.deliveredOn,
              )
            : b,
    ],
  );

  /// Số món của cả đơn: không chia nhiều đợt hơn số món.
  double get _pieces => parts
      .where((p) => p.line.kind != OrderLineKind.free)
      .fold<double>(0, (n, p) => n + (p.line.kind.countable ? p.qty : 1));

  bool get canAdd => batches.length < maxBatches && batches.length < _pieces;

  OrderBatchPlan add(DateTime today) {
    if (!canAdd) return this;
    var last = _day(today);
    for (final b in batches) {
      if (b.dueOn != null && b.dueOn!.isAfter(last)) last = b.dueOn!;
    }
    return _with(
      seq: seq + 1,
      batches: [
        ...batches,
        BatchDraft(key: 'n$seq', dueOn: _plus(last, 7)),
      ],
    );
  }

  /// Đợt bỏ được ở cuối danh sách; null khi chỉ còn hai đợt hoặc đợt cuối đã
  /// giao.
  BatchDraft? get removable {
    final b = batches.last;
    return b.open && batches.length > minBatches && open.length > 1 ? b : null;
  }

  /// Bỏ một đợt chưa giao: hàng về đợt chưa giao liền trước (không có thì liền
  /// sau).
  OrderBatchPlan remove(String batchKey) {
    final list = open;
    final at = list.indexWhere((b) => b.key == batchKey);
    if (at < 0 || batches.length <= minBatches || list.length < 2) return this;
    final target = at > 0 ? list[at - 1] : list[at + 1];
    return _with(
      batches: [
        for (final b in batches)
          if (b.key != batchKey) b,
      ],
      parts: [
        for (final p in parts)
          p.batchKey == batchKey ? p.copyWith(batchKey: target.key) : p,
      ],
    );
  }

  /// Số món hàng của một đợt (dòng khác không tính).
  double countOf(String batchKey) => parts
      .where((p) => p.batchKey == batchKey && p.line.kind != OrderLineKind.free)
      .fold<double>(0, (n, p) => n + p.qty);

  /// Lỗi đầu tiên chặn lưu; null = lưu được.
  String? get error {
    final nos = numbers;
    for (final b in open) {
      final no = nos[b.key];
      if (countOf(b.key) == 0) return 'Đợt $no chưa có món nào.';
      if (b.dueOn == null) return 'Đợt $no chưa có ngày hẹn giao.';
    }
    return null;
  }

  /// Tiền từng đợt xem trước (như `OrderBatches::money` của API): tiền hàng của
  /// đợt, giảm giá cả đơn và VAT chia theo tiền hàng. null = người xem không có
  /// giá từng dòng.
  Map<String, double>? totals({required double value, required double vat}) {
    if (parts.any((p) => p.line.unitPrice == null)) return null;
    final nos = numbers;
    final order = [...batches]
      ..sort((a, b) => nos[a.key]!.compareTo(nos[b.key]!));
    double sum(String key, double Function(BatchPart) qty) => parts
        .where((p) => p.batchKey == key)
        .fold<double>(
          0,
          (n, p) => n + (qty(p) * p.line.unitPrice!).roundToDouble(),
        );
    final gross = [for (final b in order) sum(b.key, (p) => p.qty)];
    final net = [
      for (final b in order)
        sum(b.key, (p) => math.max(0, p.qty - p.line.returnedQty)),
    ];
    final diff = _share(value - net.fold<double>(0, (a, b) => a + b), gross);
    final goods = [for (final (i, v) in net.indexed) v + diff[i]];
    final tax = _share(vat, goods);
    return {for (final (i, b) in order.indexed) b.key: goods[i] + tax[i]};
  }

  /// Chia [amount] theo [weights], phần cuối nhận số lẻ còn lại.
  static List<double> _share(double amount, List<double> weights) {
    final sum = weights.fold<double>(0, (a, b) => a + b);
    var used = 0.0;
    return [
      for (final (i, w) in weights.indexed)
        () {
          final part = i == weights.length - 1
              ? amount - used
              : sum == 0
              ? 0.0
              : (amount * w / sum).roundToDouble();
          used += part;
          return part;
        }(),
    ];
  }

  /// Thân `PUT /orders/{id}/batches`.
  List<Map<String, Object?>> get body => [
    for (final b in batches)
      {
        'no': ?b.no,
        'due_on': b.dueOn == null ? null : _iso(b.dueOn!),
        'lines': [
          for (final p in parts)
            if (p.batchKey == b.key)
              {
                'line_id': p.lineId,
                if (p.line.kind.countable) 'qty': jsonQty(p.qty),
              },
        ],
      },
  ];

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime _plus(DateTime d, int days) =>
      DateTime(d.year, d.month, d.day + days);
  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// Số lượng gửi lên: số nguyên không mang phần lẻ.
num jsonQty(double q) => q == q.roundToDouble() ? q.round() : q;
