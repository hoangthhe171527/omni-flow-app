import 'package:flutter/foundation.dart';

import '../../../core/utils/formatters.dart' show DateUtilsX;
import '../../../core/utils/json.dart';
import '../../inventory/inventory.dart' show KhoFile, khoFilesOf;

/// Tình trạng bảo hành của một cây đã giao.
enum WarrantyState {
  inTerm('in', 'Còn hạn'),
  soon('soon', 'Gần hết'),
  out('out', 'Hết hạn'),
  none('none', 'Không bảo hành');

  const WarrantyState(this.wire, this.label);

  final String wire;
  final String label;

  /// Sửa có tính tiền khách.
  bool get charged => this == out || this == none;

  static WarrantyState parse(Object? raw) =>
      values.where((s) => s.wire == raw).firstOrNull ?? none;
}

enum ClaimStatus {
  fresh('new', 'Mới'),
  inProgress('in_progress', 'Đang xử lý'),
  done('done', 'Xong'),
  rejected('rejected', 'Từ chối');

  const ClaimStatus(this.wire, this.label);

  final String wire;
  final String label;

  bool get open => this == fresh || this == inProgress;

  static ClaimStatus parse(Object? raw) =>
      values.where((s) => s.wire == raw).firstOrNull ?? fresh;
}

/// Viên lọc của "Đàn đã bán" (`state`).
enum UnitTab {
  all('all', 'Tất cả'),
  inTerm('in', 'Còn hạn'),
  soon('soon', 'Gần hết'),
  out('out', 'Hết hạn');

  const UnitTab(this.wire, this.label);

  final String wire;
  final String label;
}

/// Viên lọc của "Yêu cầu bảo hành" (`status`).
enum ClaimTab {
  all('all', 'Tất cả'),
  fresh('new', 'Mới'),
  inProgress('in_progress', 'Đang xử lý'),
  late('late', 'Quá hẹn'),
  done('done', 'Xong'),
  rejected('rejected', 'Từ chối');

  const ClaimTab(this.wire, this.label);

  final String wire;
  final String label;
}

/// Ba số đầu màn + phí thợ tháng này (null = không được xem phí).
@immutable
class WarrantySummary {
  const WarrantySummary({
    required this.sold,
    required this.covered,
    required this.soon,
    required this.fresh,
    required this.inProgress,
    required this.late,
    this.feeMonth,
  });

  factory WarrantySummary.fromJson(Map<String, dynamic> j) => WarrantySummary(
    sold: j.intOr('sold'),
    covered: j.intOr('covered'),
    soon: j.intOr('soon'),
    fresh: j.intOr('new'),
    inProgress: j.intOr('in_progress'),
    late: j.intOr('late'),
    feeMonth: _intOrNull(j, 'technician_fee_month'),
  );

  final int sold;
  final int covered;
  final int soon;
  final int fresh;
  final int inProgress;
  final int late;
  final int? feeMonth;
}

/// Yêu cầu chưa đóng của một cây.
typedef OpenClaim = ({String id, String code});

/// Một cây đã giao khách, kèm hạn bảo hành.
@immutable
class WarrantyUnit {
  const WarrantyUnit({
    required this.id,
    required this.label,
    required this.state,
    this.serial,
    this.customerId,
    this.customerName,
    this.customerPhone,
    this.orderId,
    this.orderCode,
    this.deliveredOn,
    this.until,
    this.daysLeft,
    this.openClaim,
  });

  factory WarrantyUnit.fromJson(Map<String, dynamic> j) {
    final open = j.child('open_claim');
    return WarrantyUnit(
      id: j.strOr('id', ''),
      label: j.strOr('label', ''),
      state: WarrantyState.parse(j['state']),
      serial: j.str('serial'),
      customerId: j.str('customer_id'),
      customerName: j.str('customer_name'),
      customerPhone: j.str('customer_phone'),
      orderId: j.str('order_id'),
      orderCode: j.str('order_code'),
      deliveredOn: j.day('delivered_on'),
      until: j.day('warranty_until'),
      daysLeft: _intOrNull(j, 'days_left'),
      openClaim: open.str('id') == null
          ? null
          : (id: open.strOr('id', ''), code: open.strOr('code', '')),
    );
  }

  final String id;
  final String label;
  final WarrantyState state;
  final String? serial;
  final String? customerId;
  final String? customerName;
  final String? customerPhone;
  final String? orderId;
  final String? orderCode;
  final DateTime? deliveredOn;
  final DateTime? until;
  final int? daysLeft;
  final OpenClaim? openClaim;

  /// "Còn 12 ngày" / "Hết 3 ngày trước".
  String get leftText => switch (daysLeft) {
    null => WarrantyState.none.label,
    < 0 && final n => 'Hết ${-n} ngày trước',
    final n => 'Còn $n ngày',
  };
}

/// Nút máy chủ cho phép trên một yêu cầu.
@immutable
class ClaimCan {
  const ClaimCan({
    this.assign = false,
    this.complete = false,
    this.reject = false,
    this.reopen = false,
    this.collect = false,
    this.payFee = false,
  });

  factory ClaimCan.fromJson(Map<String, dynamic> j) => ClaimCan(
    assign: j.flag('assign'),
    complete: j.flag('complete'),
    reject: j.flag('reject'),
    reopen: j.flag('reopen'),
    collect: j.flag('collect'),
    payFee: j.flag('pay_fee'),
  );

  final bool assign;
  final bool complete;
  final bool reject;
  final bool reopen;
  final bool collect;
  final bool payFee;
}

