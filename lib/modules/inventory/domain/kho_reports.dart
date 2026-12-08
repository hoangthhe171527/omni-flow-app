import 'package:flutter/foundation.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/json.dart';
import 'inventory_format.dart';
import 'kho_report_models.dart';

/// Báo cáo Kho đủ như web (KHO-7, artifact kho-nxt · kho-period ·
/// kho-nxt-docs · kho-card · kho-flow): Nhập–xuất–tồn, phiếu của một ô, Luồng
/// hàng, kỳ báo cáo và các bảng Excel. Đọc `GET /kho/reports/{nxt,nxt/docs,
/// flow,card}` (API #187, #195, #199). Thiếu `kho.cost` thì API bỏ mọi trường
/// giá trị nên mọi số tiền ở đây nullable.

String _pad(int n) => n.toString().padLeft(2, '0');

int _lastDay(int y, int m) => DateTime(y, m + 1, 0).day;

/// Kỳ báo cáo `from`–`to` (Y-m-d, gồm hai đầu) — như web `report-utils.ts`.
@immutable
class KhoPeriod {
  const KhoPeriod(this.from, this.to);

  /// Tháng này tới hôm nay — kỳ mặc định của API và web.
  factory KhoPeriod.thisMonth(String today) =>
      KhoPeriod('${today.substring(0, 8)}01', today);

  final String from;
  final String to;

  /// `dd/mm – dd/mm` (khác năm thì kèm năm hai đầu).
  String get range {
    String dm(String iso) => InventoryFormat.dmy(iso).substring(0, 5);
    if (from.substring(0, 4) != to.substring(0, 4)) {
      return '${InventoryFormat.dmy(from)} – ${InventoryFormat.dmy(to)}';
    }
    return '${dm(from)} – ${dm(to)}';
  }

  @override
  bool operator ==(Object other) =>
      other is KhoPeriod && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);

  @override
  String toString() => 'KhoPeriod($from, $to)';
}

/// Kỳ chọn nhanh của sheet Kỳ báo cáo (artifact kho-period): tháng này (tới
/// hôm nay), tháng trước, năm nay (tới hôm nay) — như `usePresets` của web.
typedef KhoPeriodPreset = ({KhoPeriod period, String label, String short});

List<KhoPeriodPreset> khoPeriodPresets(String today) {
  final y = int.parse(today.substring(0, 4));
  final m = int.parse(today.substring(5, 7));
  final prev = DateTime(y, m - 1);
  final py = prev.year, pm = prev.month;
  return [
    (
      period: KhoPeriod.thisMonth(today),
      label: 'Tháng ${_pad(m)}/$y',
      short: 'Tháng $m',
    ),
    (
      period: KhoPeriod(
        '$py-${_pad(pm)}-01',
        '$py-${_pad(pm)}-${_pad(_lastDay(py, pm))}',
      ),
      label: 'Tháng ${_pad(pm)}/$py',
      short: 'Tháng $pm',
    ),
    (period: KhoPeriod('$y-01-01', today), label: 'Năm $y', short: 'Năm $y'),
  ];
}

/// Nhãn ngắn của kỳ trên viên lọc: tên kỳ chọn nhanh, không thì khoảng ngày.
String khoPeriodShort(KhoPeriod p, String today) {
  for (final x in khoPeriodPresets(today)) {
    if (x.period == p) return x.short;
  }
  return p.range;
}

/// Bộ lọc chung của báo cáo: kỳ, kho, loại hàng (web `ReportSearch`).
@immutable
class KhoReportFilter {
  const KhoReportFilter({required this.period, this.warehouseId, this.kindId});

  final KhoPeriod period;
  final String? warehouseId;
  final String? kindId;

  KhoReportFilter copyWith({
    KhoPeriod? period,
    Object? warehouseId = _keep,
    Object? kindId = _keep,
  }) => KhoReportFilter(
    period: period ?? this.period,
    warehouseId: identical(warehouseId, _keep)
        ? this.warehouseId
        : warehouseId as String?,
    kindId: identical(kindId, _keep) ? this.kindId : kindId as String?,
  );

