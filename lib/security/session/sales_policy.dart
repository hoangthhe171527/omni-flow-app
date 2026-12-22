import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'session_controller.dart';

/// Một hạng khách của công ty (`customer_tiers[]`, từ cao xuống thấp).
@immutable
class CustomerTierDef {
  const CustomerTierDef(this.code, this.name, this.minAmount);

  final String code;
  final String name;

  /// Doanh số 12 tháng tối thiểu (đồng).
  final int minAmount;

  static CustomerTierDef? _maybe(Object? raw) => switch (raw) {
    {
      'code': final String code,
      'name': final String name,
      'min_amount': final num min,
    } =>
      CustomerTierDef(code, name, min.round()),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is CustomerTierDef &&
      other.code == code &&
      other.name == name &&
      other.minAmount == minAmount;

  @override
  int get hashCode => Object.hash(code, name, minAmount);
}

/// Cài đặt giữ hàng của đơn chưa cọc (`/auth/context` → `data.sales_policy`,
/// hợp đồng `omni-flow-docs/api/da-nganh/08-GOP-Y.md` §1.2). App không có màn
/// Cài đặt bán hàng — chỉ đọc giá trị máy chủ đã giải:
///
/// | Công ty | [unpaidHoldDays] | [unpaidHoldCapped] |
/// |---|---|---|
/// | Chưa đặt (mặc định, API cũ) | 7 | false — điền sẵn, không chặn |
/// | Đặt N ngày | N | true — điền sẵn, chặn quá hôm nay + N |
/// | Không giới hạn | null | false — ẩn "Giữ đến", không gửi hạn |
class SalesPolicy {
  const SalesPolicy({
    this.unpaidHoldDays = defaultHoldDays,
    this.unpaidHoldCapped = false,
    this.customerTiers = const [],
    this.dormantDays = defaultDormantDays,
    this.approvalMode = defaultApprovalMode,
    this.belowFloorAction = defaultViolationAction,
    this.belowCostAction = defaultViolationAction,
    this.minDepositPct = 0,
    this.minDepositVnd = 0,
    this.blockDuplicatePhone = false,
    this.vatRates = defaultVatRates,
    this.defaultVat = defaultVatRate,
    this.defaultMoneyAccountId,
    this.customerOwnershipMode = defaultCustomerOwnershipMode,
    this.warrantyMode = defaultWarrantyMode,
    this.defaultVatMode = defaultVatModeValue,
    this.customerCodeMode = defaultCustomerCodeMode,
  });

  /// `OrderHold::DEFAULT_HOLD_DAYS` của API.
  static const defaultHoldDays = 7;

  /// Mặc định ngưỡng khách ngủ đông (ngày).
  static const defaultDormantDays = 90;

  /// Mặc định chế độ duyệt đơn: `'all'` (mọi đơn) | `'cond'` (khi vi phạm giá).
  static const defaultApprovalMode = 'all';

  /// Mặc định xử lý bán dưới giá sàn / giá vốn: `'approve'` | `'block'`.
  static const defaultViolationAction = 'approve';

  /// Mặc định danh sách thuế suất VAT cho phép (%).
  static const defaultVatRates = [0, 5, 8, 10];

  /// Mặc định thuế suất VAT (%).
  static const defaultVatRate = 8;

  /// Mặc định chế độ quản lý khách hàng: `'assigned'` | `'shared'`.
  static const defaultCustomerOwnershipMode = 'assigned';

  /// Mặc định chế độ bảo hành: `'by_kind'` | `'per_order_line'`.
  static const defaultWarrantyMode = 'by_kind';

  /// Mặc định cách tính VAT trên giỏ tạo đơn: `'none'` | `'rate'` | `'incl'` | `'custom'`.
  static const defaultVatModeValue = 'none';

  /// Mặc định quy ước sinh mã khách hàng: `'auto'` | `'by_type'`.
  static const defaultCustomerCodeMode = 'auto';

  /// Không chặn: lịch chọn tới một năm sau (như trước khi có cài đặt).
  static const _openEndedDays = 365;

  /// Số ngày giữ mặc định; null = Không giới hạn.
  final int? unpaidHoldDays;

  /// Máy chủ chặn `hold_until` sau hôm nay + [unpaidHoldDays].
  final bool unpaidHoldCapped;

  /// Hạng khách từ cao xuống thấp; trống = API cũ.
  final List<CustomerTierDef> customerTiers;

  /// Ngưỡng số ngày không mua để tính là khách ngủ đông (1..3650).
  final int dormantDays;

  /// Chế độ duyệt đơn: `'all'` | `'cond'`.
  final String approvalMode;

  /// Khi bán dưới giá sàn: `'approve'` | `'block'`.
  final String belowFloorAction;

