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

part 'message_bubble_swipe.dart';
part 'message_bubble_meta.dart';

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
