import 'package:intl/intl.dart';

import '../../../core/utils/formatters.dart';
import 'nk_models.dart';

/// Định dạng của app Nhập khẩu. Ngày API là chuỗi `YYYY-MM-DD` (ngày nghiệp
/// vụ, không múi giờ) nên đổi thẳng, không qua giờ máy.
abstract final class NkFormat {
  static final _number = NumberFormat.decimalPattern('vi_VN');

  static String number(num n) => _number.format(n.round());

  /// Tiền đồng đủ số: `12.500.000đ`.
  static String vnd(num n) => Formatters.money(n);

  /// Tiền yên đủ số: `1.250.000 ¥`.
  static String yen(num n) => '${number(n)} ¥';

  /// Tỉ lệ ₫/¥ hai số lẻ (quyết định #20): `186,00`.
  static String rate(num n) {
    final p = n.toStringAsFixed(2).split('.');
    return '${number(int.parse(p[0]))},${p[1]}';
  }

  static DateTime? parse(String? ymd) => ymd == null
      ? null
      : DateTime.tryParse(ymd.length >= 10 ? ymd.substring(0, 10) : ymd);

  static String ymd(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

  /// `06/12`.
  static String dayMonth(String ymd) {
    final d = parse(ymd);
    return d == null ? ymd : '${_two(d.day)}/${_two(d.month)}';
  }

  /// `06/12/2026`.
  static String date(String ymd) {
    final d = parse(ymd);
    return d == null ? ymd : '${_two(d.day)}/${_two(d.month)}/${d.year}';
  }

  /// [today] lùi [days] ngày, `YYYY-MM-DD`.
  static String daysBefore(String today, int days) {
    final d = parse(today) ?? DateTime.now();
    return ymd(DateTime(d.year, d.month, d.day - days));
  }

  /// Sắp theo ngày dự kiến về; lô chưa có ETA xuống cuối.
  static int byEta(NkLot a, NkLot b) =>
      (a.eta ?? '9999').compareTo(b.eta ?? '9999');

  static String _two(int n) => n.toString().padLeft(2, '0');
}
