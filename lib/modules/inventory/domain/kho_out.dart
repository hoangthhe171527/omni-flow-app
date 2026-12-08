import 'package:flutter/foundation.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/utils/json.dart';
import 'kho_moi_models.dart';
import 'kho_stock.dart' show khoMonthLocked;

/// Nhãn ô của sheet "Điền tỉ giá xuất hóa đơn" theo ngoại tệ các cây đang
/// lọc (`kpi.fx`): một mã → "Tỉ giá (đ cho 1 USD)"; không có / chỉ JPY →
/// chữ cũ "Tỉ giá (đ cho 1 ¥)"; nhiều mã → "đơn vị ngoại tệ".
String khoInvoiceRateLabel(Iterable<String> currencies) =>
    'Tỉ giá (đ cho 1 ${FxMoney.commonSymbol(currencies) ?? 'đơn vị ngoại tệ'})';

/// Xuất hàng của Kho (KHO-6, artifact `kho.src.html` kho-out · kho-returns ·
/// kho-doc-new · kho-vat; web `out-page.tsx`, `returns-page.tsx`,
/// `vat-page.tsx`, `invoice-dialog.tsx`; API `modules/Kho`).

// ---------------------------------------------------------------- Hàng đã giao

/// Lọc "Thu tiền" của Hàng đã giao (web `out-page.tsx` `pay`): lọc trên các
/// dòng đã tải — API không lọc theo tiền đơn.
enum KhoOutPay {
  all('Tất cả'),
  owing('Còn phải thu'),
  paid('Đã thu đủ');

  const KhoOutPay(this.label);
  final String label;
}

/// Kỳ "Ngày giao" của Hàng đã giao (web `DAYS`).
const khoOutPeriods = [30, 90, 365];

/// Truy vấn phía máy chủ của Hàng đã giao: kỳ, ô tìm (số phiếu, serial, tên
/// hàng — `MongoKhoStockRepository::docQuery`), lô, loại (gồm loại con).
@immutable
class KhoOutQuery {
  const KhoOutQuery({this.days = 90, this.q = '', this.lotId, this.kindId});

  final int days;
  final String q;
  final String? lotId;
  final String? kindId;

  /// Ngày đầu kỳ `YYYY-MM-DD` tính từ [today].
  String from(String today) {
    final t = DateTime.parse(today);
    final d = DateTime(t.year, t.month, t.day - days);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  /// Tham số chung của danh sách và ô tổng (không gồm ô tìm — ô tổng của web
  /// là cả kỳ, không theo ô tìm).
  Map<String, Object?> params(String today) => {
    'type': 'XK',
    'status': 'posted',
    'from': from(today),
    'lot_id': ?lotId,
    'kind_id': ?kindId,
  };

  @override
  bool operator ==(Object other) =>
      other is KhoOutQuery &&
      other.days == days &&
      other.q == q &&
      other.lotId == lotId &&
      other.kindId == kindId;

  @override
  int get hashCode => Object.hash(days, q, lotId, kindId);
}

/// Một dòng của phiếu XK (cây hoặc hàng mới) — như `OutRow` của web.
@immutable
class KhoOutRow {
  const KhoOutRow({
    required this.key,
    required this.name,
    this.docId = '',
    this.docCode = '',
    this.date = '',
    this.brand,
    this.model,
    this.serial,
    this.unitId,
    this.qty = 1,
    this.returnedQty = 0,
    this.price,
    this.cost,
    this.revalue = 0,
    this.returned = false,
    this.lotId,
    this.lotCode,
    this.kindId,
    this.orderId,
    this.due,
    this.invoice,
  });

  final String key;
  final String name;
  final String docId;
  final String docCode;
  final String date;
  final String? brand;
  final String? model;
  final String? serial;
  final String? unitId;

  /// Số chiếc đang tính (hàng mới trả một phần: phần còn lại; trả hết: số đã
  /// giao, dòng xám).
  final int qty;

  /// Hàng mới: số chiếc khách đã trả theo đơn.
  final int returnedQty;