  /// Số bộ lọc kho / loại đang bật (viên "Kho · Loại").
  int get scopeCount =>
      (warehouseId == null ? 0 : 1) + (kindId == null ? 0 : 1);

  Map<String, Object?> get query => {
    'from': period.from,
    'to': period.to,
    'warehouse_id': ?warehouseId,
    'kind_id': ?kindId,
  };

  @override
  bool operator ==(Object other) =>
      other is KhoReportFilter &&
      other.period == period &&
      other.warehouseId == warehouseId &&
      other.kindId == kindId;

  @override
  int get hashCode => Object.hash(period, warehouseId, kindId);
}

const _keep = Object();

KhoQtyValue _qv(Map<String, dynamic> j) =>
    (qty: j.intOr('qty'), value: j.dbl('value'));

// ---------------------------------------------------------------- NXT

/// Cột bấm được của Nhập–xuất–tồn (`col` của `/reports/nxt/docs`).
enum KhoNxtCol {
  inbound('in', 'Nhập'),
  outbound('out', 'Xuất'),
  revalue('revalue', 'Đánh giá lại');

  const KhoNxtCol(this.wire, this.label);
  final String wire;
  final String label;

  static KhoNxtCol parse(String? raw) =>
      values.firstWhere((c) => c.wire == raw, orElse: () => inbound);
}

/// Một loại phiếu trong một dòng NXT (dòng con của bảng web).
@immutable
class KhoNxtDocType {
  const KhoNxtDocType({
    required this.type,
    this.label = '',
    this.inbound = (qty: 0, value: null),
    this.outbound = (qty: 0, value: null),
    this.revalue,
  });

  factory KhoNxtDocType.fromJson(Map<String, dynamic> j) => KhoNxtDocType(
    type: j.strOr('type', ''),
    label: j.strOr('label', j.strOr('type', '')),
    inbound: _qv(j.child('in')),
    outbound: _qv(j.child('out')),
    revalue: j.child('revalue').dbl('value'),
  );

  final String type;
  final String label;
  final KhoQtyValue inbound;
  final KhoQtyValue outbound;
  final double? revalue;

  /// Ô của cột [col] có số khác 0 (chip lọc của màn phiếu).
  bool has(KhoNxtCol col) => switch (col) {
    KhoNxtCol.inbound => inbound.qty != 0 || (inbound.value ?? 0) != 0,
    KhoNxtCol.outbound => outbound.qty != 0 || (outbound.value ?? 0) != 0,
    KhoNxtCol.revalue => (revalue ?? 0) != 0,
  };
}

/// Một dòng NXT: một loại hàng (gom theo loại) hoặc một mã (gom theo mã).
@immutable
class KhoNxtRow {
  const KhoNxtRow({
    required this.key,
    this.label = '',
    this.byQty = false,
    this.kindId,
    this.kindName,
    this.itemId,
    this.opening = (qty: 0, value: null),
    this.inbound = (qty: 0, value: null),
    this.outbound = (qty: 0, value: null),
    this.revalue,
    this.closing = (qty: 0, value: null),
    this.revalueOnSold,
    this.docs = const [],
  });

  factory KhoNxtRow.fromJson(Map<String, dynamic> j) => KhoNxtRow(
    key: j.strOr('key', ''),
    label: j.strOr('label', ''),
    byQty: j.str('tracking') == 'qty',
    kindId: j.str('kind_id'),
    kindName: j.str('kind_name'),
    itemId: j.str('item_id'),
    opening: _qv(j.child('opening')),
    inbound: _qv(j.child('in')),
    outbound: _qv(j.child('out')),
    revalue: j.child('revalue').dbl('value'),
    closing: _qv(j.child('closing')),
    revalueOnSold: j.child('revalue_on_sold').dbl('value'),
    docs: j.mapList('docs').map(KhoNxtDocType.fromJson).toList(),
  );

