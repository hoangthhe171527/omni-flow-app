part of 'kho_out.dart';

// ---------------------------------------------------------------- Khách trả

/// Một dòng cây của phiếu TH / XK.
typedef KhoDocUnitLine = ({
  String unitId,
  String name,
  String serial,
  int? price,
  bool returned,
});

/// Một dòng hàng mới của phiếu TH / XK (`returnedQty`: số khách đã trả theo
/// đơn, chỉ phiếu XK có).
typedef KhoDocItemLine = ({
  String itemId,
  String name,
  int qty,
  int returnedQty,
  int? price,
});

List<KhoDocUnitLine> _unitLines(Map<String, dynamic> d) => [
  for (final l in d.mapList('lines'))
    (
      unitId: l.strOr('unit_id', ''),
      name: l.strOr('name', ''),
      serial: l.strOr('serial', ''),
      price: l.dbl('price')?.round(),
      returned: l.flag('returned'),
    ),
];

List<KhoDocItemLine> _itemLines(Map<String, dynamic> d) => [
  for (final l in d.mapList('qty_lines'))
    (
      itemId: l.strOr('item_id', ''),
      name: l.strOr('name', ''),
      qty: l.intOr('qty'),
      returnedQty: l.intOr('returned_qty'),
      price: l.dbl('price')?.round(),
    ),
];

/// Phiếu khách trả TH (`GET /kho/docs?type=TH`).
@immutable
class KhoReturnDoc {
  const KhoReturnDoc({
    required this.id,
    required this.code,
    this.date = '',
    this.status = 'posted',
    this.warehouseId,
    this.reason,
    this.byName,
    this.orderId,
    this.refund = 0,
    this.accountId,
    this.lines = const [],
    this.qtyLines = const [],
    this.refurbNote,
    this.voidRequest,
  });

  factory KhoReturnDoc.fromJson(Map<String, dynamic> j) {
    final meta = j.child('meta');
    return KhoReturnDoc(
      id: j.strOr('id', ''),
      code: j.strOr('code', ''),
      date: j.strOr('date', ''),
      status: j.strOr('status', 'posted'),
      warehouseId: j.str('warehouse_id'),
      reason: j.str('reason'),
      byName: j.str('by_name'),
      orderId: j.child('ref').str('order_id'),
      refund: meta.dbl('refund')?.round() ?? 0,
      accountId: meta.str('account_id'),
      lines: _unitLines(j),
      qtyLines: _itemLines(j),
      refurbNote: khoRefurbNote(meta.child('refurb_reset')),
      voidRequest: khoVoidPending(j),
    );
  }

  final String id;
  final String code;
  final String date;
  final String status;
  final String? warehouseId;
  final String? reason;
  final String? byName;
  final String? orderId;

  /// Tiền hoàn khách ghi trên phiếu (đồng).
  final int refund;
  final String? accountId;
  final List<KhoDocUnitLine> lines;
  final List<KhoDocItemLine> qtyLines;

  /// Câu báo việc tân trang vừa mở / bỏ qua (`meta.refurb_reset`, KH-15).
  final String? refurbNote;

  /// Yêu cầu huỷ đang chờ duyệt (Bản Chính 5B-2).
  final KhoVoidRequest? voidRequest;

  bool get cancelled => status == 'cancelled';

  /// Số món nhận lại (cây + chiếc).
  int get pieces => lines.length + qtyLines.fold(0, (a, l) => a + l.qty);

  /// Giá đã bán của hàng trả (web `soldOf`).
  int get sold =>
      lines.fold<int>(0, (a, l) => a + (l.price ?? 0)) +
      qtyLines.fold<int>(0, (a, l) => a + (l.price ?? 0) * l.qty);

  /// "YAMAHA W106, Ghế × 1".
  String get goods => [
    for (final l in lines)
      if (l.name.isNotEmpty) l.name,
    for (final l in qtyLines)
      if (l.name.isNotEmpty) '${l.name} × ${l.qty}',
  ].join(', ');
}

/// Câu báo dưới toast khi nhận hàng trả (web `refurbNote`).
String? khoRefurbNote(Map<String, dynamic> r) {
  if (r.isEmpty) return null;
  final created = r.child('created').length;
  final skipped = [for (final v in r.child('skipped').values) '$v'];
  int n(String k) => skipped.where((x) => x == k).length;
  final parts = [
    if (created > 0) 'Đã mở $created việc ${Vocab.refurb}.',
    if (n('no_refurb') > 0)
      '${n('no_refurb')} ${Vocab.unit} thuộc loại không cần ${Vocab.refurb}.',
    if (n('no_work') > 0)
      '${n('no_work')} ${Vocab.unit} chưa có công đoạn ${Vocab.refurb} nên chưa mở việc.',
    if (n('open') > 0)
      '${n('open')} ${Vocab.unit} đã có việc ${Vocab.refurb} đang mở.',
    if (n('busy') > 0) '${n('busy')} ${Vocab.unit} đang bận việc khác ở xưởng.',
    if (n('failed') > 0)
      '${n('failed')} ${Vocab.unit} chưa mở được việc ${Vocab.refurb}, mở tay ở ${Vocab.refurbCap}.',
  ];
  return parts.isEmpty ? null : parts.join(' ');
}

/// Ô số của Khách trả hàng: mọi phiếu TH đã ghi (`GET /kho/docs/summary`).
@immutable
class KhoReturnsSummary {
  const KhoReturnsSummary({
    this.docs = 0,
    this.units = 0,
    this.qty = 0,
    this.refund = 0,
  });

