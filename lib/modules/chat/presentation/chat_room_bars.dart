part of 'chat_room_page.dart';

/// Thanh báo thay ô soạn khi đã rời / bị bớt khỏi nhóm (`.cn-nosend`): khối
/// bo 32 nền xám (khác nền hội thoại cả Sáng lẫn Tối).
class _LeftBar extends StatelessWidget {
  const _LeftBar({this.removed = false});

  /// Bị người khác bớt (khác tự rời).
  final bool removed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Container(
          key: const Key('chat-left-bar'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(32),
          ),
          child: Semantics(
            liveRegion: true,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  LucideIcons.logOut,
                  size: OmniIconSize.sm,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    removed
                        ? 'Bạn đã được mời ra khỏi nhóm'
                        : 'Bạn đã rời nhóm, không gửi tin được nữa',
                    textAlign: TextAlign.center,
                    style: OmniType.caption.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Đầu màn hội thoại (`.th-head`): ‹ · avatar 36 + tên + dòng phụ · ⓘ.
class _RoomHeader extends StatelessWidget implements PreferredSizeWidget {
  const _RoomHeader({
    required this.room,
    required this.subtitle,
    this.onInfo,
    this.myId,
    this.onPullDown,
    this.onCall,
    this.inCall = false,
  });

  final String? myId;

  /// Gọi thoại (chỉ phòng 1-1, cờ `chat_call` bật). Null = không có nút.
  final VoidCallback? onCall;

  /// Đang trong một cuộc gọi: nút gọi mờ, chạm = về màn gọi.
  final bool inCall;

  /// Kéo nhẹ đầu màn xuống → mở ô tìm trong hội thoại.
  final VoidCallback? onPullDown;

  final ChatRoom? room;
  final String subtitle;
  final VoidCallback? onInfo;

  static const _height = 92.0;

  @override
  Size get preferredSize => const Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = room;
    var pulled = 0.0;
    // Có nút gọi: hai ô bên rộng bằng nhau (96) để tên vẫn ở giữa.
    final side = onCall != null && onInfo != null ? 96.0 : 52.0;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: onPullDown == null ? null : (_) => pulled = 0,
      onVerticalDragUpdate: onPullDown == null
          ? null
          : (d) {
              pulled += d.delta.dy;
              if (pulled > 24) {
                pulled = -1e9; // một lần mỗi cú kéo
                onPullDown!();
              }
            },
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: Material(
          color: scheme.surface,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: scheme.outlineVariant, width: .5),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: _height - 8,
                child: Row(
                  children: [
                    SizedBox(
                      width: side,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: 52,
                          child: OmniTopBarAction(
                            icon: isApple(context)
                                ? LucideIcons.chevronLeft
                                : LucideIcons.arrowLeft,
                            tooltip: 'Quay lại',
                            color: scheme.primary,
                            onPressed: () {
                              final nav = Navigator.of(context);
                              if (nav.canPop()) {
                                nav.maybePop();
                              } else {
                                context.goNamed(ChatRoutes.list);
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: r == null
                          ? const SizedBox.shrink()
                          : Semantics(
                              button: onInfo != null,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: onInfo,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    ChatRoomAvatar(
                                      room: r,
                                      size: 36,
                                      myId: myId,
                                      presence: true,
                                      awayPill: false,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      r.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: OmniType.bodySm.copyWith(
                                        fontWeight: FontWeight.w600,
                                        height: 1.2,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                    if (subtitle.isNotEmpty)
                                      Text(
                                        subtitle,
                                        key: const Key('chat-room-subtitle'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: OmniChatType.meta.copyWith(
                                          height: 1.2,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                    SizedBox(
                      width: side,
                      child: onInfo == null
                          ? null
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (onCall != null)
                                  SizedBox(
                                    width: 44,
                                    child: OmniTopBarAction(
                                      key: const Key('chat-room-call'),
                                      icon: LucideIcons.phone,
                                      tooltip: inCall
                                          ? 'Đang trong cuộc gọi'
                                          : 'Gọi thoại',
                                      color: inCall
                                          ? scheme.onSurfaceVariant
                                          : scheme.primary,
                                      onPressed: onCall!,
                                    ),
                                  ),
                                SizedBox(
                                  width: 52,
                                  child: OmniTopBarAction(
                                    icon: LucideIcons.info,
                                    tooltip: r?.isGroup ?? false
                                        ? 'Thông tin nhóm'
                                        : 'Thông tin',
                                    color: scheme.primary,
                                    onPressed: onInfo!,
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
        ),
      ),
    );
  }
}
