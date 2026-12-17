import 'package:intl/intl.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/utils/fx_money.dart';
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

  /// Tiền ngoại tệ của lô đủ số (đa ngành Đợt 4): JPY y hệt [yen]
  /// (`1.250.000 ¥`), mã khác theo đơn vị nhỏ `1.234,56 USD`. [n] là số đơn
  /// vị nhỏ; thiếu mã = JPY.
  static String fx(num n, String? currency) =>
      FxMoney.isLegacy(currency) ? yen(n) : FxMoney.format(n, currency);

  /// Tổng theo từng ngoại tệ (không cộng lẫn mã — 06-NGOAI-TE §2): JPY trước,
  /// mã khác theo ABC, nối ` · `. Rỗng → `0 ¥` (như bản cũ khi không nợ).
  static String fxTotals(Map<String, num> byCurrency) {
    if (byCurrency.isEmpty) return yen(0);
    final keys = byCurrency.keys.toList()
      ..sort((a, b) {
        if (a == b) return 0;
        if (FxMoney.isLegacy(a)) return -1;
        if (FxMoney.isLegacy(b)) return 1;
        return a.compareTo(b);
      });
    return [for (final k in keys) fx(byCurrency[k]!, k)].join(' · ');
  }

  /// Ký hiệu trong nhãn: `¥` (JPY, như cũ) · `USD`.
  static String fxSymbol(String? currency) => FxMoney.symbol(currency);

  /// Hậu tố bàn phím / ô nhập: ` ¥` · ` USD`.
  static String fxUnit(String? currency) => FxMoney.unit(currency);

  /// Đơn vị tỉ lệ: `đ/¥` · `đ/USD`.
  static String perFx(String? currency) => FxMoney.rateUnitD(currency);

  /// Đơn vị tỉ lệ trong tiêu đề ô: `₫/¥` · `₫/USD`.
  static String rateUnit(String? currency) => FxMoney.rateUnit(currency);

  /// Chữ đọc của đơn vị lớn (trợ năng): `yên` · `USD`.
  /// Số một chữ số thập phân kiểu Việt: 10.5 → "10,5", 4.0 → "4".
  static String number1(num n) {
    final r = (n * 10).round() / 10;
    final s = r == r.roundToDouble()
        ? r.round().toString()
        : r.toStringAsFixed(1).replaceAll('.', ',');
    return s;
  }

  static String fxSpoken(String? currency) =>
      FxMoney.isLegacy(currency) ? 'yên' : currency!;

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
