import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/chat_providers.dart';
import '../application/chat_thread_controller.dart';
import '../domain/chat_backgrounds.dart';
import 'widgets/chat_backdrop.dart';
import 'widgets/chat_bubble.dart';

/// Thông tin → "Nền chat": lưới 3 cột, mỗi ô có bong bóng mẫu theo Sáng /
/// Tối; đang chọn = viền mực + ✓. Chạm ô → xem trước toàn màn; "Đặt nền"
/// đóng cả hai màn và trả mã nền đã chọn (Thông tin lưu, báo lỗi nếu có).
///
/// Đợt này chỉ "Chỉ mình tôi" — không "Ảnh của bạn", không "Cả nhóm".
class ChatBackgroundPage extends ConsumerWidget {
  const ChatBackgroundPage({super.key, required this.roomId});

  final String roomId;

  /// Mở màn chọn; trả mã nền khi người dùng bấm "Đặt nền", null khi huỷ.
  static Future<String?> open(BuildContext context, String roomId) =>
      Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => ChatBackgroundPage(roomId: roomId)),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final room = ref.watch(chatThreadProvider(roomId).select((s) => s.room));
    final current = ChatBackgrounds.of(room?.myBackground).code;

    Future<void> pick(ChatBackground bg) async {
      final ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => ChatBackgroundPreview(roomId: roomId, background: bg),
        ),
      );
      if (ok == true && context.mounted) Navigator.of(context).pop(bg.code);
    }

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: const OmniAppBar(title: 'Nền chat', showAccount: false),
      body: Semantics(
        label: 'Nền chat',
        explicitChildNodes: true,
        child: GridView.builder(
          key: const Key('chat-bg-grid'),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 14,
            crossAxisSpacing: 12,
            mainAxisExtent: 132 + 9 + 6 + 20,
          ),
          itemCount: ChatBackgrounds.all.length,
          itemBuilder: (context, i) {
            final bg = ChatBackgrounds.all[i];
            return _Tile(
              background: bg,
              selected: bg.code == current,
              onTap: () => pick(bg),
            );
          },
        ),
      ),
    );
  }
}

/// Một ô nền: bong bóng nhận, gửi, nhận ngắn (+ viên mốc giờ khi hoạ tiết).
class _Tile extends StatelessWidget {
  const _Tile({
    required this.background,
    required this.selected,
    required this.onTap,
  });

  final ChatBackground background;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? OmniColors.darkForeground : OmniColors.ink;
    final canvas = Theme.of(context).scaffoldBackgroundColor;
    final style = ChatBackdropStyle(background: background, dark: dark);
    final incoming = background.isDefault
        ? OmniColors.byBrightness(
            context,
            OmniColors.muted,
            OmniColors.darkMuted,
          )
        : style.incoming;
    final edge = background.isDefault ? null : style.incomingEdge;

