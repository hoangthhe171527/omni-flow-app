import 'package:flutter/material.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../tasks/domain/task.dart';
import '../../domain/board_views.dart';
import '../widgets/board_task_card.dart';
import 'board_common.dart';

/// Bảng › Xếp thẻ theo Theo người (artifact viec-theo-nguoi, web `UserView`):
/// dải người như dải nhóm việc (avatar, tên, số việc), "Chưa giao" là một mục
/// riêng; chỉ hiện thẻ của người đang chọn; nút "Giao cho ›" giao lại.
class BoardPeopleView {
  const BoardPeopleView({
    required this.tasks,
    required this.selectedId,
    required this.onSelect,
    required this.onOpen,
    required this.canComplete,
    this.onAssign,
  });

  /// Việc đã lọc.
  final List<Task> tasks;

  /// Người đang chọn (null = người đầu dải).
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final ValueChanged<Task> onOpen;
  final bool canComplete;

  /// null = không giao lại được.
  final ValueChanged<Task>? onAssign;

  List<BoardPersonCount> get people => boardPeople(tasks);

  String? effectiveId(List<BoardPersonCount> people) {
    if (people.isEmpty) return null;
    if (people.any((p) => p.id == selectedId)) return selectedId;
    return people.first.id;
  }

  Widget strip() {
    final list = people;
    final current = effectiveId(list);
    return OmniPillFilter(
      key: const Key('board-people-strip'),
      semanticsLabel: 'Người phụ trách',
      padding: EdgeInsets.zero,
      index: list.indexWhere((p) => p.id == current).clamp(0, list.length),
      onChanged: (i) => onSelect(list[i].id),
      items: [
        for (final p in list)
          OmniPillFilterItem(
            p.name,
            key: ValueKey('board-person-${p.id}'),
            tally: p.count,
            leading: p.id.isEmpty ? null : OmniAvatar(name: p.name, size: 24),
          ),
      ],
    );
  }

  List<Widget> slivers(BuildContext context) {
    final list = people;
    final id = effectiveId(list);
    if (id == null) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Chưa có việc.',
              textAlign: TextAlign.center,
              style: OmniType.body.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ];
    }
    final mine = boardTasksOf(tasks, id);
    return [
      const SliverToBoxAdapter(child: SizedBox(height: 8)),
      SliverList.separated(
        itemCount: mine.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          final t = mine[i];
          return BoardTaskCard(
            key: ValueKey('board-person-card-${t.id}'),
            task: t,
            rise: false,
            canComplete: canComplete,
            onTap: () => onOpen(t),
            action: onAssign == null || t.isLocked
                ? null
                : BoardCardButton(
                    key: ValueKey('board-assign-${t.id}'),
                    label: 'Giao cho',
                    semanticsLabel: 'Giao ${boardTitle(t)} cho người khác',
                    onPressed: () => onAssign!(t),
                  ),
          );
        },
      ),
    ];
  }
}