  /// Khi bán dưới giá vốn: `'approve'` | `'block'`.
  final String belowCostAction;

  /// Mức cọc tối thiểu (%) để thoát trạng thái giữ hàng quá hạn chưa cọc.
  final int minDepositPct;

  /// Mức cọc tối thiểu (VND) để thoát trạng thái giữ hàng quá hạn chưa cọc.
  final int minDepositVnd;

  /// Chặn trùng số điện thoại khi tạo/sửa khách hàng.
  final bool blockDuplicatePhone;

  /// Các mức thuế suất VAT (%) được phép chọn.
  final List<int> vatRates;

  /// Mức thuế suất VAT mặc định (%).
  final int defaultVat;

  /// Tài khoản nhận tiền mặc định (`tkDef`), null nếu chưa đặt.
  final String? defaultMoneyAccountId;

  /// Chế độ quản lý khách hàng: `'assigned'` | `'shared'`.
  final String customerOwnershipMode;

  /// Chế độ bảo hành: `'by_kind'` | `'per_order_line'`.
  final String warrantyMode;

  /// Cách tính VAT mặc định trên giỏ tạo đơn: `'none'` | `'rate'` | `'incl'` | `'custom'`.
  final String defaultVatMode;

  /// Quy ước sinh mã khách hàng: `'auto'` | `'by_type'`.
  final String customerCodeMode;

  /// Công ty chọn "Không giới hạn": đơn chưa cọc không cần hạn giữ.
  bool get unlimited => unpaidHoldDays == null;

  bool get blocksBelowFloor => belowFloorAction == 'block';
  bool get blocksBelowCost => belowCostAction == 'block';
  bool get conditionalApproval => approvalMode == 'cond';
  bool get isSharedCustomerPool => customerOwnershipMode == 'shared';
  bool get isPerOrderLineWarranty => warrantyMode == 'per_order_line';
  bool get isCodeByType => customerCodeMode == 'by_type';

  static int _parseInt(Object? raw, int fallback, int min, int max) {
    if (raw is num) {
      final v = raw.toInt();
      if (v >= min && v <= max) return v;
    }
    return fallback;
  }

  static String _parseOneOf(
    Object? raw,
    List<String> allowed,
    String fallback,
  ) => raw is String && allowed.contains(raw) ? raw : fallback;

  static List<int> _parseVatRates(Object? raw) {
    if (raw is! List || raw.isEmpty) return defaultVatRates;
    final out = <int>[];
    for (final item in raw) {
      if (item is num) {
        final v = item.toInt();
        if (v >= 0 && v <= 100 && !out.contains(v)) out.add(v);
      }
    }
    return out.isEmpty ? defaultVatRates : out;
  }

