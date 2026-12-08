import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/utils/thousands_input_formatter.dart';
import 'package:omni_app/modules/hr/domain/hr_format.dart';
import 'package:omni_app/modules/inventory/domain/kho_stock_import_view.dart';

/// Ba lỗi biên (dọn cuối Gói ngành): dán số quá dài làm ô tiền ném lỗi,
/// "−0 đ" ở Nhân sự, tên tệp nhập Excel bị cắt đôi emoji.
void main() {
  group('ThousandsInputFormatter', () {
    const f = ThousandsInputFormatter();
    TextEditingValue edit(String old, String next) => f.formatEditUpdate(
      TextEditingValue(text: old),
      TextEditingValue(text: next),
    );

    test('gõ bình thường', () {
      expect(edit('', '38500000').text, '38.500.000');
      expect(edit('1', '').text, '');
    });

    test('số lớn nhất của int vẫn định dạng', () {
      expect(edit('', '9223372036854775807').text, '9.223.372.036.854.775.807');
    });

    test('dán > 19 chữ số: giữ giá trị trước, không ném lỗi', () {
      const old = TextEditingValue(
        text: '1.000',
        selection: TextSelection.collapsed(offset: 5),
      );
      final next = TextEditingValue(text: '1.000${'9' * 25}');
      expect(f.formatEditUpdate(old, next), old);
      expect(edit('12', '99999999999999999999').text, '12');
    });
  });

  group('HrFormat.money', () {
    test('âm làm tròn về 0 không còn dấu trừ', () {
      expect(HrFormat.money(-0.4), '0 đ');
      expect(HrFormat.money(0), '0 đ');
    });

    test('âm thật giữ dấu trừ (−)', () {
      expect(HrFormat.money(-0.6), '−1 đ');
      expect(HrFormat.money(-1500), '−1.500 đ');
      expect(HrFormat.money(19566000), '19.566.000 đ');
    });
  });

  group('khoImportFileName', () {
    test('mặc định và tên ngắn giữ nguyên', () {
      expect(khoImportFileName(null), 'Dán từ Excel');
      expect(khoImportFileName('ton-kho.xlsx'), 'ton-kho.xlsx');
    });

    test('tên dài cắt đúng 255', () {
      expect(khoImportFileName('a' * 300), 'a' * 255);
    });

    test('không chẻ đôi emoji ở mép 255', () {
      final cut = khoImportFileName('${'a' * 254}😀.xlsx');
      expect(cut, 'a' * 254);
      expect(cut.codeUnits.last, 'a'.codeUnitAt(0));
    });

    test('không tách dấu tổ hợp khỏi chữ', () {
      final cut = khoImportFileName('${'a' * 254}é.xlsx');
      expect(cut, 'a' * 254);
    });

    test('emoji vừa đủ chỗ thì giữ', () {
      final cut = khoImportFileName('${'a' * 253}😀${'b' * 10}');
      expect(cut, '${'a' * 253}😀');
      expect(cut.length, 255);
    });
  });
}
