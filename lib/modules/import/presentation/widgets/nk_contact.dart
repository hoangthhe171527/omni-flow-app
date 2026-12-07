import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';

/// Liên hệ một chạm của hồ sơ đại lý (artifact nk-fwd-detail: "Gọi, Zalo,
/// Email một chạm"; nhân sự: gọi / Zalo).

/// Số để quay: bỏ mọi ký tự không phải chữ số, giữ `+` đầu; `00` → `+`.
String nkDialNumber(String raw) {
  final t = raw.trim();
  var d = t.replaceAll(RegExp(r'\D'), '');
  if (!t.startsWith('+')) {
    if (!d.startsWith('00')) return d;
    d = d.substring(2);
  }
  if (d.startsWith('840')) d = '84${d.substring(3)}';
  return '+$d';
}

/// Số cho zalo.me: chữ số kèm mã nước, đầu `0` trong nước → `84`.
String nkZaloNumber(String raw) {
  var d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('00')) {
    d = d.substring(2);
  } else if (d.startsWith('0')) {
    d = '84${d.substring(1)}';
  }
  if (d.startsWith('840')) d = '84${d.substring(3)}';
  return d;
}

Uri nkTelUri(String phone) => Uri(scheme: 'tel', path: nkDialNumber(phone));
Uri nkZaloUri(String phone) =>
    Uri.parse('https://zalo.me/${nkZaloNumber(phone)}');
Uri nkMailUri(String email) => Uri(scheme: 'mailto', path: email.trim());

/// Mở [url] bằng ứng dụng ngoài; không mở được → toast [failure].
Future<void> nkLaunch(
  BuildContext context,
  Uri url,
  String failure, {
  LaunchMode mode = LaunchMode.platformDefault,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  var opened = false;
  try {
    opened = await launchUrl(url, mode: mode);
  } on Object {
    opened = false;
  }
  if (opened || !context.mounted) return;
  showOmniToast(null, failure, messenger: messenger);
}

/// Ba nút Gọi · Zalo · Email dưới đầu hồ sơ; thiếu số / email thì nút mờ.
class NkContactActions extends StatelessWidget {
  const NkContactActions({
    super.key,
    required this.phone,
    required this.zalo,
    required this.email,
  });

  final String phone;
  final String zalo;
  final String email;

  @override
  Widget build(BuildContext context) {
    Widget button(
      String key,
      IconData icon,
      String label,
      VoidCallback? onTap,
    ) => Expanded(
      child: OutlinedButton.icon(
        key: ValueKey(key),
        onPressed: onTap,
        icon: Icon(icon, size: OmniIconSize.sm),
        label: Text(label, maxLines: 1, softWrap: false),
      ),
    );
    return OmniTintedButtons(
      child: Row(
        children: [
          button(
            'nk-fwd-call',
            LucideIcons.phone,
            'Gọi',
            phone.isEmpty
                ? null
                : () => nkLaunch(
                    context,
                    nkTelUri(phone),
                    'Không mở được ứng dụng gọi điện.',
                  ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          button(
            'nk-fwd-zalo',
            LucideIcons.messageCircle,
            'Zalo',
            zalo.isEmpty
                ? null
                : () => nkLaunch(
                    context,
                    nkZaloUri(zalo),
                    'Không mở được Zalo.',
                    mode: LaunchMode.externalApplication,
                  ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          button(
            'nk-fwd-email',
            LucideIcons.mail,
            'Email',
            email.isEmpty
                ? null
                : () => nkLaunch(
                    context,
                    nkMailUri(email),
                    'Không mở được ứng dụng email.',
                  ),
          ),
        ],
      ),
    );
  }
}
