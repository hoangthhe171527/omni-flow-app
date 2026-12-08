import 'decimal_input.dart';
import 'formatters.dart';

/// Ngoại tệ chung của lô nhập khẩu / nhà cung cấp (đa ngành Đợt 4 —
/// `omni-flow-docs/api/da-nganh/06-NGOAI-TE.md`), thay cho ¥ cứng.
///
/// - Số tiền ngoại tệ là SỐ NGUYÊN theo đơn vị nhỏ ISO 4217: JPY, KRW có 0 chữ
///   số lẻ (1500 = ¥1.500), mã khác 2 (1234 = 12,34 USD). Không bao giờ float.
/// - Tỉ lệ / tỉ giá (`rate`, `applied_rate`, `closed_rate`) = ₫ cho 1 đơn vị
///   LỚN (1 ¥, 1 USD).
/// - ₫ = round(fx × rate ÷ 10^exponent). Exponent 0 dùng đúng biểu thức cũ
///   (`fx × rate`) nên lô ¥ ra từng đồng như trước.
/// - Thiếu `fx_currency` (API cũ, dữ liệu trước Đợt 4) = JPY: mọi chữ ¥ giữ
///   nguyên từng ký tự.
///
/// Thuần Dart, không import `modules/` (luật lớp `core`).
abstract final class FxMoney {
  /// Ngoại tệ của dữ liệu cũ và của gói `piano`.
  static const legacy = 'JPY';

  /// Nhà cung cấp trong nước mua bằng tiền Việt (không phải ngoại tệ của lô).
  static const vndCode = 'VND';

  /// Mã → exponent, đúng `config/currencies.php` (`fx`) của API, cùng thứ tự.
  /// Thêm mã ở API thì thêm một dòng ở đây.
  static const exponents = <String, int>{
    'JPY': 0,
    'CNY': 2,
    'USD': 2,
    'EUR': 2,
    'KRW': 0,
    'TWD': 2,
    'THB': 2,
    'HKD': 2,
    'SGD': 2,
    'GBP': 2,
    'AUD': 2,
    'CAD': 2,
    'CHF': 2,
  };

  /// Mã ngoại tệ nhận cho lô (thứ tự của API).
  static List<String> get codes => exponents.keys.toList(growable: false);

  /// Mã nhận cho "Tiền mua hàng" của nhà cung cấp: mọi ngoại tệ + `VND`.
  static List<String> get supplierCodes => [...codes, vndCode];

  static final _iso = RegExp(r'^[A-Z]{3}$');

  /// Ngoại tệ của lô / cây đọc từ API: mã ISO viết hoa; thiếu / sai = JPY
  /// (06-NGOAI-TE §3: `fx_currency` thiếu = `JPY`).
  static String code(Object? raw) {
    if (raw is! String) return legacy;
    final c = raw.trim().toUpperCase();
    return _iso.hasMatch(c) ? c : legacy;
  }

  /// Mã ISO 3 chữ đã viết hoa (kể cả `VND`, mã app chưa biết), null khi thiếu
  /// / sai — dùng cho tiền mua hàng của NCC, KHÔNG đoán thành JPY.
  static String? iso(Object? raw) {
    if (raw is! String) return null;
    final c = raw.trim().toUpperCase();
    return _iso.hasMatch(c) ? c : null;
  }

  /// Mã là ngoại tệ của lô (trong [exponents]); `VND` / mã lạ → null.
  static String? lotCode(Object? raw) {
    final c = iso(raw);
    return c != null && exponents.containsKey(c) ? c : null;
  }

  /// Số chữ số lẻ của đơn vị nhỏ. [server] (`totals.fx_exponent`) thắng khi
  /// có; mã app chưa biết lấy 2 (đa số mã ISO 4217); thiếu mã = JPY (0).
  static int exponent(String? code, [int? server]) {
    if (server != null && server >= 0 && server <= 4) return server;
    return exponents[code ?? legacy] ?? 2;
  }

  static bool isLegacy(String? code) => (code ?? legacy) == legacy;

  /// Ký hiệu hiện trên màn: `¥` cho JPY (giữ chữ cũ), mã ISO cho mã khác.
  static String symbol(String? code) => isLegacy(code) ? '¥' : code!;

  static int _pow10(int e) {
    var p = 1;
    for (var i = 0; i < e; i++) {
      p *= 10;
    }
    return p;
  }

