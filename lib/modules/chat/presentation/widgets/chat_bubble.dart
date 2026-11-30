import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../design/components/components.dart';
import '../../../../design/platform/omni_motion_scope.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/chat_format.dart';
import '../../domain/chat_models.dart';

/// Bong bóng tin của Nhắn tin — cùng luật với Hộp thư (D1 iMessage, D13 bo
/// 19 / đuôi 5, `OmniChatType`): tin tôi gửi nền `primaryFillOf` chữ trắng
/// (ngoại lệ `chat-out` của màu nhấn), tin nhận nền xám không bóng.
///
/// Cử chỉ luôn có lối một chạm: nhấn giữ hoặc chạm tin → nút ⋯ mở cùng menu;
/// vuốt phải = Trả lời; chạm đúp = 👍 — cả ba có trong menu và
/// `customSemanticsActions`.
class ChatBubble extends StatefulWidget {
  const ChatBubble({
    super.key,
    required this.message,
    required this.outbound,
    required this.myId,
    this.showSender = false,
    this.showAvatar = false,
    this.groupedWithPrevious = false,
    this.lastInGroup = true,
    this.gutter = false,
    this.receipt,
    this.highlight = false,
    this.onMenu,
    this.onReply,
    this.onLike,
    this.onRetry,
    this.onDiscard,
    this.onReactions,
  });

  final ChatMessage message;
  final bool outbound;
  final String? myId;

  /// Tên người gửi trên tin đầu cụm (chỉ nhóm, tin nhận).
  final bool showSender;

  /// Avatar 28 ở tin cuối cụm (chỉ nhóm, tin nhận).
  final bool showAvatar;

  /// Chừa chỗ avatar (nhóm, tin nhận) để bong bóng thẳng hàng.
  final bool gutter;
  final bool groupedWithPrevious;
  final bool lastInGroup;

  /// Dòng dưới tin cuối của tôi: "Đã xem" / "3 người đã xem".
  final String? receipt;

  /// Tin được mở từ chuông "nhắc bạn": viền nhấn một nhịp.
  final bool highlight;
  final VoidCallback? onMenu;
  final VoidCallback? onReply;
  final VoidCallback? onLike;
  final VoidCallback? onRetry;
  final VoidCallback? onDiscard;
  final VoidCallback? onReactions;

