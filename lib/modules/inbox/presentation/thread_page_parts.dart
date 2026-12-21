part of 'thread_page.dart';

class _MessageList extends StatelessWidget {
  const _MessageList({
    required this.state,
    required this.controller,
    required this.conversation,
    required this.onRetry,
    required this.onDiscard,
    required this.onReply,
    required this.onPin,
    required this.onCreateTask,
    required this.onCreateOpportunity,
    required this.onReact,
    required this.myUserId,
    required this.myName,
    required this.memberNames,
    required this.keyForMessage,
    this.typingLabel = '',
  });

  final ThreadState state;
  final ScrollController controller;
  final Conversation? conversation;
  final void Function(Message message) onRetry;
  final void Function(Message message) onDiscard;
  final void Function(Message message) onReply;
  final void Function(Message message)? onPin;
  final void Function(Message message)? onCreateTask;
  final void Function(Message message)? onCreateOpportunity;
  final void Function(Message message, String emoji)? onReact;
  final String? myUserId;
  final String? myName;
  final Map<String, String> memberNames;
  final GlobalKey Function(String id) keyForMessage;

  /// "Lan đang trả lời" cuối luồng; rỗng = không hiện.
  final String typingLabel;

  @override
  Widget build(BuildContext context) {
    // Rendered bottom-up so new messages land where the eye already is and
    // loading history never shifts the viewport.
    // `visible` is history plus this device's outbox — a queued or failed
    // send is not in `messages` and would otherwise never render. It is sorted
    // once per state; indexing it from the end instead of `.reversed.toList()`
    // means this build copies nothing.
    final visible = state.visible
        .where((m) => !m.isNote)
        .toList(growable: false);
    final conversation = this.conversation;
    final showIntro =
        !state.hasMore && conversation != null && !conversation.isGroup;
    final isGroup = conversation?.isGroup ?? false;
    final count = visible.length;
    // Trạng thái (Đang gửi… / Đã gửi / Đã xem 10:42) CHỈ ở tin cuối của cả
    // luồng, và chỉ khi tin đó là CỦA TÔI (như Nhắn tin, chốt 01/12): khách
    // hay đồng nghiệp đã nói sau đó thì không còn dòng trạng thái nào.
    final last = count == 0 ? null : visible[count - 1];
    final statusMessage = last != null && last.isMineFor(myUserId)
        ? last
        : null;
    final typing = typingLabel.isNotEmpty ? 1 : 0;
    // The list runs newest→oldest: reversed index i is visible[count - 1 - i].
    Message? at(int reversedIndex) =>
        reversedIndex < 0 || reversedIndex >= count
        ? null
        : visible[count - 1 - reversedIndex];
    // Khoá ổn định theo id: tin mới chèn ở đáy không làm các bong bóng đang
    // hiện đổi chỗ (giữ chỗ khi đang đọc phía trên).
    final indexById = <String, int>{
      for (var i = 0; i < count; i++) visible[count - 1 - i].id: i + typing,
    };

    return ListView.builder(
      controller: controller,
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      // 12 đều hai bên: cột tin vào (sau avatar) và cột tin ra soi gương nhau.
      padding: const EdgeInsets.fromLTRB(
        12,
        OmniSpacing.lg,
        12,
        OmniSpacing.md,
      ),
      itemCount: typing + count + (state.hasMore ? 1 : 0) + (showIntro ? 1 : 0),
      findChildIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        final value = key.value;
        if (value == 'typing') return typing == 1 ? 0 : null;
        if (!value.startsWith('m:')) return null;
        return indexById[value.substring(2)];
      },
      itemBuilder: (context, rawIndex) {
        if (typing == 1 && rawIndex == 0) {
          return ThreadTypingRow(
            key: const ValueKey('typing'),
            label: typingLabel,
          );
        }
        final index = rawIndex - typing;
        if (index >= count) {
          if (showIntro) return ThreadIntro(conversation: conversation);
          return const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              ),
            ),
          );
        }

        final message = at(index)!;
        // Newest→oldest, so the *next* index is the earlier message.
        final earlier = at(index + 1);
        final later = at(index - 1);
        final needsStamp = threadNeedsStamp(message, earlier);
        final laterStamped = later != null && threadNeedsStamp(later, message);

        // Cụm: tin liền nhau cùng phía, cách nhau ≤ 5 phút, không mốc giờ
        // chen giữa (như Nhắn tin). Chỉ tin CUỐI cụm mang đuôi / avatar.
        final grouped =
            !needsStamp &&
            earlier != null &&
            threadSameCluster(earlier, message);
        final isLastInGroup =
            later == null || laterStamped || !threadSameCluster(message, later);

        return KeyedSubtree(
          key: ValueKey('m:${message.id}'),
          child: KeyedSubtree(
            key: keyForMessage(message.id),
            child: Column(
              // Without this the Column defaults to centre, which collapsed to
              // the bubble's own width and parked every message in the middle
              // of the screen — the side a message is on is the whole point of
              // a thread.
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (needsStamp) _DaySeparator(date: message.sentAt!),
                MessageBubble(
                  message: message,
                  showSender: isGroup && !message.isOutbound && !grouped,
                  groupedWithPrevious: grouped,
                  isLastInGroup: isLastInGroup,
                  isLatestOutbound: identical(message, statusMessage),
                  // 1-1 không có avatar nhỏ bên tin khách (duyệt 26/11/2026).
                  showAvatar: isGroup,
                  // Kênh không có đường gửi đi: gửi lại không bao giờ được.
                  onRetry:
                      message.status == DeliveryStatus.failed &&
                          !message.isChannelUnsupported
                      ? () => onRetry(message)
                      : null,
                  onDiscard: message.status == DeliveryStatus.failed
                      ? () => onDiscard(message)
                      : null,
                  onReply: () => onReply(message),
                  onPin: onPin == null ? null : () => onPin!(message),
                  onCreateTask: onCreateTask == null
                      ? null
                      : () => onCreateTask!(message),
                  onCreateOpportunity: onCreateOpportunity == null
                      ? null
                      : () => onCreateOpportunity!(message),
                  // Chỉ tin đã có id server: tin nháp chưa có gì để thả lên.
                  onReact:
                      onReact == null ||
                          message.isPending ||
                          message.isNote ||
                          message.id.isEmpty
                      ? null
                      : (emoji) => onReact!(message, emoji),
                  myUserId: myUserId,
                  myName: myName,
                  memberNames: memberNames,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Mốc giờ giữa luồng (như Nhắn tin app): tin đầu, sang ngày mới (giờ VN —
/// không theo ngày UTC hay múi máy, APP-I14), hoặc cách tin trước > 60 phút.
@visibleForTesting
bool threadNeedsStamp(Message message, Message? earlier) {
  final at = message.sentAt;
  if (at == null) return false;
  final before = earlier?.sentAt;
  if (before == null) return true;
  return VnTime.day(at) != VnTime.day(before) ||
      at.difference(before).inMinutes > 60;
}

/// Hai tin liền nhau cùng cụm: cùng phía và cách nhau ≤ 5 phút.
@visibleForTesting
bool threadSameCluster(Message earlier, Message later) {
  if (earlier.isOutbound != later.isOutbound) return false;
  final a = earlier.sentAt;
  final b = later.sentAt;
  if (a == null || b == null) return true;
  return b.difference(a).inMinutes.abs() <= 5;
}

class _DaySeparator extends StatelessWidget {
  const _DaySeparator({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // Mốc giờ trần, giữa: "09:40, Hôm nay". Cỡ 12 w500, chữ thường: mốc là
    // phụ, không to bằng tin. Lề trên 24 tách hẳn khỏi cụm trước; tin đầu cụm
    // sau đã tự cách 16.
    // Chữ phụ `muted` cả hai chế độ: #8A95A8 cũ chỉ 3,0:1 trên trắng (C1).
    final color = scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Center(
        child: Text(
          Formatters.threadStamp(date),
          style: OmniType.micro.copyWith(
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// Kênh của hội thoại không gửi tin đi được (`can_send:false` hoặc `text:
/// none`, vd TikTok): thay composer, cùng chỗ với [_ReadOnlyBar].
class _ChannelCannotSendBar extends StatelessWidget {
  const _ChannelCannotSendBar();

  @override
  Widget build(BuildContext context) => const _NoComposerBar(
    icon: LucideIcons.ban,
    text:
        'Kênh này chưa gửi tin được từ Hộp thư — hãy trả lời trên ứng dụng '
        'của kênh.',
  );
}

class _ReadOnlyBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) => const _NoComposerBar(
    icon: LucideIcons.lock,
    text: 'Bạn chỉ có quyền xem hội thoại này.',
  );
}

class _NoComposerBar extends StatelessWidget {
  const _NoComposerBar({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        // Chỗ ô soạn tin: nền đặc bo 16 (spec phong cách iOS §3.1 — kính chỉ
        // cho điều hướng).
        child: Container(
          decoration: BoxDecoration(
            color: OmniColors.byBrightness(
              context,
              OmniColors.card,
              scheme.surfaceContainerHigh,
            ),
            borderRadius: OmniRadius.xxlAll,
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: OmniIconSize.sm, color: scheme.onSurfaceVariant),
              const SizedBox(width: OmniSpacing.sm),
              Expanded(
                child: Text(
                  text,
                  style: OmniType.caption.copyWith(
                    color: scheme.onSurfaceVariant,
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