  /// Thiếu khoá / sai dạng (API cũ) → mặc định 7 ngày, không chặn — y như
  /// trước 09/12. Chỉ `unpaid_hold_days: null` CÓ MẶT mới là Không giới hạn.
  factory SalesPolicy.fromJson(Object? raw) {
    if (raw is! Map) {
      return const SalesPolicy();
    }
    final tiers = [
      if (raw['customer_tiers'] case final List<Object?> list)
        for (final t in list) ?CustomerTierDef._maybe(t),
    ];
    final dormantDays = _parseInt(
      raw['dormant_days'],
      defaultDormantDays,
      1,
      3650,
    );
    final approvalMode = _parseOneOf(raw['approval_mode'], const [
      'all',
      'cond',
    ], defaultApprovalMode);
    final belowFloorAction = _parseOneOf(raw['below_floor_action'], const [
      'approve',
      'block',
    ], defaultViolationAction);
    final belowCostAction = _parseOneOf(raw['below_cost_action'], const [
      'approve',
      'block',
    ], defaultViolationAction);
    final minDepositPct = _parseInt(raw['min_deposit_pct'], 0, 0, 100);
    final minDepositVnd = _parseInt(raw['min_deposit_vnd'], 0, 0, 1 << 50);
    final blockDuplicatePhone = raw['block_duplicate_phone'] == true;
    final vatRates = _parseVatRates(raw['vat_rates']);
    final defaultVat = _parseInt(raw['default_vat'], defaultVatRate, 0, 100);
    final defaultMoneyAccountId = switch (raw['default_money_account_id']) {
      final String s when s.trim().isNotEmpty => s.trim(),
      _ => null,
    };
    final customerOwnershipMode = _parseOneOf(
      raw['customer_ownership_mode'],
      const ['assigned', 'shared'],
      defaultCustomerOwnershipMode,
    );
    final warrantyMode = _parseOneOf(raw['warranty_mode'], const [
      'by_kind',
      'per_order_line',
    ], defaultWarrantyMode);
    final defaultVatMode = _parseOneOf(raw['default_vat_mode'], const [
      'none',
      'rate',
      'incl',
      'custom',
    ], defaultVatModeValue);
    final customerCodeMode = _parseOneOf(raw['customer_code_mode'], const [
      'auto',
      'by_type',
    ], defaultCustomerCodeMode);

    final int? unpaidHoldDays;
    final bool unpaidHoldCapped;
    if (!raw.containsKey('unpaid_hold_days')) {
      unpaidHoldDays = defaultHoldDays;
      unpaidHoldCapped = false;
    } else {
      final days = raw['unpaid_hold_days'];
      if (days == null) {
        unpaidHoldDays = null;
        unpaidHoldCapped = false;
      } else if (days is! num || days < 1) {
        unpaidHoldDays = defaultHoldDays;
        unpaidHoldCapped = false;
      } else {
        unpaidHoldDays = days.toInt();
        unpaidHoldCapped = raw['unpaid_hold_capped'] == true;
      }
    }

    return SalesPolicy(
      customerTiers: tiers,
      unpaidHoldDays: unpaidHoldDays,
      unpaidHoldCapped: unpaidHoldCapped,
      dormantDays: dormantDays,
      approvalMode: approvalMode,
      belowFloorAction: belowFloorAction,
      belowCostAction: belowCostAction,
      minDepositPct: minDepositPct,
      minDepositVnd: minDepositVnd,
      blockDuplicatePhone: blockDuplicatePhone,
      vatRates: vatRates,
      defaultVat: defaultVat,
      defaultMoneyAccountId: defaultMoneyAccountId,
      customerOwnershipMode: customerOwnershipMode,
      warrantyMode: warrantyMode,
      defaultVatMode: defaultVatMode,
      customerCodeMode: customerCodeMode,
    );
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// "Giữ đến" điền sẵn: hôm nay + N. Không giới hạn → null.
  DateTime? defaultHoldUntil(DateTime today) {
    final n = unpaidHoldDays;
    if (n == null) return null;
    final t = _day(today);
    return DateTime(t.year, t.month, t.day + n);
  }

  /// Ngày xa nhất lịch "Giữ đến" cho chọn.
  DateTime holdLastDate(DateTime today) {
    final t = _day(today);
    final n = unpaidHoldCapped && unpaidHoldDays != null
        ? unpaidHoldDays!
        : _openEndedDays;
    return DateTime(t.year, t.month, t.day + n);
  }

  /// [wanted] kẹp vào khoảng chọn được (hôm nay … [holdLastDate]).
  DateTime clampHold(DateTime wanted, DateTime today) {
    final first = _day(today);
    final last = holdLastDate(today);
    final w = _day(wanted);
    if (w.isBefore(first)) return first;
    if (w.isAfter(last)) return last;
    return w;
  }

  /// Dòng nhắc dưới nhóm "Giữ và giao" khi máy chủ chặn.
  String? get capHint => unpaidHoldCapped && unpaidHoldDays != null
      ? 'Chưa cọc: giữ tối đa $unpaidHoldDays ngày.'
      : null;

  @override
  bool operator ==(Object other) =>
      other is SalesPolicy &&
      other.unpaidHoldDays == unpaidHoldDays &&
      other.unpaidHoldCapped == unpaidHoldCapped &&
      listEquals(other.customerTiers, customerTiers) &&
      other.dormantDays == dormantDays &&
      other.approvalMode == approvalMode &&
      other.belowFloorAction == belowFloorAction &&
      other.belowCostAction == belowCostAction &&
      other.minDepositPct == minDepositPct &&
      other.minDepositVnd == minDepositVnd &&
      other.blockDuplicatePhone == blockDuplicatePhone &&
      listEquals(other.vatRates, vatRates) &&
      other.defaultVat == defaultVat &&
      other.defaultMoneyAccountId == defaultMoneyAccountId &&
      other.customerOwnershipMode == customerOwnershipMode &&
      other.warrantyMode == warrantyMode &&
      other.defaultVatMode == defaultVatMode &&
      other.customerCodeMode == customerCodeMode;

  @override
  int get hashCode => Object.hash(
    unpaidHoldDays,
    unpaidHoldCapped,
    Object.hashAll(customerTiers),
    dormantDays,
    approvalMode,
    belowFloorAction,
    belowCostAction,
    minDepositPct,
    minDepositVnd,
    blockDuplicatePhone,
    Object.hashAll(vatRates),
    defaultVat,
    defaultMoneyAccountId,
    customerOwnershipMode,
    warrantyMode,
    defaultVatMode,
    customerCodeMode,
  );
}

/// Cài đặt giữ hàng của công ty đang chọn. Dựng lại khi `/auth/context` tải lại.
final salesPolicyProvider = Provider<SalesPolicy>(
  (ref) => ref.watch(sessionProvider.select((s) => s.salesPolicy)),
);
