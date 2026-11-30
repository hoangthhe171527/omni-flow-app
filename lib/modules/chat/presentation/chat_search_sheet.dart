import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/chat_search_controller.dart';
import '../domain/chat_format.dart';
import '../domain/chat_models.dart';

/// Sheet "Tìm tin" trong một phòng: gõ → kết quả mới nhất trước (khớp đầu
/// từ); chạm một tin → đóng sheet, trả tin đó để màn hội thoại cuộn tới.
Future<ChatMessage?> showChatSearchSheet(
  BuildContext context, {
  required String roomId,
}) => showOmniSheet<ChatMessage>(
  context: context,
  expand: true,
  showDragHandle: true,
  builder: (_) => _ChatSearchSheet(roomId: roomId),
);

class _ChatSearchSheet extends ConsumerWidget {
  const _ChatSearchSheet({required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(chatSearchProvider(roomId));
    final search = ref.read(chatSearchProvider(roomId).notifier);
    final scheme = Theme.of(context).colorScheme;

    final Widget results;
    if (state.query.isEmpty) {
      results = const SizedBox.shrink();
    } else if (state.loading) {
      results = const OmniSkeletonBox(height: 180, radius: 16);
    } else if (state.error != null) {
      results = OmniErrorView(
        error: state.error!,
        onRetry: () => search.search(state.query),
      );
    } else if (state.results.isEmpty) {
      results = const OmniEmptyState(
        key: Key('chat-search-empty'),
        compact: true,
        icon: LucideIcons.searchX,
        title: 'Không có tin khớp',
      );
    } else {
      results = OmniGroupSection(
        title: '${state.results.length}${state.hasMore ? '+' : ''} tin',
        dividerIndent: 56,
        children: [
          for (final m in state.results)
            OmniGroupRow(
              key: ValueKey('chat-search-hit-${m.id}'),
              leading: OmniAvatar(
                name: m.senderName,
                imageUrl: m.senderAvatar,
                size: 32,
                borderRadius: 999,
              ),
              title: m.senderName,
              subtitle: m.body.isNotEmpty
                  ? m.body
                  : (m.attachments.isNotEmpty ? m.attachments.first.name : ''),
              trailing: Text(
                ChatFormat.stamp(m.createdAt),
                style: OmniType.micro.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: OmniType.tabular,
                ),
              ),
              chevron: false,
              onTap: () => Navigator.of(context).pop(m),
            ),
          if (state.hasMore)
            OmniGroupRow(
              key: const Key('chat-search-more'),
              title: state.loadingMore ? 'Đang tải…' : 'Xem tin cũ hơn',
              accent: true,
              chevron: false,
              onTap: state.loadingMore ? null : search.loadMore,
            ),
        ],
      );
    }

    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Tìm tin'),
      children: [
        OmniSearchField(
          key: const Key('chat-search-field'),
          hint: 'Tìm trong cuộc trò chuyện',
          flat: true,
          dense: true,
          autofocus: true,
          debounce: const Duration(milliseconds: 300),
          onChanged: search.search,
        ),
        results,
      ],
    );
  }
}
