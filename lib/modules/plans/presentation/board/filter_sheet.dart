import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../tasks/application/tasks_providers.dart';
import '../../../tasks/domain/task.dart';
import '../../../team/team.dart';
import '../../domain/board_filter.dart';

/// Bộ lọc của bảng (artifact viec-loc, web `TaskFilterPanel` + lọc Khách):
/// Từ khoá, Đến hạn, Người phụ trách, Ưu tiên, Trạng thái, Nhãn màu, Khách
/// (bảng có cây), Lưu trữ; nút đáy "Xem n việc". Trả bộ lọc mới, null = đóng.
///
/// [tasks] là việc đang nạp (phạm vi lưu trữ hiện tại) — để đếm trước và lấy
/// tên người / khách; đổi phạm vi lưu trữ thì chưa đếm được trước.
Future<BoardFilter?> showBoardFilterSheet(
  BuildContext context, {
  required BoardFilter current,
  required List<Task> tasks,
}) => showOmniSheet<BoardFilter>(
  context: context,
  builder: (_) => _FilterSheet(current: current, tasks: tasks),
);

class _FilterSheet extends ConsumerStatefulWidget {
  const _FilterSheet({required this.current, required this.tasks});

  final BoardFilter current;
  final List<Task> tasks;

  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  late BoardFilter _f = widget.current;

  /// Người: thành viên công ty + người đang có việc trên bảng, theo tên.
  Map<String, String> _people() {
    final out = <String, String>{};
    for (final t in widget.tasks) {
      for (var i = 0; i < t.assigneeIds.length; i++) {
        out.putIfAbsent(
          t.assigneeIds[i],
          () => i < t.assigneeNames.length
              ? t.assigneeNames[i]
              : t.assigneeIds[i],
        );
      }
    }
    for (final m
        in ref.watch(teamMembersProvider).valueOrNull ?? const <TeamMember>[]) {
      out.putIfAbsent(m.userId, () => m.name);
    }
    final sorted = out.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    return {
      BoardFilter.unassignedKey: 'Chưa giao',
      for (final e in sorted) e.key: e.value,
    };
  }

  String _summary(Set<String> picked, Map<String, String> names) =>
      picked.isEmpty
      ? 'Tất cả'
      : [for (final k in picked) names[k] ?? k].join(', ');

  Future<void> _pickMany(
    String title,
    Map<String, String> options,
    Set<String> current,
    void Function(Set<String>) onDone,
  ) async {
    final picked = await showOmniSheet<Set<String>>(
      context: context,
      builder: (_) =>
          _MultiPick(title: title, options: options, current: current),
    );
    if (picked != null && mounted) setState(() => onDone(picked));
  }

