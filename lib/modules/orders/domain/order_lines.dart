import '../../../core/utils/json.dart';

/// Loại dòng đơn (`lines[].kind` của `GET /orders/{id}`, treo D #46).
enum OrderLineKind {
  /// Cây trong kho.
  unit,

  /// Hàng mới trong kho (có số lượng).
  sku,

  /// Cây đặt trước theo lô (chưa về).
  lot,

  /// Hàng mới đặt trước theo lô (có số lượng).
  lotItem,

  /// Dòng "chưa chọn cây".
  pick,

  /// Dòng gõ tay.
  free;

  static OrderLineKind parse(Object? raw) => switch (raw) {
    'unit' => unit,
    'sku' => sku,
    'lot' => lot,
    'lot_item' => lotItem,
    'pick' => pick,
    _ => free,
  };

  /// Đi nguyên dòng khi tách: cây và cây đặt trước theo lô (API
  /// `split_invalid_quantity`). Loại khác chọn số lượng nguyên.
  bool get whole => this == unit || this == lot;

  /// Giữ hàng ở Kho (`OrderHold::HOLD_KINDS`).
  bool get holds =>
      this == unit || this == sku || this == lot || this == lotItem;

  /// Chưa có hàng trong kho (nhóm "Chờ hàng" của màn đơn).
  bool get waiting => this == lot || this == lotItem || this == pick;
}

/// Một dòng đơn gọn (`GET /orders/{id}` → `lines[]`): mọi người đọc được đơn
/// đều có; [unitPrice] chỉ khi xem được giá dòng (`orders.cost`).
class OrderLine {
  const OrderLine({
    required this.id,
    required this.name,
    required this.kind,
    this.quantity = 1,
    this.serial,
    this.unitId,
    this.itemId,
    this.unitPrice,
    this.intact = false,
  });

  factory OrderLine.fromJson(Map<String, dynamic> j) => OrderLine(
    id: j.strOr('id', ''),
    name: j.strOr('name', ''),
    kind: OrderLineKind.parse(j['kind']),
    quantity: j.dbl('quantity') ?? 1,
    serial: j.str('serial'),
    unitId: j.str('unit_id'),
    itemId: j.str('item_id'),
    unitPrice: j.dbl('unit_price'),
    intact: j['intact'] == true,
  );

  final String id;
  final String name;
  final OrderLineKind kind;
  final double quantity;
  final String? serial;
  final String? unitId;
  final String? itemId;

  /// null = người xem không có quyền giá dòng đơn.
  final double? unitPrice;

  /// Cây Nguyên kiện (Tạo đơn 9): giao ngay, không vào xưởng.
  final bool intact;

  /// Số lượng nguyên của dòng (dòng lẻ số thập phân chỉ tách nguyên dòng).
  int get wholeQty =>
      quantity == quantity.roundToDouble() ? quantity.round() : 1;

  /// Chọn được một phần số lượng: loại không đi nguyên chiếc, số lượng
  /// nguyên và lớn hơn 1.
  bool get partial =>
      !kind.whole && quantity == quantity.roundToDouble() && quantity > 1;

  double? amountOf(num qty) => unitPrice == null ? null : unitPrice! * qty;

  double? get amount => amountOf(quantity);
}

/// Khay Tách đơn (treo D #44–#46): dòng nào sang đơn mới, bao nhiêu. Luật
/// như `OrderController::split`: cây / cây đặt trước theo lô nguyên chiếc,
/// hàng mới chọn số lượng nguyên; đơn gốc phải còn ít nhất một phần; đã thu ở
/// lại đơn gốc nên đơn gốc không được còn ít hơn số đã thu.
class OrderSplitPlan {
  const OrderSplitPlan({
    required this.lines,
    required this.picked,
    this.paid = 0,
  });

  final List<OrderLine> lines;

  /// id dòng → số lượng sang đơn mới (số nguyên ≥ 1).
  final Map<String, int> picked;

  /// Đã thu của đơn gốc — ở lại đơn gốc.
  final double paid;

  /// Tách được đơn này: có dòng thứ hai, hoặc một dòng chia được số lượng.
  static bool possible(List<OrderLine> lines) =>
      lines.length > 1 || (lines.length == 1 && lines.first.partial);

  /// Mọi người xem có giá dòng (thiếu một giá thì không tính tiền ở app —
  /// máy chủ vẫn kiểm).
  bool get priced =>
      lines.isNotEmpty && lines.every((l) => l.unitPrice != null);

  int qtyOf(OrderLine l) => picked[l.id] ?? 0;

  bool isPicked(OrderLine l) => qtyOf(l) > 0;

  /// Số lượng thật sang đơn mới: dòng không chia được đi nguyên dòng.
  double movedQty(OrderLine l) => !isPicked(l)
      ? 0
      : l.partial && qtyOf(l) < l.wholeQty
      ? qtyOf(l).toDouble()
      : l.quantity;

  /// Số dòng của đơn mới.
  int get newCount => lines.where(isPicked).length;

  /// Số dòng còn ở đơn gốc (dòng tách một phần vẫn còn ở gốc).
  int get stayCount => lines.where((l) => movedQty(l) < l.quantity).length;

  double? get newValue => !priced
      ? null
      : lines.fold<double>(0, (s, l) => s + (l.amountOf(movedQty(l)) ?? 0));

  double? get stayValue => !priced
      ? null
      : lines.fold<double>(
          0,
          (s, l) => s + (l.amountOf(l.quantity - movedQty(l)) ?? 0),
        );

  /// Đơn gốc còn ít hơn số đã thu (API `value_below_paid`).
  bool get belowPaid {
    final stay = stayValue;
    return stay != null && paid > 0 && stay < paid;
  }

  /// Đơn mới có dòng giữ hàng → hỏi "Giữ đến" (đơn mới chưa cọc).
  bool get newHolds => lines.any((l) => isPicked(l) && l.kind.holds);

  bool get ready => newCount > 0 && stayCount > 0 && !belowPaid;

  OrderSplitPlan toggle(OrderLine l) {
    final next = {...picked};
    if (next.remove(l.id) == null) {
      // Dòng chia được: mặc định 1 khi số lượng > 1 — đi nguyên dòng thì
      // chọn toàn bộ.
      next[l.id] = l.partial ? 1 : l.wholeQty;
    }
    return OrderSplitPlan(lines: lines, picked: next, paid: paid);
  }

  OrderSplitPlan withQty(OrderLine l, int qty) => OrderSplitPlan(
    lines: lines,
    picked: {...picked, l.id: qty.clamp(1, l.wholeQty)},
    paid: paid,
  );

  /// Thân `POST /orders/{id}/split` → `lines`: dòng đi nguyên không gửi
  /// `quantity`.
  List<Map<String, Object>> get body => [
    for (final l in lines)
      if (isPicked(l))
        {'line_id': l.id, if (movedQty(l) < l.quantity) 'quantity': qtyOf(l)},
  ];
}
