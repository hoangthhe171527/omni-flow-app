import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kpi_providers.dart';
import '../application/kpi_settings.dart';
import '../domain/kpi_config.dart';
import '../domain/kpi_format.dart';
import '../domain/kpi_models.dart';
import '../routes.dart';
import 'widgets/kpi_ui.dart';

/// Công việc › Cài đặt › KPI đội thợ (artifact tách hoa hồng/KPI/phụ cấp,
/// duyệt 10/12/2026 — màn `cv`; web `workshop-kpi-section.tsx`): chỉ tiêu KPI
/// có mục tiêu nguồn `tasks` của tháng — nhóm thợ trước, rồi người. Chạm một
/// dòng để sửa (quyền `kpi.manage`); "Giao KPI đội thợ" áp mẫu cho tháng.
/// Ẩn hẳn khi KPI tắt hoặc không có quyền xem.
class WorkshopKpiSection extends ConsumerStatefulWidget {
  const WorkshopKpiSection({super.key});

  @override
  ConsumerState<WorkshopKpiSection> createState() => _WorkshopKpiSectionState();
}

class _WorkshopKpiSectionState extends ConsumerState<WorkshopKpiSection> {
  String? _period;

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(kpiAccessProvider);
    if (!access.read) return const SizedBox.shrink();
    final now = ref.watch(kpiThisMonthProvider);
    final period = _period ?? now;
    final rows = ref.watch(workshopRowsProvider(period));
    final metrics = ref.watch(kpiMetricsProvider).valueOrNull ?? const {};
    final add = access.manage
        ? OmniGroupRow.add(
            key: const ValueKey('wk-assign'),
            title: 'Giao KPI đội thợ',
            onTap: () => context.pushNamed(
              KpiRoutes.workshopAssign,
              queryParameters: {'period': period},
            ),
          )
        : null;
    return Column(
      key: const ValueKey('wk-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const OmniGroupHeader(title: 'KPI đội thợ'),
        KpiMonthBar(
          period: period,
          thisMonth: KpiFormat.shift(now, 1),
          onChanged: (p) => setState(() => _period = p),
        ),
        const SizedBox(height: OmniSpacing.sm),
        OmniAsyncView<List<KpiOverviewRow>>(
          value: rows,
          loading: const OmniSkeletonList(count: 2, height: 64, inline: true),
          onRetry: () async => ref.invalidate(kpiOverviewProvider(period)),
          data: (list) => OmniGroupSection(
            key: const ValueKey('wk-rows'),
            dividerIndent: 14,
            children: [
              if (list.isEmpty)
                OmniGroupRow(
                  key: const ValueKey('wk-empty'),
                  title: '${KpiFormat.monthLabel(period)} chưa giao KPI',
                  chevron: false,
                ),
              for (final r in list)
                _row(context, r, metrics, period, access.manage),
              ?add,
            ],
          ),
        ),
        if (access.manage) const _WorkshopTemplates(),
      ],
    );
  }

  OmniGroupRow _row(
    BuildContext context,
    KpiOverviewRow r,
    Map<String, KpiMetric> metrics,
    String period,
    bool canEdit,
  ) {
    final team = r.subject.type == 'team';
    final goal = r.goals.firstOrNull;
    final m = goal == null ? null : KpiFormat.metric(goal.metric, metrics);
    final rule = r.rewardRule;
    final top = rule != null && rule.enabled && rule.tiers.isNotEmpty
        ? rule.tiers.last
        : null;
    return OmniGroupRow(
      key: ValueKey('wk-${r.planId}'),
      icon: team ? LucideIcons.users : LucideIcons.user,
      title: r.subject.name,
      subtitle: [
        if (goal != null && m != null)
          '${m.label} ${KpiFormat.value(goal.target, m.unit)}'
        else
          'Chưa có chỉ tiêu',
        if (top != null)
          'Thưởng tới ${KpiFormat.money(top.amount)} · ${rule!.tiers.length} mức'
        else
          'Chưa có thưởng',
        if (team) splitModeLabels[r.splitMode ?? 'percent'] ?? '',
      ].where((s) => s.isNotEmpty).join('\n'),
      value: goal == null || m == null
          ? null
          : '${KpiFormat.value(goal.value, m.unit)}/'
                '${KpiFormat.value(goal.target, m.unit)}',
      onTap: canEdit
          ? () => context.pushNamed(
              KpiRoutes.workshopPlan,
              pathParameters: {'planId': r.planId},
            )
          : null,
      chevron: canEdit,
    );
  }
}

/// Mẫu KPI đội thợ (áp cho các tháng sau): chạm để sửa luật của mẫu.
class _WorkshopTemplates extends ConsumerWidget {
  const _WorkshopTemplates();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list =
        ref.watch(workshopTemplatesProvider).valueOrNull ??
        const <KpiTemplate>[];
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: OmniGroupSection.gap),
      child: OmniGroupSection(
        key: const ValueKey('wk-templates'),
        title: 'Mẫu KPI đội thợ',
        dividerIndent: 14,
        children: [
          for (final t in list)
            OmniGroupRow(
              key: ValueKey('wk-tpl-${t.id}'),
              icon: LucideIcons.fileText,
              title: t.name,
              subtitle: [
                if (t.reward case final r? when r.enabled && r.tiers.isNotEmpty)
                  'Thưởng tới ${KpiFormat.money(r.tiers.last.amount)} · '
                      '${r.tiers.length} mức'
                else
                  'Chưa có thưởng',
                if (t.autoNext) 'Tự giao tháng sau',
              ].join(' · '),
              onTap: () => context.pushNamed(
                KpiRoutes.workshopTemplate,
                pathParameters: {'templateId': t.id},
              ),
            ),
        ],
      ),
    );
  }
}
