import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';
import 'kho_files.dart';
import 'kho_void.dart';

/// Trạng thái phiếu điều chỉnh (`DC`, Kho Đợt 3a KH-16): Chờ duyệt (người
/// không có quyền duyệt lập, chưa đổi tồn) · Đã ghi · Từ chối · Đã huỷ.
enum KhoAdjustStatus {
  pending('Chờ duyệt'),
  posted('Đã ghi'),
  rejected('Từ chối'),
  cancelled('Đã huỷ');

  const KhoAdjustStatus(this.label);
  final String label;

  static KhoAdjustStatus parse(Object? raw) => switch (raw) {
    'pending' => pending,
    'rejected' => rejected,
    'cancelled' => cancelled,
    _ => posted,
  };
}

/// Bốn lý do điều chỉnh theo thứ tự web (`AdjustRequest` `reason`; nhãn
/// `kho.json` › adjust.reason).
const khoAdjustReasons = <(String, String)>[
  ('damaged', 'Hỏng'),
  ('lost', 'Mất'),
  ('liquidated', 'Thanh lý'),
  ('internal', 'Dùng nội bộ'),
];

/// Lý do điều chỉnh (chữ như web `kho.json` › adjust.reason).
String khoAdjustReasonLabel(String? reason) => switch (reason) {
  'damaged' => 'Hỏng',
  'lost' => 'Mất',
  'liquidated' => 'Thanh lý',
  'internal' => 'Dùng nội bộ',
  // Bản Chính 5B: phiếu sinh khi hoàn tất kiểm kê (không lập tay).
  'count' => 'Chênh lệch kiểm kê',
  _ => 'Điều chỉnh',
};

/// Một dòng hàng của phiếu: cây (`lines[]`) hoặc hàng mới (`qty_lines[]`).
@immutable
class KhoAdjustLine {
  const KhoAdjustLine({
    required this.name,
    this.serial = '',
    this.qty = 1,
    this.cost,
    this.unitId,
    this.kindId = '',
    this.itemId,
    this.warehouseId,
  });

  final String name;
  final String serial;
  final int qty;

  /// Loại hàng của cây (`lines[].kind_id`); hàng mới để trống.
  final String kindId;

  /// Giá vốn dòng (một cây, hoặc đơn giá hàng mới); null = thiếu `kho.cost`.
  final double? cost;
  final String? unitId;

  /// Mã hàng mới (`qty_lines[].item_id`); cây để trống.
  final String? itemId;

  /// Kho của dòng hàng mới (`qty_lines[].warehouse_id`).
  final String? warehouseId;

  double? get total => cost == null ? null : cost! * qty;
}

/// Phiếu điều chỉnh (`GET /kho/docs?type=DC`, `GET /kho/docs/{id}`).
@immutable
class KhoAdjustDoc {
  const KhoAdjustDoc({
    required this.id,
    this.code = '',
    this.status = KhoAdjustStatus.posted,
    this.date = '',
    this.reason,
    this.lines = const [],
    this.amount = 0,
    this.note,
    this.byId,
    this.rejectReason,
    this.cancelAsked = false,
    this.buyer,
    this.accountId,
    this.files = const [],
    this.warehouseId,
    this.byName,
    this.cancelReason,
    this.cancelRejectReason,
    this.cancelRejected = false,
  });