    Widget bar(double width, Color color, {Color? border, bool end = false}) =>
        Align(
          alignment: end ? Alignment.centerRight : Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: width,
            child: Container(
              height: 14,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(7),
                border: border == null
                    ? null
                    : Border.all(color: border, width: .5),
              ),
            ),
          ),
        );

    final preview = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 132,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: ChatBackgroundPainter(
                  background,
                  dark: dark,
                  scale: .5,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (background.needsPill) ...[
                    FractionallySizedBox(
                      widthFactor: .34,
                      child: Container(
                        height: 8,
                        decoration: BoxDecoration(
                          color: style.pillColor,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                  ],
                  bar(.64, incoming, border: edge),
                  const SizedBox(height: 5),
                  bar(.52, OmniColors.primaryFillOf(context), end: true),
                  const SizedBox(height: 5),
                  bar(.42, incoming, border: edge),
                ],
              ),
            ),
            if (selected)
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  key: const Key('chat-bg-check'),
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
                  child: Icon(LucideIcons.check, size: 13, color: canvas),
                ),
              ),
          ],
        ),
      ),
    );

    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      label: background.name,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('chat-bg-${background.code}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            // Đang chọn: khe màu nền 2 + viền mực 2,5 (D12) — ô chưa chọn
            // giữ cùng khung để lưới không xô.
            Container(
              padding: const EdgeInsets.all(2),
              foregroundDecoration: selected
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(18.5),
                      border: Border.all(color: ink, width: 2.5),
                    )
                  : null,
              child: selected
                  ? Padding(padding: const EdgeInsets.all(2.5), child: preview)
                  : Padding(
                      padding: const EdgeInsets.all(2.5),
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: dark
                                ? OmniColors.darkBorder
                                : OmniColors.border,
                            width: .5,
                          ),
                        ),
                        child: preview,
                      ),
                    ),
            ),
            const SizedBox(height: 6),
            Text(
              background.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OmniType.caption.copyWith(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Xem trước toàn màn bằng tin thật của phòng: "Huỷ" trái, tên nền giữa,
/// "Đặt nền" ghim đáy trong khay. Trả `true` khi bấm "Đặt nền".
class ChatBackgroundPreview extends ConsumerWidget {
  const ChatBackgroundPreview({
    super.key,
    required this.roomId,
    required this.background,
  });

  final String roomId;
  final ChatBackground background;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(chatThreadProvider(roomId));
    final me = ref.watch(chatMeProvider);
    final scheme = Theme.of(context).colorScheme;
    final group = state.room?.isGroup ?? false;
    final real = state.messages
        .where((m) => !m.isPending && !m.recalled)
        .toList();
    final messages = real.length > 8 ? real.sublist(real.length - 8) : real;

    final items = <Widget>[];
    for (var i = 0; i < messages.length; i++) {
      final m = messages[i];
      if (m.isSystem) {
        items.add(ChatSystemLine(text: m.body));
        continue;
      }
      final prev = i > 0 ? messages[i - 1] : null;
      final next = i + 1 < messages.length ? messages[i + 1] : null;
      final out = m.senderId == me.id;
      final withPrev =
          prev != null && !prev.isSystem && prev.senderId == m.senderId;
      final withNext =
          next != null && !next.isSystem && next.senderId == m.senderId;
      items.add(
        ChatBubble(
          message: m,
          outbound: out,
          myId: me.id,
          gutter: group && !out,
          showSender: group && !out && !withPrev,
          showAvatar: group && !out && !withNext,
          groupedWithPrevious: withPrev,
          lastInGroup: !withNext,
          receipt: out && next == null ? const ChatReceipt('Đã gửi') : null,
        ),
      );
    }

    final title = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          background.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: OmniType.navTitle.copyWith(color: scheme.onSurface),
        ),
        Text(
          'Xem trước',
          style: OmniChatType.meta.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );

    final bottom = OmniDockLayer.listBottom(context);
    return Scaffold(
      backgroundColor: OmniColors.threadOf(context),
      body: Column(
        children: [
          // Thanh trên đặc (như cuộc trò chuyện): nền chỉ ở luồng tin.
          ColoredBox(
            color: scheme.surface,
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: 56,
                child: Row(
                  children: [
                    SizedBox(
                      width: 84,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: const Key('chat-bg-cancel'),
                          onPressed: () => Navigator.of(context).pop(false),
                          child: const Text('Huỷ'),
                        ),
                      ),
                    ),
                    Expanded(child: Semantics(header: true, child: title)),
                    const SizedBox(width: 84),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: OmniDockLayer(
              body: ChatBackdrop(
                code: background.code,
                child: SingleChildScrollView(
                  reverse: true,
                  padding: EdgeInsets.only(top: 12, bottom: bottom),
                  // Xem trước: tin chỉ để nhìn, không chạm.
                  child: IgnorePointer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: items,
                    ),
                  ),
                ),
              ),
              dock: OmniBottomDock(
                action: FilledButton(
                  key: const Key('chat-bg-apply'),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Đặt nền'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dòng "Nền chat" của Thông tin: ô màu + tên nền đang dùng.
class ChatBackgroundValue extends StatelessWidget {
  const ChatBackgroundValue({super.key, required this.code});

  final String? code;

  @override
  Widget build(BuildContext context) {
    final bg = ChatBackgrounds.of(code);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ChatBackgroundSwatch(background: bg),
        const SizedBox(width: 8),
        Text(
          bg.name,
          style: OmniType.body.copyWith(
            fontSize: 14,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