  /// Giá bán GỒM phần VAT của đơn (lãi gồm VAT, người dùng chốt 06/12);
  /// vắng khi thiếu `kho.cost`.
  final int? price;

  /// Giá vốn theo giá chốt (giá vốn lúc giao + đánh giá lại sau ngày giao).
  final int? cost;
  final int revalue;

  /// Khách đã trả (phiếu TH còn hiệu lực) — không tính tổng, không lãi.
  final bool returned;
  final String? lotId;
  final String? lotCode;
  final String? kindId;
  final String? orderId;

  /// Còn phải thu của đơn sau hàng khách trả (`order_money.due`); null khi
  /// thiếu `kho.cost` hoặc phiếu không có đơn.
  final int? due;

  /// Hóa đơn bán ra rút gọn của cây (API #250); hàng mới không có.
  final KhoUnitInvoice? invoice;

  int? get profit =>
      returned || price == null || cost == null ? null : price! - cost!;

  /// Mọi dòng cây + dòng hàng mới của một phiếu XK (`with_returned=1`), cùng
  /// phép tính với web `OutPage`.
  static List<KhoOutRow> ofDoc(Map<String, dynamic> d) {
    final id = d.strOr('id', '');
    final date = d.strOr('date', '');
    final code = d.strOr('code', '');
    final orderId = d.child('ref').str('order_id');
    final money = d['order_money'] is Map ? d.child('order_money') : null;
    final due = money?.dbl('due')?.round();
    int? n(Map<String, dynamic> l, String k) => l.dbl(k)?.round();
    return [
      for (final l in d.mapList('lines'))
        KhoOutRow(
          key: '$id:${l.strOr('unit_id', '')}',
          docId: id,
          docCode: code,
          date: date,
          name: l.strOr('name', ''),
          brand: l.str('brand'),
          model: l.str('model'),
          serial: l.str('serial'),
          unitId: l.str('unit_id'),
          price: n(l, 'price') == null
              ? null
              : n(l, 'price')! + (n(l, 'vat') ?? 0),
          cost: n(l, 'cost') == null
              ? null
              : n(l, 'cost')! + (n(l, 'revalue') ?? 0),
          revalue: n(l, 'revalue') ?? 0,
          returned: l.flag('returned'),
          lotId: l.str('lot_id'),
          lotCode: l.str('lot_code'),
          kindId: l.str('kind_id'),
          orderId: orderId,
          due: due,
          invoice: l['invoice'] is Map
              ? KhoUnitInvoice.fromJson(l.child('invoice'))
              : null,
        ),
      for (final (i, l) in d.mapList('qty_lines').indexed)
        () {
          final qty = l.intOr('qty');
          final back = l.intOr('returned_qty').clamp(0, qty);
          final left = qty - back;
          // Trả hết: dòng xám ghi số đã giao; trả một phần: chỉ phần còn lại.
          final shown = left == 0 && back > 0 ? back : left;
          final price = n(l, 'price');
          final vat = n(l, 'vat') ?? 0;
          return KhoOutRow(
            key: '$id:q$i',
            docId: id,
            docCode: code,
            date: date,
            name: l.strOr('name', ''),
            brand: l.str('brand'),
            model: l.str('model'),
            qty: shown,
            returnedQty: back,
            price: price == null
                ? null
                : price * shown + (qty > 0 ? (vat * shown / qty).round() : 0),
            cost: n(l, 'cost') == null ? null : n(l, 'cost')! * shown,
            returned: left == 0 && back > 0,
            kindId: l.str('kind_id'),
            orderId: orderId,
            due: due,
          );
        }(),
    ];
  }
}

/// `GET /kho/docs/summary?type=XK&exclude_returned=1`: gộp ở máy chủ trên MỌI
/// phiếu của kỳ (trừ hàng khách đã trả). Tiền vắng khi thiếu `kho.cost`.
@immutable
class KhoOutSummary {
  const KhoOutSummary({
    this.orders = 0,
    this.units = 0,
    this.qty = 0,
    this.price,
    this.cost,
    this.profit,
    this.receivable,
    this.receivableOrders = 0,
  });

