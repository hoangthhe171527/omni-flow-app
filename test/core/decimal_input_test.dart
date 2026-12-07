import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/utils/decimal_input.dart';

void main() {
  group('parseDecimalInput (chốt 07/12/2026: "168.52" là thập phân)', () {
    test('chấm đứng một mình là thập phân', () {
      expect(parseDecimalInput('168.52'), 168.52);
      expect(parseDecimalInput('212.5'), 212.5);
      expect(parseDecimalInput('205'), 205);
    });

    test('phẩy là thập phân, chấm đi kèm phẩy là phân nhóm', () {
      expect(parseDecimalInput('212,50'), 212.5);
      expect(parseDecimalInput('1.212,5'), 1212.5);
    });

    test('dạng phân nhóm nghìn: chấm là phân nhóm', () {
      expect(parseDecimalInput('1.234'), 1234);
      expect(parseDecimalInput('1.234.567'), 1234567);
    });

    test('trống, khoảng trắng, sai', () {
      expect(parseDecimalInput(''), isNull);
      expect(parseDecimalInput('  '), isNull);
      expect(parseDecimalInput(' 168.52 '), 168.52);
      expect(parseDecimalInput('abc'), isNull);
    });
  });
}