  @override
  State<ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<ChatBubble> {
  bool _showMore = false;
  double _dx = 0;
  static const _replyAt = 56.0;

  ChatMessage get m => widget.message;

  bool get _interactive => !m.isPending && !m.recalled && !m.isSystem;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final out = widget.outbound;
    final failed = m.sendState == ChatSendState.failed;

    final bubble = _bubbleBody(context);
    final column = Column(
      crossAxisAlignment: out
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.showSender)
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 2),
            child: Text(
              m.senderName,
              style: OmniChatType.meta.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (out && _showMore && _interactive) _moreButton(context),
            Flexible(child: bubble),
            if (!out && _showMore && _interactive) _moreButton(context),
          ],
        ),
        if (m.reactions.isNotEmpty) _reactions(context),
        if (failed)
          _FailedLine(
            onRetry: widget.onRetry,
            onDiscard: widget.onDiscard,
            error: m.sendError,
          )
        else if (m.sendState == ChatSendState.sending)
          _meta(context, 'Đang gửi', icon: LucideIcons.clock)
        else if (widget.receipt != null || (m.edited && !m.recalled))
          _meta(
            context,
            [
              if (m.edited && !m.recalled) 'Đã sửa',
              ?widget.receipt,
            ].join(' · '),
          ),
      ],
    );

    final maxWidth = MediaQuery.sizeOf(context).width * .76;
    Widget row = Padding(
      padding: EdgeInsets.only(
        top: widget.groupedWithPrevious ? 2 : 8,
        left: 12,
        right: 12,
      ),
      child: Row(
        mainAxisAlignment: out
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!out && widget.gutter) ...[
            if (widget.showAvatar)
              OmniAvatar(
                name: m.senderName,
                imageUrl: m.senderAvatar,
                size: 28,
                borderRadius: 999,
              )
            else
              const SizedBox(width: 28),
            const SizedBox(width: 6),
          ],
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: column,
          ),
        ],
      ),
    );

    if (!_interactive) return row;

    // Vuốt phải = Trả lời (kích khi nhấc tay qua ngưỡng).
    row = GestureDetector(
      onHorizontalDragUpdate: widget.onReply == null
          ? null
          : (d) => setState(
              () => _dx = (_dx + d.primaryDelta!).clamp(0.0, _replyAt + 16),
            ),
      onHorizontalDragEnd: widget.onReply == null
          ? null
          : (_) {
              if (_dx >= _replyAt) {
                HapticFeedback.selectionClick();
                widget.onReply!();
              }
              setState(() => _dx = 0);
            },
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_dx > 8)
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Opacity(
                opacity: (_dx / _replyAt).clamp(0.0, 1.0),
                child: Icon(
                  LucideIcons.reply,
                  size: OmniIconSize.md,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          Transform.translate(offset: Offset(_dx, 0), child: row),
        ],
      ),
    );

    return Semantics(
      customSemanticsActions: {
        if (widget.onReply != null)
          const CustomSemanticsAction(label: 'Trả lời'): widget.onReply!,
        if (widget.onLike != null)
          const CustomSemanticsAction(label: 'Thả 👍'): widget.onLike!,
        if (widget.onMenu != null)
          const CustomSemanticsAction(label: 'Thao tác tin nhắn'):
              widget.onMenu!,
      },
      child: row,
    );
  }

  Widget _moreButton(BuildContext context) => IconButton(
    key: ValueKey('chat-more-${m.key}'),
    tooltip: 'Thao tác tin nhắn',
    onPressed: widget.onMenu,
    icon: Icon(
      LucideIcons.ellipsis,
      size: OmniIconSize.md,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  Widget _bubbleBody(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final out = widget.outbound;
    final onFill = out && !m.recalled;
    final fill = m.recalled
        ? Colors.transparent
        : out
        ? OmniColors.primaryFillOf(context)
        : OmniColors.byBrightness(
            context,
            OmniColors.muted,
            OmniColors.darkMuted,
          );
    final ink = onFill ? Colors.white : scheme.onSurface;
    const round = Radius.circular(19);
    final top = Radius.circular(widget.groupedWithPrevious ? 6 : 19);
    final tail = Radius.circular(widget.lastInGroup ? 5 : 6);
    final radius = out
        ? BorderRadius.only(
            topLeft: round,
            bottomLeft: round,
            topRight: top,
            bottomRight: tail,
          )
        : BorderRadius.only(
            topRight: round,
            bottomRight: round,
            topLeft: top,
            bottomLeft: tail,
          );

    final images = m.attachments.where((a) => a.isImage).toList();
    final files = m.attachments.where((a) => !a.isImage).toList();
    final hasText = m.body.trim().isNotEmpty || m.recalled;

    final content = <Widget>[
      if (m.replyTo != null && !m.recalled)
        _Quote(reply: m.replyTo!, onFill: onFill),
      if (m.recalled)
        Text(
          'Tin nhắn đã được thu hồi',
          style: OmniChatType.message.copyWith(
            fontStyle: FontStyle.italic,
            color: scheme.onSurfaceVariant,
          ),
        )
      else if (hasText)
        _MessageText(text: m.body, color: ink, outbound: out),
    ];

    final textBox = content.isEmpty
        ? null
        : DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: radius,
              border: m.recalled
                  ? Border.all(color: scheme.outlineVariant)
                  : (widget.highlight
                        ? Border.all(color: scheme.primary, width: 2)
                        : null),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: content,
              ),
            ),
          );

    final body = Column(
      crossAxisAlignment: out
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!m.recalled)
          for (final a in images)
            _ImageTile(attachment: a, pending: m.isPending),
        if (!m.recalled)
          for (final f in files) _FileCard(attachment: f),
        ?textBox,
      ],
    );

    final motion = OmniMotion.enabled(context);
    return GestureDetector(
      onTap: _interactive ? () => setState(() => _showMore = !_showMore) : null,
      onLongPress: _interactive && widget.onMenu != null
          ? () {
              HapticFeedback.mediumImpact();
              widget.onMenu!();
            }
          : null,
      onDoubleTap: _interactive ? widget.onLike : null,
      child: AnimatedOpacity(
        opacity: m.sendState == ChatSendState.sending ? .7 : 1,
        duration: motion ? const Duration(milliseconds: 200) : Duration.zero,
        child: body,
      ),
    );
  }

  Widget _reactions(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final myKey = m.myReactionKey(widget.myId);
    return Transform.translate(
      offset: const Offset(0, -4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Semantics(
          button: true,
          label:
              'Cảm xúc: ${m.reactions.map((r) => '${r.emoji} ${r.count}').join(', ')}',
          excludeSemantics: true,
          child: InkWell(
            key: ValueKey('chat-reactions-${m.key}'),
            onTap: widget.onReactions,
            borderRadius: BorderRadius.circular(999),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 32),
              child: Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final r in m.reactions)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: r.key == myKey
                              ? scheme.primary
                              : scheme.outlineVariant,
                        ),
                      ),
                      child: Text(
                        r.count > 1 ? '${r.emoji} ${r.count}' : r.emoji,
                        style: OmniChatType.reactionChip.copyWith(
                          color: scheme.onSurface,
                          fontFeatures: OmniType.tabular,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _meta(BuildContext context, String text, {IconData? icon}) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: OmniIconSize.xs, color: color),
            const SizedBox(width: 3),
          ],
          Text(text, style: OmniChatType.meta.copyWith(color: color)),
        ],
      ),
    );
  }
}

