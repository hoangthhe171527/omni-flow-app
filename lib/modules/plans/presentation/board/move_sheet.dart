import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../tasks/domain/task.dart';
import '../../application/plans_providers.dart';
import '../../domain/board_views.dart';

/// "Chuyển sang cột" (artifact viec-chuyen): một chạm thay kéo-thả. Chọn sẵn
/// nhóm kế tiếp còn vào được; nhóm có Cổng chất lượng mà việc chưa xong việc
/// con thì khoá kèm lý do; cột "Đã giao" khoá ("Tự chuyển khi giao đơn").
///
/// Trả id nhóm đích, null = đóng.
Future<String?> showBoardMoveSheet(
  BuildContext context, {
  required Task task,
  required BoardBuckets board,
}) => showOmniSheet<String>(
  context: context,
  builder: (_) => _MoveSheet(task: task, board: board),
);

class _MoveSheet extends StatefulWidget {
  const _MoveSheet({required this.task, required this.board});

  final Task task;
  final BoardBuckets board;

  @override
  State<_MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends State<_MoveSheet> {
  late String? _picked = _defaultTarget();

  int get _current => widget.board.buckets.indexWhere(
    (b) => b.any((t) => t.id == widget.task.id),
  );

  String? _lockReason(int i) {
    final s = widget.board.columns[i];
    if (s.isDelivered) return 'Tự chuyển khi giao đơn';
    if (s.id.isEmpty) return 'Kế hoạch chưa có nhóm việc';
    return qualityGateReason(s, widget.task);
  }

  /// Nhóm kế tiếp sau nhóm hiện tại còn vào được; hết thì nhóm đầu được.
  String? _defaultTarget() {
    final cols = widget.board.columns;
    final cur = _current;
    for (var i = cur + 1; i < cols.length; i++) {
      if (_lockReason(i) == null) return cols[i].id;
    }
    for (var i = 0; i < cols.length; i++) {
      if (i != cur && _lockReason(i) == null) return cols[i].id;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cols = widget.board.columns;
    final cur = _current;
    final pickedName = cols.where((c) => c.id == _picked).firstOrNull?.name;
    final scheme = Theme.of(context).colorScheme;

    return OmniSheetBody(
      semanticsLabel: 'Chuyển sang cột',
      header: OmniSheetHeader(
        title: 'Chuyển sang cột',
        subtitle: boardTitle(widget.task),
      ),
      footer: FilledButton(
        key: const Key('board-move-submit'),
        onPressed: _picked == null
            ? null
            : () => Navigator.of(context).pop(_picked),
        child: Text(
          pickedName == null ? 'Chuyển' : 'Chuyển sang $pickedName',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            for (var i = 0; i < cols.length; i++)
              () {
                final reason = i == cur ? null : _lockReason(i);
                final locked = reason != null;
                return OmniGroupRow(
                  key: ValueKey('board-move-to-${cols[i].id}'),
                  title: cols[i].name,
                  subtitle: i == cur
                      ? 'Đang ở đây'
                      : cols[i].isDelivered
                      ? reason
                      : null,
                  leading: locked
                      ? Icon(
                          LucideIcons.lock,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        )
                      : null,
                  value: cols[i].isDelivered
                      ? null
                      : '${widget.board.countOf(i)}',
                  selected: i == cur || cols[i].id == _picked,
                  chevron: false,
                  error: locked && !cols[i].isDelivered ? reason : null,
                  onTap: i == cur || locked
                      ? null
                      : () => setState(() => _picked = cols[i].id),
                );
              }(),
          ],
        ),
      ],
    );
  }
}

/// Mục của menu nhanh trên thẻ (artifact viec-the-nhanh; web `task-card.tsx`
/// menu: lên / xuống, chuyển cột, ghim).
enum BoardCardAction { open, move, up, down, pin }

/// Chạm giữ thẻ: Mở việc · Chuyển sang cột · Chuyển lên trên · Chuyển xuống
/// dưới · Ghim lên đầu cột (Bỏ ghim). Mục không làm được thì mờ; ghim chỉ khi
/// [canPin] (quản lý kế hoạch + khả năng `tasks.pin`).
Future<BoardCardAction?> showBoardCardMenu(
  BuildContext context, {
  required Rect anchor,
  required Task task,
  required String? nextSection,
  required bool canMove,
  required bool canUp,
  required bool canDown,
  required bool canPin,
}) => showOmniAnchoredMenu<BoardCardAction>(
  context: context,
  anchor: anchor,
  width: 248,
  menuKey: const Key('board-card-menu'),
  semanticsLabel: 'Tuỳ chọn việc',
  builder: (menu) {
    void pop(BoardCardAction a) => Navigator.of(menu).pop(a);
    final muted = Theme.of(menu).colorScheme.onSurfaceVariant;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        OmniAnchoredMenuItem(
          icon: LucideIcons.arrowRight,
          label: 'Mở việc',
          onTap: () => pop(BoardCardAction.open),
        ),
        if (canMove)
          OmniAnchoredMenuItem(
            icon: LucideIcons.squareKanban,
            label: 'Chuyển sang cột',
            divider: true,
            trailing: nextSection == null
                ? null
                : Text(
                    nextSection,
                    maxLines: 1,
                    style: TextStyle(color: muted),
                  ),
            onTap: () => pop(BoardCardAction.move),
          ),
        if (canMove) ...[
          OmniAnchoredMenuItem(
            icon: LucideIcons.arrowUp,
            label: 'Chuyển lên trên',
            divider: true,
            onTap: canUp ? () => pop(BoardCardAction.up) : null,
          ),
          OmniAnchoredMenuItem(
            icon: LucideIcons.arrowDown,
            label: 'Chuyển xuống dưới',
            onTap: canDown ? () => pop(BoardCardAction.down) : null,
          ),
        ],
        if (canPin)
          OmniAnchoredMenuItem(
            icon: task.isPinned ? LucideIcons.pinOff : LucideIcons.pin,
            label: task.isPinned ? 'Bỏ ghim' : 'Ghim lên đầu cột',
            divider: true,
            onTap: () => pop(BoardCardAction.pin),
          ),
      ],
    );
  },
);
