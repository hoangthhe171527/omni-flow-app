import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../application/kpi_actions.dart';
import '../application/kpi_providers.dart';
import '../domain/kpi_format.dart';
import '../domain/kpi_models.dart';
import 'kpi_adjust_sheet.dart';
import 'widgets/kpi_ui.dart';

/// Màn **Trưởng đội** (artifact K0 màn 3): một đội theo tháng — chỉ số chính
/// trên thang mốc, quỹ đội (đã trừ phạt), mốc kế; phần từng người; thưởng /
/// phạt trong tháng. Người có `kpi.manage` thấy MỘT nút chính ghim đáy "Ghi
/// thưởng / phạt"; kỳ đã chốt chỉ đọc.
class KpiTeamPage extends ConsumerStatefulWidget {
  const KpiTeamPage({super.key, required this.teamId, this.initialPeriod});

  /// Id đội (đối tượng của chỉ tiêu), không phải id chỉ tiêu — đổi tháng là
  /// đổi chỉ tiêu.
  final String teamId;
  final String? initialPeriod;

  @override
  ConsumerState<KpiTeamPage> createState() => _KpiTeamPageState();
}

class _KpiTeamPageState extends ConsumerState<KpiTeamPage> {
  String? _period;

  Future<void> _record(KpiPlanDetail plan) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showKpiAdjustSheet(context: context, plan: plan);
    if (result == null || !mounted) return;
    final amount = result.adjustment.isBonus
        ? result.adjustment.amount ?? 0
        : -(result.adjustment.amount ??
              plan.ruleAmount(result.adjustment.kind));
    final what = result.adjustment.isBonus ? 'Đã ghi thưởng' : 'Đã ghi phạt';
    showOmniToast(
      null,
      '$what ${KpiFormat.signedMoney(amount)}',
      messenger: messenger,
      actionLabel: omniUndoLabel,
      onAction: () => _undo(result, messenger),
    );
  }

  Future<void> _undo(
    KpiAdjustResult result,
    ScaffoldMessengerState messenger,
  ) async {
    try {
      await ref.read(kpiActionsProvider).undo(result);
      showOmniToast(null, 'Đã hoàn tác', messenger: messenger);
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  @override
  Widget build(BuildContext context) {
    final thisMonth = ref.watch(kpiThisMonthProvider);
    final period = _period ?? widget.initialPeriod ?? thisMonth;
    final access = ref.watch(kpiAccessProvider);
    final overview = ref.watch(kpiOverviewProvider(period));
    final row = overview.valueOrNull?.teamRow(widget.teamId);
    final plan = row == null ? null : ref.watch(kpiPlanProvider(row.planId));
    final detail = plan?.valueOrNull;
    final name = detail?.subject.name ?? row?.subject.name ?? '';
    final canRecord = access.manage && detail != null && !detail.closed;

    final Widget? badge = detail != null
        ? kpiPeriodBadge(
            closed: detail.closed,
            at: detail.closedAt == null
                ? null
                : KpiFormat.dayMonth(detail.closedAt!),
          )
        : (overview.hasValue && row == null
              ? kpiPeriodBadge(closed: false, empty: true)
              : null);

    final List<Widget> children;
    final error = overview.hasError ? overview.error : plan?.error;
    if (overview.hasValue && overview.value == null) {
      children = const [KpiDeniedState(title: 'Bạn chưa có quyền xem KPI đội')];
    } else if (error != null &&
        !overview.isLoading &&
        !(plan?.isLoading ?? false)) {
      children = [
        if (kpiIsDenied(error))
          const KpiDeniedState(title: 'Bạn chưa có quyền xem KPI đội')
        else
          KpiErrorState(
            title: 'Không tải được KPI đội',
            onRetry: () {
              ref.invalidate(kpiOverviewProvider(period));
              if (row != null) ref.invalidate(kpiPlanProvider(row.planId));
            },
          ),
      ];
    } else if (overview.hasValue && row == null) {
      children = [
        OmniEmptyState(
          key: const ValueKey('kpi-team-empty'),
          icon: LucideIcons.target,
          title: 'Đội chưa có chỉ tiêu ${KpiFormat.monthWord(period)}',
          message: 'Giao chỉ tiêu cho đội trên web, mục tiêu hiện ở đây.',
        ),
      ];
    } else if (detail == null) {
      children = const [KpiSkeleton(hero: 190)];
    } else {
      children = _content(detail);
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: name.isEmpty ? 'Đội' : name,
        subtitle: detail == null || detail.memberCount == 0
            ? null
            : '${detail.memberCount} người',
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: canRecord
            ? OmniBottomDock(
                action: FilledButton.icon(
                  key: const ValueKey('kpi-record'),
                  onPressed: () => _record(detail),
                  icon: const Icon(LucideIcons.diff),
                  label: const Text('Ghi thưởng / phạt'),
                ),
              )
            : null,
        body: OmniTopBarOverlap.wrap(
          child: Builder(
            builder: (context) {
              final top = OmniTopBarOverlap.of(context);
              return RefreshIndicator.adaptive(
                edgeOffset: top,
                onRefresh: () async {
                  ref.invalidate(kpiOverviewProvider(period));
                  if (row != null) ref.invalidate(kpiPlanProvider(row.planId));
                  await ref
                      .read(kpiOverviewProvider(period).future)
                      .then((_) {}, onError: (_) {});
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: kpiListPadding(
                    context,
                    top,
                    bottom: canRecord
                        ? OmniDockLayer.listBottom(context)
                        : null,
                  ),
                  children: [
                    KpiMonthBar(
                      period: period,
                      thisMonth: thisMonth,
                      badge: badge,
                      onChanged: (p) => setState(() => _period = p),
                    ),
                    const SizedBox(height: OmniSpacing.sm),
                    ...children,
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _content(KpiPlanDetail plan) {
    final scheme = Theme.of(context).colorScheme;
    final catalog = ref.watch(kpiMetricsProvider).valueOrNull ?? const {};
    final me = ref.watch(sessionProvider.select((s) => s.membershipId));
    final lead = plan.lead;
    final metric = KpiFormat.metric(lead?.metric ?? '', catalog);
    final r = plan.reward;
    final next = r.nextTier;
    final byTiers = r.enabled && !r.byPercent && r.tiers.isNotEmpty;
    final adjTotal = plan.adjustments.fold<int>(
      0,
      (s, a) => s + KpiFormat.adjustmentAmount(a, plan),
    );
    final payouts = [...plan.payouts]
      ..sort((a, b) => b.amount.compareTo(a.amount));

    String share(KpiPayout p) {
      if (plan.pool <= 0) return '';
      return '${KpiFormat.number((p.amount * 1000 / plan.pool).round() / 10)}%';
    }

    String basis(KpiPayout p) {
      final w = KpiFormat.number(p.weight);
      final head = switch (plan.splitMode) {
        'percent' => 'Tỉ lệ $w%',
        'squad' => 'Hệ số tổ ${KpiFormat.number(p.factor)} · $w',
        _ => 'Hệ số $w',
      };
      final days = p.workdays;
      if (!plan.splitWorkday || days == null) return head;
      return '$head · ${KpiFormat.number(days)}/${KpiFormat.number(plan.stdDays)} công';
    }

    return [
      OmniTotalCard(
        key: const ValueKey('kpi-team-hero'),
        label: lead == null ? 'Chỉ tiêu đội' : metric.label,
        trailingLabel: lead == null ? null : KpiFormat.pct(lead.pct),
        amount: lead == null
            ? KpiFormat.pct(plan.score)
            : '${KpiFormat.value(lead.value, metric.unit)} / '
                  '${KpiFormat.withNoun(lead.target, metric)}',
        stats: [
          OmniTotalStat(
            value: KpiFormat.money(plan.pool),
            label: plan.deducted > 0 ? 'Quỹ đội · đã trừ phạt' : 'Quỹ đội',
          ),
          if (!plan.closed && r.enabled && next != null && next.gain > 0)
            OmniTotalStat(
              value: '+${KpiFormat.money(next.gain)}',
              label: KpiFormat.nextStep(next, r),
            ),
        ],
        child: lead == null
            ? null
            : byTiers
            ? KpiTierBar(
                value: lead.value,
                tiers: [for (final t in r.tiers) t.at],
              )
            : KpiBar(pct: lead.pct),
      ),
      if (payouts.isNotEmpty) ...[
        const SizedBox(height: OmniSpacing.lg),
        OmniGroupSection(
          title: 'Thành viên · ${payouts.length}',
          trailingTitle: _Muted(KpiFormat.money(plan.pool)),
          children: [
            for (final p in payouts)
              OmniMoneyRow(
                key: ValueKey('kpi-member-${p.membershipId}'),
                leading: OmniAvatar(
                  name: p.name.isEmpty ? '?' : p.name,
                  size: 32,
                ),
                title: p.membershipId == me
                    ? '${p.name.isEmpty ? 'Bạn' : p.name} · Bạn'
                    : (p.name.isEmpty ? 'Thành viên' : p.name),
                amount: KpiFormat.money(p.amount),
                subtitle: Text(basis(p)),
                status: Text(
                  share(p),
                  style: OmniType.caption.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
              ),
          ],
        ),
      ],
      if (plan.adjustments.isNotEmpty) ...[
        const SizedBox(height: OmniSpacing.lg),
        OmniGroupSection(
          key: const ValueKey('kpi-adjustments'),
          title: 'Thưởng / phạt ${KpiFormat.monthWord(plan.period)}',
          trailingTitle: _Muted(
            KpiFormat.signedMoney(adjTotal),
            danger: adjTotal < 0,
          ),
          children: [
            for (final a in plan.adjustments.reversed)
              _AdjustmentRow(adjustment: a, plan: plan),
          ],
        ),
      ],
    ];
  }
}

class _Muted extends StatelessWidget {
  const _Muted(this.text, {this.danger = false});

  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: OmniType.caption.copyWith(
      fontWeight: FontWeight.w600,
      color: danger
          ? OmniColors.dangerTextOf(context)
          : Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: OmniType.tabular,
    ),
  );
}

class _AdjustmentRow extends StatelessWidget {
  const _AdjustmentRow({required this.adjustment, required this.plan});

  final KpiAdjustment adjustment;
  final KpiPlanDetail plan;

  @override
  Widget build(BuildContext context) {
    final a = adjustment;
    final amount = KpiFormat.adjustmentAmount(a, plan);
    final at = a.occurredAt;
    return OmniMoneyRow(
      key: ValueKey('kpi-adj-${a.id}'),
      leading: OmniIconTile(
        a.isBonus ? LucideIcons.gift : LucideIcons.wrench,
        color: a.isBonus ? null : OmniColors.dangerTextOf(context),
      ),
      title: plan.ruleName(a.kind) ?? KpiFormat.kindLabel(a.kind),
      amount: KpiFormat.signedMoney(amount),
      amountColor: amount < 0 ? OmniColors.dangerTextOf(context) : null,
      subtitle: a.note == null ? null : Text(a.note!),
      status: at == null
          ? null
          : Text(
              KpiFormat.dayMonth(at),
              style: OmniType.caption.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
    );
  }
}
