// Gom định dạng tiền về `Formatters.money` / `ThousandsInputFormatter`
// (refactor 08/12/2026): bảng so đầu ra của bản cũ (chép nguyên văn thân hàm
// trước khi gom) với hàm công khai hiện tại. Không chữ nào được đổi.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:omni_app/core/utils/formatters.dart';
import 'package:omni_app/core/utils/thousands_input_formatter.dart';
import 'package:omni_app/modules/hr/domain/hr_format.dart';
import 'package:omni_app/modules/import/domain/nk_format.dart';
import 'package:omni_app/modules/inventory/domain/kho_adjust_slip.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/inventory_ui.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/kho_moi_ui.dart';
import 'package:omni_app/modules/kpi/domain/kpi_format.dart';
import 'package:omni_app/modules/orders/domain/order_slip.dart';
import 'package:omni_app/modules/orders/presentation/widgets/order_ui.dart';

// ---- Bản cũ, chép nguyên văn ----

final _decimal = NumberFormat.decimalPattern('vi_VN');
final _group = NumberFormat('#,##0', 'vi_VN');

String _invNumber(num? n) {
  if (n == null || !n.isFinite) return '—';
  return _group.format(n.round());
}

/// NkFormat.vnd, KpiFormat.money.
String oldNkVnd(num n) => '${_decimal.format(n.round())}đ';

/// KhoAdjustSlip.vnd, OrderSlip.vnd.
String oldSlipVnd(num n) => '${_invNumber(n.round())} ₫';

/// HrFormat.money.
String oldHrMoney(num amount) {
  final abs = _decimal.format(amount.abs().round());
  return amount < 0 ? '−$abs đ' : '$abs đ';
}

/// InvUi.vnd, KhoUi.vnd (Formatters.vnd không đổi).
String oldInvVnd(num? n) => Formatters.vnd(n?.round());

/// OrderUi.vnd.
String oldOrderUiVnd(num? n) => n == null ? '—' : '${_invNumber(n.round())} ₫';

/// `_ThousandsFormatter` của Nhân sự (HrFormat.number).
TextEditingValue oldHrThousands(TextEditingValue newValue) {
  final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return const TextEditingValue();
  final text = _decimal.format(int.parse(digits).round());
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}

/// `_ThousandsFormatter` của Kho (2 bản) + `KhoThousandsFormatter`.
TextEditingValue oldKhoThousands(TextEditingValue newValue) {
  final digits = newValue.text.replaceAll(RegExp(r'[^\d]'), '');
  if (digits.isEmpty) return const TextEditingValue();
  final text = _invNumber(int.parse(digits));
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}

const _values = <num>[
  0,
  1,
  999,
  1000,
  12500,
  12500000,
  34990000,
  -1,
  -5000,
  -12500000,
  999999999999,
  1234567890123456,
  9007199254740991,
  0.4,
  0.5,
  2.5,
  -0.4,
  -2.5,
  12500000.49,
  12500000.5,
  1e15,
];

void main() {
  test('mẫu số: decimalPattern == #,##0 với số nguyên (vi_VN)', () {
    for (final v in _values) {
      expect(
        _decimal.format(v.round()),
        _group.format(v.round()),
        reason: '$v',
      );
    }
    expect(Formatters.number(12500000), '12.500.000');
    expect(Formatters.number(-5000), '-5.000');
  });

  group('tiền: bản cũ == bản gom', () {
    for (final v in _values) {
      test('$v', () {
        expect(NkFormat.vnd(v), oldNkVnd(v));
        expect(KpiFormat.money(v), oldNkVnd(v));
        expect(KhoAdjustSlip.vnd(v), oldSlipVnd(v));
        expect(OrderSlip.vnd(v), oldSlipVnd(v));
        // Lệch có chủ ý (dọn cuối 08/12): bản cũ in "−0 đ" khi số làm tròn về 0 từ phía âm; nay "0 đ".
        if (v < 0 && v.round() == 0) {
          expect(HrFormat.money(v), '0 đ');
        } else {
          expect(HrFormat.money(v), oldHrMoney(v));
        }
        expect(InvUi.vnd(v), oldInvVnd(v));
        expect(KhoUi.vnd(v), oldInvVnd(v));
        expect(OrderUi.vnd(v), oldOrderUiVnd(v));
      });
    }

    test('null như cũ', () {
      expect(InvUi.vnd(null), oldInvVnd(null));
      expect(KhoUi.vnd(null), oldInvVnd(null));
      expect(OrderUi.vnd(null), oldOrderUiVnd(null));
      expect(Formatters.money(null), '—');
    });

    test('chuỗi mẫu đã duyệt', () {
      expect(NkFormat.vnd(12500000), '12.500.000đ');
      expect(InvUi.vnd(12500000), '12.500.000đ');
      expect(OrderUi.vnd(38500000), '38.500.000 ₫');
      expect(KhoAdjustSlip.vnd(0), '0 ₫');
      expect(HrFormat.money(19566000), '19.566.000 đ');
      expect(HrFormat.money(-5000), '−5.000 đ');
      expect(KpiFormat.money(-5000), '-5.000đ');
      expect(KpiFormat.signedMoney(-300000), '−300.000đ');
    });

    test('Formatters.vnd không đổi: vẫn in phần lẻ, không làm tròn', () {
      expect(Formatters.vnd(1234.5), '${_decimal.format(1234.5)}đ');
      expect(Formatters.vnd(null), '—');
    });
  });

  group('ô nhập nghìn: bản cũ == ThousandsInputFormatter', () {
    const inputs = [
      '',
      'abc',
      '0',
      '1',
      '999',
      '1000',
      '12500000',
      '12.500.000',
      '12.500.0001',
      '-5000',
      '00012',
      '1 250 000đ',
      '9223372036854775807',
    ];
    const f = ThousandsInputFormatter();
    for (final s in inputs) {
      test('"$s"', () {
        final v = TextEditingValue(
          text: s,
          selection: TextSelection.collapsed(offset: s.length),
        );
        final now = f.formatEditUpdate(TextEditingValue.empty, v);
        expect(now, oldHrThousands(v));
        expect(now, oldKhoThousands(v));
      });
    }

    test(
      'quá 19 chữ số: bản cũ ném FormatException (lỗi); bản gom giữ giá trị trước, không ném',
      () {
        const v = TextEditingValue(text: '99999999999999999999');
        expect(() => oldKhoThousands(v), throwsFormatException);
        expect(() => oldHrThousands(v), throwsFormatException);
        const before = TextEditingValue(text: '12.500');
        expect(f.formatEditUpdate(before, v), before);
      },
    );
  });
}
