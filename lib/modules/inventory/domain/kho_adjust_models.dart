import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';
import 'kho_files.dart';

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

/// Lý do điều chỉnh (chữ như web `kho.json` › adjust.reason).
String khoAdjustReasonLabel(String? reason) => switch (reason) {
  'damaged' => 'Hỏng',
  'lost' => 'Mất',
  'liquidated' => 'Thanh lý',
  'internal' => 'Dùng nội bộ',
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
  });

  final String name;
  final String serial;
  final int qty;

  /// Loại hàng của cây (`lines[].kind_id`); hàng mới để trống.
  final String kindId;

  /// Giá vốn dòng (một cây, hoặc đơn giá hàng mới); null = thiếu `kho.cost`.
  final double? cost;
  final String? unitId;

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
  });

  factory KhoAdjustDoc.fromJson(Map<String, dynamic> j) {
    final meta = j.child('meta');
    final requested = meta.child('requested');
    final rejected = meta.child('rejected');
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
          ),
      ],
      amount: meta.dbl('amount') ?? 0,
      note: j.str('note'),
      byId: requested.str('by') ?? j.str('by'),
      rejectReason: rejected.str('reason'),
      cancelAsked: meta['cancel_request'] is Map,
      buyer: meta.str('buyer'),
      accountId: meta.str('account_id'),
      files: khoFilesOf(meta['files']),
      warehouseId: j.str('warehouse_id'),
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

  /// Kho của phiếu (`warehouse_id`); in tên kho khi công ty có nhiều kho.
  final String? warehouseId;

  bool get liquidated => reason == 'liquidated';

  bool get pending => status == KhoAdjustStatus.pending;

  String get reasonLabel => khoAdjustReasonLabel(reason);

  /// Số món: cây + số lượng hàng mới.
  int get pieces => lines.fold(0, (s, l) => s + l.qty);

  /// Tổng giá vốn rời kho; null khi thiếu `kho.cost` (API bỏ `cost`).
  double? get cost {
    if (lines.isEmpty || lines.any((l) => l.cost == null)) return null;
    return lines.fold<double>(0, (s, l) => s + l.total!);
  }
}
