part of 'chat_composer.dart';

/// ☺ / ⌨ cuối ô soạn: mở bảng emoji + nhãn dán, hoặc quay lại bàn phím.
class _PanelToggle extends StatelessWidget {
  const _PanelToggle({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      key: const Key('chat-emoji-toggle'),
      tooltip: open ? 'Bàn phím' : 'Biểu tượng cảm xúc, nhãn dán',
      onPressed: onTap,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 40),
      padding: EdgeInsets.zero,
      icon: Icon(
        open ? LucideIcons.keyboard : LucideIcons.smile,
        size: 22,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.enabled,
    required this.editing,
    required this.onTap,
  });

  final bool enabled;
  final bool editing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = enabled
        ? OmniColors.primaryFillOf(context)
        : scheme.surfaceContainerHighest;
    return Semantics(
      button: true,
      enabled: enabled,
      label: editing ? 'Lưu tin đã sửa' : 'Gửi',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: Material(
            key: const Key('chat-send'),
            color: fill,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: enabled ? onTap : null,
              child: SizedBox.square(
                dimension: 34,
                child: Icon(
                  editing ? LucideIcons.check : LucideIcons.arrowUp,
                  size: 20,
                  color: enabled ? Colors.white : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dải "Trả lời …" / "Sửa tin" trên ô soạn: vạch trái `accent` (không
/// `chatPrimary` — sửa C4 của Hộp thư) + ✕.
class _Strip extends StatelessWidget {
  const _Strip({required this.title, required this.body, this.onClose});

  final String title;
  final String body;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 4, 0),
      child: Row(
        children: [
          Container(width: 3, height: 34, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OmniChatType.meta.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  body,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OmniChatType.meta.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Bỏ',
            onPressed: onClose,
            icon: Icon(LucideIcons.x, size: 18, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Lớp gợi ý @nhắc tên ngay trên ô soạn (`.cn-mention`): dòng 52, avatar 32.
class _MentionList extends StatelessWidget {
  const _MentionList({required this.items, required this.onPick});

  final List<({String id, String name, String hint})> items;
  final ValueChanged<({String id, String name, String hint})> onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Material(
        color: scheme.surface,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant, width: .5),
        ),
        child: Semantics(
          label: 'Gợi ý nhắc tên',
          container: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final s in items)
                InkWell(
                  key: ValueKey('chat-mention-${s.id}'),
                  onTap: () => onPick(s),
                  child: SizedBox(
                    height: 52,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          if (s.id == 'all')
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                LucideIcons.atSign,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                            )
                          else
                            OmniAvatar(
                              name: s.name,
                              size: 32,
                              borderRadius: 999,
                            ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  s.id == 'all' ? '@tất cả' : s.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: OmniType.bodyStrong.copyWith(
                                    color: scheme.onSurface,
                                  ),
                                ),
                                if (s.hint.isNotEmpty)
                                  Text(
                                    s.hint,
                                    style: OmniType.caption.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
