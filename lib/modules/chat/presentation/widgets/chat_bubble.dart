import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/utils/text_search.dart';
import '../../../../design/components/components.dart';
import '../../../../design/platform/omni_motion_scope.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/chat_emoji.dart';
import '../../domain/chat_format.dart';
import '../../domain/chat_models.dart';
import '../../domain/chat_stickers.dart';
import 'chat_album.dart';
import 'chat_backdrop.dart';

/// Dòng trạng thái dưới tin cuối của tôi: "Đã gửi", "Đã xem 10:31", nhóm
/// "5 người đã xem" + tối đa 3 avatar 16 + "›" (chạm → ai đã xem).
class ChatReceipt {
  const ChatReceipt(this.text, {this.avatars = const [], this.onTap});

  final String text;

  /// (tên, ảnh) người đã xem, mới nhất trước — chỉ nhóm.
  final List<({String name, String? avatar})> avatars;
  final VoidCallback? onTap;
}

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
    this.showSending = true,
    this.highlight = false,
    this.searchHit = false,
    this.marks = const [],
    this.onMenu,
    this.onReply,
    this.onLike,
    this.onRetry,
    this.onRetryFile,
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

  /// "Đang gửi…" dưới bong bóng đang gửi — chỉ khi nó là tin gần nhất của
  /// luồng (`ChatFormat.statusMessage`); bong bóng đang gửi phía trước im.
  final bool showSending;

  /// Dòng dưới tin cuối của tôi: "Đã gửi" / "Đã xem 10:31" / "3 người đã
  /// xem ›".
  final ChatReceipt? receipt;

  /// Tin được mở từ chuông "nhắc bạn": viền nhấn một nhịp.
  final bool highlight;

  /// Kết quả tìm đang chọn: vòng vàng, nhấp nháy 2 lần (~1,2 s) rồi đứng;
  /// giảm chuyển động → vòng tĩnh.
  final bool searchHit;

  /// Từ đang tìm (đã bỏ dấu, chữ thường): chữ khớp đầu từ được tô vàng.
  final List<String> marks;
  final VoidCallback? onMenu;
  final VoidCallback? onReply;
  final VoidCallback? onLike;
  final VoidCallback? onRetry;

  /// "Thử lại" trên MỘT ô album lỗi: tải lại đúng tệp đó (cùng
  /// `client_message_id`). Bỏ trống thì dùng [onRetry].
  final void Function(ChatAttachment attachment)? onRetryFile;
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
            child: ChatMetaPill(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              builder: (_, ink) => Text(
                m.senderName,
                style: OmniChatType.meta.copyWith(
                  color: ink ?? scheme.onSurfaceVariant,
                ),
              ),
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
        else if (m.sendState == ChatSendState.sending && widget.showSending)
          _meta(context, 'Đang gửi…', icon: LucideIcons.clock)
        else if (widget.receipt?.onTap != null ||
            (widget.receipt?.avatars.isNotEmpty ?? false))
          _ReceiptButton(
            receipt: widget.receipt!,
            prefix: m.edited && !m.recalled ? 'Đã sửa · ' : '',
          )
        else if (widget.receipt != null || (m.edited && !m.recalled))
          _meta(
            context,
            [
              if (m.edited && !m.recalled) 'Đã sửa',
              ?widget.receipt?.text,
            ].join(' · '),
          ),
      ],
    );

    final maxWidth = MediaQuery.sizeOf(context).width * .76;
    final Widget content = widget.searchHit
        ? _TargetRing(key: ValueKey('chat-hit-${m.key}'), child: column)
        : column;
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
            child: content,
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
    // Nền chat khác Mặc định: bong bóng nhận đặc `card` + viền 0,5 (Sáng).
    final backdrop = ChatBackdropScope.of(context);
    final fill = m.recalled
        ? Colors.transparent
        : out
        ? OmniColors.primaryFillOf(context)
        : backdrop?.incoming ??
              OmniColors.byBrightness(
                context,
                OmniColors.muted,
                OmniColors.darkMuted,
              );
    final edge = out || m.recalled ? null : backdrop?.incomingEdge;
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

    final media = m.attachments.where((a) => a.isMedia).toList();
    final files = m.attachments.where((a) => !a.isMedia).toList();
    final hasText = m.body.trim().isNotEmpty || m.recalled;

    // Nhãn dán và tin chỉ 1–3 emoji: vẽ to, không bong bóng (thiết kế
    // "Tương tác Nhắn tin"). Trả lời / cảm xúc / thu hồi như tin thường.
    final emojiCount =
        !m.recalled &&
            m.sticker == null &&
            m.attachments.isEmpty &&
            m.replyTo == null
        ? ChatEmojiTable.emojiOnlyCount(m.body)
        : 0;
    if (m.isSticker || (emojiCount >= 1 && emojiCount <= 3)) {
      final Widget art = m.isSticker
          ? _StickerArt(sticker: m.sticker!)
          : Padding(
              key: const Key('chat-big-emoji'),
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                m.body.trim(),
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: emojiCount == 1 ? 56 : 44,
                  height: 1.15,
                  letterSpacing: 2,
                ),
              ),
            );
      return _gestures(
        context,
        Column(
          crossAxisAlignment: out
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.replyTo != null) _Quote(reply: m.replyTo!, onFill: false),
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: widget.highlight
                    ? Border.all(color: scheme.primary, width: 2)
                    : null,
              ),
              child: art,
            ),
          ],
        ),
      );
    }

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
        _MessageText(
          text: m.body,
          color: ink,
          outbound: out,
          marks: widget.marks,
        ),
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
                        : (edge == null
                              ? null
                              : Border.all(color: edge, width: .5))),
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
        // Album trên, thẻ tệp dưới, chữ cuối — vẫn MỘT tin (duyệt 02/12/2026).
        if (!m.recalled && media.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(
              bottom: files.isEmpty && textBox == null ? 0 : 4,
            ),
            child: ChatAlbum(
              media: media,
              outbound: out,
              tail: widget.lastInGroup && files.isEmpty && textBox == null,
              onOpen: m.isPending ? null : (i) => _openAlbum(context, media, i),
              onRetry: (a) => widget.onRetryFile != null
                  ? widget.onRetryFile!(a)
                  : widget.onRetry?.call(),
            ),
          ),
        if (!m.recalled)
          for (final f in files) _FileCard(attachment: f),
        ?textBox,
      ],
    );

    return _gestures(context, body);
  }

  /// Mở trình xem đúng ô đã chạm; vuốt qua mọi ảnh của album. Video mở
  /// ngoài (trình xem chỉ cho ảnh).
  void _openAlbum(BuildContext context, List<ChatAttachment> media, int i) {
    final tapped = media[i];
    if (tapped.isVideo) {
      if (tapped.url.isNotEmpty) {
        launchUrl(Uri.parse(tapped.url), mode: LaunchMode.externalApplication);
      }
      return;
    }
    final images = media.where((a) => a.isImage).toList();
    // Người gửi là dòng đậm ([OmniViewerImage.title]); dòng phụ chỉ giờ.
    final caption = m.createdAt == null
        ? null
        : ChatFormat.searchStamp(m.createdAt!);
    openOmniImageViewer(
      context,
      images: [
        for (final a in images)
          OmniViewerImage(
            url: a.expired ? '' : a.url,
            name: a.name,
            title: m.senderName,
            caption: caption,
            thumbUrl: a.thumbUrl.isNotEmpty ? a.thumbUrl : a.url,
          ),
      ],
      initialIndex: images.indexOf(tapped),
    );
  }

  /// Chạm = hiện nút ⋯, nhấn giữ = menu, chạm đúp = 👍; đang gửi thì mờ.
  Widget _gestures(BuildContext context, Widget body) {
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
                          color: r.userIds.contains(widget.myId)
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
      child: ChatMetaPill(
        builder: (context, ink) {
          final color = ink ?? Theme.of(context).colorScheme.onSurfaceVariant;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: OmniIconSize.xs, color: color),
                const SizedBox(width: 3),
              ],
              Text(text, style: OmniChatType.meta.copyWith(color: color)),
            ],
          );
        },
      ),
    );
  }
}

