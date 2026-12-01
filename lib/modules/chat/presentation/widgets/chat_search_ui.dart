import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/chat_search_controller.dart';
import '../../domain/chat_format.dart';
import '../../domain/chat_models.dart';

/// Đầu màn khi tìm trong hội thoại (`.x-shead` + `.x-chips`): ô tìm + Huỷ,
/// rồi chip Ảnh · Tệp · Liên kết · Người gửi ▾.
class ChatSearchHeader extends StatelessWidget implements PreferredSizeWidget {
  const ChatSearchHeader({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    required this.onCancel,
    required this.kind,
    required this.onKind,
    required this.senderLabel,
    required this.onSender,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onCancel;
  final ChatSearchKind? kind;
  final ValueChanged<ChatSearchKind?> onKind;

  /// Tên người gửi đang lọc; null = chưa lọc.
  final String? senderLabel;
  final VoidCallback onSender;

  @override
  Size get preferredSize => const Size.fromHeight(104);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MediaQuery.withClampedTextScaling(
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
            child: Semantics(
              container: true,
              label: 'Tìm trong cuộc trò chuyện',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 4, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 38,
                            child: ValueListenableBuilder(
                              valueListenable: controller,
                              builder: (context, value, _) => TextField(
                                key: const Key('chat-search-field'),
                                controller: controller,
                                autofocus: true,
                                onChanged: onChanged,
                                onSubmitted: onSubmitted,
                                textInputAction: TextInputAction.search,
                                style: OmniType.body.copyWith(
                                  color: scheme.onSurface,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Tìm trong cuộc trò chuyện',
                                  isDense: true,
                                  filled: true,
                                  fillColor: scheme.surfaceContainerHighest,
                                  prefixIcon: Icon(
                                    LucideIcons.search,
                                    size: 18,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  prefixIconConstraints: const BoxConstraints(
                                    minWidth: 38,
                                  ),
                                  suffixIcon: value.text.isEmpty
                                      ? null
                                      : IconButton(
                                          tooltip: 'Xoá chữ',
                                          onPressed: () {
                                            controller.clear();
                                            onChanged('');
                                          },
                                          icon: Icon(
                                            LucideIcons.x,
                                            size: 16,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                  ),
                                  border: _noBorder,
                                  enabledBorder: _noBorder,
                                  focusedBorder: _noBorder,
                                  hintStyle: OmniType.body.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        TextButton(
                          key: const Key('chat-search-cancel'),
                          onPressed: onCancel,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(52, 44),
                          ),
                          child: const Text('Huỷ'),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 42,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      children: [
                        for (final k in ChatSearchKind.values) ...[
                          _SearchChip(
                            key: ValueKey('chat-search-kind-${k.key}'),
                            icon: switch (k) {
                              ChatSearchKind.image => LucideIcons.image,
                              ChatSearchKind.file => LucideIcons.file,
                              ChatSearchKind.link => LucideIcons.link,
                            },
                            label: k.label,
                            selected: kind == k,
                            onTap: () => onKind(kind == k ? null : k),
                          ),
                          const SizedBox(width: 8),
                        ],
                        _SearchChip(
                          key: const Key('chat-search-sender'),
                          label: senderLabel ?? 'Người gửi',
                          trailing: LucideIcons.chevronDown,
                          selected: senderLabel != null,
                          onTap: onSender,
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
    );
  }

  static final _noBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide.none,
  );
}

class _SearchChip extends StatelessWidget {
  const _SearchChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.trailing,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.surface : scheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? scheme.onSurface : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 5),
                ],
                Text(label, style: OmniType.chip.copyWith(color: fg)),
                if (trailing != null) ...[
                  const SizedBox(width: 3),
                  Icon(trailing, size: 16, color: fg),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Thanh đáy khi có kết quả (`.x-sbar`): ☰ danh sách · "1/12" + người gửi ·
/// giờ · ˄ cũ hơn · ˅ mới hơn.
class ChatSearchResultsBar extends StatelessWidget {
  const ChatSearchResultsBar({
    super.key,
    required this.index,
    required this.total,
    required this.more,
    required this.current,
    required this.onList,
    required this.onOlder,
    required this.onNewer,
    this.myId,
  });

  final int index;
  final int total;
  final bool more;
  final ChatMessage? current;
  final String? myId;
  final VoidCallback onList;
  final VoidCallback? onOlder;
  final VoidCallback? onNewer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final m = current;
    final who = m == null ? '' : (m.senderId == myId ? 'Bạn' : m.senderName);
    final when = m?.createdAt == null
        ? ''
        : ChatFormat.searchStamp(m!.createdAt!);
    Widget button(Key key, IconData icon, String tip, VoidCallback? onTap) =>
        IconButton(
          key: key,
          tooltip: tip,
          onPressed: onTap,
          icon: Icon(
            icon,
            size: 22,
            color: onTap == null ? scheme.outlineVariant : scheme.primary,
          ),
        );
    return Material(
      color: scheme.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: scheme.outlineVariant, width: .5),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                button(
                  const Key('chat-search-list'),
                  LucideIcons.list,
                  'Danh sách kết quả',
                  onList,
                ),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${index + 1}/$total${more ? '+' : ''}',
                          key: const Key('chat-search-count'),
                          style: OmniType.bodyStrong.copyWith(
                            color: scheme.onSurface,
                            fontFeatures: OmniType.tabular,
                          ),
                        ),
                        if (who.isNotEmpty)
                          Text(
                            [who, when].where((s) => s.isNotEmpty).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: OmniType.caption.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                button(
                  const Key('chat-search-older'),
                  LucideIcons.chevronUp,
                  'Kết quả cũ hơn',
                  onOlder,
                ),
                button(
                  const Key('chat-search-newer'),
                  LucideIcons.chevronDown,
                  'Kết quả mới hơn',
                  onNewer,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Chưa gõ: "Tin của" + người trong phòng (chạm = lọc người gửi), chú thích
/// gõ từ 2 chữ, không cần dấu.
class ChatSearchIdle extends StatelessWidget {
  const ChatSearchIdle({super.key, required this.people, required this.onPick});

  /// (id, tên hiện) — "Bạn" cho chính mình.
  final List<({String id, String name})> people;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const Key('chat-search-idle'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        OmniGroupSection(
          title: 'Tin của',
          footer: 'Gõ từ 2 chữ. Không cần dấu: “bua” ra “búa”.',
          children: [
            for (final p in people)
              OmniGroupRow(
                key: ValueKey('chat-search-person-${p.id}'),
                leading: OmniAvatar(name: p.name, size: 32, borderRadius: 999),
                title: p.name,
                onTap: () => onPick(p.id),
              ),
          ],
        ),
      ],
    );
  }
}

/// Khung xương 3 dòng khi đang tìm.
class ChatSearchLoading extends StatelessWidget {
  const ChatSearchLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const Key('chat-search-loading'),
      padding: const EdgeInsets.all(16),
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                const OmniSkeletonBox(width: 32, height: 32, radius: 16),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const OmniSkeletonBox(width: 120, height: 12),
                      const SizedBox(height: 6),
                      OmniSkeletonBox(height: 14, width: i == 1 ? 180 : null),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Danh sách mọi kết quả (nút ☰): chạm một dòng → trả chỉ số.
Future<int?> showChatSearchResults(
  BuildContext context, {
  required List<ChatMessage> results,
  required int current,
  String? myId,
}) {
  return showOmniSheet<int>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: OmniSheetHeader(title: 'Kết quả · ${results.length}'),
      children: [
        OmniGroupSection(
          children: [
            for (var i = 0; i < results.length; i++)
              OmniGroupRow(
                key: ValueKey('chat-search-hit-${results[i].id}'),
                leading: OmniAvatar(
                  name: results[i].senderName,
                  imageUrl: results[i].senderAvatar,
                  size: 32,
                  borderRadius: 999,
                ),
                title: results[i].senderId == myId
                    ? 'Bạn'
                    : results[i].senderName,
                subtitle:
                    results[i].snippet ?? ChatFormat.messagePreview(results[i]),
                value: results[i].createdAt == null
                    ? null
                    : ChatFormat.searchStamp(results[i].createdAt!),
                selected: i == current,
                onTap: () => Navigator.of(sheet).pop(i),
              ),
          ],
        ),
      ],
    ),
  );
}