  factory KhoOutSummary.fromJson(Map<String, dynamic> j) => KhoOutSummary(
    orders: j.intOr('orders'),
    units: j.intOr('units'),
    qty: j.intOr('qty'),
    price: j.dbl('price')?.round(),
    cost: j.dbl('cost')?.round(),
    profit: j.dbl('profit')?.round(),
    receivable: j.dbl('receivable')?.round(),
    receivableOrders: j.intOr('receivable_orders'),
  );

  final int orders;
  final int units;
  final int qty;

  /// Giá bán gồm VAT, giá vốn (gồm đánh giá lại), lãi gộp.
  final int? price;
  final int? cost;
  final int? profit;

  /// Còn phải thu trên mọi đơn của kỳ (KH-03) + số đơn chưa thu đủ.
  final int? receivable;
  final int receivableOrders;

  /// Số món (cây + chiếc) — web `out.units`.
  int get pieces => units + qty;
}

/// Loại [kindId] và mọi loại con (API lọc `kind_id` gồm loại con).
Set<String> khoKindTree(List<KhoKind> kinds, String kindId) {
  final out = {kindId};
  var grew = true;
  while (grew) {
    grew = false;
    for (final k in kinds) {
      if (k.parentId != null && out.contains(k.parentId) && out.add(k.id)) {
        grew = true;
      }
    }
  }
  return out;
}

/// Lọc dòng trên máy như web: phiếu khớp lô / loại có thể còn dòng khác lô /
/// loại; "Thu tiền" chỉ lọc ở máy (dòng khách đã trả bỏ khi đang lọc).
List<KhoOutRow> khoOutVisible(
  List<KhoOutRow> rows, {
  Set<String>? kinds,
  String? lotId,
  KhoOutPay pay = KhoOutPay.all,
}) => [
  for (final r in rows)
    if ((kinds == null || (r.kindId != null && kinds.contains(r.kindId))) &&
        (lotId == null || r.lotId == lotId) &&
        switch (pay) {
          KhoOutPay.all => true,
          KhoOutPay.paid => !r.returned && r.due != null && r.due! <= 0,
          KhoOutPay.owing => !r.returned && (r.due ?? 0) > 0,
        })
      r,
];

/// Dòng chia theo ngày giao (artifact kho-out: đầu nhóm "05/12"), giữ thứ tự.
List<({String date, List<KhoOutRow> rows})> khoOutDayGroups(
  List<KhoOutRow> rows,
) {
  final out = <({String date, List<KhoOutRow> rows})>[];
  for (final r in rows) {
    if (out.isNotEmpty && out.last.date == r.date) {
      out.last.rows.add(r);
    } else {
      out.add((date: r.date, rows: [r]));
    }
  }
  return out;
}

/// Dòng ĐẦU của mỗi đơn (chưa trả) trong [rows] — thu tiền là của đơn, chỉ
/// ghi ở dòng đầu; dòng sau ghi "cùng đơn" (web `firstOfOrder`).
Set<String> khoOutFirstOfOrder(List<KhoOutRow> rows) {
  final seen = <String>{};
  return {
    for (final r in rows)
      if (!r.returned && (r.orderId == null || seen.add(r.orderId!))) r.key,
  };
}

/// Bảng Excel của Hàng đã giao (web `excelRows`, thiết kế `x-out`).
List<Map<String, Object?>> khoOutExcelRows(
  List<KhoOutRow> rows, {
  required String? Function(String? kindId) kindName,
  required String? Function(String? orderId) customer,
  required String? Function(String? orderId) orderCode,
  required bool cost,
  required bool dot4,
}) => [
  for (final r in rows)
    {
      'Ngày giao': _dmy(r.date),
      'Khách hàng': customer(r.orderId) ?? '',
      if (dot4) 'Loại hàng': kindName(r.kindId) ?? '',
      'Hãng': r.model != null ? (r.brand ?? '') : '',
      'Model': r.model ?? r.name,
      'Serial / số lượng': (r.serial ?? '').isEmpty ? r.qty : r.serial,
      if (dot4) 'Lô': r.lotCode ?? '',
      'Giá bán': r.price ?? '',
      if (cost) 'Giá vốn': r.cost ?? '',
      if (cost) 'Lãi': r.profit ?? '',
      'Mã đơn': orderCode(r.orderId) ?? '',
      'Khách đã trả': r.returned ? 'Có' : '',
    },
];

String _dmy(String iso) => iso.length < 10
    ? iso
    : '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';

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
  required bool resetRefurb,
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
    'reset_refurb': resetRefurb,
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

// ---------------------------------------------------------------- Hóa đơn VAT

/// Thuế suất hóa đơn (API `KhoSalesInvoices::VAT_RATES`, nhãn web `vat.vr`).
const khoVatRates = <(String, String)>[
  ('10', '10%'),
  ('8', '8% (giảm thuế)'),
  ('5', '5%'),
  ('0', '0%'),
  ('kct', 'Không chịu thuế'),
];

String khoVatRateLabel(String? vr) =>
    khoVatRates.where((r) => r.$1 == vr).firstOrNull?.$2 ?? '';

/// Tình trạng hóa đơn (`none` · `created` · `issued`, nhãn web `vat.status`).
const khoInvoiceStatuses = <(String, String)>[
  ('none', 'Chưa xuất'),
  ('created', 'Đã tạo'),
  ('issued', 'Đã xuất'),
];

/// Phạm vi "Hàng" của màn VAT (`scope`).
enum KhoInvoiceScope {
  all(null, 'Tất cả'),
  inStock('in', 'Đang trong kho'),
  out('out', 'Đã giao');