  factory KhoAdjustDoc.fromJson(Map<String, dynamic> j) {
    final meta = j.child('meta');
    final requested = meta.child('requested');
    final rejected = meta.child('rejected');
    final asked = khoVoidPending(j);
    final voidReq = j.child('void_request');
    final voidRejected = voidReq.str('status') == 'rejected';
    // Phiếu bị bác huỷ trước Bản Chính 5B chỉ có `meta.cancel_rejected`.
    final cancelRejected = meta.child('cancel_rejected');
    return KhoAdjustDoc(
      id: j.strOr('id', ''),
      code: j.strOr('code', ''),
      status: KhoAdjustStatus.parse(j['status']),
      date: j.strOr('date', ''),
      reason: j.str('reason'),
      lines: [
        for (final l in j.mapList('lines'))
          KhoAdjustLine(
            name: l.strOr('name', ''),
            serial: l.strOr('serial', ''),
            cost: l.dbl('cost'),
            unitId: l.str('unit_id'),
            kindId: l.strOr('kind_id', ''),
          ),
        for (final l in j.mapList('qty_lines'))
          KhoAdjustLine(
            name: l.strOr('name', ''),
            qty: l.intOr('qty', 1),
            cost: l.dbl('cost'),
            itemId: l.str('item_id'),
            warehouseId: l.str('warehouse_id'),
          ),
      ],
      amount: meta.dbl('amount') ?? 0,
      note: j.str('note'),
      byId: requested.str('by') ?? j.str('by'),
      rejectReason: rejected.str('reason'),
      cancelAsked: asked != null,
      buyer: meta.str('buyer'),
      accountId: meta.str('account_id'),
      files: khoFilesOf(meta['files']),
      warehouseId:
          j.str('warehouse_id') ??
          [
            for (final l in j.mapList('qty_lines')) ?l.str('warehouse_id'),
          ].firstOrNull,
      byName: j.str('by_name'),
      cancelReason: asked?.reason,
      cancelRejected: voidRejected || meta['cancel_rejected'] is Map,
      cancelRejectReason: voidRejected
          ? voidReq.str('decide_note')
          : cancelRejected.child('rejected').str('reason'),
    );
  }

  final String id;
  final String code;
  final KhoAdjustStatus status;

  /// Ngày phiếu `Y-m-d`.
  final String date;
  final String? reason;
  final List<KhoAdjustLine> lines;

  /// Thu về (thanh lý); 0 = không có.
  final double amount;
  final String? note;

  /// Người lập (id): `meta.requested.by` (phiếu đề xuất) hoặc `by`.
  final String? byId;

  /// Lý do từ chối (`meta.rejected.reason`).
  final String? rejectReason;
  final bool cancelAsked;

  /// Người mua (phiếu thanh lý, Đợt 4 KH-33 — `meta.buyer`).
  final String? buyer;

  /// Tài khoản nhận tiền thu về (`meta.account_id`).
  final String? accountId;

  /// Tệp đính kèm (ảnh, biên bản — `meta.files`).
  final List<KhoFile> files;

  /// Kho của phiếu (`warehouse_id`, phiếu DC không có — lấy kho của dòng
  /// hàng mới); in tên kho khi công ty có nhiều kho.
  final String? warehouseId;

  /// Tên người lập (`by_name` của danh sách chứng từ).
  final String? byName;

  /// Lý do của yêu cầu huỷ đang chờ (`void_request.reason`).
  final String? cancelReason;

  /// Yêu cầu huỷ trước đã bị bác (`void_request.status = rejected`, phiếu
  /// trước 5B: `meta.cancel_rejected`).
  final bool cancelRejected;
  final String? cancelRejectReason;

  /// Đang chờ duyệt huỷ: đã ghi + có yêu cầu huỷ (web `adjust-page.tsx:300`;
  /// API không có trạng thái riêng).
  bool get cancelPending => status != KhoAdjustStatus.cancelled && cancelAsked;

  /// Nhãn trạng thái hiện ra: "Chờ duyệt huỷ" đè "Đã ghi".
  String get statusLabel => cancelPending ? 'Chờ duyệt huỷ' : status.label;

  bool get liquidated => reason == 'liquidated';

  bool get pending => status == KhoAdjustStatus.pending;

  String get reasonLabel => khoAdjustReasonLabel(reason);

  /// Số món: cây + số lượng hàng mới.
  /// Số chiếc lệch: phiếu kiểm kê có dòng âm (thiếu) lẫn dương (dư).
  int get pieces => lines.fold(0, (s, l) => s + l.qty.abs());

