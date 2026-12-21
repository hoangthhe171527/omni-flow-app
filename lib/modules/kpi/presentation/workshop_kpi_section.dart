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
import '../domain/kpi_rules.dart' show kpiCountingMetric;
import '../routes.dart';
import 'widgets/kpi_ui.dart';

/// Công việc › Cài đặt: nhóm "KPI ĐỘI THỢ · THÁNG M" (artifact Đợt C, duyệt
/// 15/12/2026 — mục 5): mỗi tổ một dòng "còn 6 tới mốc 40 · 34 / 60 điểm",
/// chạm mở trang KPI của tổ (`kpi.manage`); dòng cuối "Theo tháng" mở
/// [WorkshopKpiPage]. Ẩn hẳn khi KPI tắt hoặc không có quyền xem.
class WorkshopKpiSection extends ConsumerWidget {
  const WorkshopKpiSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(kpiAccessProvider);
    if (!access.read) return const SizedBox.shrink();
    final period = ref.watch(kpiThisMonthProvider);
    final rows = ref.watch(workshopRowsProvider(period));
    final metrics = ref.watch(kpiMetricsProvider).valueOrNull ?? const {};
    return Column(
      key: const ValueKey('wk-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OmniGroupHeader(title: 'KPI đội thợ · ${KpiFormat.monthWord(period)}'),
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
                WorkshopTeamRow(
                  key: ValueKey('wk-${r.planId}'),
                  row: r,
                  metrics: metrics,
                  canEdit: access.manage,
                ),
              OmniGroupRow(
                key: const ValueKey('wk-settlement'),
                icon: LucideIcons.award,
                title: 'Chốt thưởng tháng',
                onTap: () => context.pushNamed(KpiRoutes.workshopSettlement),
              ),
              OmniGroupRow(
                key: const ValueKey('wk-months'),
                icon: LucideIcons.calendarDays,
                title: 'KPI đội thợ theo tháng',
                onTap: () => context.pushNamed(KpiRoutes.workshopMonths),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Một tổ trong KPI đội thợ: tên · dòng phụ · "34 / 60 điểm" (đơn vị theo cột
/// đếm của chỉ tiêu). [monthly] = dòng của màn theo tháng: dòng phụ là nhãn
/// "Giống tháng 11 · 4 mốc"; không thì "còn 6 tới mốc 40".
class WorkshopTeamRow extends ConsumerWidget {
  const WorkshopTeamRow({
    super.key,
    required this.row,
    required this.metrics,
    required this.canEdit,
    this.monthly = false,
  });

  final KpiOverviewRow row;
  final Map<String, KpiMetric> metrics;
  final bool canEdit;
  final bool monthly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = row;
    final team = r.subject.type == 'team';
    // Cấu hình đầy đủ của chỉ tiêu: đơn vị đếm (điểm / cây) và `carried_from`
    // — bảng kỳ (`/kpi/overview`) không có hai khoá này.
    final cfg = ref.watch(kpiPlanConfigProvider(r.planId)).valueOrNull;
    final goal = r.goals.firstOrNull;
    final m = goal == null ? null : KpiFormat.metric(goal.metric, metrics);
    // Chỉ tiêu "Cây duyệt" chưa cài cột đếm vẫn đếm theo cây.
    final unit =
        cfg?.countUnit ?? (goal?.metric == kpiCountingMetric ? 'cây' : null);
    String fmt(double v) =>
        unit != null ? KpiFormat.number(v) : KpiFormat.value(v, m?.unit ?? '');
    final rule = r.rewardRule;
    final tiers = rule != null && rule.enabled
        ? ([...rule.tiers]..sort((a, b) => a.at.compareTo(b.at)))
        : const <KpiTierCfg>[];
    final String subtitle;
    if (monthly) {
      // Nhãn chép tháng trước khi có; không thì số mốc (một dòng, không ngắt).
      subtitle =
          cfg?.carriedFrom?.label(cfg.period) ??
          (tiers.isEmpty ? 'Chưa có mốc thưởng' : '${tiers.length} mốc');
    } else if (goal == null) {
      subtitle = 'Chưa có chỉ tiêu';
    } else if (tiers.isEmpty) {
      subtitle = 'Chưa có mốc thưởng';
    } else {
      final next = tiers.where((t) => t.at > goal.value).firstOrNull;
      subtitle = next == null
          ? 'Đã đạt mốc cao nhất'
          : 'còn ${fmt(next.at - goal.value)} tới mốc ${fmt(next.at)}';
    }
    return OmniGroupRow(
      icon: team ? LucideIcons.users : LucideIcons.user,
      title: r.subject.name,
      subtitle: subtitle,
      value: goal == null
          ? null
          : '${fmt(goal.value)} / ${fmt(goal.target)}'
                '${unit == null ? '' : ' $unit'}',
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

/// Cài đặt › KPI đội thợ theo tháng (artifact Đợt C, mục 5): đổi tháng, danh
/// sách tổ ("Giống tháng 11 · 4 mốc"), mẫu KPI, nút "Giao đội mới" ghim đáy
/// (`kpi.manage`). Tháng mới tự dùng cài đặt tháng trước — không còn "Chép
/// tháng trước".
class WorkshopKpiPage extends ConsumerStatefulWidget {
  const WorkshopKpiPage({super.key});

  @override
  ConsumerState<WorkshopKpiPage> createState() => _WorkshopKpiPageState();
}

class _WorkshopKpiPageState extends ConsumerState<WorkshopKpiPage> {
  String? _period;

  @override
  Widget build(BuildContext context) {
    const title = 'KPI đội thợ';
    final access = ref.watch(kpiAccessProvider);
    if (!access.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: title),
        body: OmniEmptyState(
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem KPI',
        ),
      );
    }
    final now = ref.watch(kpiThisMonthProvider);
    final period = _period ?? now;
    final rows = ref.watch(workshopRowsProvider(period));
    final metrics = ref.watch(kpiMetricsProvider).valueOrNull ?? const {};
    final list = ListView(
      key: const ValueKey('wk-page'),
      padding: EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.sm,
        OmniSpacing.lg,
        access.manage
            ? OmniDockLayer.listBottom(context)
            : OmniFabLayer.listBottom(context, hasFab: false),
      ),
      children: [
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
            title: 'Đội',
            dividerIndent: 14,
            children: [
              if (list.isEmpty)
                OmniGroupRow(
                  key: const ValueKey('wk-empty'),
                  title: '${KpiFormat.monthLabel(period)} chưa giao KPI',
                  chevron: false,
                ),
              for (final r in list)
                WorkshopTeamRow(
                  key: ValueKey('wk-${r.planId}'),
                  row: r,
                  metrics: metrics,
                  canEdit: access.manage,
                  monthly: true,
                ),
            ],
          ),
        ),
        if (access.manage) const _WorkshopTemplates(),
      ],
    );
    return Scaffold(
      appBar: const OmniAppBar(title: title),
      body: access.manage
          ? OmniDockLayer(
              dock: OmniBottomDock(
                action: FilledButton(
                  key: const ValueKey('wk-assign'),
                  onPressed: () => context.pushNamed(
                    KpiRoutes.workshopAssign,
                    queryParameters: {'period': period},
                  ),
                  child: const Text('Giao đội mới'),
                ),
              ),
              body: list,
            )
          : list,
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