  final String key;
  final String label;

  /// Hàng theo số lượng (chiếc) — không thì theo cây.
  final bool byQty;
  final String? kindId;
  final String? kindName;
  final String? itemId;
  final KhoQtyValue opening;
  final KhoQtyValue inbound;
  final KhoQtyValue outbound;
  final double? revalue;
  final KhoQtyValue closing;

  /// Đánh giá lại hàng đã bán (KH-01): không thuộc tồn cuối.
  final double? revalueOnSold;
  final List<KhoNxtDocType> docs;

  /// `cây` / `chiếc`.
  String get unitWord => byQty ? 'chiếc' : Vocab.unit;

  /// Loại phiếu có số ở cột [col] (chip lọc), theo thứ tự trên bảng.
  List<KhoNxtDocType> typesFor(KhoNxtCol col) => [
    for (final d in docs)
      if (d.has(col)) d,
  ];
}

/// Bốn số tổng theo một đơn vị (cây hoặc chiếc).
typedef KhoNxtSums = ({int opening, int inbound, int outbound, int closing});

/// Tổng giá trị (chỉ khi có `kho.cost`).
typedef KhoNxtValues = ({
  double opening,
  double inbound,
  double outbound,
  double revalue,
  double closing,
  double? revalueOnSold,
});

KhoNxtSums _sums(Map<String, dynamic> j) => (
  opening: j.intOr('opening'),
  inbound: j.intOr('in'),
  outbound: j.intOr('out'),
  closing: j.intOr('closing'),
);

/// `GET /kho/reports/nxt`.
@immutable
class KhoNxt {
  const KhoNxt({
    this.from = '',
    this.to = '',
    this.byItem = false,
    this.transfersNetted = false,
    this.rows = const [],
    this.units = (opening: 0, inbound: 0, outbound: 0, closing: 0),
    this.pieces = (opening: 0, inbound: 0, outbound: 0, closing: 0),
    this.values,
  });

  factory KhoNxt.fromJson(Map<String, dynamic> j) {
    final t = j.child('totals');
    final v = t['value'] is Map ? t.child('value') : null;
    return KhoNxt(
      from: j.strOr('from', ''),
      to: j.strOr('to', ''),
      byItem: j.str('group') == 'item',
      transfersNetted: j.flag('transfers_netted'),
      rows: j.mapList('rows').map(KhoNxtRow.fromJson).toList(),
      units: _sums(t.child('unit')),
      pieces: _sums(t.child('qty')),
      values: v == null
          ? null
          : (
              opening: v.dbl('opening') ?? 0,
              inbound: v.dbl('in') ?? 0,
              outbound: v.dbl('out') ?? 0,
              revalue: v.dbl('revalue') ?? 0,
              closing: v.dbl('closing') ?? 0,
              revalueOnSold: v.dbl('revalue_on_sold'),
            ),
    );
  }

  final String from;
  final String to;
  final bool byItem;

  /// Xem mọi kho: chuyển kho tự triệt tiêu (câu 32).
  final bool transfersNetted;
  final List<KhoNxtRow> rows;
  final KhoNxtSums units;
  final KhoNxtSums pieces;

  /// null khi thiếu `kho.cost` (API bỏ khối `value`).
  final KhoNxtValues? values;

  /// "12 cây · 63 chiếc" của một cột (web `mix`); cả hai 0 → "0".
  String mix(int Function(KhoNxtSums s) pick) {
    final u = pick(units), p = pick(pieces);
    final parts = [
      if (u != 0) '${InventoryFormat.number(u)} ${Vocab.unit}',
      if (p != 0) '${InventoryFormat.number(p)} chiếc',
    ];
    return parts.isEmpty ? '0' : parts.join(' · ');
  }
}

