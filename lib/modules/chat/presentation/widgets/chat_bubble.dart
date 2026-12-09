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

part 'chat_bubble_body.dart';
part 'chat_bubble_widgets.dart';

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

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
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
