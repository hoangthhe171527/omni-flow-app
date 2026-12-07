import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import 'change_password_sheet.dart';

/// Quản trị tổng vừa cấp mật khẩu tạm (`/auth/me` → `must_change_password`):
/// router đưa mọi đường về đây tới khi đổi xong. Không ‹ (cửa một chiều);
/// lối thoát duy nhất là Đăng xuất. Đổi xong → đọc lại phiên → cờ tắt → router
/// nhả về chỗ định tới.
class ForcedPasswordPage extends ConsumerStatefulWidget {
  const ForcedPasswordPage({super.key});

  static const path = '/doi-mat-khau';

  @override
  ConsumerState<ForcedPasswordPage> createState() => _ForcedPasswordPageState();
}

class _ForcedPasswordPageState extends ConsumerState<ForcedPasswordPage> {
  bool _busy = false;

  Future<void> _change() async {
    final changed = await showChangePasswordSheet(context);
    if (changed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(sessionControllerProvider.notifier).refreshContext();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(OmniSpacing.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Lời giải thích giữa màn; hai nút ghim đáy (vùng ngón cái).
                    const Spacer(),
                    Icon(
                      LucideIcons.keyRound,
                      size: 40,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: OmniSpacing.lg),
                    Text(
                      'Đặt mật khẩu mới',
                      textAlign: TextAlign.center,
                      style: OmniType.title.copyWith(color: scheme.onSurface),
                    ),
                    const SizedBox(height: OmniSpacing.sm),
                    Text(
                      'Bạn đang dùng mật khẩu tạm do quản trị cấp. Đặt mật '
                      'khẩu mới để tiếp tục.',
                      textAlign: TextAlign.center,
                      style: OmniType.body.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    FilledButton(
                      key: const ValueKey('forced-password-change'),
                      onPressed: _busy ? null : _change,
                      child: const Text('Đặt mật khẩu mới'),
                    ),
                    const SizedBox(height: OmniSpacing.sm),
                    TextButton(
                      key: const ValueKey('forced-password-logout'),
                      onPressed: _busy
                          ? null
                          : () => ref
                                .read(sessionControllerProvider.notifier)
                                .logout(),
                      child: const Text('Đăng xuất'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
