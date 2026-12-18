import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';
import 'kho_models.dart';
import 'kho_void.dart';

/// Một cây trên phiếu chuyển kho (`lines[]` của phiếu CK). [fromWarehouseId]
/// vắng khi người xem thiếu `kho.cost` (API bỏ `from` cùng các trường tiền —
/// `KhoPresenter::LINE_MONEY`).
@immutable
class KhoMoveLine {
  const KhoMoveLine({
    this.unitId,
    this.name = '',
    this.serial = '',
    this.fromWarehouseId,
  });

  factory KhoMoveLine.fromJson(Map<String, dynamic> j) => KhoMoveLine(
    unitId: j.str('unit_id'),
    name: j.strOr('name', ''),
    serial: j.strOr('serial', ''),
    fromWarehouseId: j.str('from'),
  );

  final String? unitId;
  final String name;
  final String serial;
  final String? fromWarehouseId;
}

/// Một dòng hàng mới trên phiếu chuyển kho (`qty_lines[]`).
@immutable
class KhoMoveQtyLine {
  const KhoMoveQtyLine({
    this.itemId,
    this.name = '',
    this.qty = 0,
    this.fromWarehouseId,
  });

  factory KhoMoveQtyLine.fromJson(Map<String, dynamic> j) => KhoMoveQtyLine(
    itemId: j.str('item_id'),
    name: j.strOr('name', ''),
    qty: j.intOr('qty'),
    fromWarehouseId: j.str('from'),
  );

  final String? itemId;
  final String name;
  final int qty;
  final String? fromWarehouseId;
}

/// Phiếu chuyển kho `CK` (`GET /kho/docs?type=CK`, web `moves-page.tsx`).
@immutable
class KhoMoveDoc {
  const KhoMoveDoc({
    required this.id,
    this.code = '',
    this.date = '',
    this.status = 'posted',
    this.toWarehouseId,
    this.lines = const [],
    this.qtyLines = const [],
    this.note,
    this.byName,
    this.missing = 0,
    this.voidRequest,
  });

  factory KhoMoveDoc.fromJson(Map<String, dynamic> j) => KhoMoveDoc(
    id: j.strOr('id', ''),
    code: j.strOr('code', ''),
    date: j.strOr('date', ''),
    status: j.strOr('status', 'posted'),
    toWarehouseId: j.str('to_warehouse_id'),
    lines: j.mapList('lines').map(KhoMoveLine.fromJson).toList(),
    qtyLines: j.mapList('qty_lines').map(KhoMoveQtyLine.fromJson).toList(),
    note: j.str('note'),
    byName: j.str('by_name'),
    missing: j.child('meta').child('received').mapList('missing').length,
    voidRequest: khoVoidPending(j),
  );

  final String id;
  final String code;

  /// `YYYY-MM-DD`.
  final String date;
  final String status;
  final String? toWarehouseId;
  final List<KhoMoveLine> lines;
  final List<KhoMoveQtyLine> qtyLines;
  final String? note;

  /// Người chuyển (`by_name` của danh sách chứng từ).
  final String? byName;

  /// Số món kho đến không nhận (`meta.received.missing`, Bản Chính 5B-2).
  final int missing;

  /// Yêu cầu huỷ đang chờ duyệt.
  final KhoVoidRequest? voidRequest;

  bool get cancelled => status == 'cancelled';

  /// Đang chở, chờ kho đến bấm Nhận hàng (cài đặt `transfer_confirm`).
  bool get inTransit => status == 'in_transit';

  int get units => lines.length;

  int get qty => qtyLines.fold(0, (a, l) => a + l.qty);

  /// Kho nguồn (không trùng, theo thứ tự dòng) — web cột "Từ kho".
  List<String> get fromWarehouseIds => [
    ...{
      for (final l in lines) ?l.fromWarehouseId,
      for (final l in qtyLines) ?l.fromWarehouseId,
    },
  ];

  /// Phiếu có đụng kho [warehouseId] (nguồn hoặc đích) — lọc Kho trên máy.
  bool touches(String warehouseId) =>
      toWarehouseId == warehouseId || fromWarehouseIds.contains(warehouseId);

  /// Tên hàng ("YAMAHA U1H, Ghế piano × 4") — web cột "Hàng".
  String get goods => [
    for (final l in lines)
      if (l.name.isNotEmpty) l.name,
    for (final l in qtyLines)
      if (l.name.isNotEmpty) '${l.name} × ${l.qty}',
  ].join(', ');
}

