import 'package:flutter/foundation.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/utils/json.dart';
import 'kho_models.dart';
import 'kho_stock.dart' show khoMonthLocked;
import 'kho_void.dart';

part 'kho_return_models.dart';
part 'kho_invoice_models.dart';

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
