import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';

/// Màn "Nhắn tin chưa bật": liên kết / thông báo cũ mở khi cờ `chat` đã tắt
/// (hoặc thiếu quyền `chat.use`). Không màn trắng; chỉ chỗ quản trị bật; một
/// lối về.
class ChatDisabledView extends StatelessWidget {
  const ChatDisabledView({super.key, this.rootTab = false});

  /// Đang là gốc tab (không có ‹): bỏ nút "Về Bàn làm việc".
  final bool rootTab;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: rootTab
          ? const OmniTopBar(semanticsTitle: 'Nhắn tin')
          : OmniAppBar(
              title: 'Nhắn tin',
              showAccount: false,
              fallbackBack: () => context.go('/'),
            ),
      body: Center(
        child: OmniEmptyState(
          key: const Key('chat-disabled'),
          icon: LucideIcons.messageSquareOff,
          tone: OmniEmptyTone.neutral,
          title: 'Nhắn tin chưa bật',
          message: 'Quản trị bật trong Cài đặt, mục Ứng dụng và tính năng.',
          actionLabel: rootTab ? null : 'Về Bàn làm việc',
          onAction: rootTab ? null : () => context.go('/'),
        ),
      ),
    );
  }
}