/// Nhãn dán 120 × 120, không bong bóng. Mã lạ (gói mới hơn app) → ô xám
/// "Nhãn dán" thay vì vỡ.
class _StickerArt extends StatelessWidget {
  const _StickerArt({required this.sticker});

  final ChatStickerRef sticker;

  @override
  Widget build(BuildContext context) {
    final s = ChatStickers.find(sticker);
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: 120,
      height: 120,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        'Nhãn dán',
        style: OmniChatType.meta.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
    return Semantics(
      key: const Key('chat-sticker'),
      image: true,
      label: s == null ? 'Nhãn dán' : 'Nhãn dán: ${s.label}',
      excludeSemantics: true,
      child: s == null
          ? fallback
          : Image.asset(
              s.asset,
              width: 120,
              height: 120,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

/// Nhóm: chỉ avatar người đã xem (tối đa 5 chồng nhau, quá thì "+N"), không chữ; cả dòng là nút cao 44 mở
/// danh sách Đã xem / Chưa xem. 1-1: một avatar người kia, không bấm (giờ xem ở nhãn đọc màn hình). Tin đã
/// sửa thêm "Đã sửa" phía trước.
class _ReceiptButton extends StatelessWidget {
  const _ReceiptButton({required this.receipt, this.prefix = ''});

  final ChatReceipt receipt;
  final String prefix;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final backdrop = ChatBackdropScope.of(context);
    final pill = backdrop != null && backdrop.pill;
    final color = pill ? backdrop.pillInk : scheme.onSurfaceVariant;
    final faces = receipt.avatars.take(5).toList();
    final more = receipt.avatars.length - faces.length;
    return Semantics(
      button: receipt.onTap != null,
      label: receipt.onTap != null
          ? '$prefix${receipt.text}, xem danh sách'
          : '$prefix${receipt.text}',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('chat-receipt'),
        onTap: receipt.onTap,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              child: ChatMetaPill(
                builder: (_, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (faces.isNotEmpty) ...[
                      SizedBox(
                        width: 16 + 12.0 * (faces.length - 1),
                        height: 16,
                        child: Stack(
                          children: [
                            for (var i = 0; i < faces.length; i++)
                              Positioned(
                                left: 12.0 * i,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: pill
                                          ? backdrop.pillColor
                                          : OmniColors.threadOf(context),
                                      width: 1.5,
                                    ),
                                  ),
                                  child: OmniAvatar(
                                    name: faces[i].name,
                                    imageUrl: faces[i].avatar,
                                    size: 16,
                                    borderRadius: 999,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (more > 0)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Text(
                          '+$more',
                          style: OmniChatType.meta.copyWith(color: color),
                        ),
                      ),
                    // Không có avatar (dữ liệu cũ) → giữ chữ để vẫn biết đã xem.
                    if (prefix.isNotEmpty || faces.isEmpty)
                      Padding(
                        padding: EdgeInsets.only(left: faces.isEmpty ? 0 : 6),
                        child: Text(
                          faces.isEmpty
                              ? '$prefix${receipt.text}'
                              : prefix.replaceAll(' · ', ''),
                          style: OmniChatType.meta.copyWith(color: color),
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

/// Chữ tin: `@Tên` đậm (nhắc người), liên kết bấm được.
class _MessageText extends StatelessWidget {
  const _MessageText({
    required this.text,
    required this.color,
    required this.outbound,
    this.marks = const [],
  });

  final String text;
  final Color color;
  final bool outbound;
  final List<String> marks;

  static final _token = RegExp(r'(@[^\s@]+)|(https?://\S+)');
  static final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  /// Chữ thường kèm tô vàng phần đầu từ khớp [marks] (khớp không dấu, như
  /// máy chủ).
  void _plain(List<InlineSpan> spans, String chunk) {
    if (marks.isEmpty) {
      spans.add(TextSpan(text: chunk));
      return;
    }
    var at = 0;
    for (final w in _word.allMatches(chunk)) {
      final folded = foldDiacritics(w.group(0)!);
      var len = 0;
      for (final t in marks) {
        if (t.isNotEmpty && folded.startsWith(t) && t.length > len) {
          len = t.length;
        }
      }
      if (len == 0) continue;
      if (w.start > at) spans.add(TextSpan(text: chunk.substring(at, w.start)));
      spans.add(
        TextSpan(
          text: chunk.substring(w.start, w.start + len),
          style: const TextStyle(
            backgroundColor: OmniColors.searchMark,
            color: OmniColors.searchMarkForeground,
          ),
        ),
      );
      at = w.start + len;
    }
    if (at < chunk.length) spans.add(TextSpan(text: chunk.substring(at)));
  }

  @override
  Widget build(BuildContext context) {
    final base = OmniChatType.message.copyWith(color: color);
    final spans = <InlineSpan>[];
    var at = 0;
    for (final match in _token.allMatches(text)) {
      if (match.start > at) {
        _plain(spans, text.substring(at, match.start));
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
    if (at < text.length) _plain(spans, text.substring(at));
    return Text.rich(TextSpan(children: spans), style: base);
  }
}

/// Vòng vàng quanh kết quả tìm đang chọn (`.x-tgt`): nhấp nháy 2 lần rồi
/// đứng; giảm chuyển động → đứng ngay.
class _TargetRing extends StatefulWidget {
  const _TargetRing({super.key, required this.child});

  final Widget child;

  @override
  State<_TargetRing> createState() => _TargetRingState();
}

class _TargetRingState extends State<_TargetRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  late final Animation<double> _blink = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1, end: .15), weight: 1),
    TweenSequenceItem(tween: Tween(begin: .15, end: 1), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1, end: .15), weight: 1),
    TweenSequenceItem(tween: Tween(begin: .15, end: 1), weight: 2),
  ]).animate(_c);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (OmniMotion.enabled(context)) {
      _c.forward();
    } else {
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _blink,
      builder: (_, child) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(21),
          border: Border.all(
            color: OmniColors.searchMark.withValues(alpha: _blink.value),
            width: 2.5,
          ),
        ),
        child: child,
      ),
      child: Padding(padding: const EdgeInsets.all(3), child: widget.child),
    );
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
      child: Center(
        child: ChatMetaPill(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          builder: (context, ink) => Text(
            text,
            textAlign: TextAlign.center,
            style: OmniType.micro.copyWith(
              color: ink ?? Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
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
        child: ChatMetaPill(
          builder: (context, ink) => Text(
            text,
            style: OmniType.micro.copyWith(
              fontWeight: FontWeight.w500,
              color:
                  ink ??
                  OmniColors.byBrightness(
                    context,
                    OmniColors.mutedForeground,
                    OmniColors.darkMutedForeground,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}
