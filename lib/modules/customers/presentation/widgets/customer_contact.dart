import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../design/components/components.dart';

/// Số để quay: bỏ mọi ký tự không phải chữ số, giữ dấu `+` đứng đầu; tiền tố
/// quốc tế `00` đổi thành `+`, và `+84 0…` (gõ thừa số 0 sau mã nước, như
/// [zaloNumber]) → `+84…`.
String dialNumber(String raw) {
  final trimmed = raw.trim();
  var digits = trimmed.replaceAll(RegExp(r'\D'), '');
  if (!trimmed.startsWith('+')) {
    if (!digits.startsWith('00')) return digits;
    digits = digits.substring(2);
  }
  if (digits.startsWith('840')) digits = '84${digits.substring(3)}';
  return '+$digits';
}

/// Số cho zalo.me: chỉ chữ số kèm mã nước, không `+`. Tiền tố quốc tế `00`
/// bỏ đi, đầu `0` trong nước → `84`, và `84 0…` (gõ thừa số 0 sau mã nước)
/// → `84…`.
String zaloNumber(String raw) {
  var digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.startsWith('00')) {
    digits = digits.substring(2);
  } else if (digits.startsWith('0')) {
    digits = '84${digits.substring(1)}';
  }
  if (digits.startsWith('840')) digits = '84${digits.substring(3)}';
  return digits;
}

/// Gọi [phone] bằng ứng dụng điện thoại; không mở được thì báo.
Future<void> callPhone(BuildContext context, String phone) => launchWithToast(
  context,
  Uri(scheme: 'tel', path: dialNumber(phone)),
  'Không mở được ứng dụng gọi điện.',
);

Future<void> launchWithToast(
  BuildContext context,
  Uri url,
  String failure, {
  LaunchMode mode = LaunchMode.platformDefault,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(url, mode: mode);
  } catch (_) {
    opened = false;
  }
  if (opened || !context.mounted) return;
  showOmniToast(null, failure, messenger: messenger);
}
