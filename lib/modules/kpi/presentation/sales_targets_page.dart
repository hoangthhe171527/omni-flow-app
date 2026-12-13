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

/// Bán hàng › Cài đặt › Chỉ tiêu & hoa hồng (artifact tách hoa hồng/KPI/phụ
/// cấp, duyệt 10/12/2026 — màn `bh`; web `sales-targets-section.tsx`). Mỗi
/// nhóm / người một khối: chỉ tiêu tháng, hoa hồng, mức đạt; người trong nhóm
/// có hoa hồng tạm tính và nhãn "theo nhóm" / "riêng". Giao mới ở nút đáy.
class SalesTargetsPage extends ConsumerStatefulWidget {
  const SalesTargetsPage({super.key});

  static const title = 'Chỉ tiêu & hoa hồng';

  @override
  ConsumerState<SalesTargetsPage> createState() => _SalesTargetsPageState();
}

class _SalesTargetsPageState extends ConsumerState<SalesTargetsPage> {
  String? _period;

  void _assign(String period, [SalesEntry? e]) => context.pushNamed(
    KpiRoutes.salesAssign,
    queryParameters: {
      'period': period,
      if (e is SalesGroup) 'template': e.template.id,
      if (e is SalesPerson) 'plan': e.row.planId,
    },
  );

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(kpiAccessProvider);
    if (!access.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: SalesTargetsPage.title),
        body: OmniEmptyState(
          key: ValueKey('st-off'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa bật KPI',
          message:
              'Bật KPI ở Cài đặt chung › Ứng dụng và tính năng, hoặc xin quyền '
              'xem KPI.',
        ),
      );
    }
    final now = ref.watch(kpiThisMonthProvider);
    final period = _period ?? now;
    final entries = ref.watch(salesEntriesProvider(period));
    final metrics = ref.watch(kpiMetricsProvider).valueOrNull ?? const {};
    Future<void> refresh() async => ref
      ..invalidate(kpiOverviewProvider(period))
      ..invalidate(kpiTemplatesProvider);

    return Scaffold(
      appBar: const OmniAppBar(title: SalesTargetsPage.title),
      body: OmniDockLayer(
        dock: access.manage
            ? OmniBottomDock(
                action: FilledButton(
                  key: const ValueKey('st-assign'),
                  onPressed: () => _assign(period),
                  child: const Text('Giao chỉ tiêu', maxLines: 1),
                ),
              )
            : null,
        body: RefreshIndicator.adaptive(
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              access.manage
                  ? OmniDockLayer.listBottom(context)
                  : OmniFabLayer.listBottom(context, hasFab: false),
            ),
            children: [
              KpiMonthBar(
                period: period,
                // Giao trước được tháng sau.
                thisMonth: KpiFormat.shift(now, 1),
                onChanged: (p) => setState(() => _period = p),
              ),
              const SizedBox(height: OmniSpacing.md),
              OmniAsyncView<List<SalesEntry>>(
                value: entries,
                loading: const OmniSkeletonList(
                  count: 4,
                  height: 72,
                  inline: true,
                ),
                onRetry: refresh,
                isEmpty: (l) => l.isEmpty,
                empty: OmniEmptyState(
                  key: const ValueKey('st-empty'),
                  icon: LucideIcons.target,
                  tone: OmniEmptyTone.neutral,
                  compact: true,
                  title: '${KpiFormat.monthLabel(period)} chưa giao chỉ tiêu',
                ),
                data: (list) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final e in list) ...[
                      _EntrySection(
                        entry: e,
                        metrics: metrics,
                        onEdit: access.manage && e is! SalesTeam
                            ? () => _assign(period, e)
                            : null,
                      ),
                      const SizedBox(height: OmniGroupSection.gap),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chữ của một quy tắc hoa hồng ("3% lợi nhuận · tối đa 5.000.000đ").
String commissionText(
  CommissionRule rule,
  Map<String, KpiMetric> metrics, {
  bool short = false,
}) {
  String label(String m) =>
      (metrics[m]?.label ?? salesMetrics[m] ?? m).toLowerCase();
  return switch (rule) {
    CommissionNone() => 'Không có hoa hồng',
    CommissionRate(:final ratePct, :final metric, :final cap) =>
      short
          ? '${KpiFormat.number(ratePct)}%'
          : [
              '${KpiFormat.number(ratePct)}% ${label(metric)}',
              if (cap != null) 'tối đa ${KpiFormat.money(cap)} mỗi người',
            ].join(' · '),
    CommissionTiers(:final tiers) =>
      short || tiers.isEmpty
          ? 'Theo mức đạt'
          : 'Theo mức đạt · đạt ${KpiFormat.number(tiers.last.at)} được '
                '${KpiFormat.money(tiers.last.amount)}',
  };
}

String _targetsText(List<KpiOverviewRow> rows, Map<String, KpiMetric> m) {
  final totals = targetTotals(rows);
  if (totals.isEmpty) return 'Chưa có chỉ tiêu';
  return [
    for (final (key, target) in totals)
      () {
        final metric = KpiFormat.metric(key, m);
        return '${metric.label} ${KpiFormat.value(target, metric.unit)}';
      }(),
  ].join(' · ');
}

class _EntrySection extends StatelessWidget {
  const _EntrySection({
    required this.entry,
    required this.metrics,
    required this.onEdit,
  });

  final SalesEntry entry;
  final Map<String, KpiMetric> metrics;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final (name, kind, rule) = switch (e) {
      SalesGroup(:final template, :final members, :final rule) => (
        groupNameOf(template),
        'Nhóm · ${members.length} người',
        commissionText(rule, metrics),
      ),
      SalesPerson(:final row, :final rule) => (
        row.subject.name,
        'Một người',
        commissionText(rule, metrics),
      ),
      SalesTeam(:final row) => (
        row.subject.name,
        'Chỉ tiêu nhóm',
        'Chia theo từng người',
      ),
    };
    return OmniGroupSection(
      key: ValueKey('st-${e.key}'),
      dividerIndent: 14,
      children: [
        OmniGroupRow(
          key: ValueKey('st-head-${e.key}'),
          icon: e is SalesPerson ? LucideIcons.user : LucideIcons.users,
          title: name,
          subtitle: '$kind\n${_targetsText(e.rows, metrics)}\n$rule',
          value: KpiFormat.pct(avgScore(e.rows)),
          onTap: onEdit,
          chevron: onEdit != null,
        ),
        if (e is SalesGroup)
          for (final m in e.members)
            OmniGroupRow(
              key: ValueKey('st-member-${m.row.planId}'),
              title: m.row.subject.name,
              subtitle: m.own
                  ? 'riêng: ${commissionText(m.rule, metrics, short: true)}'
                  : 'theo nhóm',
              value: KpiFormat.money(m.row.reward),
              semanticsLabel:
                  '${m.row.subject.name}, hoa hồng tạm tính '
                  '${KpiFormat.money(m.row.reward)}',
              chevron: false,
            ),
      ],
    );
  }
}