  const KhoInvoiceScope(this.wire, this.label);
  final String? wire;
  final String label;
}

/// Lọc của màn Xuất hóa đơn VAT (ô tìm, phạm vi, lô, tab tình trạng).
@immutable
class KhoInvoiceFilter {
  const KhoInvoiceFilter({
    this.q = '',
    this.scope = KhoInvoiceScope.all,
    this.lotId,
    this.status = 'none',
  });

  final String q;
  final KhoInvoiceScope scope;
  final String? lotId;

  /// Tab: `none` · `created` · `issued` · null (Tất cả).
  final String? status;

  Map<String, Object?> get params => {
    'q': q.trim().isEmpty ? null : q.trim(),
    'scope': scope.wire,
    'lot_id': lotId,
    'status': status,
  };

  KhoInvoiceFilter copyWith({
    String? q,
    KhoInvoiceScope? scope,
    Object? lotId = _keep,
    Object? status = _keep,
  }) => KhoInvoiceFilter(
    q: q ?? this.q,
    scope: scope ?? this.scope,
    lotId: identical(lotId, _keep) ? this.lotId : lotId as String?,
    status: identical(status, _keep) ? this.status : status as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is KhoInvoiceFilter &&
      other.q == q &&
      other.scope == scope &&
      other.lotId == lotId &&
      other.status == status;

  @override
  int get hashCode => Object.hash(q, scope, lotId, status);
}

const _keep = Object();

/// Một cây của màn Xuất hóa đơn VAT (`GET /kho/invoices`).
@immutable
class KhoInvoiceRow {
  const KhoInvoiceRow({
    required this.id,
    this.brand = '',
    this.model = '',
    this.serial = '',
    this.kindId,
    this.lotId,
    this.lotCode,
    this.sale = '',
    this.orderId,
    this.customerName,
    this.invoiceJpy,
    this.byYen = false,
    this.rate,
    this.rateSet = false,
    this.lotRate,
    this.invoiceVnd,
    this.salePrice,
    this.invoice = KhoUnitInvoice.none,
    this.profit,
    this.fxCurrency = FxMoney.legacy,
  });

