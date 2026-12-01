import 'package:flutter/material.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/conversation.dart';

/// Một dòng hội thoại trong hộp thư (duyệt 26/11/2026, rà soát mục 9):
///
///   ● [avatar] Tên ............................ giờ
///              [OA] tin cuối ..................  [HT]
///
/// Bố cục, chấm chưa đọc và bấm giữ nằm ở [OmniConversationRow] (dùng chung
/// với Nhắn tin); ở đây chỉ còn phần riêng của hộp thư: nhãn kênh xám, ô người
/// phụ trách, giờ đỏ khi khẩn / quá hạn trả lời.
class ConversationRow extends StatelessWidget {
  const ConversationRow({
    super.key,
    required this.conversation,
    required this.onTap,
    this.onPeek,
    this.selected = false,
    this.selectionMode = false,
    this.draft,
  });

  /// Thời gian giữ để mở xem trước.
  static const peekDelay = OmniConversationRow.peekDelay;

  final Conversation conversation;
  final VoidCallback onTap;
  final VoidCallback? onPeek;
  final bool selected;
  final bool selectionMode;

  /// Nháp tôi đang soạn dở cho hội thoại này: dòng xem trước thành
  /// "Nháp: …" (như Nhắn tin).
  final String? draft;

  @override
  Widget build(BuildContext context) {
    final c = conversation;
    // Khẩn / quá hạn trả lời: giờ đổi sang đỏ "cần chú ý" thay cho chấm đỏ
    // giữa câu (duyệt 26/11/2026).
    final attention = c.urgent || c.breachesSla;
    final draft = this.draft?.trim() ?? '';
    final hasDraft = draft.isNotEmpty;
    return OmniConversationRow(
      title: c.title,
      preview: hasDraft ? draft.replaceAll(RegExp(r'\s+'), ' ') : c.lastMessage,
      draft: hasDraft,
      typing: !hasDraft && c.typing,
      stamp: Formatters.relative(c.lastMessageAt),
      leading: _Avatar(conversation: c),
      onTap: onTap,
      onPeek: onPeek,
      unread: c.isUnread,
      muted: c.isMuted,
      attention: attention,
      stampTooltip: attention
          ? (c.urgent
                ? 'Khẩn'
                : 'Quá hạn trả lời ${Formatters.duration(c.waiting!)}')
          : null,
      previewLeading: _ChannelTag(conversation: c),
      // Chỉ hiện người phụ trách khi ĐÃ gán; chưa gán không vẽ gì (bỏ vòng
      // "+" nét đứt — gán ở menu nhấn giữ).
      previewTrailing: _AssigneeBox.hasAssignee(c)
          ? _AssigneeBox(conversation: c)
          : null,
      selected: selected,
      selectionMode: selectionMode,
    );
  }
}

/// Nhãn kênh xám (duyệt 26/11/2026, rà soát mục 8): một kiểu cho mọi kênh —
/// nền `surfaceContainerHighest`, chữ `onSurfaceVariant` w600, bo 5. Kênh là
/// thông tin, không phải trạng thái, nên không tô màu theo kênh. Tên tài
/// khoản kênh ("Trung Nguyên") nằm ở dòng nguồn đầu màn hội thoại.
class _ChannelTag extends StatelessWidget {
  const _ChannelTag({required this.conversation});

  final Conversation conversation;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final account = conversation.sourceAccount;
    final kind = conversation.channel.sourceKind;
    return Semantics(
      label: account == null ? 'Kênh $kind' : 'Kênh $kind $account',
      // Nút riêng: InkWell của dòng không nuốt vào nhãn gộp.
      container: true,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          kind,
          maxLines: 1,
          // 12 là sàn cỡ chữ của app (OmniType.micro) — bản duyệt ghi 11.
          style: OmniType.micro.copyWith(
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
            height: 1.3,
          ),
        ),
      ),
    );
  }
}

/// Ô tròn 22 của người phụ trách (inbox-assignee-uiux.html, phương án B):
/// chữ tắt trên nền nhạt theo từng người. Chưa gán thì dòng không vẽ ô nào
/// (bỏ vòng nét đứt "+", duyệt 26/11/2026).
class _AssigneeBox extends StatelessWidget {
  const _AssigneeBox({required this.conversation});

  final Conversation conversation;

  static const double _size = 22;

  static bool hasAssignee(Conversation c) {
    final name = c.assigneeName;
    return !c.isUnassigned && name != null && name.trim().isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final name = conversation.assigneeName;
    if (name == null || !hasAssignee(conversation)) {
      return const SizedBox.shrink();
    }

    final dark = Theme.of(context).brightness == Brightness.dark;
    final tones = dark
        ? OmniColors.darkAssigneeTones
        : OmniColors.assigneeTones;
    // Màu cố định theo người: cùng người luôn cùng màu ở mọi dòng, mọi lần mở.
    final seed = conversation.assigneeId ?? name;
    final (bg, fg) =
        tones[seed.codeUnits.fold<int>(0, (a, c) => a + c) % tones.length];

    return Semantics(
      label: 'Phụ trách: $name',
      excludeSemantics: true,
      child: Container(
        key: const Key('assignee-chip'),
        width: _size,
        height: _size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Text(
          Formatters.initials(name),
          maxLines: 1,
          textScaler: TextScaler.noScaling,
          style: OmniType.micro.copyWith(
            fontWeight: FontWeight.w600,
            color: fg,
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// Avatar 38 bo 6, không huy hiệu kênh (kênh đã nằm ở dòng nguồn).
class _Avatar extends StatelessWidget {
  const _Avatar({required this.conversation});

  final Conversation conversation;

  @override
  Widget build(BuildContext context) {
    if (conversation.isGroup) {
      return OmniGroupAvatar(
        names: conversation.groupMembers.map((m) => m.name ?? '?').toList(),
        size: 38,
      );
    }
    return OmniAvatar(
      name: conversation.title,
      imageUrl: conversation.customerAvatar,
      size: 42,
      borderRadius: 999,
    );
  }
}
