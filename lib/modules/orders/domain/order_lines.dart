import '../../../core/domain/item_specs.dart';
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

  /// Hàng đếm được: một dòng nhiều món chia được cho nhiều đợt giao. Cây, dòng
  /// khác đi nguyên dòng.
  bool get countable => this == sku || this == lotItem;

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
    this.batchNo,
    this.deliveredOn,
    this.returnedQty = 0,
    this.warrantyMonths = 0,
    this.warrantyUntil,
    this.specs = const [],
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
    batchNo: switch (j.intOr('batch_no')) {
      final n when n > 0 => n,
      _ => null,
    },
    deliveredOn: j.day('delivered_on'),
    returnedQty: j.dbl('returned_quantity') ?? 0,
    warrantyMonths: j.intOr('warranty_months'),
    warrantyUntil: j.day('warranty_until'),
    specs: ItemSpec.parseList(j['specs']),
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

  /// Đợt giao của dòng; null = đơn giao một lần.
  final int? batchNo;
  final DateTime? deliveredOn;

  /// Số khách đã trả.
  final double returnedQty;

  /// Thời hạn bảo hành của loại hàng (tháng), 0 = không bảo hành; hạn chỉ có
  /// sau khi giao.
  final int warrantyMonths;
  final DateTime? warrantyUntil;

  /// Thuộc tính của món theo khai báo của loại hàng; API cũ → rỗng.
  final List<ItemSpec> specs;

  /// "Đen · 121 cm" cho dòng phụ; null = không có gì để hiện.
  String? get specText => switch (itemOrderSpec(specs)) {
    '' => null,
    final s => s,
  };

  /// Tên trên chứng từ: kèm thuộc tính bật "Phiếu in".
  String get printName => itemPrintName(name, specs);

  /// Số còn lại sau khi khách trả.
  double get left => quantity > returnedQty ? quantity - returnedQty : 0;

  /// Số lượng nguyên của dòng.
  int get wholeQty =>
      quantity == quantity.roundToDouble() ? quantity.round() : 1;

  double? amountOf(num qty) => unitPrice == null ? null : unitPrice! * qty;

  double? get amount => amountOf(quantity);
}
