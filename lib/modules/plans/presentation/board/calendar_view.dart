import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../tasks/domain/task.dart';
import '../../domain/board_views.dart';
import 'board_common.dart';

const _weekdays = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
const _dayNames = [
  'Thứ Hai',
  'Thứ Ba',
  'Thứ Tư',
  'Thứ Năm',
  'Thứ Sáu',
  'Thứ Bảy',
  'Chủ nhật',
];

/// "Thứ Bảy, 12/12".
String boardDayTitle(DateTime day) =>
    '${_dayNames[day.weekday - 1]}, ${Formatters.dayMonth(day)}';

/// Lịch › Lịch tháng (artifact viec-lich, web `CalendarView`): lưới tháng có
/// chấm ở ngày có việc (đỏ = có việc trễ), hôm nay viền, ngày đang chọn tô
/// đặc; dưới lưới là việc của ngày đang chọn. Ngày của việc = hạn, không có
/// thì ngày bắt đầu (như web).
class BoardCalendarView {
  const BoardCalendarView({
    required this.tasks,
    required this.month,
    required this.day,
    required this.onMonth,
    required this.onDay,
    required this.onOpen,
    required this.sectionNames,
    this.clock,
  });

  final List<Task> tasks;

  /// Ngày 1 của tháng đang xem (giờ VN, UTC).
  final DateTime month;
  final DateTime day;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<Task> onOpen;
  final Map<String, String> sectionNames;
  final DateTime? clock;

  List<Widget> slivers(BuildContext context) {
    final today = VnTime.today(clock);
    final byDay = <DateTime, List<Task>>{};
    for (final t in tasks) {
      final d = boardCalendarDay(t);
      if (d != null) (byDay[d] ??= []).add(t);
    }
    final dayTasks = byDay[day] ?? const <Task>[];
    final scheme = Theme.of(context).colorScheme;

    return [
      SliverToBoxAdapter(
        child: BoardGroupTitle(
          title: 'Tháng ${month.month}, ${month.year}',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _NavButton(
                key: const Key('board-cal-prev'),
                icon: LucideIcons.chevronLeft,
                label: 'Tháng trước',
                onTap: () => onMonth(DateTime.utc(month.year, month.month - 1)),
              ),
              TextButton(
                key: const Key('board-cal-today'),
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                onPressed: () {
                  onMonth(DateTime.utc(today.year, today.month));
                  onDay(today);
                },
                child: const Text('Hôm nay'),
              ),
              _NavButton(
                key: const Key('board-cal-next'),
                icon: LucideIcons.chevronRight,
                label: 'Tháng sau',
                onTap: () => onMonth(DateTime.utc(month.year, month.month + 1)),
              ),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: OmniCard(
          padding: const EdgeInsets.all(8),
          child: _MonthGrid(
            month: month,
            today: today,
            selected: day,
            byDay: byDay,
            onDay: onDay,
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: BoardGroupTitle(
          key: const Key('board-cal-day-title'),
          title: '${boardDayTitle(day)} · ${dayTasks.length} việc',
        ),
      ),
      if (dayTasks.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Không có việc nào trong ngày.',
              textAlign: TextAlign.center,
              style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        )
      else
        SliverToBoxAdapter(
          child: OmniGroupSection(
            children: [
              for (final t in dayTasks)
                OmniGroupRow(
                  key: ValueKey('board-cal-row-${t.id}'),
                  icon: LucideIcons.squareKanban,
                  title: boardTitle(t),
                  subtitle: [
                    ?sectionNames[t.sectionId],
                    if (t.assigneeNames.isNotEmpty) t.assigneeNames.join(', '),
                  ].join(' · '),
                  trailing: BoardStatusLabel(task: t),
                  chevron: false,
                  onTap: () => onOpen(t),
                ),
            ],
          ),
        ),
    ];
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: EdgeInsets.zero,
    onPressed: onTap,
    icon: Icon(icon, size: OmniIconSize.md),
  );
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.today,
    required this.selected,
    required this.byDay,
    required this.onDay,
  });

  final DateTime month;
  final DateTime today;
  final DateTime selected;
  final Map<DateTime, List<Task>> byDay;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = boardMonday(month);
    final last = DateTime.utc(month.year, month.month + 1, 0);
    final weeks = (last.difference(first).inDays ~/ 7) + 1;

    Widget cell(DateTime d) {
      final inMonth = d.month == month.month;
      final isSel = d == selected;
      final isToday = d == today;
      final list = byDay[d] ?? const <Task>[];
      final late = list.any((t) => isBoardOverdue(t, today));
      final fg = isSel
          ? Colors.white
          : inMonth
          ? scheme.onSurface
          : scheme.onSurfaceVariant;
      return Expanded(
        child: Semantics(
          button: true,
          selected: isSel,
          label: [
            boardDayTitle(d),
            if (isToday) 'hôm nay',
            if (list.isNotEmpty) '${list.length} việc',
            if (late) 'có việc trễ',
          ].join(', '),
          excludeSemantics: true,
          child: InkWell(
            key: ValueKey('board-cal-day-${d.month}-${d.day}'),
            onTap: () => onDay(d),
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              height: 48,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSel ? OmniColors.primaryFillOf(context) : null,
                      border: isToday && !isSel
                          ? Border.all(color: scheme.primary, width: 1.5)
                          : null,
                    ),
                    child: Text(
                      '${d.day}',
                      style: OmniType.bodySm.copyWith(
                        color: fg,
                        fontWeight: isSel || isToday
                            ? FontWeight.w600
                            : FontWeight.w400,
                        fontFeatures: OmniType.tabular,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  SizedBox(
                    height: 5,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var k = 0; k < list.length.clamp(0, 3); k++) ...[
                          if (k > 0) const SizedBox(width: 3),
                          Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: late && k == 0
                                  ? OmniColors.dangerTextOf(context)
                                  : scheme.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (final w in _weekdays)
              Expanded(
                child: Text(
                  w,
                  textAlign: TextAlign.center,
                  style: OmniType.micro.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var w = 0; w < weeks; w++)
          Row(
            children: [
              for (var d = 0; d < 7; d++)
                cell(
                  DateTime.utc(first.year, first.month, first.day + w * 7 + d),
                ),
            ],
          ),
      ],
    );
  }
}
