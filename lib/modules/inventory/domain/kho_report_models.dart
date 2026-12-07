import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';
import 'kho_moi_models.dart';

/// Báo cáo Kho trên app: Tồn lâu và Thẻ kho (Đợt 5, câu 33–34); KHO-7 thêm
/// Nhập–xuất–tồn, Luồng hàng (`kho_reports.dart`). Đọc `GET /kho/reports/aged`,
/// `/kho/reports/card` (API #187). Thiếu `kho.cost` thì API bỏ mọi trường giá
/// trị (`value`, `values`, `balance.value`…) nên mọi số tiền ở đây nullable —
/// màn ẩn tiền (câu 41).

/// Số cây + vốn của một ô (vd `over`).
typedef KhoQtyValue = ({int qty, double? value});

KhoQtyValue _qv(Map<String, dynamic> j) =>
    (qty: j.intOr('qty'), value: j.dbl('value'));

/// Một loại hàng trong Tồn lâu: ngưỡng của loại, số cây theo 5 mốc tuổi.
@immutable
class KhoAgedKind {
  const KhoAgedKind({
    required this.kindId,
    this.kindName = '',
    this.threshold = 90,
    this.qty = 0,
    this.counts = const [],
    this.over = (qty: 0, value: null),
  });

  factory KhoAgedKind.fromJson(Map<String, dynamic> j) => KhoAgedKind(
    kindId: j.strOr('kind_id', ''),
    kindName: j.strOr('kind_name', ''),
    threshold: j.intOr('threshold', 90),
    qty: j.intOr('qty'),
    counts: [
      for (final c in j['counts'] is List ? j['counts'] as List : const [])
        c is num ? c.toInt() : 0,
    ],
    over: _qv(j.child('over')),
  );

  final String kindId;
  final String kindName;

  /// Ngưỡng tồn lâu (ngày) hiệu lực của loại (riêng → cha → 90).
  final int threshold;
  final int qty;

  /// Số cây theo mốc 0–30 · 31–90 · 91–180 · 181–365 · >365.
  final List<int> counts;

  /// Cây quá ngưỡng của loại (+ vốn khi có `kho.cost`).
  final KhoQtyValue over;
}

/// Một cây quá ngưỡng (`units[]` — như `/kho/units` + số ngày quá).
@immutable
class KhoAgedUnit {
  const KhoAgedUnit({
    required this.unit,
    this.overDays = 0,
    this.since,
    this.sinceReturn = false,
  });

  factory KhoAgedUnit.fromJson(Map<String, dynamic> j) => KhoAgedUnit(
    unit: KhoUnit.fromJson(j),
    overDays: j.intOr('over_days'),
    since: j.str('since'),
    sinceReturn: j.flag('since_return'),
  );

  final KhoUnit unit;

  /// Số ngày đã quá ngưỡng của loại.
  final int overDays;

  /// Ngày bắt đầu tính tuổi (nhập, hoặc ngày khách trả khi [sinceReturn]).
  final String? since;
  final bool sinceReturn;
}

/// Một mã hàng mới quá ngưỡng (`items[]`, API #199): tuổi tính từ lần bán
/// gần nhất, chưa bán thì lần nhập gần nhất.
@immutable
class KhoAgedItem {
  const KhoAgedItem({
    required this.id,
    this.code,
    this.name = '',
    this.kindId,
    this.qty = 0,
    this.value,
    this.since,
    this.sinceSale = false,
    this.days = 0,
    this.threshold = 0,
    this.overDays = 0,
  });

  factory KhoAgedItem.fromJson(Map<String, dynamic> j) => KhoAgedItem(
    id: j.strOr('id', ''),
    code: j.str('code'),
    name: j.strOr('name', ''),
    kindId: j.str('kind_id'),
    qty: j.intOr('qty'),
    value: j.dbl('value'),
    since: j.str('since'),
    sinceSale: j.flag('since_sale'),
    days: j.intOr('days'),
    threshold: j.intOr('threshold'),
    overDays: j.intOr('over_days'),
  );

  final String id;
  final String? code;
  final String name;
  final String? kindId;
  final int qty;

  /// Vốn nằm (null khi thiếu `kho.cost`).
  final double? value;
  final String? since;
  final bool sinceSale;
  final int days;
  final int threshold;
  final int overDays;
}

