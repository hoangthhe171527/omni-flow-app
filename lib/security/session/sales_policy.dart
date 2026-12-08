import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'session_controller.dart';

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
  });

  /// `OrderHold::DEFAULT_HOLD_DAYS` của API.
  static const defaultHoldDays = 7;

  /// Không chặn: lịch chọn tới một năm sau (như trước khi có cài đặt).
  static const _openEndedDays = 365;

  /// Số ngày giữ mặc định; null = Không giới hạn.
  final int? unpaidHoldDays;

  /// Máy chủ chặn `hold_until` sau hôm nay + [unpaidHoldDays].
  final bool unpaidHoldCapped;

  /// Công ty chọn "Không giới hạn": đơn chưa cọc không cần hạn giữ.
  bool get unlimited => unpaidHoldDays == null;

  /// Thiếu khoá / sai dạng (API cũ) → mặc định 7 ngày, không chặn — y như
  /// trước 09/12. Chỉ `unpaid_hold_days: null` CÓ MẶT mới là Không giới hạn.
  factory SalesPolicy.fromJson(Object? raw) {
    if (raw is! Map || !raw.containsKey('unpaid_hold_days')) {
      return const SalesPolicy();
    }
    final days = raw['unpaid_hold_days'];
    if (days == null) return const SalesPolicy(unpaidHoldDays: null);
    if (days is! num || days < 1) return const SalesPolicy();
    return SalesPolicy(
      unpaidHoldDays: days.toInt(),
      unpaidHoldCapped: raw['unpaid_hold_capped'] == true,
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
      other.unpaidHoldCapped == unpaidHoldCapped;

  @override
  int get hashCode => Object.hash(unpaidHoldDays, unpaidHoldCapped);
}

/// Cài đặt giữ hàng của công ty đang chọn. Dựng lại khi `/auth/context` tải lại.
final salesPolicyProvider = Provider<SalesPolicy>(
  (ref) => ref.watch(sessionProvider.select((s) => s.salesPolicy)),
);