/// Một yêu cầu bảo hành (dòng danh sách).
@immutable
class WarrantyClaim {
  WarrantyClaim.fromJson(Map<String, dynamic> j)
    : id = j.strOr('id', ''),
      code = j.strOr('code', ''),
      rev = j.intOr('rev'),
      status = ClaimStatus.parse(j['status']),
      late = j.flag('late'),
      unitId = j.strOr('unit_id', ''),
      unitLabel = j.strOr('unit_label', ''),
      serial = j.str('serial'),
      orderId = j.str('order_id'),
      orderCode = j.str('order_code'),
      customerId = j.str('customer_id'),
      customerName = j.str('customer_name'),
      openedOn = j.day('opened_on'),
      description = j.strOr('description', ''),
      files = khoFilesOf(j['files']),
      inWarranty = j.flag('in_warranty'),
      assigneeId = j.str('assignee_id'),
      assigneeName = j.str('assignee_name'),
      dueOn = j.day('due_on'),
      charge = j.intOr('customer_charge'),
      chargeDue = j.intOr('charge_due'),
      outOfScopeReason = j.str('out_of_scope_reason'),
      result = j.str('result'),
      rejectReason = j.str('reject_reason'),
      closedOn = j.day('closed_on'),
      fee = _intOrNull(j, 'technician_fee'),
      feeDue = j.intOr('fee_due'),
      can = ClaimCan.fromJson(j.child('can'));

  final String id;
  final String code;

  /// Bản đang xem; lệch với máy chủ thì lệnh bị từ chối (409).
  final int rev;
  final ClaimStatus status;

  /// Đang xử lý mà đã qua ngày hẹn.
  final bool late;
  final String unitId;
  final String unitLabel;
  final String? serial;
  final String? orderId;
  final String? orderCode;
  final String? customerId;
  final String? customerName;
  final DateTime? openedOn;
  final String description;
  final List<KhoFile> files;

  /// Còn hạn lúc mở yêu cầu: không thu khách.
  final bool inWarranty;
  final String? assigneeId;
  final String? assigneeName;
  final DateTime? dueOn;
  final int charge;

  /// Số tiền khách còn phải trả; 0 = không còn.
  final int chargeDue;
  final String? outOfScopeReason;
  final String? result;
  final String? rejectReason;
  final DateTime? closedOn;

  /// null = người xem không được xem phí thợ.
  final int? fee;

  /// Phí còn phải trả thợ; 0 = không còn.
  final int feeDue;
  final ClaimCan can;

  String get statusLabel => late ? 'Quá hẹn' : status.label;
}

/// Một lần thu khách / trả thợ đã ghi.
@immutable
class ClaimPaid {
  const ClaimPaid({this.date, this.accountName});

  static ClaimPaid? parse(Map<String, dynamic> j) => j.isEmpty
      ? null
      : ClaimPaid(date: j.day('date'), accountName: j.str('account_name'));

  final DateTime? date;
  final String? accountName;
}

/// Một mốc nhật ký.
@immutable
class ClaimEvent {
  ClaimEvent.fromJson(Map<String, dynamic> j)
    : at = DateUtilsX.parse(j['at']),
      action = j.strOr('action', ''),
      note = j.str('note'),
      byName = j.str('by_name'),
      assigneeName = j.str('assignee_name'),
      dueOn = j.day('due_on'),
      amount = _intOrNull(j, 'amount');

  final DateTime? at;
  final String action;
  final String? note;
  final String? byName;
  final String? assigneeName;
  final DateTime? dueOn;
  final int? amount;

  String get label => switch (action) {
    'opened' => 'Mở yêu cầu',
    'edited' => 'Sửa yêu cầu',
    'assigned' => 'Nhận xử lý',
    'completed' => 'Hoàn tất',
    'rejected' => 'Từ chối',
    'reopened' => 'Mở lại',
    'charge_paid' => 'Thu khách',
    'fee_paid' => 'Trả thợ',
    _ => action,
  };
}

/// Chi tiết yêu cầu.
@immutable
class WarrantyClaimDetail extends WarrantyClaim {
  WarrantyClaimDetail.fromJson(super.j)
    : chargePaid = ClaimPaid.parse(j.child('charge_paid')),
      feePaid = ClaimPaid.parse(j.child('fee_paid')),
      customerPhone = j.str('customer_phone'),
      customerAddress = j.str('customer_address'),
      ownerName = j.str('owner_name'),
      unitUntil = j.day('unit_warranty_until'),
      events = [for (final e in j.mapList('events')) ClaimEvent.fromJson(e)],
      super.fromJson();

  final ClaimPaid? chargePaid;
  final ClaimPaid? feePaid;
  final String? customerPhone;
  final String? customerAddress;
  final String? ownerName;
  final DateTime? unitUntil;

  /// Mới nhất trước.
  final List<ClaimEvent> events;
}

/// Người giao việc được, kèm số yêu cầu đang làm.
@immutable
class Technician {
  const Technician({
    required this.id,
    required this.name,
    required this.openCount,
    this.team,
  });

  factory Technician.fromJson(Map<String, dynamic> j) => Technician(
    id: j.strOr('user_id', ''),
    name: j.strOr('name', ''),
    team: j.str('team'),
    openCount: j.intOr('open'),
  );

  final String id;
  final String name;
  final String? team;
  final int openCount;
}

int? _intOrNull(Map<String, dynamic> j, String key) => j.dbl(key)?.round();