/// Một dòng hàng mới của phiếu chuyển đang lập: mã, kho nguồn, số lượng.
@immutable
class KhoMoveItemDraft {
  const KhoMoveItemDraft({
    required this.item,
    required this.fromWarehouseId,
    this.qty = 1,
  });

  final KhoItem item;
  final String fromWarehouseId;
  final int qty;

  /// Còn ở kho nguồn (`items[].stock[].qty`).
  int get left => khoItemQtyAt(item, fromWarehouseId);

  KhoMoveItemDraft copyWith({String? fromWarehouseId, int? qty}) =>
      KhoMoveItemDraft(
        item: item,
        fromWarehouseId: fromWarehouseId ?? this.fromWarehouseId,
        qty: qty ?? this.qty,
      );
}

/// Số chiếc của [item] ở kho [warehouseId].
int khoItemQtyAt(KhoItem item, String warehouseId) {
  for (final s in item.stock) {
    if (s.warehouseId == warehouseId) return s.qty;
  }
  return 0;
}

/// Kho nguồn mặc định của một mã: kho đầu tiên còn hàng (web
/// `moves-page.tsx:296-301`), khác kho đích nếu được.
String? khoMoveDefaultSource(KhoItem item, String? to) {
  String? first;
  for (final s in item.stock) {
    if (s.qty <= 0) continue;
    first ??= s.warehouseId;
    if (s.warehouseId != to) return s.warehouseId;
  }
  return first;
}

/// Cây chuyển được sang [to]: còn trong kho (Còn bán / Đã giữ — API
/// `KhoUnits::IN_STOCK`) và chưa ở kho [to] (API bỏ qua cây đã ở kho đích).
bool khoMovable(KhoUnit u, String? to) =>
    u.inStock && u.transitDocId == null && (to == null || u.warehouseId != to);

/// Số "món" của nút "Chuyển N món": cây sẽ chuyển + SỐ DÒNG hàng mới (web
/// `moves-page.tsx:182`, không cộng số chiếc).
int khoMoveCount(
  List<KhoUnit> units,
  List<KhoMoveItemDraft> items,
  String? to,
) =>
    units.where((u) => khoMovable(u, to)).length +
    items.where((i) => i.qty > 0 && i.fromWarehouseId != to).length;

/// Thân `POST /kho/transfers` (`TransferRequest`): cây chưa ở kho đích,
/// dòng hàng mới khác kho đích và số lượng ≥ 1; ghi chú trống gửi null.
Map<String, Object?> khoTransferBody({
  required String to,
  required List<KhoUnit> units,
  List<KhoMoveItemDraft> items = const [],
  String? note,
}) {
  final n = note?.trim() ?? '';
  return {
    'to_warehouse_id': to,
    'unit_ids': [
      for (final u in units)
        if (khoMovable(u, to)) u.id,
    ],
    'items': [
      for (final i in items)
        if (i.qty > 0 && i.fromWarehouseId != to)
          {
            'item_id': i.item.id,
            'from_warehouse_id': i.fromWarehouseId,
            'qty': i.qty,
          },
    ],
    'note': n.isEmpty ? null : n,
  };
}

/// Kết quả `POST /kho/transfers`: mã phiếu + cây đang giữ cho đơn (vẫn chuyển,
/// `warnings[].code = reserved`).
typedef KhoTransferResult = ({String? code, List<String> reservedUnitIds});

/// Phiếu chia theo tháng (artifact kho-moves: đầu nhóm "Tháng 12"). Giữ thứ
/// tự của [docs] (mới nhất trước); năm khác [today] thì ghi kèm năm.
List<({String label, List<T> docs})> khoMonthGroups<T>(
  List<T> docs,
  String Function(T) dateOf,
  String today,
) {
  final out = <({String label, List<T> docs})>[];
  for (final d in docs) {
    final date = dateOf(d);
    if (date.length < 7) continue;
    final y = date.substring(0, 4);
    final m = int.parse(date.substring(5, 7));
    final label = y == today.substring(0, 4) ? 'Tháng $m' : 'Tháng $m/$y';
    if (out.isNotEmpty && out.last.label == label) {
      out.last.docs.add(d);
    } else {
      out.add((label: label, docs: [d]));
    }
  }
  return out;
}
