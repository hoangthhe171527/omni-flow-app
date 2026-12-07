import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../tasks/domain/task.dart';
import '../../application/plans_providers.dart';
import '../../domain/board_views.dart';
import 'board_common.dart';

/// Lịch › Dòng thời gian (artifact viec-gantt, web `project-timeline`): thanh
/// từ ngày bắt đầu tới hạn theo nhóm việc, vạch hôm nay, đỏ = trễ hạn, xanh lá
/// = xong. Cửa sổ Tuần · Tháng · Quý, ‹ › lùi / tới một cửa sổ. Chạm thanh để
/// sửa ngày (khi được sửa việc); việc chưa đặt lịch có nút "Đặt ngày".
class BoardTimelineView {
  const BoardTimelineView({
    required this.board,
    required this.zoom,
    required this.windowStart,
    required this.onZoom,
    required this.onShift,
    required this.onOpen,
    this.onSchedule,
    this.clock,
  });

  final BoardBuckets board;
  final BoardZoom zoom;
  final DateTime windowStart;
  final ValueChanged<BoardZoom> onZoom;

  /// −1 lùi, +1 tới một cửa sổ.
  final ValueChanged<int> onShift;
  final ValueChanged<Task> onOpen;

  /// null = không sửa ngày được (chỉ xem): chạm thanh mở việc.
  final ValueChanged<Task>? onSchedule;
  final DateTime? clock;

  List<Widget> slivers(BuildContext context) {
    final today = VnTime.today(clock);
    final unscheduled = [
      for (final b in board.buckets)
        for (final t in b)
          if (boardUnscheduled(t)) t,
    ];
    final sectionOf = <String, String>{
      for (var i = 0; i < board.columns.length; i++)
        for (final t in board.buckets[i]) t.id: board.columns[i].name,
    };
    final end = windowStart.add(Duration(days: zoom.days - 1));
    final scheme = Theme.of(context).colorScheme;

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
          child: Row(
            children: [
              IconButton(
                key: const Key('board-gantt-prev'),
                tooltip: 'Lùi',
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                padding: EdgeInsets.zero,
                onPressed: () => onShift(-1),
                icon: const Icon(LucideIcons.chevronLeft, size: 20),
              ),
              Expanded(
                child: Text(
                  '${Formatters.dayMonth(windowStart)} – '
                  '${Formatters.dayMonth(end)}',
                  key: const Key('board-gantt-range'),
                  style: OmniType.bodyStrong.copyWith(
                    color: scheme.onSurface,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
              ),
              IconButton(
                key: const Key('board-gantt-next'),
                tooltip: 'Tới',
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                padding: EdgeInsets.zero,
                onPressed: () => onShift(1),
                icon: const Icon(LucideIcons.chevronRight, size: 20),
              ),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Wrap(
          spacing: 8,
          children: [
            for (final z in BoardZoom.values)
              OmniChoicePill(
                key: ValueKey('board-gantt-zoom-${z.name}'),
                label: z.label,
                selected: z == zoom,
                onTap: () => onZoom(z),
              ),
          ],
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 10)),
      SliverToBoxAdapter(
        child: OmniCard(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
          child: _Chart(
            board: board,
            windowStart: windowStart,
            days: zoom.days,
            zoom: zoom,
            today: today,
            onTap: onSchedule ?? onOpen,
          ),
        ),
      ),
      if (unscheduled.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: BoardGroupTitle(
            title: 'Chưa đặt lịch',
            trailing: BoardCount(unscheduled.length),
          ),
        ),
        SliverToBoxAdapter(
          child: OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final t in unscheduled)
                OmniGroupRow(
                  key: ValueKey('board-gantt-unscheduled-${t.id}'),
                  title: boardTitle(t),
                  subtitle: sectionOf[t.id],
                  chevron: false,
                  onTap: () => onOpen(t),
                  trailing: onSchedule == null
                      ? null
                      : TextButton(
                          key: ValueKey('board-gantt-set-${t.id}'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(44, 44),
                          ),
                          onPressed: () => onSchedule!(t),
                          child: const Text('Đặt ngày'),
                        ),
                ),
            ],
          ),
        ),
      ],
      if (onSchedule != null)
        const SliverToBoxAdapter(
          child: BoardHint(
            text: 'Chạm thanh để sửa ngày bắt đầu, hạn; đỏ = trễ hạn',
          ),
        ),
    ];
  }
}

