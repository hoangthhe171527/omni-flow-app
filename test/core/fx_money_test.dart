import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:omni_app/core/utils/fx_money.dart';

/// Đa ngành Đợt 4 — ngoại tệ chung (omni-flow-docs/api/da-nganh/06-NGOAI-TE.md):
/// số ngoại tệ là số nguyên đơn vị nhỏ, tỉ lệ = ₫ / 1 đơn vị lớn,
/// ₫ = round(fx × rate ÷ 10^exponent). JPY ra y hệt bản cũ.
void main() {
  // Thân `NkFormat.yen` trước Đợt 4, chép nguyên văn.
  final decimal = NumberFormat.decimalPattern('vi_VN');
  String oldYen(num n) => '${decimal.format(n.round())} ¥';

  group('định dạng', () {
    test('JPY y hệt chữ cũ (bảng số)', () {
      for (final n in <num>[
        0,
        1,
        999,
        1000,
        126000,
        1250000,
        -50000,
        1.5,
        2.4999,
        999999999999,
      ]) {
        expect(FxMoney.format(n, 'JPY'), oldYen(n), reason: '$n');
        expect(FxMoney.format(n, null), oldYen(n), reason: 'thiếu mã: $n');
      }
    });

    test('mã 2 số lẻ theo đơn vị nhỏ, không qua float', () {
      expect(FxMoney.format(123456, 'USD'), '1.234,56 USD');
      expect(FxMoney.format(5, 'USD'), '0,05 USD');
      expect(FxMoney.format(-5, 'EUR'), '-0,05 EUR');
      expect(FxMoney.format(1099999, 'CNY'), '10.999,99 CNY');
      expect(FxMoney.format(100000, 'EUR'), '1.000,00 EUR');
      expect(FxMoney.format(123456789012, 'USD'), '1.234.567.890,12 USD');
    });

    test('KRW exponent 0: số nguyên kèm mã', () {
      expect(FxMoney.format(1500000, 'KRW'), '1.500.000 KRW');
    });

    test('ký hiệu, hậu tố, đơn vị tỉ lệ', () {
      expect(FxMoney.symbol(null), '¥');
      expect(FxMoney.symbol('JPY'), '¥');
      expect(FxMoney.symbol('USD'), 'USD');
      expect(FxMoney.unit('JPY'), ' ¥');
      expect(FxMoney.unit('CNY'), ' CNY');
      expect(FxMoney.rateUnit(null), '₫/¥');
      expect(FxMoney.rateUnit('USD'), '₫/USD');
      expect(FxMoney.rateUnitD('JPY'), 'đ/¥');
      expect(FxMoney.rateUnitD('EUR'), 'đ/EUR');
    });
  });

  group('quy đổi ₫ = round(fx × rate ÷ 10^exponent)', () {
    test('USD invoice_fx 123456 × 25.400 → đúng 31.357.824 ₫', () {
      expect(FxMoney.toVnd(123456, 25400, code: 'USD'), 31357824);
      expect(FxMoney.toVnd(123456, 25400, exponent: 2), 31357824);
    });

    test('CNY 10.999,99 × 3.520,50 → 38.725.465 ₫', () {
      expect(FxMoney.toVnd(1099999, 3520.5, code: 'CNY'), 38725465);
    });

    test('JPY: đúng biểu thức cũ (¥ × tỉ lệ).round()', () {
      for (final (yen, rate) in const [
        (1500, 186.5),
        (126000, 190.0),
        (123456, 186.5),
        (1, 0.5),
        (333, 206.67),
      ]) {
        expect(
          FxMoney.toVnd(yen, rate, code: 'JPY'),
          (yen * rate).round(),
          reason: '$yen × $rate',
        );
        expect(FxMoney.toVnd(yen, rate), (yen * rate).round());
      }
    });

    test('.5 làm tròn nửa xa số 0 (như PHP round)', () {
      expect(FxMoney.toVnd(1, 50, code: 'USD'), 1); // 0,5 ₫
      expect(FxMoney.toVnd(1, 150, code: 'USD'), 2); // 1,5 ₫
      expect(FxMoney.toVnd(105, 10, code: 'USD'), 11); // 10,5 ₫
      expect(FxMoney.toVnd(1, 0.5, code: 'JPY'), 1);
      expect(FxMoney.toVnd(-1, 50, code: 'USD'), -1);
    });

    test('KRW exponent 0', () {
      expect(FxMoney.toVnd(1000000, 18.5, code: 'KRW'), 18500000);
    });

    test('tỉ lệ từ số tiền: ₫ × 10^e ÷ fx', () {
      expect(FxMoney.perMajor(31357824, 123456, code: 'USD'), 25400);
      expect(FxMoney.perMajor(279750, 1500, code: 'JPY'), 186.5);
      expect(FxMoney.perMajor(279750, 1500), 279750 / 1500);
    });
  });

  group('mã, exponent, dự phòng khi thiếu', () {
    test('thiếu / sai fx_currency = JPY', () {
      expect(FxMoney.code(null), 'JPY');
      expect(FxMoney.code(''), 'JPY');
      expect(FxMoney.code(12), 'JPY');
      expect(FxMoney.code('usd'), 'USD');
      expect(FxMoney.code(' cny '), 'CNY');
    });

    test('exponent: JPY/KRW 0, mã khác 2, mã lạ 2, server thắng', () {
      expect(FxMoney.exponent(null), 0);
      expect(FxMoney.exponent('JPY'), 0);
      expect(FxMoney.exponent('KRW'), 0);
      expect(FxMoney.exponent('USD'), 2);
      expect(FxMoney.exponent('TWD'), 2);
      expect(FxMoney.exponent('XYZ'), 2);
      expect(FxMoney.exponent('USD', 0), 0);
      expect(FxMoney.exponent('JPY', 2), 2);
    });

    test('danh sách mã = config/currencies.php; NCC thêm VND', () {
      expect(FxMoney.codes, [
        'JPY',
        'CNY',
        'USD',
        'EUR',
        'KRW',
        'TWD',
        'THB',
        'HKD',
        'SGD',
        'GBP',
        'AUD',
        'CAD',
        'CHF',
      ]);
      expect(FxMoney.supplierCodes.last, 'VND');
      expect(FxMoney.lotCode('VND'), isNull);
      expect(FxMoney.lotCode('usd'), 'USD');
      expect(FxMoney.iso('VND'), 'VND');
      expect(FxMoney.iso('INR'), 'INR');
      expect(FxMoney.iso(null), isNull);
    });

    test('map theo mã bỏ mục sai', () {
      expect(FxMoney.map({'JPY': 400000, 'USD': 1234, 'b1': 1, 'EUR': 'x'}), {
        'JPY': 400000,
        'USD': 1234,
      });
      expect(FxMoney.map(null), isEmpty);
      expect(FxMoney.map(const []), isEmpty);
    });
  });

  group('ô nhập', () {
    test('đơn vị lớn → đơn vị nhỏ', () {
      expect(FxMoney.parse('12,34', 'USD'), 1234);
      expect(FxMoney.parse('12.34', 'USD'), 1234);
      expect(FxMoney.parse('1.234,56', 'USD'), 123456);
      expect(FxMoney.parse('1.234', 'USD'), 123400);
      expect(FxMoney.parse('0,1', 'EUR'), 10);
      expect(FxMoney.parse('', 'USD'), isNull);
      expect(FxMoney.parse('abc', 'USD'), isNull);
      expect(FxMoney.parse('-5', 'USD'), isNull);
    });

    test('JPY chỉ lấy chữ số như ô ¥ cũ', () {
      expect(FxMoney.parse('1.250.000', 'JPY'), 1250000);
      expect(FxMoney.parse('1250000', null), 1250000);
      expect(FxMoney.parse('', 'JPY'), isNull);
    });

    test('chữ trong ô, ô Excel', () {
      expect(FxMoney.input(123456, 'USD'), '1.234,56');
      expect(FxMoney.input(1250000, 'JPY'), '1.250.000');
      expect(FxMoney.input(null, 'USD'), '');
      expect(FxMoney.cell(1234, code: 'USD'), 12.34);
      expect(FxMoney.cell(1500, code: 'JPY'), 1500);
      expect(FxMoney.cell(1500.0, code: null), isA<int>());
    });
  });
}
