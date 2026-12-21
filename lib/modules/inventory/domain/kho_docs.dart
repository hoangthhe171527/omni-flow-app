import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';
import 'kho_inbound.dart';
import 'kho_void.dart';

/// Trang Phiếu kho chung (Bản Chính 6E, artifact A4 `kho/phieu`, web
/// `/kho/docs`): mọi phiếu trừ kiểm kê — KK có màn riêng. Phiếu giá vốn GV / SV
/// máy chủ tự ẩn với người không có `kho.cost`.
const khoDocListTypes = 'LO,NK,NL,TD,PM,CK,DC,GV,SV,XK,TH,KG,RTV';

/// Lọc trạng thái của thiết kế: một lựa chọn có thể gồm nhiều trạng thái máy
/// chủ (gửi `status` nối dấu phẩy, API #353).
const khoDocStatusFilters = <({String value, String label})>[
  (value: 'in_transit', label: 'Chờ nhận'),
  (value: 'pending,awaiting_price', label: 'Chờ duyệt'),
  (value: 'draft', label: 'Nháp'),
  (value: 'posted', label: 'Đã ghi'),
  (value: 'cancelled,rejected', label: 'Đã huỷ, bị bác'),
];

/// Nhãn trạng thái một phiếu.
String khoDocStatusLabel(String status) => switch (status) {
  'draft' => 'Nháp',
  'posted' => 'Đã ghi',
  'counting' => 'Đang kiểm',
  'cancelled' => 'Đã huỷ',
  'rejected' => 'Bị bác',
  'pending' => 'Chờ duyệt',
  'in_transit' => 'Chờ nhận',
  'awaiting_price' => 'Chờ giá',
  _ => status,
};

/// Tên loại phiếu (như web `kho.json` `doc.*`).
String khoDocTypeLabel(String type) => switch (type) {
  'NK' => 'Nhập hàng mới',
  'NL' => 'Nhập lẻ',
  'PM' => 'Mua trong nước',
  'LO' => 'Nhận lô',
  'CK' => 'Chuyển kho',
  'KK' => 'Kiểm kê',
  'DC' => 'Điều chỉnh',
  'TH' => 'Khách trả',
  'XK' => 'Xuất bán',
  'GV' => 'Chốt giá vốn',
  'SV' => 'Sửa giá vốn',
  'TD' => 'Nhập tồn đầu',
  'KG' => 'Ký gửi',
  'RTV' => 'Trả NCC',
  _ => type,
};

const _inbound = {'LO', 'NK', 'NL', 'TD', 'PM'};

/// Một dòng của trang Phiếu kho (`GET /kho/docs`).
@immutable
class KhoDocRow {
  const KhoDocRow({
    required this.id,
    required this.type,
    this.code = '',
    this.date = '',
    this.status = 'posted',
    this.warehouseId,
    this.toWarehouseId,
    this.fromWarehouseIds = const [],
    this.byName,
    this.party,
    this.note,
    this.lines = const [],
    this.qtyLines = const [],
    this.costDeltas = const [],
    this.voidRequest,
  });

  factory KhoDocRow.fromJson(Map<String, dynamic> j) {
    final meta = j.child('meta');
    final rawLines = j.mapList('lines');
    final rawQty = j.mapList('qty_lines');
    final type = j.strOr('type', '');
    final gv = type == 'GV' || type == 'SV';
    return KhoDocRow(
      id: j.strOr('id', ''),
      type: type,
      code: j.strOr('code', ''),
      date: j.strOr('date', ''),
      status: j.strOr('status', 'posted'),
      warehouseId: j.str('warehouse_id'),
      toWarehouseId: j.str('to_warehouse_id'),
      // Phiếu chuyển ghi kho nguồn trên từng dòng (`from` là chuỗi); phiếu
      // giá vốn dùng `from` / `to` là số tiền.
      fromWarehouseIds: gv
          ? const []
          : {
              for (final l in [...rawLines, ...rawQty])
                if (l['from'] is String) l['from'] as String,
            }.toList(),
      byName: j.str('by_name'),
      party:
          meta.child('seller').str('name') ??
          meta.str('supplier_name') ??
          meta.str('partner_name') ??
          meta.str('customer_name') ??
          j.child('ref').str('lot_code'),
      note: j.str('note'),
      lines: rawLines.map(KhoDocLine.fromJson).toList(),
      qtyLines: rawQty.map(KhoDocQtyLine.fromJson).toList(),
      costDeltas: gv
          ? [
              for (final l in rawLines)
                (l['from'] is num && l['to'] is num)
                    ? ((l['to'] as num) - (l['from'] as num)).round()
                    : null,
            ]
          : const [],
      voidRequest: khoVoidPending(j),
    );
  }