/// Một phiếu tạo nên một ô NXT (`GET /kho/reports/nxt/docs` → `data[]`).
@immutable
class KhoNxtDoc {
  const KhoNxtDoc({
    required this.docId,
    this.code = '',
    this.type = '',
    this.typeLabel = '',
    this.date = '',
    this.note = const KhoCardNote(),
    this.qty = 0,
    this.value,
  });

  factory KhoNxtDoc.fromJson(Map<String, dynamic> j) => KhoNxtDoc(
    docId: j.strOr('doc_id', ''),
    code: j.strOr('code', ''),
    type: j.strOr('type', ''),
    typeLabel: j.strOr('type_label', j.strOr('type', '')),
    date: j.strOr('date', ''),
    note: KhoCardNote.fromJson(j.child('note')),
    qty: j.intOr('qty'),
    value: j.dbl('value'),
  );

  final String docId;
  final String code;
  final String type;
  final String typeLabel;
  final String date;
  final KhoCardNote note;
  final int qty;
  final double? value;

  /// Diễn giải phẳng (web `noteText`): lô · đơn · khách · NCC · lý do.
  String get noteText => [
    ?note.lotCode,
    ?note.orderCode,
    ?note.customerName,
    ?note.supplierName,
    ?note.reason,
  ].join(' · ');
}

/// Một trang phiếu của một ô; [sumQty] / [sumValue] khớp số trên ô.
@immutable
class KhoNxtDocsResult {
  const KhoNxtDocsResult({
    this.items = const [],
    this.total = 0,
    this.page = 1,
    this.perPage = 50,
    this.sumQty = 0,
    this.sumValue,
  });

  final List<KhoNxtDoc> items;
  final int total;
  final int page;
  final int perPage;
  final int sumQty;
  final double? sumValue;

  bool get hasMore => page * perPage < total;
}

/// Ô vừa chạm của NXT: dòng, cột, (tuỳ chọn) loại phiếu.
typedef KhoNxtPick = ({
  String row,
  String rowLabel,
  KhoNxtCol col,
  String? docType,
  bool byQty,
});

/// Truy vấn trang phiếu của một ô.
@immutable
class KhoNxtDocsQuery {
  const KhoNxtDocsQuery({
    required this.filter,
    required this.byItem,
    required this.row,
    required this.col,
    this.docType,
  });

  final KhoReportFilter filter;
  final bool byItem;
  final String row;
  final KhoNxtCol col;
  final String? docType;

  KhoNxtDocsQuery withType(String? type) => KhoNxtDocsQuery(
    filter: filter,
    byItem: byItem,
    row: row,
    col: col,
    docType: type,
  );

  Map<String, Object?> query({int page = 1, int perPage = 50}) => {
    ...filter.query,
    if (byItem) 'group': 'item',
    'row': row,
    'col': col.wire,
    'doc_type': ?docType,
    'page': page,
    'per_page': perPage,
  };

  @override
  bool operator ==(Object other) =>
      other is KhoNxtDocsQuery &&
      other.filter == filter &&
      other.byItem == byItem &&
      other.row == row &&
      other.col == col &&
      other.docType == docType;

  @override
  int get hashCode => Object.hash(filter, byItem, row, col, docType);
}

// ---------------------------------------------------------------- Excel