  Future<void> _pickCustomer(List<({String id, String name})> customers) async {
    final picked = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Khách'),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              OmniGroupRow(
                title: 'Tất cả',
                selected: _f.customerId == null,
                onTap: () => Navigator.of(sheet).pop(''),
              ),
              for (final c in customers)
                OmniGroupRow(
                  key: ValueKey('board-filter-customer-${c.id}'),
                  title: c.name,
                  selected: _f.customerId == c.id,
                  onTap: () => Navigator.of(sheet).pop(c.id),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    setState(
      () => _f = picked.isEmpty
          ? _f.copyWith(clearCustomer: true)
          : _f.copyWith(customerId: picked),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final people = _people();
    final labels = ref.watch(taskLabelsProvider).valueOrNull ?? const [];
    final labelNames = {for (final l in labels) l.code: l.label};
    final customers = boardCustomers(widget.tasks);
    final sameScope = _f.archive == widget.current.archive;
    final count = sameScope ? _f.apply(widget.tasks).length : null;

    return OmniSheetBody(
      semanticsLabel: 'Bộ lọc',
      header: OmniSheetHeader(
        title: 'Bộ lọc',
        trailing: OmniSheetTextAction(
          key: const Key('board-filter-clear'),
          label: 'Xoá lọc',
          onPressed: _f.isEmpty
              ? null
              : () => setState(() => _f = BoardFilter.empty),
        ),
      ),
      footer: FilledButton(
        key: const Key('board-filter-apply'),
        onPressed: () => Navigator.of(context).pop(_f),
        child: Text(count == null ? 'Xem việc' : 'Xem $count việc'),
      ),
      children: [
        OmniSearchField(
          key: const Key('board-filter-query'),
          hint: 'Từ khoá',
          value: _f.query,
          debounce: Duration.zero,
          onChanged: (v) => setState(() => _f = _f.copyWith(query: v)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Text(
            'Đến hạn',
            style: OmniType.bodyStrong.copyWith(color: scheme.onSurface),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in BoardDuePreset.values)
              OmniChoicePill(
                key: ValueKey('board-filter-due-${p.name}'),
                label: p.label,
                selected: _f.due == p,
                onTap: () => setState(() => _f = _f.copyWith(due: p)),
              ),
          ],
        ),
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniGroupRow(
              key: const Key('board-filter-people'),
              title: 'Người phụ trách',
              value: _summary(_f.assignees, people),
              onTap: () => _pickMany(
                'Người phụ trách',
                people,
                _f.assignees,
                (v) => _f = _f.copyWith(assignees: v),
              ),
            ),
            OmniGroupRow(
              key: const Key('board-filter-priority'),
              title: 'Ưu tiên',
              value: _summary(_f.priorities, boardPriorityLabels),
              onTap: () => _pickMany(
                'Ưu tiên',
                boardPriorityLabels,
                _f.priorities,
                (v) => _f = _f.copyWith(priorities: v),
              ),
            ),
            OmniGroupRow(
              key: const Key('board-filter-status'),
              title: 'Trạng thái',
              value: _summary(_f.statuses, boardStatusLabels),
              onTap: () => _pickMany(
                'Trạng thái',
                boardStatusLabels,
                _f.statuses,
                (v) => _f = _f.copyWith(statuses: v),
              ),
            ),
            if (labels.isNotEmpty)
              OmniGroupRow(
                key: const Key('board-filter-labels'),
                title: 'Nhãn màu',
                value: _summary(_f.labels, labelNames),
                onTap: () => _pickMany(
                  'Nhãn màu',
                  labelNames,
                  _f.labels,
                  (v) => _f = _f.copyWith(labels: v),
                ),
              ),
            if (customers.isNotEmpty)
              OmniGroupRow(
                key: const Key('board-filter-customer'),
                title: 'Khách',
                value:
                    customers
                        .where((c) => c.id == _f.customerId)
                        .firstOrNull
                        ?.name ??
                    'Tất cả',
                onTap: () => _pickCustomer(customers),
              ),
          ],
        ),
        OmniSegmented(
          key: const Key('board-filter-archive'),
          labels: [for (final a in BoardArchive.values) a.label],
          index: _f.archive.index,
          onChanged: (i) =>
              setState(() => _f = _f.copyWith(archive: BoardArchive.values[i])),
        ),
      ],
    );
  }
}

/// Chọn nhiều giá trị của một mặt lọc; "Xong" trả tập đã chọn.
class _MultiPick extends StatefulWidget {
  const _MultiPick({
    required this.title,
    required this.options,
    required this.current,
  });

  final String title;
  final Map<String, String> options;
  final Set<String> current;

  @override
  State<_MultiPick> createState() => _MultiPickState();
}

class _MultiPickState extends State<_MultiPick> {
  late final Set<String> _picked = {...widget.current};

  @override
  Widget build(BuildContext context) => OmniSheetBody(
    semanticsLabel: widget.title,
    header: OmniSheetHeader(
      title: widget.title,
      trailing: OmniSheetTextAction(
        key: const Key('board-filter-pick-done'),
        label: 'Xong',
        strong: true,
        onPressed: () => Navigator.of(context).pop(_picked),
      ),
    ),
    children: [
      OmniGroupSection(
        dividerIndent: 16,
        children: [
          OmniGroupRow(
            title: 'Tất cả',
            selected: _picked.isEmpty,
            onTap: () => setState(_picked.clear),
          ),
          for (final e in widget.options.entries)
            OmniGroupRow(
              key: ValueKey('board-filter-pick-${e.key}'),
              title: e.value,
              selected: _picked.contains(e.key),
              onTap: () => setState(() {
                if (!_picked.remove(e.key)) _picked.add(e.key);
              }),
            ),
        ],
      ),
    ],
  );
}
