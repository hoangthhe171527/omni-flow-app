import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../application/mcp_providers.dart';
import '../routes.dart';

/// Dòng "Kết nối Claude" ở Tài khoản (artifact § 7 › "App · Tài khoản"):
/// một nhóm một dòng, phụ đề "Đang bật · 2 khoá · 3 chờ duyệt". Chạm mở màn
/// trạng thái. API cũ (chưa có `/mcp/ket-noi`) → không vẽ gì.
class ClaudeAccountRow extends ConsumerWidget {
  const ClaudeAccountRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mcpStatusProvider);
    if (async.hasValue && async.value == null) return const SizedBox.shrink();
    final subtitle =
        async.valueOrNull?.summary ??
        (async.hasError ? 'Chưa tải được trạng thái' : 'Đang tải…');
    return OmniGroupSection(
      key: const ValueKey('account-claude'),
      children: [
        OmniGroupRow(
          key: const ValueKey('account-claude-row'),
          icon: LucideIcons.sparkles,
          title: 'Kết nối Claude',
          subtitle: subtitle,
          onTap: () => context.pushNamed(ClaudeRoutes.connection),
        ),
      ],
    );
  }
}