/// Chữ tin: `@Tên` đậm (nhắc người), liên kết bấm được.
class _MessageText extends StatelessWidget {
  const _MessageText({
    required this.text,
    required this.color,
    required this.outbound,
  });

  final String text;
  final Color color;
  final bool outbound;

  static final _token = RegExp(r'(@[^\s@]+)|(https?://\S+)');

  @override
  Widget build(BuildContext context) {
    final base = OmniChatType.message.copyWith(color: color);
    final spans = <InlineSpan>[];
    var at = 0;
    for (final match in _token.allMatches(text)) {
      if (match.start > at) {
        spans.add(TextSpan(text: text.substring(at, match.start)));
      }
      final value = match.group(0)!;
      if (match.group(1) != null) {
        spans.add(
          TextSpan(
            text: value,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              decoration: outbound ? TextDecoration.underline : null,
              decorationColor: color,
            ),
          ),
        );
      } else {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: () {
                final uri = Uri.tryParse(value);
                if (uri != null) {
                  launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              child: Text(
                value,
                style: base.copyWith(
                  decoration: TextDecoration.underline,
                  decorationColor: color,
                ),
              ),
            ),
          ),
        );
      }
      at = match.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(children: spans), style: base);
  }
}

/// Trích tin được trả lời trong bong bóng: vạch trái 3 theo màu chữ bong
/// bóng (không xanh — `.th-q`), bo 10.
class _Quote extends StatelessWidget {
  const _Quote({required this.reply, required this.onFill});

  final ChatReplyRef reply;
  final bool onFill;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = onFill ? Colors.white : scheme.onSurface;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      decoration: BoxDecoration(
        color: onFill
            ? Colors.white.withValues(alpha: .16)
            : scheme.surface.withValues(alpha: .7),
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: ink, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            reply.senderName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: OmniChatType.meta.copyWith(
              color: ink,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            reply.preview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: OmniChatType.meta.copyWith(color: ink),
          ),
        ],
      ),
    );
  }
}

