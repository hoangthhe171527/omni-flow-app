import 'package:flutter/material.dart';

import '../../../../design/components/components.dart';

/// Bàn phím số cho một khoản tiền — nay ở thư viện
/// (`design/components/omni_money_keypad.dart`, dùng chung Kho, Nhập khẩu,
/// Công việc). Giữ tên cũ cho các màn Kho / Nhập khẩu.
Future<int?> showMoneyKeypad({
  required BuildContext context,
  required String title,
  String? subtitle,
  num? initial,
  String unit = 'đ',
  int decimals = 0,
}) => showOmniMoneyKeypad(
  context: context,
  title: title,
  subtitle: subtitle,
  initial: initial,
  unit: unit,
  decimals: decimals,
);
