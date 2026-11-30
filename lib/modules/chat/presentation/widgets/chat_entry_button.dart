import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../application/chat_providers.dart';
import '../../routes.dart';

/// Biểu tượng Nhắn tin trên đầu màn Ứng dụng, đứng trước chuông (CN-0): chấm
/// đỏ khi có tin chưa đọc (không số). Không dùng được Nhắn tin (cờ tắt, thiếu
/// quyền) thì không vẽ gì.
class ChatEntryButton extends ConsumerWidget {
  const ChatEntryButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(chatPermsProvider).canUse) return const SizedBox.shrink();
    final unread = ref.watch(unreadChatProvider) > 0;
    return Semantics(
      button: true,
      label: unread ? 'Nhắn tin, có tin mới' : 'Nhắn tin',
      excludeSemantics: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          OmniTopBarAction(
            key: const Key('chat-entry'),
            icon: LucideIcons.messagesSquare,
            tooltip: 'Nhắn tin',
            onPressed: () => context.goNamed(ChatRoutes.list),
          ),
          if (unread)
            const Positioned(
              top: 9,
              right: 9,
              child: IgnorePointer(
                child: OmniUnreadDot(size: 10, excludeSemantics: true),
              ),
            ),
        ],
      ),
    );
  }
}
