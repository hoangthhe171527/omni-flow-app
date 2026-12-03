import 'package:intl/intl.dart';

/// Logic thuần của Kho (không widget) — cùng quy tắc với web `domain/format.ts`.
abstract final class InventoryFormat {
  static final _group = NumberFormat('#,##0', 'vi_VN');
  static final _nonDigit = RegExp(r'[^\d]');

  /// Số đủ chữ số, dấu chấm hàng nghìn (`1.850.000`) — không rút gọn.
  static String number(num? n) {
    if (n == null || !n.isFinite) return '—';
    return _group.format(n.round());
  }

  /// `yyyy-mm-dd…` → `dd/mm/yyyy`.
  static String dmy(String? iso) {
    if (iso == null || iso.length < 10) return '—';
    final p = iso.substring(0, 10).split('-');
    if (p.length != 3) return '—';
    return '${p[2]}/${p[1]}/${p[0]}';
  }

  /// Ngày hôm nay dạng `yyyy-mm-dd` (giờ máy).
  static String isoDay(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String digits(String raw) => raw.replaceAll(_nonDigit, '');

  /// Chuỗi gõ vào ô tìm khách trông như số điện thoại.
  static bool looksLikePhone(String raw) =>
      RegExp(r'^[\d\s.+]+$').hasMatch(raw.trim()) && digits(raw).length >= 3;
}