/// Hàng Excel của Nhập–xuất–tồn — đúng cột web (`nxt-page.tsx` exportRows):
/// mỗi dòng rồi các loại phiếu (thụt lề) của dòng. [money] = có cột ₫.
List<Map<String, Object?>> khoNxtExcelRows(
  KhoNxt d, {
  required bool money,
  String Function(String type, String label)? docLabel,
}) {
  Map<String, Object?> base(
    String label,
    String unit, {
    KhoQtyValue? opening,
    required KhoQtyValue inbound,
    required KhoQtyValue outbound,
    KhoQtyValue? closing,
    double? revalue,
    double? onSold,
    bool child = false,
  }) => {
    'Loại hàng': label,
    'Đơn vị': unit,
    'Tồn đầu kỳ SL': child ? '' : opening?.qty ?? '',
    if (money) 'Tồn đầu kỳ ₫': child ? 0 : opening?.value ?? 0,
    'Nhập SL': inbound.qty,
    if (money) 'Nhập ₫': inbound.value ?? 0,
    'Xuất SL': outbound.qty,
    if (money) 'Xuất ₫': outbound.value ?? 0,
    if (money) 'Đánh giá lại ₫': revalue ?? 0,
    'Tồn cuối kỳ SL': child ? '' : closing?.qty ?? '',
    if (money) 'Tồn cuối kỳ ₫': child ? 0 : closing?.value ?? 0,
    if (money) 'Đánh giá lại hàng đã bán ₫': child ? '' : onSold ?? 0,
  };
  return [
    for (final r in d.rows) ...[
      base(
        r.label,
        r.unitWord,
        opening: r.opening,
        inbound: r.inbound,
        outbound: r.outbound,
        closing: r.closing,
        revalue: r.revalue,
        onSold: r.revalueOnSold,
      ),
      for (final doc in r.docs)
        if (doc.inbound.qty != 0 ||
            doc.outbound.qty != 0 ||
            (doc.revalue ?? 0) != 0)
          base(
            '   ${docLabel?.call(doc.type, doc.label) ?? doc.label}',
            r.unitWord,
            inbound: doc.inbound,
            outbound: doc.outbound,
            revalue: doc.revalue,
            child: true,
          ),
    ],
  ];
}

/// Số nhập / xuất của một dòng thẻ kho (dòng huỷ đảo dấu — web `cardInOut`).
({int inbound, int outbound}) khoCardInOut(KhoCardRow r) => r.reversal
    ? (inbound: -r.qtyOut, outbound: -r.qtyIn)
    : (inbound: r.qtyIn, outbound: r.qtyOut);

/// Diễn giải phẳng của dòng thẻ kho (web `noteParts`).
String khoCardNoteText(KhoCardRow r, String? Function(String? id) whName) {
  final n = r.note;
  if (r.muted || r.kind == KhoCardKind.transfer) {
    final from = r.fromWarehouseIds.map(whName).nonNulls.join(', ');
    final to = r.toWarehouseIds.map(whName).nonNulls.join(', ');
    return [
      '${from.isEmpty ? '—' : from} – ${to.isEmpty ? '—' : to}',
      if (r.moved > 0) '${r.moved} cái',
    ].join(' · ');
  }
  return [
    if (n.lotCode != null) 'Lô ${n.lotCode}',
    ?n.supplierName,
    ?n.orderCode,
    ?n.customerName,
    ?n.reason,
  ].join(' · ');
}

/// Hàng Excel của thẻ kho (cây hoặc mã hàng mới) — đúng cột web
/// (`card-page.tsx` exportRows): dòng "Tồn đầu kỳ" rồi mọi dòng phiếu.
List<Map<String, Object?>> khoCardExcelRows(
  KhoCard c, {
  required bool money,
  required String from,
  required String? Function(String? id) warehouseName,
  String Function(String type, String label)? docLabel,
}) {
  String wh(String? id) => warehouseName(id) ?? '—';
  return [
    {
      'Ngày': InventoryFormat.dmy(from),
      'Chứng từ': 'Tồn đầu kỳ',
      'Diễn giải': '',
      'Kho': '',
      'Nhập': '',
      'Xuất': '',
      'Tồn': c.openingQty,
      if (money) 'Giá trị (₫)': '',
      if (money) 'Số dư (₫)': c.openingValue ?? 0,
    },
    for (final r in c.rows)
      {
        'Ngày': InventoryFormat.dmy(r.date),
        'Chứng từ':
            '${docLabel?.call(r.docType, r.docLabel) ?? r.docLabel}'
            ' · ${r.docCode}',
        'Diễn giải': khoCardNoteText(r, warehouseName),
        'Kho': r.muted || r.kind == KhoCardKind.transfer
            ? ''
            : wh(r.warehouseId),
        'Nhập': khoCardInOut(r).inbound == 0 ? '' : khoCardInOut(r).inbound,
        'Xuất': khoCardInOut(r).outbound == 0 ? '' : khoCardInOut(r).outbound,
        'Tồn': r.balanceQty,
        if (money) 'Giá trị (₫)': r.value ?? 0,
        if (money) 'Số dư (₫)': r.balanceValue ?? 0,
      },
  ];
}