class _Chart extends StatelessWidget {
  const _Chart({
    required this.board,
    required this.windowStart,
    required this.days,
    required this.zoom,
    required this.today,
    required this.onTap,
  });

  final BoardBuckets board;
  final DateTime windowStart;
  final int days;
  final BoardZoom zoom;
  final DateTime today;
  final ValueChanged<Task> onTap;

  static const double _label = 104;
  static const double _row = 36;

  /// Mốc trên trục: mỗi ngày (Tuần), mỗi tuần (Tháng), mỗi 4 tuần (Quý).
  List<int> get _ticks => switch (zoom) {
    BoardZoom.week => [for (var d = 0; d < days; d++) d],
    BoardZoom.month => [for (var d = 0; d < days; d += 7) d],
    BoardZoom.quarter => [for (var d = 0; d < days; d += 28) d],
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final todayOffset = today.difference(windowStart).inDays;
    final hasToday = todayOffset >= 0 && todayOffset < days;

    return LayoutBuilder(
      builder: (context, box) {
        final track = box.maxWidth - _label;
        double x(num day) => _label + track * day / days;

        final rows = <Widget>[];
        for (var i = 0; i < board.columns.length; i++) {
          final scheduled = [
            for (final t in board.buckets[i])
              if (!boardUnscheduled(t)) t,
          ];
          if (scheduled.isEmpty) continue;
          rows.add(
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              child: Text(
                board.columns[i].name,
                style: OmniType.micro.copyWith(
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
          for (final t in scheduled) {
            final bar = boardBar(t, windowStart, days);
            final late = isBoardOverdue(t, today);
            final color = t.isDone
                ? OmniColors.successMarkOf(context)
                : late
                ? OmniColors.dangerTextOf(context)
                : scheme.primary;
            rows.add(
              Semantics(
                button: true,
                label: [
                  boardTitle(t),
                  if (t.startDate case final s?)
                    'bắt đầu ${Formatters.dayMonth(s)}',
                  if (t.dueDate case final d?) 'hạn ${Formatters.dayMonth(d)}',
                  if (late) 'trễ hạn',
                  if (t.isDone) 'đã xong',
                ].join(', '),
                excludeSemantics: true,
                child: InkWell(
                  key: ValueKey('board-gantt-bar-${t.id}'),
                  onTap: () => onTap(t),
                  child: SizedBox(
                    height: _row,
                    child: Stack(
                      children: [
                        Positioned(
                          left: 0,
                          width: _label - 8,
                          top: 0,
                          bottom: 0,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              boardShortTitle(t),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: OmniType.caption.copyWith(
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                        if (bar != null)
                          Positioned(
                            left: _label + track * bar.left,
                            width: (track * bar.width).clamp(6.0, track),
                            top: 10,
                            height: _row - 20,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: color.withValues(
                                  alpha: t.isDone ? .55 : .85,
                                ),
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }
        }

        return Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 18,
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        top: 0,
                        child: Text(
                          'Việc',
                          style: OmniType.micro.copyWith(color: muted),
                        ),
                      ),
                      for (final d in _ticks)
                        Positioned(
                          left: x(d),
                          top: 0,
                          child: Text(
                            zoom == BoardZoom.week
                                ? '${windowStart.add(Duration(days: d)).day}'
                                : Formatters.dayMonth(
                                    windowStart.add(Duration(days: d)),
                                  ),
                            style: OmniType.micro.copyWith(
                              color: muted,
                              fontFeatures: OmniType.tabular,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Không có việc nào có ngày.',
                      textAlign: TextAlign.center,
                      style: OmniType.body.copyWith(color: muted),
                    ),
                  )
                else
                  ...rows,
              ],
            ),
            if (hasToday)
              Positioned(
                key: const Key('board-gantt-today'),
                left: x(todayOffset + .5),
                top: 18,
                bottom: 0,
                width: 1.5,
                child: IgnorePointer(
                  child: ColoredBox(color: OmniColors.dangerTextOf(context)),
                ),
              ),
          ],
        );
      },
    );
  }
}