  final String id;
  final String type;
  final String code;

  /// `YYYY-MM-DD`.
  final String date;
  final String status;
  final String? warehouseId;
  final String? toWarehouseId;
  final List<String> fromWarehouseIds;
  final String? byName;

  /// Nhà cung cấp / người bán, hoặc mã lô (phiếu nhận lô, chốt giá vốn).
  final String? party;
  final String? note;
  final List<KhoDocLine> lines;
  final List<KhoDocQtyLine> qtyLines;

  /// Phiếu giá vốn: chênh lệch `to − from` từng cây (cùng thứ tự [lines]).
  final List<int?> costDeltas;
  final KhoVoidRequest? voidRequest;

  bool get awaitingPrice => status == khoAwaitingPrice;
  bool get isTransfer => type == 'CK';

  /// Tên các món: cây rồi hàng theo số lượng.
  List<String> get goodsNames => [
    for (final l in lines)
      if (l.name.isNotEmpty) l.name else if (l.serial.isNotEmpty) l.serial,
    for (final l in qtyLines)
      if (l.name.isNotEmpty) l.name,
  ];

  /// "Tên đầu và N mặt hàng" như thiết kế.
  String get goodsLabel {
    final n = goodsNames;
    if (n.isEmpty) return '—';
    return n.length > 1 ? '${n.first} và ${n.length - 1} mặt hàng' : n.first;
  }

  /// Số chiếc; phiếu từ kiểm kê có số âm (thiếu) lẫn dương (dư).
  int get qty => lines.length + qtyLines.fold(0, (a, l) => a + l.qty.abs());

  /// Giá trị dòng cây thứ [i]: giá vốn; phiếu giá vốn = chênh lệch.
  int? unitValue(int i) =>
      costDeltas.isNotEmpty ? costDeltas[i] : lines[i].cost;

  /// Giá trị một dòng hàng theo số lượng: số lượng × giá vốn (phiếu nhập:
  /// đơn giá nhập `price`; phiếu xuất không lấy giá bán).
  int? qtyValue(KhoDocQtyLine l) {
    final each = l.cost ?? (_inbound.contains(type) ? l.price : null);
    return each == null ? null : each * l.qty.abs();
  }

  /// Giá trị phiếu như sổ Nhập kho; không dòng nào có số → null.
  int? get value {
    final parts = [
      for (var i = 0; i < lines.length; i++) unitValue(i),
      for (final l in qtyLines) qtyValue(l),
    ].whereType<int>();
    return parts.isEmpty ? null : parts.fold<int>(0, (a, n) => a + n);
  }
}

/// Bộ lọc của trang Phiếu kho.
@immutable
class KhoDocsQuery {
  const KhoDocsQuery({this.q = '', this.status, this.warehouseId});

  final String q;

  /// Giá trị của [khoDocStatusFilters] (có thể nhiều trạng thái).
  final String? status;
  final String? warehouseId;

  Map<String, Object?> get params => {
    'type': khoDocListTypes,
    'q': q.trim().isEmpty ? null : q.trim(),
    'status': status,
    'warehouse_id': warehouseId,
  };

  @override
  bool operator ==(Object other) =>
      other is KhoDocsQuery &&
      other.q == q &&
      other.status == status &&
      other.warehouseId == warehouseId;

  @override
  int get hashCode => Object.hash(q, status, warehouseId);
}
