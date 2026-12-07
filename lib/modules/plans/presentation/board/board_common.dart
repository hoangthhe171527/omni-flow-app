import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../tasks/domain/task.dart';
import '../../domain/board_filter.dart';

/// Tông nhãn trạng thái việc (artifact viec-bang-bieu, viec-lich): Cần làm
/// xám, Đang làm vàng, Chờ phản hồi xanh, Hoàn thành xanh lá.
OmniTone boardStatusTone(String status) => switch (status) {
  'doing' => OmniTone.warning,
  'waiting' => OmniTone.info,
  'done' => OmniTone.success,
  _ => OmniTone.neutral,
};

/// Nhãn trạng thái của một việc.
class BoardStatusLabel extends StatelessWidget {
  const BoardStatusLabel({super.key, required this.task});

  final Task task;

  @override
  Widget build(BuildContext context) => OmniStatusLabel(
    label: boardStatusLabel(task.status),
    tone: boardStatusTone(task.status),
  );
}

/// Nút chữ cuối thẻ (`.mvb` của artifact): "Chuyển sang ›", "Giao cho ›".
/// Vùng chạm cao 44, chữ một dòng.
class BoardCardButton extends StatelessWidget {
  const BoardCardButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.semanticsLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: semanticsLabel ?? label,
      excludeSemantics: true,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.only(left: 12, right: 6),
          backgroundColor: scheme.primary.withValues(alpha: .1),
          foregroundColor: scheme.primary,
          shape: const StadiumBorder(),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: OmniType.chip.copyWith(fontWeight: FontWeight.w600),
            ),
            const Icon(LucideIcons.chevronRight, size: 16),
          ],
        ),
      ),
    );
  }
}

/// Đầu một nhóm trong danh sách (tên trái, số phải) — `.hdr2` của artifact.
class BoardGroupTitle extends StatelessWidget {
  const BoardGroupTitle({
    super.key,
    required this.title,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(4, 16, 4, 8),
  });

  final String title;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: OmniType.bodyStrong.copyWith(color: scheme.onSurface),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Số đếm xám bên phải đầu nhóm.
class BoardCount extends StatelessWidget {
  const BoardCount(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Text(
    '$count',
    style: OmniType.body.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: OmniType.tabular,
    ),
  );
}

/// Dòng ghi chú xám có icon (`.lockline` của artifact).
class BoardHint extends StatelessWidget {
  const BoardHint({
    super.key,
    required this.text,
    this.icon = LucideIcons.info,
  });

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 14, color: muted),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: OmniType.caption.copyWith(color: muted)),
          ),
        ],
      ),
    );
  }
}

/// Khung của [context] trên màn (neo menu nổi); null khi chưa dựng.
Rect? boardAnchorOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}