class _ImageTile extends StatelessWidget {
  const _ImageTile({required this.attachment, required this.pending});

  final ChatAttachment attachment;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final box = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 220,
        height: 160,
        child: attachment.url.isEmpty
            ? ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: Icon(LucideIcons.image, color: scheme.onSurfaceVariant),
              )
            : Image.network(
                attachment.url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: scheme.surfaceContainerHighest,
                  child: Icon(
                    LucideIcons.imageOff,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        image: true,
        label: 'Ảnh: ${attachment.name}',
        button: !pending,
        child: GestureDetector(
          onTap: pending || attachment.url.isEmpty
              ? null
              : () => openOmniImageViewer(
                  context,
                  images: [
                    OmniViewerImage(url: attachment.url, name: attachment.name),
                  ],
                ),
          child: box,
        ),
      ),
    );
  }
}

/// Thẻ tệp (`.th-file`): nền `card` đặc, ô icon 40 nền nhấn nhạt, tên ≤ 2
/// dòng, dòng phụ "PDF · 290 KB".
class _FileCard extends StatelessWidget {
  const _FileCard({required this.attachment});

  final ChatAttachment attachment;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final meta = ChatFormat.fileMeta(attachment);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant, width: .5),
        ),
        child: InkWell(
          onTap: attachment.url.isEmpty
              ? null
              : () => launchUrl(
                  Uri.parse(attachment.url),
                  mode: LaunchMode.externalApplication,
                ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: OmniColors.byBrightness(
                      context,
                      OmniColors.accent,
                      OmniColors.darkAccent,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    LucideIcons.fileText,
                    size: 20,
                    color: OmniColors.byBrightness(
                      context,
                      OmniColors.accentForeground,
                      OmniColors.darkAccentForeground,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        attachment.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: OmniType.bodySm.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (meta.isNotEmpty)
                        Text(
                          meta,
                          style: OmniChatType.meta.copyWith(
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
    );
  }
}

/// Tin gửi lỗi: "Chưa gửi được" đỏ + Gửi lại · Bỏ (vùng chạm 44). Không bao
/// giờ tự gửi lại.
class _FailedLine extends StatelessWidget {
  const _FailedLine({this.onRetry, this.onDiscard, this.error});

  final VoidCallback? onRetry;
  final VoidCallback? onDiscard;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final red = OmniColors.dangerTextOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2, right: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.circleAlert, size: OmniIconSize.sm, color: red),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  error == null || error!.isEmpty ? 'Chưa gửi được' : error!,
                  style: OmniType.micro.copyWith(color: red),
                ),
              ),
            ],
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              key: const Key('chat-retry'),
              onPressed: onRetry,
              style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
              child: const Text('Gửi lại'),
            ),
            TextButton(
              key: const Key('chat-discard'),
              onPressed: onDiscard,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 44),
                foregroundColor: scheme.onSurfaceVariant,
              ),
              child: const Text('Bỏ'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Tin hệ thống giữa màn ("Bạn đã thêm Hùng vào nhóm").
class ChatSystemLine extends StatelessWidget {
  const ChatSystemLine({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 2),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: OmniType.micro.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Mốc giờ giữa màn (`.th-day`): chữ `muted` (≥ 4.5:1, sửa C1 của Hộp thư).
class ChatDayStamp extends StatelessWidget {
  const ChatDayStamp({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 4),
      child: Center(
        child: Text(
          text,
          style: OmniType.micro.copyWith(
            fontWeight: FontWeight.w500,
            color: OmniColors.byBrightness(
              context,
              OmniColors.mutedForeground,
              OmniColors.darkMutedForeground,
            ),
          ),
        ),
      ),
    );
  }
}