/// Tên tệp Excel thẻ kho như web: `the-kho-<từ>-<đến>.xlsx`.
String khoCardFileName(String from, String to) => 'the-kho-$from-$to.xlsx';

/// Tên tệp Excel NXT như web: `nhap-xuat-ton-<từ>-<đến>.xlsx`.
String khoNxtFileName(KhoPeriod p) => 'nhap-xuat-ton-${p.from}-${p.to}.xlsx';

// ---------------------------------------------------------------- Luồng hàng

/// Một ô nguồn vào / đi ra theo loại phiếu.
typedef KhoFlowBox = ({String type, String label, int qty, double? value});

KhoFlowBox _box(Map<String, dynamic> j) => (
  type: j.strOr('type', ''),
  label: j.strOr('label', j.strOr('type', '')),
  qty: j.intOr('qty'),
  value: j.dbl('value'),
);

/// Một phía của sơ đồ trong kỳ: cây (`unit`) hoặc hàng mới (`qty`).
@immutable
class KhoFlowSide {
  const KhoFlowSide({
    this.opening = (qty: 0, value: null),
    this.closing = (qty: 0, value: null),
    this.inbound = const [],
    this.outbound = const [],
    this.revalue,
  });

  factory KhoFlowSide.fromJson(Map<String, dynamic> j) => KhoFlowSide(
    opening: _qv(j.child('opening')),
    closing: _qv(j.child('closing')),
    inbound: j.mapList('in').map(_box).toList(),
    outbound: j.mapList('out').map(_box).toList(),
    revalue: j.child('revalue').dbl('value'),
  );

  final KhoQtyValue opening;
  final KhoQtyValue closing;
  final List<KhoFlowBox> inbound;
  final List<KhoFlowBox> outbound;
  final double? revalue;

  int get sumIn => inbound.fold(0, (a, b) => a + b.qty);
  int get sumOut => outbound.fold(0, (a, b) => a + b.qty);

  int qtyOf(List<KhoFlowBox> boxes, String type) =>
      boxes.where((b) => b.type == type).fold(0, (a, b) => a + b.qty);

  bool get empty =>
      sumIn == 0 && sumOut == 0 && opening.qty == 0 && closing.qty == 0;
}

/// Một lô trong bảng "Theo lô".
@immutable
class KhoFlowLot {
  const KhoFlowLot({
    required this.id,
    this.code = '',
    this.status = '',
    this.eta,
    this.receivedAt,
    this.lateDays = 0,
    this.units = 0,
    this.coming = 0,
    this.pre = 0,
    this.inStock = 0,
    this.held = 0,
    this.delivered = 0,
    this.returned = 0,
    this.sellDaysAvg,
    this.news = 0,
    this.newsComing = 0,
  });

  factory KhoFlowLot.fromJson(Map<String, dynamic> j) => KhoFlowLot(
    id: j.strOr('id', ''),
    code: j.strOr('code', ''),
    status: j.strOr('status', ''),
    eta: j.str('eta'),
    receivedAt: j.str('received_at'),
    lateDays: j.intOr('late_days'),
    units: j.intOr('units'),
    coming: j.intOr('coming'),
    pre: j.intOr('pre'),
    inStock: j.intOr('in_stock'),
    held: j.intOr('held'),
    delivered: j.intOr('delivered'),
    returned: j.intOr('returned'),
    sellDaysAvg: j.dbl('sell_days_avg')?.round(),
    news: j.intOr('news'),
    newsComing: j.intOr('news_coming'),
  );

