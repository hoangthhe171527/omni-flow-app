import 'package:flutter/material.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../tasks/domain/task.dart';
import '../../application/plans_providers.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/board_filter.dart';
import '../../domain/board_views.dart';
import 'board_common.dart';

/// Bảng › Xếp thẻ theo Bảng biểu (artifact viec-bang-bieu, web `TableView`):
/// nhóm theo nhóm việc; cột Phụ trách · Ưu tiên · Hạn · Tiến độ thành dòng
/// phụ, Trạng thái là nhãn bên phải. Sắp xếp ở góc phải thanh trên.
class BoardTableView {
  const BoardTableView({
    required this.board,
    required this.sort,
    required this.onOpen,
    this.clock,
  });

  final BoardBuckets board;
  final BoardSort sort;
  final ValueChanged<Task> onOpen;
  final DateTime? clock;

  List<Widget> slivers(BuildContext context) {
    final today = VnTime.today(clock);
    return [
      for (var i = 0; i < board.columns.length; i++)
        if (board.buckets[i].isNotEmpty) ...[
          SliverToBoxAdapter(
            child: BoardGroupTitle(
              key: ValueKey('board-table-group-${board.columns[i].id}'),
              title: board.columns[i].name,
              trailing: BoardCount(board.buckets[i].length),
            ),
          ),
          SliverToBoxAdapter(
            child: OmniGroupSection(
              dividerIndent: 16,
              children: [
                for (final t in boardSorted(board.buckets[i], sort))
                  _TableRow(
                    key: ValueKey('board-table-row-${t.id}'),
                    task: t,
                    today: today,
                    onTap: () => onOpen(t),
                  ),
              ],
            ),
          ),
        ],
    ];
  }
}

/// Một dòng Bảng biểu: tên (2 dòng) + nhãn trạng thái; dòng phụ "HN, TU ·
/// Cao · 06/12 · 7/10", hạn trễ tô đỏ.
class _TableRow extends StatelessWidget {
  const _TableRow({
    super.key,
    required this.task,
    required this.today,
    required this.onTap,
  });

  final Task task;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = task;
    final scheme = Theme.of(context).colorScheme;
    final late = isBoardOverdue(t, today);
    final who = t.assigneeNames.isEmpty
        ? 'Chưa giao'
        : t.assigneeNames.map(Formatters.initials).join(', ');
    final due = t.dueDate == null ? null : Formatters.dayMonth(t.dueDate!);
    final parts = <InlineSpan>[
      TextSpan(text: '$who · ${boardPriorityLabel(t.priority)}'),
      if (due != null) ...[
        const TextSpan(text: ' · '),
        TextSpan(
          text: due,
          style: late
              ? TextStyle(
                  color: OmniColors.dangerTextOf(context),
                  fontWeight: FontWeight.w600,
                )
              : null,
        ),
      ],
      if (t.hasSubtasks) TextSpan(text: ' · ${t.doneCount}/${t.totalCount}'),
    ];
    return Semantics(
      button: true,
      label: [
        boardTitle(t),
        boardStatusLabel(t.status),
        who,
        boardPriorityLabel(t.priority),
        if (due != null) late ? 'hạn $due, đã trễ' : 'hạn $due',
        if (t.hasSubtasks) '${t.doneCount} trên ${t.totalCount} việc con',
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        boardTitle(t),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: OmniType.body.copyWith(
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(children: parts),
                        style: OmniType.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontFeatures: OmniType.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                BoardStatusLabel(task: t),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