  /// Số đơn vị nhỏ → chữ số kiểu Việt, đủ số, không ký hiệu: JPY `1.250.000`,
  /// USD `1.234,56`, `-0,05`. Không qua float ở phần lẻ.
  static String digits(num minor, String? code, {int? exponent}) {
    final e = FxMoney.exponent(code, exponent);
    if (e == 0) return Formatters.number(minor);
    final m = minor.round();
    final p = _pow10(e);
    final abs = m.abs();
    final sign = m < 0 ? '-' : '';
    final frac = (abs % p).toString().padLeft(e, '0');
    return '$sign${Formatters.number(abs ~/ p)},$frac';
  }

  /// Tiền ngoại tệ đủ số: `1.250.000 ¥` (JPY, như bản cũ) · `1.234,56 USD`.
  static String format(num minor, String? code, {int? exponent}) =>
      '${digits(minor, code, exponent: exponent)} ${symbol(code)}';

  /// Hậu tố của ô nhập / bàn phím: ` ¥` (như cũ) · ` USD`.
  static String unit(String? code) => ' ${symbol(code)}';

  /// "₫/¥" · "₫/USD" (đơn vị của tỉ lệ).
  static String rateUnit(String? code) => '₫/${symbol(code)}';

  /// "đ/¥" · "đ/USD" (chữ cũ của Nhập khẩu).
  static String rateUnitD(String? code) => 'đ/${symbol(code)}';

  /// Ký hiệu chung của một nhóm mã (cây / lô đang lọc): mọi mã như nhau →
  /// [symbol] của mã đó (rỗng, thiếu mã → `¥` như cũ); nhiều mã khác nhau →
  /// `null`, bên gọi viết chữ chung.
  static String? commonSymbol(Iterable<String?> codes) {
    final set = {for (final c in codes) code(c)};
    return set.length > 1 ? null : symbol(set.firstOrNull);
  }

  /// ₫ chưa làm tròn của [minor] đơn vị nhỏ ở tỉ giá [rate] ₫ / đơn vị lớn.
  /// Exponent 0 = đúng biểu thức cũ `minor × rate` (API `Fx::vnd`).
  static num vndRaw(num minor, num rate, int exponent) =>
      exponent == 0 ? minor * rate : minor * rate / _pow10(exponent);

  /// ₫ = round(fx × rate ÷ 10^exponent) — làm tròn nửa xa số 0 như PHP
  /// `round()`.
  static int toVnd(num minor, num rate, {String? code, int? exponent}) =>
      vndRaw(minor, rate, FxMoney.exponent(code, exponent)).round();

  /// Tỉ lệ ₫ / đơn vị lớn (chưa làm tròn) khi [vnd] đồng ứng với [minor] đơn
  /// vị nhỏ: ₫ × 10^exponent ÷ fx. [minor] phải khác 0.
  static double perMajor(num vnd, num minor, {String? code, int? exponent}) {
    final e = FxMoney.exponent(code, exponent);
    return e == 0 ? vnd / minor : vnd * _pow10(e) / minor;
  }

  /// Chữ người gõ theo đơn vị LỚN (`12,34`, `1.250.000`) → số nguyên đơn vị
  /// nhỏ; trống / sai / âm → null. Exponent 0 chỉ lấy chữ số (như ô ¥ cũ).
  static int? parse(String raw, String? code, {int? exponent}) {
    final e = FxMoney.exponent(code, exponent);
    if (e == 0) {
      final d = raw.replaceAll(RegExp(r'[^\d]'), '');
      return d.isEmpty ? null : int.tryParse(d);
    }
    final v = parseDecimalInput(raw);
    if (v == null || v < 0 || !v.isFinite) return null;
    return (v * _pow10(e)).round();
  }

  /// Số đơn vị nhỏ → chữ trong ô nhập (đơn vị lớn, không ký hiệu); null → ''.
  static String input(num? minor, String? code, {int? exponent}) =>
      minor == null ? '' : digits(minor, code, exponent: exponent);

  /// Số đơn vị nhỏ → số theo đơn vị LỚN cho ô Excel: exponent 0 → số nguyên
  /// (y như cũ), mã khác → số thập phân (`1234` USD → `12.34`).
  static num cell(num minor, {String? code, int? exponent}) {
    final e = FxMoney.exponent(code, exponent);
    if (e == 0) return minor.round();
    return minor.round() / _pow10(e);
  }

  /// Map mã → số đơn vị nhỏ (`due_fx`, `kpi.fx`…), bỏ mục sai.
  static Map<String, int> map(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if (iso(e.key) case final c?)
          if (e.value is num) c: (e.value as num).round(),
    };
  }
}