  /// Tổng giá vốn rời kho; null khi thiếu `kho.cost` (API bỏ `cost`).
  double? get cost {
    if (lines.isEmpty || lines.any((l) => l.cost == null)) return null;
    return lines.fold<double>(0, (s, l) => s + l.total!);
  }
}

/// Tổng phiếu điều chỉnh đã ghi theo lý do (`GET /kho/docs/summary?type=DC
/// &status=posted` → `by_reason`); [cost] vắng khi thiếu `kho.cost`.
typedef KhoAdjustReasonTotal = ({int docs, int pieces, int amount, int? cost});

@immutable
class KhoAdjustSummary {
  const KhoAdjustSummary({this.byReason = const {}});

  factory KhoAdjustSummary.fromJson(Map<String, dynamic> j) {
    final by = j.child('by_reason');
    return KhoAdjustSummary(
      byReason: {
        for (final (key, _) in khoAdjustReasons)
          if (by[key] is Map)
            key: (
              docs: by.child(key).intOr('docs'),
              // Số món = cây + chiếc hàng mới (web `adjust-page.tsx:222`).
              pieces: by.child(key).intOr('units') + by.child(key).intOr('qty'),
              amount: (by.child(key).dbl('amount') ?? 0).round(),
              cost: by.child(key).dbl('cost')?.round(),
            ),
      },
    );
  }

  final Map<String, KhoAdjustReasonTotal> byReason;

  int get pieces => byReason.values.fold(0, (a, r) => a + r.pieces);

  /// Tổng vốn rời kho; null khi thiếu `kho.cost`.
  int? get cost {
    if (byReason.values.any((r) => r.cost == null)) return null;
    return byReason.values.fold<int>(0, (a, r) => a + r.cost!);
  }

  int piecesOf(String reason) => byReason[reason]?.pieces ?? 0;
}

/// Một cây trên phiếu điều chỉnh đang lập (chọn từ Tồn kho, trang cây, hoặc
/// kết quả kiểm kê).
typedef KhoAdjustPickUnit = ({String id, String name, String serial});

/// Một dòng hàng mới trên phiếu đang lập.
typedef KhoAdjustPickItem = ({String id, String name, int qty, int left});

/// Thân `POST /kho/adjustments` (`AdjustmentRequest`, web `AdjustDialog`):
/// tiền + tài khoản chỉ khi thanh lý có thu về; người mua chỉ thanh lý;
/// ngày, người mua, tệp chỉ khi API có `kho.dot4`.
Map<String, Object?> khoAdjustBody({
  required String reason,
  required List<KhoAdjustPickUnit> units,
  List<KhoAdjustPickItem> items = const [],
  String? warehouseId,
  int amount = 0,
  String? accountId,
  String? note,
  bool dot4 = false,
  String? date,
  String? buyer,
  List<KhoFile> files = const [],
}) {
  final liquidated = reason == 'liquidated';
  final n = note?.trim() ?? '';
  final who = buyer?.trim() ?? '';
  return {
    'reason': reason,
    'unit_ids': [for (final u in units) u.id],
    'items': [
      for (final i in items)
        if (i.qty > 0)
          {'item_id': i.id, 'warehouse_id': warehouseId, 'qty': i.qty},
    ],
    if (liquidated) 'amount': amount,
    if (liquidated && amount > 0) 'account_id': ?accountId,
    'note': n.isEmpty ? null : n,
    if (dot4) ...{
      'date': ?date,
      if (liquidated && who.isNotEmpty) 'buyer': who,
      if (files.isNotEmpty) 'files': [for (final f in files) f.toJson()],
    },
  };
}

/// Số món của phiếu đang lập: cây + số chiếc hàng mới (web `AdjustDialog`).
int khoAdjustPieces(
  List<KhoAdjustPickUnit> units,
  List<KhoAdjustPickItem> items,
) => units.length + items.fold(0, (a, i) => a + (i.qty > 0 ? i.qty : 0));
