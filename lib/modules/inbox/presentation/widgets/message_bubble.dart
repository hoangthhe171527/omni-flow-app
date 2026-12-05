import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/platform/omni_motion_scope.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/message.dart';
import 'message_attachments.dart';
import 'message_images.dart';
import 'composer_snack_bar.dart';
import 'heart_burst.dart';
import 'message_link_preview.dart';
import 'team_reactions.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    this.showSender = false,
    this.groupedWithPrevious = false,
    this.isLastInGroup = true,
    this.isLatestOutbound = false,
    this.showAvatar = false,
    this.onRetry,
    this.onDiscard,
    this.onReply,
    this.onPin,
    this.onCreateTask,
    this.onCreateOpportunity,
    this.onReact,
    this.myUserId,
    this.myName,
    this.memberNames = const {},
  });

  final Message message;

  /// Group threads: the member who sent it, above the bubble.
  final bool showSender;

  /// The message directly above came from the same side. Consecutive messages
  /// used to sit the same distance apart as a change of speaker, so the thread
  /// had no rhythm — a run of five replies looked like five unrelated events.
  final bool groupedWithPrevious;

  /// Last of a run from the same side. Only this one wears the avatar, the way
  /// Zalo does; the others reserve the space so the column stays aligned.
  final bool isLastInGroup;

  /// Tin GỬI mới nhất của hội thoại: chỉ tin này ghi chữ "Đã nhận / Đã xem"
  /// (như Messenger); tin gửi cũ hơn chỉ còn dấu tích.
  final bool isLatestOutbound;

  /// Avatar nhỏ cạnh tin khách — CHỈ nhóm chat (nhiều người nói). Hội thoại
  /// 1-1 không hiện: chỉ có một người, và tin thiếu tên ra ô "?" (duyệt
  /// 26/11/2026, kiểu iMessage).
  final bool showAvatar;

  final VoidCallback? onRetry;
  final VoidCallback? onDiscard;
  final VoidCallback? onReply;
  final VoidCallback? onPin;

  /// Menu bấm giữ: ẩn mục tương ứng khi null (thiếu quyền / tính năng tắt).
  final VoidCallback? onCreateTask;
  final VoidCallback? onCreateOpportunity;

  /// Thả / bỏ cảm xúc NỘI BỘ (`team_reactions`). null = không có thanh cảm xúc
  /// trong menu và không bắt bấm đúp (thiếu quyền, tin nháp, ghi chú).
  final ValueChanged<String>? onReact;

  /// Người đang xem — để biết viên nào là của tôi và bấm đúp là thả hay bỏ.
  final String? myUserId;

  /// Tên của tôi trong phiên — cho viên của tôi khi server chưa có `user_name`.
  final String? myName;

  /// Tên theo `user_id` từ danh bạ đội (khi đã nạp), ưu tiên hơn tên server
  /// chụp lại lúc thả.
  final Map<String, String> memberNames;

  Future<void> _copy(BuildContext context) async {
    // Lấy messenger TRƯỚC khi chờ: sau await, context có thể đã gỡ.
    final messenger = ScaffoldMessenger.maybeOf(context);
    var notice = 'Đã sao chép.';
    try {
      await Clipboard.setData(ClipboardData(text: message.text));
    } on PlatformException {
      notice = 'Không sao chép được. Vui lòng thử lại.';
    }
    if (!context.mounted) return;
    showComposerToast(context, notice, messenger: messenger);
  }

  @override
  Widget build(BuildContext context) {
    // Ghi chú nội bộ không hiện trong hội thoại (danh sách đã lọc).
    if (message.isNote) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final outbound = message.isOutbound;
    final failed = message.status == DeliveryStatus.failed;

    // Kiểu iMessage (duyệt 26/11/2026): tin khách nền xám (sáng #EDEFF3, tối
    // #2C2C2E) chữ mực; tin mình nền xanh đặc `primaryFillOf` chữ trắng ở CẢ
    // sáng lẫn tối (bản tối cũ ra xám xanh — sai quy tắc "xanh = của mình").
    final bubbleColor = failed
        ? scheme.errorContainer
        : outbound
        ? OmniColors.primaryFillOf(context)
        : OmniColors.byBrightness(context, _inboundLight, OmniColors.darkMuted);
    final onBubble = failed
        ? scheme.onErrorContainer
        : outbound
        ? Colors.white
        : scheme.onSurface;
    final onPrimaryBubble = outbound && !failed;
    final metaColor = onPrimaryBubble
        ? Colors.white.withValues(alpha: 0.85)
        : scheme.onSurfaceVariant;
    // Bo 19; góc "đuôi" (dưới-phải tin mình, dưới-trái tin khách) 5 ở tin
    // cuối cụm, 6 ở tin giữa cụm; góc trên phía đuôi 6 khi nối tin trước
    // (duyệt 26/11/2026).
    final tailTop = Radius.circular(groupedWithPrevious ? 6 : 19);
    final tailBottom = Radius.circular(isLastInGroup ? 5 : 6);
    const round = Radius.circular(19);
    final bubbleRadius = outbound
        ? BorderRadius.only(
            topLeft: round,
            bottomLeft: round,
            topRight: tailTop,
            bottomRight: tailBottom,
          )
        : BorderRadius.only(
            topRight: round,
            bottomRight: round,
            topLeft: tailTop,
            bottomLeft: tailBottom,
          );

    final images = message.recalled
        ? const <MessageAttachment>[]
        : message.attachments
              .where((attachment) => attachment.isImage)
              .toList();
    final videos = message.recalled
        ? const <MessageAttachment>[]
        : message.attachments
              .where((attachment) => attachment.isVideo)
              .toList();
    final stickers = message.recalled
        ? const <MessageAttachment>[]
        : message.attachments
              .where((attachment) => attachment.isSticker)
              .toList();
    final files = message.attachments
        .where(
          (attachment) =>
              !attachment.isImage &&
              !attachment.isVideo &&
              !attachment.isSticker,
        )
        .toList();
    final hasBubbleContent =
        message.recalled ||
        message.text.isNotEmpty ||
        files.isNotEmpty ||
        videos.isNotEmpty;
    final hasCustomerReaction =
        message.reaction != null && message.reaction!.isNotEmpty;
    final mediaHeroPrefix = message.id.isNotEmpty
        ? message.id
        : 'local-${identityHashCode(message)}';

    // Dòng dưới bong bóng: tin mình gửi CUỐI là "Đã xem 09:12" (chữ, không
    // dấu tích); các tin khác chỉ hiện khi chạm vào: giờ + dấu tích (duyệt
    // 26/11/2026 — giờ gom về mốc giữa màn).
    // "Đã xem 10:42" (giờ KHÁCH xem, `read_at`) thay cho giờ gửi.
    final seenAt =
        outbound && isLatestOutbound && message.status == DeliveryStatus.read
        ? message.readAt
        : null;
    Widget messageMeta(Color color) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (outbound && isLatestOutbound) ...[
          _DeliveryReceipt(
            status: message.status,
            fallbackColor: color,
            showLabel: true,
            readAt: seenAt,
          ),
          if (seenAt == null) const SizedBox(width: 4),
        ],
        if (seenAt == null)
          Text(
            Formatters.time(message.sentAt),
            style: OmniChatType.meta.copyWith(color: color),
          ),
        if (outbound && !isLatestOutbound) ...[
          const SizedBox(width: 5),
          _DeliveryReceipt(
            status: message.status,
            fallbackColor: color,
            showLabel: false,
          ),
        ],
        if (message.pinned) ...[
          const SizedBox(width: 5),
          Icon(LucideIcons.pin, size: OmniIconSize.xs, color: color),
        ],
      ],
    );

    final bubble = Container(
      constraints: BoxConstraints(
        // 76% như bản duyệt 26/11/2026: tin dài không lấn sang phía bên kia.
        maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.76, 560),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      decoration: BoxDecoration(
        color: bubbleColor,
        // Không bóng: bong bóng là nội dung, không nổi (spec phong cách iOS
        // §3.2).
        borderRadius: bubbleRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (message.replyToMessageId != null)
            _QuotedMessage(message: message, onPrimary: onPrimaryBubble),
          if (files.isNotEmpty) ...[
            MessageFileAttachments(
              attachments: files,
              onPrimary: onPrimaryBubble,
            ),
            if (message.text.isNotEmpty) const SizedBox(height: OmniSpacing.sm),
          ],
          if (message.recalled)
            Text(
              'Tin nhắn đã được thu hồi',
              style: OmniType.caption.copyWith(
                color: metaColor,
                fontStyle: FontStyle.italic,
              ),
            )
          else if (message.text.isNotEmpty)
            _MessageText(
              text: message.text,
              color: onBubble,
              linkColor: onPrimaryBubble ? Colors.white : scheme.primary,
            ),
          if (message.text.isNotEmpty && _urlPattern.hasMatch(message.text))
            MessageLinkPreview(
              url: _urlPattern.firstMatch(message.text)!.group(0)!,
              onPrimary: onPrimaryBubble,
            ),
        ],
      ),
    );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: outbound
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        // Nhãn dán (LIKE, sticker) vẽ trần: không bong bóng, không khung.
        if (stickers.isNotEmpty) MessageStickers(stickers: stickers),
        if (images.isNotEmpty)
          MessageImageGallery(images: images, heroPrefix: mediaHeroPrefix),
        if (videos.isNotEmpty) MessageVideoAttachments(attachments: videos),
        if (hasBubbleContent) ...[
          if (images.isNotEmpty || stickers.isNotEmpty)
            const SizedBox(height: 4),
          bubble,
        ],
      ],
    );

    // Nhóm chat: avatar 28 ở tin cuối cụm, các tin khác chừa ĐÚNG bề rộng
    // đó. Hội thoại 1-1 không có cột avatar ([showAvatar]).
    final avatarGutter = Padding(
      padding: const EdgeInsets.only(right: _avatarGap),
      child: isLastInGroup
          ? OmniAvatar(
              name: message.senderName ?? '?',
              imageUrl: message.senderAvatar,
              size: _avatarSize,
            )
          : const SizedBox(width: _avatarSize),
    );

    // Bỏ giờ dưới từng bong bóng (duyệt 26/11/2026): giờ nằm ở mốc giữa màn;
    // mặc định chỉ tin mình gửi CUỐI hiện "Đã gửi/Đã xem", tin ghim hiện
    // dấu ghim. Tin khác chạm vào mới hiện giờ.
    final showMetaByDefault = (outbound && isLatestOutbound) || message.pinned;
    final underMetaColor = scheme.onSurfaceVariant;

    final myReaction = myUserId == null
        ? null
        : message.teamReactions
              .where((r) => r.userId == myUserId)
              .firstOrNull
              ?.emoji;

    return _ReplySwipe(
      enabled: onReply != null || onReact != null,
      outbound: outbound,
      onReply: onReply,
      onReact: onReact,
      myReaction: myReaction,
      onPin: onPin,
      pinned: message.pinned,
      onCopy: message.text.isEmpty || message.recalled
          ? null
          : () => _copy(context),
      onCreateTask: onCreateTask,
      onCreateOpportunity: onCreateOpportunity,
      child: Padding(
        // 2 trong cụm, 8 khi đổi người (bản duyệt 26/11/2026).
        padding: EdgeInsets.only(top: groupedWithPrevious ? 2 : 8),
        child: Row(
          mainAxisAlignment: outbound
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!outbound && showAvatar) avatarGutter,
            Flexible(
              child: _TapToRevealMeta(
                alwaysShow: showMetaByDefault,
                builder: (context, revealed, toggle) => Column(
                  crossAxisAlignment: outbound
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  children: [
                    if (showSender && message.senderName != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            OmniAvatar(
                              name: message.senderName!,
                              imageUrl: message.senderAvatar,
                              size: OmniIconSize.sm,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              message.senderName!,
                              style: OmniType.micro.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: toggle,
                          child: _BubbleArea(
                            child: onReact == null
                                ? content
                                : _BubbleDoubleTap(child: content),
                          ),
                        ),
                        // Cảm xúc của KHÁCH: vòng tròn ở góc bong bóng. Cảm xúc
                        // nội bộ của đội là viên riêng bên dưới — hai thứ không
                        // bao giờ đè nhau.
                        if (hasCustomerReaction)
                          Positioned(
                            right: outbound ? null : -6,
                            left: outbound ? -6 : null,
                            bottom: -8,
                            child: Semantics(
                              label: 'Cảm xúc của khách: ${message.reaction}',
                              excludeSemantics: true,
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: scheme.surface,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: scheme.outline),
                                ),
                                child: Text(
                                  message.reaction!,
                                  style: OmniChatType.meta,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    // Luôn dựng (rỗng thì không vẽ gì): giữ state qua các lần
                    // đổi cảm xúc, để viên MỚI nảy vào còn viên cũ thì không.
                    TeamReactionChips(
                      reactions: message.teamReactions,
                      myUserId: myUserId,
                      myName: myName,
                      memberNames: memberNames,
                      alignEnd: outbound,
                      lift: !hasCustomerReaction,
                    ),
                    if (showMetaByDefault || revealed)
                      // Nút đọc riêng: không thì giờ nhập vào nhãn của viên
                      // cảm xúc ngay phía trên.
                      Semantics(
                        container: true,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                          child: messageMeta(underMetaColor),
                        ),
                      ),
                    _MetaLine(
                      message: message,
                      onRetry: onRetry,
                      onDiscard: onDiscard,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const double _avatarSize = 28;
const double _avatarGap = 8;

/// Nền tin khách ở chế độ sáng (bản duyệt 26/11/2026, kiểu iMessage). Tối
/// dùng [OmniColors.darkMuted] #2C2C2E.
const _inboundLight = Color(0xFFEDEFF3);

/// Giữ trạng thái "đã chạm để xem giờ" của một bong bóng qua các lần danh sách
/// dựng lại. Khi giờ đã luôn hiện (tin cuối cụm) thì `toggle` là null: chạm
/// không làm gì, và không bắt chạm. Chạm vào link hay ảnh vẫn thuộc về link,
/// ảnh: bộ nhận dạng nằm sâu hơn thắng trước.
class _TapToRevealMeta extends StatefulWidget {
  const _TapToRevealMeta({required this.alwaysShow, required this.builder});

  final bool alwaysShow;
  final Widget Function(
    BuildContext context,
    bool revealed,
    VoidCallback? toggle,
  )
  builder;

  @override
  State<_TapToRevealMeta> createState() => _TapToRevealMetaState();
}

class _TapToRevealMetaState extends State<_TapToRevealMeta> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    _revealed,
    widget.alwaysShow ? null : () => setState(() => _revealed = !_revealed),
  );
}

final _urlPattern = RegExp(
  r'(?:(?:https?://|www\.)[a-zA-Z0-9][^\s<>()]+|(?:[a-zA-Z0-9-]+\.)+(?:vn|com|net|org|io)(?:/[^\s<>()]*)?)',
  caseSensitive: false,
);

class _MessageText extends StatefulWidget {
  const _MessageText({required this.text, required this.color, this.linkColor});

  final String text;
  final Color color;

  /// Màu liên kết; null = xanh kênh chat. Tin ra nền primary dùng trắng.
  final Color? linkColor;

  @override
  State<_MessageText> createState() => _MessageTextState();
}

class _MessageTextState extends State<_MessageText> {
  final _recognizers = <TapGestureRecognizer>[];

  /// Spans (and the recognizers inside them) follow the widget's LIFECYCLE,
  /// not its builds. They used to be rebuilt in `build`, and a bubble rebuilds
  /// whenever the list does — a keystroke in the composer, a receipt, a scroll
  /// — so a link-heavy thread allocated and disposed N recognizers per frame
  /// to produce the same text. Only the text decides them; the colour is
  /// applied on the root span in `build`.
  late List<InlineSpan> _spans = _buildSpans();

  @override
  void didUpdateWidget(covariant _MessageText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.linkColor != widget.linkColor) {
      _spans = _buildSpans();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  Future<void> _open(String value) async {
    final normalized = value.toLowerCase().startsWith('http')
        ? value
        : 'https://$value';
    await launchUrl(
      Uri.parse(normalized),
      mode: LaunchMode.externalApplication,
    );
  }

  List<InlineSpan> _buildSpans() {
    _disposeRecognizers();

    final spans = <TextSpan>[];
    var cursor = 0;
    for (final match in _urlPattern.allMatches(widget.text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, match.start)));
      }
      final url = match.group(0)!;
      final recognizer = TapGestureRecognizer()..onTap = () => _open(url);
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: url,
          recognizer: recognizer,
          style: TextStyle(
            color: widget.linkColor ?? Theme.of(context).colorScheme.primary,
            decoration: TextDecoration.underline,
            decorationColor:
                widget.linkColor ?? Theme.of(context).colorScheme.primary,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(cursor)));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: OmniChatType.message.copyWith(color: widget.color),
        children: _spans,
      ),
    );
  }
}

/// Bấm đúp lên CHÍNH bong bóng = thả / bỏ ❤️ (review Task 4: trước đây cả
/// hàng rộng hết màn, viên cảm xúc và "Gửi lại" cũng bắt bấm đúp). Tim bay vẫn
/// do [_ReplySwipe] vẽ. Chỉ được dựng khi có `onReact`: nhận dạng bấm đúp làm
/// chạm đơn (mở ảnh, mở link) trễ tới 300ms, nên người chỉ đọc không phải chịu.
class _BubbleDoubleTap extends StatelessWidget {
  const _BubbleDoubleTap({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onDoubleTap: () {
      HapticFeedback.lightImpact();
      context.findAncestorStateOfType<_ReplySwipeState>()?._onDoubleTap();
    },
    child: child,
  );
}

/// Đánh dấu vùng CHÍNH bong bóng cho [_ReplySwipe]: vuốt ngang chỉ là "trả
/// lời" khi ngón tay đặt lên bong bóng; vuốt ở khoảng trống cạnh tin đi tiếp
/// lên màn = quay lại (duyệt 05/12/2026, giống Nhắn tin).
class _BubbleArea extends StatelessWidget {
  const _BubbleArea({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: context.findAncestorStateOfType<_ReplySwipeState>()?._bubbleKey,
    child: child,
  );
}

/// Kéo ngang chỉ nhận ngón tay đặt trong [allow] (vùng bong bóng).
class _BubbleDragRecognizer extends HorizontalDragGestureRecognizer {
  _BubbleDragRecognizer({required this.allow});

  final bool Function(Offset globalPosition) allow;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      allow(event.position) && super.isPointerAllowed(event);
}

class _ReplySwipe extends StatefulWidget {
  const _ReplySwipe({
    required this.child,
    required this.outbound,
    required this.enabled,
    this.onReply,
    this.onPin,
    this.onCopy,
    this.pinned = false,
    this.onCreateTask,
    this.onCreateOpportunity,
    this.onReact,
    this.myReaction,
  });

  final Widget child;
  final bool outbound;
  final bool enabled;
  final VoidCallback? onReply;
  final ValueChanged<String>? onReact;

  /// Emoji nội bộ tôi đang thả trên tin này (null = chưa thả).
  final String? myReaction;
  final VoidCallback? onPin;
  final VoidCallback? onCopy;
  final bool pinned;
  final VoidCallback? onCreateTask;
  final VoidCallback? onCreateOpportunity;

  @override
  State<_ReplySwipe> createState() => _ReplySwipeState();
}

class _ReplySwipeState extends State<_ReplySwipe>
    with SingleTickerProviderStateMixin {
  static const _triggerDistance = 64.0;
  static const _maxDistance = 88.0;

  AnimationController? _controller;
  final _bubbleKey = GlobalKey();
  double _distance = 0;
  double _drag = 0;
  double _releaseStart = 0;
  bool _triggered = false;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 180),
        )..addListener(() {
          if (!mounted) return;
          final t = Curves.easeOutCubic.transform(_controller!.value);
          setState(() => _distance = _releaseStart * (1 - t));
        });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _reset() {
    if (_distance == 0 || !OmniMotion.enabled(context)) {
      if (_distance != 0 && mounted) setState(() => _distance = 0);
      return;
    }
    _releaseStart = _distance;
    _controller?.forward(from: 0);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_controller?.isAnimating ?? false) {
      _controller?.stop();
    }
    _drag += details.delta.dx;
    final towardCenter = (widget.outbound ? -_drag : _drag).clamp(
      0.0,
      _maxDistance,
    );
    if (towardCenter >= _triggerDistance && !_triggered) {
      _triggered = true;
      HapticFeedback.selectionClick();
    } else if (towardCenter < _triggerDistance && _triggered) {
      _triggered = false;
    }
    setState(() {
      _distance = towardCenter;
    });
  }

  void _onDragEnd(DragEndDetails details) {
    if (_distance >= _triggerDistance) {
      widget.onReply?.call();
    }
    _drag = 0;
    _triggered = false;
    _reset();
  }

  void _onDragCancel() {
    _drag = 0;
    _triggered = false;
    _reset();
  }

  /// Chạy sau khi hộp thoại đã đóng; cây có thể đã đổi (tin bị thu hồi, trang
  /// đóng) nên không chạm gì nếu state đã gỡ.
  VoidCallback _guarded(VoidCallback? action) => () {
    if (mounted) action?.call();
  };

  /// Tăng mỗi lần thả tim để tim bay mới thay hẳn tim đang bay (key mới).
  int _burst = 0;
  bool _bursting = false;

  /// Bấm đúp = thả / bỏ ❤️ của tôi (server tự đảo). Tim chỉ bay khi THẢ, và
  /// chỉ khi được phép chuyển động.
  void _onDoubleTap() {
    final react = widget.onReact;
    if (react == null) return;
    final adding = widget.myReaction != _heart;
    if (adding && OmniMotion.enabled(context)) {
      setState(() {
        _burst++;
        _bursting = true;
      });
    }
    react(_heart);
  }

  static const _heart = '❤️';

  void _showActions() {
    HapticFeedback.selectionClick();
    showMessageActions(
      context: context,
      bubble: widget.child,
      outbound: widget.outbound,
      myReaction: widget.myReaction,
      onReact: widget.onReact == null
          ? null
          : (emoji) {
              if (mounted) widget.onReact?.call(emoji);
            },
      items: [
        if (widget.onReply != null)
          MessageActionItem(
            label: 'Trả lời',
            icon: LucideIcons.reply,
            onTap: _guarded(widget.onReply),
          ),
        if (widget.onCopy != null)
          MessageActionItem(
            label: 'Sao chép',
            icon: LucideIcons.copy,
            onTap: _guarded(widget.onCopy),
          ),
        if (widget.onPin != null)
          MessageActionItem(
            label: widget.pinned ? 'Bỏ ghim' : 'Ghim tin',
            icon: LucideIcons.pin,
            onTap: _guarded(widget.onPin),
          ),
        if (widget.onCreateTask != null)
          MessageActionItem(
            label: 'Tạo việc từ tin này',
            icon: LucideIcons.circleCheckBig,
            onTap: _guarded(widget.onCreateTask),
          ),
        if (widget.onCreateOpportunity != null)
          MessageActionItem(
            label: 'Tạo cơ hội',
            icon: LucideIcons.trendingUp,
            onTap: _guarded(widget.onCreateOpportunity),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    final direction = widget.outbound ? -1.0 : 1.0;
    final progress = (_distance / _triggerDistance).clamp(0.0, 1.0);

    // Thao tác tin chỉ có qua vuốt / nhấn giữ / chạm đúp: mở cho trình đọc
    // màn hình (C3, WCAG 2.5.7).
    return Semantics(
      customSemanticsActions: {
        if (widget.onReply != null)
          const CustomSemanticsAction(label: 'Trả lời'): widget.onReply!,
        if (widget.onReact != null)
          const CustomSemanticsAction(label: 'Thả tim'): _onDoubleTap,
        const CustomSemanticsAction(label: 'Thao tác khác'): _showActions,
      },
      child: _gestures(direction, progress),
    );
  }

  /// Ngón tay nằm trên bong bóng? Chưa dựng được vùng (lần vẽ đầu) thì cho
  /// qua, giữ hành vi cũ.
  bool _onBubble(Offset global) {
    final box = _bubbleKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return true;
    return (box.localToGlobal(Offset.zero) & box.size).contains(global);
  }

  Widget _gestures(double direction, double progress) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        // 420ms như bản mẫu (mặc định của Flutter là 500). Kéo ngang thắng cuộc
        // đua nếu ngón tay đã đi trước khi đủ giờ, nên vuốt-để-trả-lời và cuộn
        // danh sách không bị bấm giữ nuốt.
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(
                duration: const Duration(milliseconds: 420),
              ),
              (recognizer) => recognizer.onLongPress = _showActions,
            ),
        if (widget.onReply != null)
          _BubbleDragRecognizer:
              GestureRecognizerFactoryWithHandlers<_BubbleDragRecognizer>(
                () => _BubbleDragRecognizer(allow: _onBubble),
                (recognizer) => recognizer
                  ..onUpdate = _onDragUpdate
                  ..onEnd = _onDragEnd
                  ..onCancel = _onDragCancel,
              ),
        // Bấm đúp KHÔNG bắt ở đây (cả hàng rộng hết màn): chỉ bong bóng mới
        // nhận — xem [_BubbleDoubleTap]. Viên cảm xúc và "Gửi lại" giữ chạm
        // đơn tức thì.
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Align(
              alignment: widget.outbound
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(
                  left: widget.outbound ? 0 : 14,
                  right: widget.outbound ? 14 : 0,
                ),
                child: Opacity(
                  opacity: progress,
                  child: Icon(
                    LucideIcons.reply,
                    size: OmniIconSize.lg,
                    // Dấu kéo, không bấm được: chữ phụ, không màu nhấn (C4).
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
          Transform.translate(
            offset: Offset(direction * _distance, 0),
            child: widget.child,
          ),
          // Tim bay TRÊN tin, giữa chiều dọc, cách mép trong 24
          // (`Thread.dc.html`).
          if (_bursting)
            Positioned(
              top: 0,
              bottom: 0,
              right: widget.outbound ? 24 : null,
              left: widget.outbound ? null : 24,
              child: Center(
                child: HeartBurst(
                  key: ValueKey('heart-burst-$_burst'),
                  onDone: () {
                    if (mounted) setState(() => _bursting = false);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuotedMessage extends StatelessWidget {
  const _QuotedMessage({required this.message, this.onPrimary = false});

  final Message message;

  /// Nằm trong bong bóng tin ra nền primary: màu phải đảo sang trắng.
  final bool onPrimary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Vạch trích theo màu chữ của bong bóng, không xanh (duyệt 26/11/2026).
    final accent = onPrimary ? Colors.white : scheme.onSurfaceVariant;
    // Chữ trích trong tin gửi trắng đặc: trắng .85 trên trắng .16 chỉ
    // 3,0–3,5:1 (C2).
    final bodyColor = onPrimary ? Colors.white : scheme.onSurfaceVariant;
    final author = message.replyToAuthorName ?? 'Tin nhắn trước đó';
    final text = message.replyToText?.trim();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: onPrimary
            ? OmniColors.ink.withValues(alpha: 0.16)
            : scheme.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border(
          left: BorderSide(color: accent.withValues(alpha: 0.85), width: 3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: OmniChatType.meta.copyWith(
              color: accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            text == null || text.isEmpty ? 'Tin nhắn được trích dẫn' : text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: OmniChatType.meta.copyWith(color: bodyColor),
          ),
        ],
      ),
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.message, this.onRetry, this.onDiscard});

  final Message message;
  final VoidCallback? onRetry;
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final failed = message.status == DeliveryStatus.failed;
    // Kênh không có đường gửi đi: "Gửi lại" không bao giờ thành công.
    final onRetry = message.isChannelUnsupported ? null : this.onRetry;

    if (failed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                LucideIcons.circleAlert,
                size: OmniIconSize.sm,
                color: OmniColors.dangerTextOf(context),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  message.error ??
                      (message.isChannelUnsupported
                          ? kChannelUnsupportedText
                          : 'Gửi lỗi'),
                  style: OmniType.micro.copyWith(
                    color: OmniColors.dangerTextOf(context),
                  ),
                ),
              ),
            ],
          ),
          if (onRetry != null || onDiscard != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: 2,
                children: [
                  if (onRetry != null)
                    TextButton(
                      onPressed: onRetry,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Gửi lại'),
                    ),
                  if (onDiscard != null)
                    TextButton(
                      onPressed: onDiscard,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: scheme.onSurfaceVariant,
                      ),
                      child: const Text('Bỏ'),
                    ),
                ],
              ),
            ),
        ],
      );
    }

    // Time and tick now live inside the bubble, so a delivered message needs
    // nothing here at all — this line exists only to explain a failure.
    return const SizedBox.shrink();
  }
}