  factory KhoReturnsSummary.fromJson(Map<String, dynamic> j) =>
      KhoReturnsSummary(
        docs: j.intOr('docs'),
        units: j.intOr('units'),
        qty: j.intOr('qty'),
        refund: j.dbl('refund')?.round() ?? 0,
      );

  final int docs;
  final int units;
  final int qty;
  final int refund;

  int get pieces => units + qty;
}

/// Tiền đơn của một lần giao (`order_money`, cần `kho.cost`).
typedef KhoOrderMoney = ({int total, int paid, int due});

/// Một lần giao (phiếu XK) để chọn trong "Nhận hàng khách trả".
@immutable
class KhoDelivery {
  const KhoDelivery({
    required this.id,
    required this.code,
    this.date = '',
    this.orderId,
    this.lines = const [],
    this.qtyLines = const [],
    this.money,
  });

  factory KhoDelivery.fromJson(Map<String, dynamic> j) {
    final m = j['order_money'] is Map ? j.child('order_money') : null;
    return KhoDelivery(
      id: j.strOr('id', ''),
      code: j.strOr('code', ''),
      date: j.strOr('date', ''),
      orderId: j.child('ref').str('order_id'),
      lines: _unitLines(j),
      qtyLines: _itemLines(j),
      money: m == null
          ? null
          : (
              total: m.dbl('total')?.round() ?? 0,
              paid: m.dbl('paid')?.round() ?? 0,
              due: m.dbl('due')?.round() ?? 0,
            ),
    );
  }

  final String id;
  final String code;
  final String date;
  final String? orderId;
  final List<KhoDocUnitLine> lines;
  final List<KhoDocItemLine> qtyLines;
  final KhoOrderMoney? money;

  /// Cây chưa trả của lần giao.
  List<KhoDocUnitLine> get openUnits => [
    for (final l in lines)
      if (!l.returned && l.unitId.isNotEmpty) l,
  ];

  /// Hàng mới còn trả được (đã giao − đã trả > 0).
  List<KhoDocItemLine> get openItems => [
    for (final l in qtyLines)
      if (l.qty - l.returnedQty > 0 && l.itemId.isNotEmpty) l,
  ];
}

/// Lựa chọn của form Nhận hàng khách trả: cây đã tích + số hàng mới.
@immutable
class KhoReturnPick {
  const KhoReturnPick({this.units = const {}, this.items = const {}});

  final Set<String> units;
  final Map<String, int> items;

  int get count => units.length + items.values.fold(0, (a, n) => a + n);

  /// Giá trị hàng trả theo giá bán (web `suggested`).
  int value(KhoDelivery d) =>
      d.lines
          .where((l) => units.contains(l.unitId))
          .fold<int>(0, (a, l) => a + (l.price ?? 0)) +
      d.qtyLines.fold<int>(
        0,
        (a, l) => a + (l.price ?? 0) * (items[l.itemId] ?? 0),
      );

  List<String> unitIds(KhoDelivery d) => [
    for (final l in d.lines)
      if (units.contains(l.unitId)) l.unitId,
  ];

  List<Map<String, Object?>> itemBody(KhoDelivery d) => [
    for (final l in d.qtyLines)
      if ((items[l.itemId] ?? 0) > 0)
        {'item_id': l.itemId, 'qty': items[l.itemId]},
  ];
}

/// Khoá xem trước trần hoàn (`POST /kho/returns/preview`): chuỗi chuẩn để
/// Riverpod so bằng.
@immutable
class KhoReturnPreviewKey {
  KhoReturnPreviewKey({
    required this.orderId,
    required this.date,
    required List<String> unitIds,
    required List<Map<String, Object?>> items,
  }) : unitIds = List.unmodifiable(unitIds),
       items = List.unmodifiable(items),
       _sig =
           '$orderId|$date|${unitIds.join(',')}|'
           '${items.map((i) => '${i['item_id']}:${i['qty']}').join(',')}';

  final String orderId;
  final String date;
  final List<String> unitIds;
  final List<Map<String, Object?>> items;
  final String _sig;

  Map<String, Object?> get body => {
    'order_id': orderId,
    'date': date,
    'unit_ids': unitIds,
    'items': items,
  };

  @override
  bool operator ==(Object other) =>
      other is KhoReturnPreviewKey && other._sig == _sig;

  @override
  int get hashCode => _sig.hashCode;
}

/// Thân `POST /kho/returns` (web `ReturnDialog.submit`).
Map<String, Object?> khoReturnBody({
  required String orderId,
  required String date,
  required String? warehouseId,
  required List<String> unitIds,
  required List<Map<String, Object?>> items,
  required int refund,
  required String? accountId,
  required String reason,
  List<String>? refurbUnitIds,
}) {
  final r = reason.trim();
  return {
    'order_id': orderId,
    'date': date,
    'warehouse_id': warehouseId,
    'unit_ids': unitIds,
    'items': items,
    'refund': refund,
    'account_id': refund > 0 ? accountId : null,
    'reason': r.isEmpty ? null : r,
    // Bản Chính 5B-2: cây nào cần tân trang lại; mặc định mọi cây trả về.
    'refurb_unit_ids': refurbUnitIds ?? unitIds,
  };
}

/// Dòng "Sau khi trả" (web part-4 F5): đơn còn = tổng đơn − giá trị hàng trả;
/// khách đã trả trừ tiền hoàn. `diff` > 0 khách còn nợ, < 0 vẫn trả thừa.
({int left, int paid, int refund, int diff}) khoReturnAfter(
  KhoOrderMoney money,
  int value,
  int refund,
) {
  final left = money.total - value < 0 ? 0 : money.total - value;
  return (
    left: left,
    paid: money.paid,
    refund: refund,
    diff: left - (money.paid - refund),
  );
}