  factory KhoInvoiceRow.fromJson(Map<String, dynamic> j) => KhoInvoiceRow(
    id: j.strOr('id', ''),
    brand: j.strOr('brand', ''),
    model: j.strOr('model', ''),
    serial: j.strOr('serial', ''),
    kindId: j.str('kind_id'),
    lotId: j.str('lot_id'),
    lotCode: j.str('lot_code'),
    sale: j.strOr('sale', ''),
    orderId: j.str('order_id'),
    customerName: j.str('customer_name'),
    // Đa ngành Đợt 4: `invoice_fx` / `by_fx` thắng, thiếu thì khoá ¥ cũ.
    invoiceJpy: (j.dbl('invoice_fx') ?? j.dbl('invoice_jpy'))?.round(),
    byYen: j.containsKey('by_fx') ? j.flag('by_fx') : j.flag('by_yen'),
    rate: j.dbl('rate'),
    rateSet: j.flag('rate_set'),
    lotRate: j.dbl('lot_rate'),
    invoiceVnd: j.dbl('invoice_vnd')?.round(),
    salePrice: j.dbl('sale_price')?.round(),
    invoice: KhoUnitInvoice.fromJson(j.child('invoice')),
    profit: j.dbl('profit')?.round(),
    fxCurrency: FxMoney.code(j['fx_currency']),
  );

  final String id;
  final String brand;
  final String model;
  final String serial;
  final String? kindId;
  final String? lotId;
  final String? lotCode;

  /// `available` · `reserved` · `delivered`.
  final String sale;
  final String? orderId;
  final String? customerName;

  /// Giá Invoice (JPY) — giá Yên khi chưa nhập Invoice ([byYen]).
  final int? invoiceJpy;
  final bool byYen;

  /// Tỉ giá xuất hóa đơn đang dùng; [rateSet] = đã điền (không theo lô).
  final double? rate;
  final bool rateSet;
  final double? lotRate;
  final int? invoiceVnd;
  final int? salePrice;
  final KhoUnitInvoice invoice;

  /// Lãi trên hóa đơn = giá xuất − giá Invoice (VNĐ).
  final int? profit;

  /// Ngoại tệ của giá Invoice (đa ngành Đợt 4; thiếu = JPY): [invoiceJpy] là
  /// đơn vị nhỏ của mã này, [rate] là ₫ / 1 đơn vị lớn.
  final String fxCurrency;

  String get name {
    final n = [brand, model].where((s) => s.isNotEmpty).join(' ');
    return n.isEmpty ? '—' : n;
  }

  bool get delivered => sale == 'delivered';
}

/// Một trang của màn VAT + ô số trên MỌI cây khớp lọc.
@immutable
class KhoInvoicePage {
  const KhoInvoicePage({
    this.rows = const [],
    this.total = 0,
    this.page = 1,
    this.counts = const {},
    this.kpi = const {},
    this.truncated = false,
    this.kpiFx = const {},
  });

  factory KhoInvoicePage.fromRaw(Map<String, dynamic> raw) {
    final meta = raw.child('meta');
    final rows = raw.mapList('data').map(KhoInvoiceRow.fromJson).toList();
    return KhoInvoicePage(
      rows: rows,
      total: meta.intOr('total', rows.length),
      page: meta.intOr('page', 1),
      counts: meta.countMap('counts'),
      kpi: meta.countMap('kpi'),
      truncated: meta.flag('truncated'),
      kpiFx: FxMoney.map(meta.child('kpi')['fx']),
    );
  }

  final List<KhoInvoiceRow> rows;
  final int total;
  final int page;

  /// `all` · `none` · `created` · `issued`.
  final Map<String, int> counts;

  /// `none_vnd` · `created_price` · `issued_price` · `jpy` · `vnd`.
  final Map<String, int> kpi;
  final bool truncated;

  /// `kpi.fx`: giá Invoice theo từng ngoại tệ (đa ngành Đợt 4; `jpy` chỉ
  /// cộng cây ¥). Rỗng ở API cũ.
  final Map<String, int> kpiFx;
}

/// Bản nháp của sheet "Tình trạng xuất hóa đơn" (web `InvoiceForm`).
@immutable
class KhoInvoiceDraft {
  const KhoInvoiceDraft({
    this.status = 'none',
    this.no = '',
    this.date = '',
    this.price,
    this.vr = '',
    this.note = '',
    this.rate = '',
  });