class _DeliveryReceipt extends StatelessWidget {
  const _DeliveryReceipt({
    required this.status,
    required this.fallbackColor,
    required this.showLabel,
    this.readAt,
  });

  final DeliveryStatus status;
  final Color fallbackColor;
  final bool showLabel;

  /// Khách xem lúc nào (`read_at`): "Đã xem 10:42".
  final DateTime? readAt;

  @override
  Widget build(BuildContext context) {
    final read = status == DeliveryStatus.read;
    final failed = status == DeliveryStatus.failed;
    // "Đã xem" xám như các dòng phụ khác — xanh chỉ cho hành động (duyệt
    // 26/11/2026).
    final color = failed ? OmniColors.dangerTextOf(context) : fallbackColor;
    final label = switch (status) {
      DeliveryStatus.queued => 'Đang gửi…',
      DeliveryStatus.sent => 'Đã gửi',
      DeliveryStatus.delivered => 'Đã nhận',
      DeliveryStatus.read when readAt != null =>
        'Đã xem ${Formatters.time(readAt)}',
      DeliveryStatus.read => 'Đã xem',
      DeliveryStatus.failed => 'Gửi lỗi',
      _ => 'Đã gửi',
    };
    final icon = switch (status) {
      DeliveryStatus.queued => LucideIcons.clock,
      DeliveryStatus.sent => LucideIcons.check,
      DeliveryStatus.delivered || DeliveryStatus.read => LucideIcons.checkCheck,
      DeliveryStatus.failed => LucideIcons.circleAlert,
      _ => LucideIcons.check,
    };

    return Semantics(
      label: label,
      child: AnimatedSwitcher(
        duration: OmniDuration.base,
        reverseDuration: OmniDuration.fast,
        switchInCurve: Curves.easeOutBack,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: animation, child: child),
        ),
        child: Row(
          key: ValueKey('delivery-receipt-${status.name}'),
          mainAxisSize: MainAxisSize.min,
          children: [
            // Tin cuối: chỉ chữ "Đã xem" (kiểu iMessage); tin khác: dấu tích.
            if (!showLabel) Icon(icon, size: OmniIconSize.sm, color: color),
            if (showLabel) ...[
              Text(
                label,
                style: OmniChatType.meta.copyWith(
                  color: color,
                  fontWeight: read ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