  final String id;
  final String code;
  final String status;
  final String? eta;
  final String? receivedAt;
  final int lateDays;
  final int units;
  final int coming;
  final int pre;
  final int inStock;
  final int held;
  final int delivered;
  final int returned;
  final int? sellDaysAvg;
  final int news;
  final int newsComing;

  /// Dòng phụ thẻ 390 (web `LotState` + `cardLine`): `về 06/12 · trong kho
  /// 21 · giữ 3 · giao 0` (+ đặt trước, hàng mới).
  String get line {
    String dm(String iso) => InventoryFormat.dmy(iso).substring(0, 5);
    final state = receivedAt != null
        ? 'về ${dm(receivedAt!)}'
        : eta != null
        ? 'dự kiến ${dm(eta!)}${lateDays > 0 ? ' · trễ $lateDays ngày' : ''}'
        : 'chưa có ngày về';
    return [
      state,
      'trong kho $inStock · giữ $held · giao $delivered',
      if (pre > 0) 'đặt trước $pre',
      if (news > 0) 'hàng mới $news chiếc',
    ].join(' · ');
  }
}

/// `GET /kho/reports/flow`.
@immutable
class KhoFlow {
  const KhoFlow({
    this.from = '',
    this.to = '',
    this.transfersNetted = false,
    this.units = const KhoFlowSide(),
    this.pieces = const KhoFlowSide(),
    this.incomingUnits = 0,
    this.incomingPre = 0,
    this.incomingNews = 0,
    this.incomingLots = 0,
    this.incomingNewsLots = 0,
    this.lots = const [],
  });

  factory KhoFlow.fromJson(Map<String, dynamic> j) {
    final inc = j.child('incoming');
    final incLots = inc.mapList('lots');
    return KhoFlow(
      from: j.strOr('from', ''),
      to: j.strOr('to', ''),
      transfersNetted: j.flag('transfers_netted'),
      units: KhoFlowSide.fromJson(j.child('unit')),
      pieces: KhoFlowSide.fromJson(j.child('qty')),
      incomingUnits: inc.intOr('units'),
      incomingPre: inc.intOr('pre'),
      incomingNews: inc.intOr('news'),
      incomingLots: incLots.length,
      incomingNewsLots: incLots.where((l) => l.intOr('news') > 0).length,
      lots: j.mapList('lots').map(KhoFlowLot.fromJson).toList(),
    );
  }

  final String from;
  final String to;
  final bool transfersNetted;
  final KhoFlowSide units;
  final KhoFlowSide pieces;
  final int incomingUnits;
  final int incomingPre;
  final int incomingNews;

  /// Số lô đang về / số lô đang về có hàng mới.
  final int incomingLots;
  final int incomingNewsLots;
  final List<KhoFlowLot> lots;
}

/// Tình trạng tân trang của mọi cây đang trong kho
/// (`GET /kho/units/work-summary`).
typedef KhoWorkSummary = ({int none, int todo, int doing, int done, int issue});

KhoWorkSummary khoWorkSummaryFromJson(Map<String, dynamic> j) => (
  none: j.intOr('none'),
  todo: j.intOr('todo'),
  doing: j.intOr('doing'),
  done: j.intOr('done'),
  issue: j.intOr('issue'),
);

/// Gộp ô nguồn vào / đi ra thành dòng phụ: `22 nhận lô · 1 khách trả`.
String khoFlowBreakdown(
  List<KhoFlowBox> boxes, {
  String Function(String type, String label)? docLabel,
}) => [
  for (final b in boxes)
    if (b.qty != 0)
      '${InventoryFormat.number(b.qty)} '
          '${(docLabel?.call(b.type, b.label) ?? b.label).toLowerCase()}',
].join(' · ');

/// Số tiền có dấu `+18.400.000` / `−1.200.000` / `0` (web `fmtSigned`).
String khoSignedMoney(double? n) {
  if (n == null) return '—';
  if (n == 0) return '0';
  return '${n > 0 ? '+' : '−'}${InventoryFormat.number(n.abs())}';
}
