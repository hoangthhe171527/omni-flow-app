import 'package:flutter/services.dart';

import 'formatters.dart';

/// Ô nhập tiền / số: `38500000` → `38.500.000` khi gõ (chỉ giữ chữ số, con
/// trỏ về cuối; xoá hết → ô trống). Dùng chung cho Kho, Nhân sự… thay các bản
/// chép `_ThousandsFormatter` (refactor 08/12/2026, cùng kết quả).
class ThousandsInputFormatter extends TextInputFormatter {
  const ThousandsInputFormatter();

  static final _nonDigit = RegExp(r'[^0-9]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(_nonDigit, '');
    if (digits.isEmpty) return const TextEditingValue();
    final text = Formatters.number(int.parse(digits));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