/// `GET /kho/reports/aged`.
@immutable
class KhoAged {
  const KhoAged({
    this.asOf = '',
    this.kinds = const [],
    this.qty = 0,
    this.counts = const [],
    this.over = (qty: 0, value: null),
    this.units = const [],
    this.unitsTotal = 0,
    this.items = const [],
    this.itemsTotal = 0,
    this.avgDays,
  });

  factory KhoAged.fromJson(Map<String, dynamic> j) {
    final t = j.child('totals');
    final items = j.mapList('items').map(KhoAgedItem.fromJson).toList();
    return KhoAged(
      asOf: j.strOr('as_of', ''),
      kinds: j.mapList('kinds').map(KhoAgedKind.fromJson).toList(),
      qty: t.intOr('qty'),
      counts: [
        for (final c in t['counts'] is List ? t['counts'] as List : const [])
          c is num ? c.toInt() : 0,
      ],
      over: _qv(t.child('over')),
      units: j.mapList('units').map(KhoAgedUnit.fromJson).toList(),
      unitsTotal: j.intOr('units_total'),
      items: items,
      itemsTotal: j.intOr('items_total', items.length),
      avgDays: t.dbl('avg_days')?.round(),
    );
  }

  /// Hàng mới quá ngưỡng (theo số chiếc), xếp theo số ngày quá.
  final List<KhoAgedItem> items;
  final int itemsTotal;

  /// Tuổi tồn trung bình (ngày) của mọi hàng đang tồn; null khi kho trống.
  final int? avgDays;

  /// Số theo 5 mốc 0–30 · 31–90 · 91–180 · 181–365 · trên 365 (artifact
  /// kho-aged `stat5`).
  List<int> get buckets => [
    for (var i = 0; i < 5; i++) i < counts.length ? counts[i] : 0,
  ];

  final String asOf;
  final List<KhoAgedKind> kinds;

  /// Tổng cây đang trong kho.
  final int qty;

  /// Tổng theo 5 mốc tuổi.
  final List<int> counts;

  /// Cây quá ngưỡng (theo ngưỡng từng loại) + vốn khi có `kho.cost`.
  final KhoQtyValue over;

  /// Cây quá ngưỡng, xếp theo số ngày quá (server trần 500).
  final List<KhoAgedUnit> units;
  final int unitsTotal;

  /// Bốn đoạn của thanh tuổi tồn trên app: 0–30 · 31–90 · 91–180 · trên 180
  /// (gộp hai mốc cuối — artifact `a-aged`).
  List<int> get bars {
    int at(int i) => i < counts.length ? counts[i] : 0;
    return [at(0), at(1), at(2), at(3) + at(4)];
  }

  int? thresholdOf(String kindId) =>
      kinds.where((k) => k.kindId == kindId).firstOrNull?.threshold;
}

/// Kiểu dòng thẻ kho (`kind`).
enum KhoCardKind {
  inbound,
  outbound,
  revalue,

  /// Phiếu chuyển giữa hai kho khi xem mọi kho: một dòng xám, không đổi tồn.
  transfer;

  static KhoCardKind parse(Object? raw) => switch (raw) {
    'out' || 'transfer_out' => outbound,
    'revalue' => revalue,
    'transfer' => transfer,
    _ => inbound,
  };
}

/// Diễn giải của dòng thẻ kho (`note`): lô, đơn, khách, NCC, lý do.
@immutable
class KhoCardNote {
  const KhoCardNote({
    this.lotId,
    this.lotCode,
    this.orderId,
    this.orderCode,
    this.customerName,
    this.supplierName,
    this.reason,
  });

  factory KhoCardNote.fromJson(Map<String, dynamic> j) => KhoCardNote(
    lotId: j.str('lot_id'),
    lotCode: j.str('lot_code'),
    orderId: j.str('order_id'),
    orderCode: j.str('order_code'),
    customerName: j.str('customer_name'),
    supplierName: j.str('supplier_name'),
    reason: j.str('reason'),
  );

  final String? lotId;
  final String? lotCode;
  final String? orderId;
  final String? orderCode;
  final String? customerName;
  final String? supplierName;
  final String? reason;
}

/// Một dòng thẻ kho (`GET /kho/reports/card` → `rows[]`, cũ → mới).
@immutable
class KhoCardRow {
  const KhoCardRow({
    this.date = '',
    this.docId = '',
    this.docType = '',
    this.docLabel = '',
    this.docCode = '',
    this.kind = KhoCardKind.inbound,
    this.warehouseId,
    this.qtyIn = 0,
    this.qtyOut = 0,
    this.value,
    this.balanceQty = 0,
    this.balanceValue,
    this.reversal = false,
    this.muted = false,
    this.fromWarehouseIds = const [],
    this.toWarehouseIds = const [],
    this.note = const KhoCardNote(),
    this.moved = 0,
  });