  /// Bản đầu từ hóa đơn đang có.
  factory KhoInvoiceDraft.of(KhoUnitInvoice inv, {double? rate}) =>
      KhoInvoiceDraft(
        status: inv.status,
        no: inv.no ?? '',
        date: inv.date ?? '',
        price: inv.price,
        vr: inv.vr ?? '',
        note: inv.note ?? '',
        rate: rate == null ? '' : khoRateText(rate),
      );

  final String status;
  final String no;
  final String date;
  final int? price;
  final String vr;
  final String note;

  /// Tỉ giá như người dùng gõ (`parseDecimalInput` đọc khi lưu).
  final String rate;

  bool get on => status != 'none';

  KhoInvoiceDraft copyWith({
    String? status,
    String? no,
    String? date,
    Object? price = _keep,
    String? vr,
    String? note,
    String? rate,
  }) => KhoInvoiceDraft(
    status: status ?? this.status,
    no: no ?? this.no,
    date: date ?? this.date,
    price: identical(price, _keep) ? this.price : price as int?,
    vr: vr ?? this.vr,
    note: note ?? this.note,
    rate: rate ?? this.rate,
  );
}

/// `172.5` → `172,5` (tỉ giá như web `fmtRate`: tối đa 4 số lẻ, bỏ số 0).
String khoRateText(double v) {
  var s = v.toStringAsFixed(4);
  s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  final parts = s.split('.');
  final whole = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return parts.length > 1 ? '$whole,${parts[1]}' : whole;
}

/// Thân `PUT /kho/units/{id}/invoice`: CHỈ trường đã đổi (web `InvoiceForm`
/// — API sửa từng phần, trường không gửi giữ nguyên). [full] = biết giá
/// xuất / thuế suất / ghi chú đang có (thuế suất mặc định 10% khi bật).
/// [rate] đã đọc từ ô (`null` = trống); [rateChanged] = người dùng đã sửa ô.
Map<String, Object?> khoInvoiceChanges({
  required KhoInvoiceDraft init,
  required KhoInvoiceDraft draft,
  required String today,
  required bool full,
  double? rate,
  bool rateChanged = false,
}) {
  final body = <String, Object?>{};
  if (draft.status != init.status) body['status'] = draft.status;
  if (draft.on) {
    final date = draft.date.isEmpty ? today : draft.date;
    final vr = draft.vr.isEmpty && full ? '10' : draft.vr;
    if (draft.no.trim() != init.no) {
      body['no'] = draft.no.trim().isEmpty ? null : draft.no.trim();
    }
    if (date != init.date) body['date'] = date;
    if (draft.price != init.price) body['price'] = draft.price;
    if (vr != init.vr) body['vr'] = vr.isEmpty ? null : vr;
  }
  if (draft.note.trim() != init.note) {
    body['note'] = draft.note.trim().isEmpty ? null : draft.note.trim();
  }
  if (rateChanged) body['rate'] = rate;
  return body;
}

/// Số cây sẽ bị bỏ qua khi đánh dấu / bỏ đánh dấu vì tháng đã khoá sổ (như
/// API `KhoSalesInvoices::mark`): ngày hóa đơn thuộc tháng khoá, hoặc đánh
/// dấu đã xuất cây chưa có ngày khi tháng hiện tại đã khoá.
int khoInvoiceLockedCount(
  Iterable<KhoInvoiceRow> rows, {
  required bool issued,
  required String? lockedThrough,
  required String today,
}) {
  if (lockedThrough == null) return 0;
  var n = 0;
  for (final r in rows) {
    final date = r.invoice.date ?? '';
    if ((date.isNotEmpty && khoMonthLocked(date, lockedThrough)) ||
        (issued && date.isEmpty && khoMonthLocked(today, lockedThrough))) {
      n++;
    }
  }
  return n;
}
