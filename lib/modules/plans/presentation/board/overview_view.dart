import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/board_filter.dart';
import '../../domain/board_views.dart';
import 'board_common.dart';

/// Phân đoạn Tổng quan (artifact viec-tong-quan, web `DashboardView`): 4 ô số,
/// vòng tiến độ tổng, phân bổ trạng thái, tiến độ theo nhóm, tải công việc
/// theo thành viên; cuối là "Tệp đính kèm" gom từ mọi việc của kế hoạch.
/// Tính tại máy trên tập việc đã lọc.
class BoardOverviewView {
  const BoardOverviewView({
    required this.stats,
    required this.fileCount,
    required this.onFiles,
  });

  final BoardOverview stats;
  final int fileCount;
  final VoidCallback onFiles;

  List<Widget> slivers(BuildContext context) {
    final s = stats;
    final scheme = Theme.of(context).colorScheme;
    final danger = OmniColors.dangerTextOf(context);

    Color statusColor(String status) => switch (status) {
      'doing' => OmniColors.warningMarkOf(context),
      'waiting' => scheme.primary,
      'done' => OmniColors.successMarkOf(context),
      _ => scheme.onSurfaceVariant,
    };

    Widget tile(String key, String label, int value, {Color? tone}) => Expanded(
      child: OmniStatTile(
        key: ValueKey('board-ov-$key'),
        label: label,
        value: '$value',
        tone: tone,
      ),
    );

    Widget block(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: OmniGroupSection.gap),
      child: OmniCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: OmniType.bodyStrong.copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );

    return [
      SliverToBoxAdapter(
        child: Column(
          children: [
            Row(
              children: [
                tile('total', 'Tổng việc', s.total),
                const SizedBox(width: 10),
                tile('open', 'Đang mở', s.open),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                tile(
                  'overdue',
                  'Quá hạn',
                  s.overdue,
                  tone: s.overdue > 0 ? danger : null,
                ),
                const SizedBox(width: 10),
                tile('done', 'Hoàn thành', s.done),
              ],
            ),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: block('Tiến độ tổng', [
          Row(
            children: [
              OmniProgressRing(
                percent: s.percent,
                color: scheme.primary,
                size: 96,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${s.done} / ${s.total}',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                          const TextSpan(text: ' việc hoàn thành'),
                        ],
                      ),
                      style: OmniType.body.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (s.overdue > 0)
                      Text(
                        '${s.overdue} việc quá hạn',
                        style: OmniType.body.copyWith(color: danger),
                      ),
                    Text(
                      '${s.open} việc đang mở',
                      style: OmniType.body.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ]),
      ),
      SliverToBoxAdapter(
        child: block('Phân bổ trạng thái', [
          for (final status in boardStatusOrder)
            _BarRow(
              key: ValueKey('board-ov-status-$status'),
              label: boardStatusLabel(status),
              value: s.total == 0 ? 0 : (s.byStatus[status] ?? 0) / s.total,
              trailing: '${s.byStatus[status] ?? 0}',
              color: statusColor(status),
            ),
        ]),
      ),
      if (s.bySection.isNotEmpty)
        SliverToBoxAdapter(
          child: block('Tiến độ theo nhóm', [
            for (final g in s.bySection)
              _BarRow(
                label: g.name,
                value: g.total == 0 ? 0 : g.done / g.total,
                trailing: '${g.done}/${g.total}',
              ),
          ]),
        ),
      SliverToBoxAdapter(
        child: block('Tải công việc theo thành viên', [
          if (s.byMember.isEmpty)
            Text(
              'Chưa có việc nào được giao.',
              style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
            ),
          for (final m in s.byMember)
            _BarRow(
              label: m.name,
              value: m.total == 0 ? 0 : m.done / m.total,
              trailing: '${m.done}/${m.total}',
            ),
        ]),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      SliverToBoxAdapter(
        child: OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const Key('board-ov-files'),
              icon: LucideIcons.paperclip,
              title: 'Tệp đính kèm',
              subtitle: 'Gom từ mọi việc của kế hoạch',
              value: '$fileCount',
              onTap: onFiles,
            ),
          ],
        ),
      ),
      const SliverToBoxAdapter(
        child: BoardHint(text: 'Số liệu theo bộ lọc đang áp trên bảng.'),
      ),
    ];
  }
}

/// `.hbr`: tên (≤ 2 dòng) · vạch · số.
class _BarRow extends StatelessWidget {
  const _BarRow({
    super.key,
    required this.label,
    required this.value,
    required this.trailing,
    this.color,
  });

  final String label;
  final double value;
  final String trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 34),
      child: Row(
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: OmniType.caption.copyWith(color: scheme.onSurface),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OmniProgressBar(value: value.clamp(0, 1), color: color),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40),
            child: Text(
              trailing,
              textAlign: TextAlign.right,
              style: OmniType.caption.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: OmniType.tabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