  factory KhoCardRow.fromJson(Map<String, dynamic> j) {
    final b = j.child('balance');
    return KhoCardRow(
      date: j.strOr('date', ''),
      docId: j.strOr('doc_id', ''),
      docType: j.strOr('doc_type', ''),
      docLabel: j.strOr('doc_label', j.strOr('doc_type', '')),
      docCode: j.strOr('doc_code', ''),
      kind: KhoCardKind.parse(j['kind']),
      warehouseId: j.str('warehouse_id'),
      qtyIn: j.intOr('qty_in'),
      qtyOut: j.intOr('qty_out'),
      value: j.dbl('value'),
      balanceQty: b.intOr('qty'),
      balanceValue: b.dbl('value'),
      reversal: j.flag('reversal'),
      muted: j.flag('muted'),
      fromWarehouseIds: j.strList('from_warehouse_ids'),
      toWarehouseIds: j.strList('to_warehouse_ids'),
      note: KhoCardNote.fromJson(j.child('note')),
      moved: j.intOr('moved'),
    );
  }

  /// Số cái đã chuyển (dòng chuyển kho xám khi xem mọi kho).
  final int moved;

  final String date;
  final String docId;
  final String docType;
  final String docLabel;
  final String docCode;
  final KhoCardKind kind;
  final String? warehouseId;
  final int qtyIn;
  final int qtyOut;

  /// Giá trị dòng (vào − ra); null khi thiếu `kho.cost`.
  final double? value;

  /// Tồn sau dòng này.
  final int balanceQty;
  final double? balanceValue;
  final bool reversal;
  final bool muted;
  final List<String> fromWarehouseIds;
  final List<String> toWarehouseIds;
  final KhoCardNote note;

  int get delta => qtyIn - qtyOut;
}

/// `GET /kho/reports/card` của một cây (hoặc mã hàng mới).
@immutable
class KhoCard {
  const KhoCard({
    this.rows = const [],
    this.openingQty = 0,
    this.closingQty = 0,
    this.truncated = false,
    this.openingValue,
    this.closingValue,
    this.inQty = 0,
    this.outQty = 0,
    this.subjectLabel = '',
    this.subjectSerial,
    this.from = '',
    this.to = '',
  });

  factory KhoCard.fromJson(Map<String, dynamic> j) {
    final totals = j.child('totals');
    final subject = j.child('subject');
    return KhoCard(
      subjectLabel: subject.strOr('label', ''),
      subjectSerial: subject.str('serial'),
      from: j.strOr('from', ''),
      to: j.strOr('to', ''),
      rows: j.mapList('rows').map(KhoCardRow.fromJson).toList(),
      openingQty: j.child('opening').intOr('qty'),
      closingQty: j.child('closing').intOr('qty'),
      truncated: j.flag('truncated'),
      openingValue: j.child('opening').dbl('value'),
      closingValue: j.child('closing').dbl('value'),
      inQty: totals.child('in').intOr('qty'),
      outQty: totals.child('out').intOr('qty'),
    );
  }

  /// Tên cây / mã của thẻ (`subject.label`, + serial của cây).
  final String subjectLabel;
  final String? subjectSerial;

  /// Kỳ server đã dùng (Y-m-d).
  final String from;
  final String to;

  /// Giá trị đầu / cuối kỳ; null khi thiếu `kho.cost` (KHO-3 thẻ kho mã hàng
  /// mới).
  final double? openingValue;
  final double? closingValue;

  /// Cộng kỳ: số nhập, số xuất (`totals.in.qty`, `totals.out.qty`).
  final int inQty;
  final int outQty;

  /// Cũ → mới (tồn chạy). Màn vẽ mới nhất trước.
  final List<KhoCardRow> rows;
  final int openingQty;
  final int closingQty;
  final bool truncated;
}

/// Đơn đang giữ một cây — cho dòng "Giữ cho DH-…" đầu thẻ kho (giữ hàng
/// không là dòng sổ). Null khi người xem không đọc được đơn.
typedef KhoHoldOrder = ({String id, String code, String? customerName});
