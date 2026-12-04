import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../orders/routes.dart';
import '../../tasks/routes.dart';
import '../application/kpi_providers.dart';
import '../domain/kpi_format.dart';
import '../domain/kpi_models.dart';
import 'widgets/kpi_ui.dart';

/// Màn **Bằng chứng** (artifact K0 màn 2): mỗi số có nguồn. Khối đầu: đã
/// tính bao nhiêu dòng, % và giá trị so với chỉ tiêu; thanh chọn Tất cả /
/// Cộng / Đảo; dòng sổ theo ngày (dòng đảo đỏ, nhãn "Đảo"). Chạm dòng có
/// nguồn là việc / đơn → mở chi tiết việc / đơn. Mở cho mọi quyền xem KPI:
/// `kpi.self` đọc chỉ tiêu của chính mình / đội mình (API #161).
class KpiEvidencePage extends ConsumerStatefulWidget {
  const KpiEvidencePage({super.key, required this.planId, this.metric});

  final String planId;

  /// Chỉ số của mục tiêu đang xem; null = mục tiêu dẫn đầu.
  final String? metric;

  @override
  ConsumerState<KpiEvidencePage> createState() => _KpiEvidencePageState();
}

class _KpiEvidencePageState extends ConsumerState<KpiEvidencePage> {
  /// 0 tất cả · 1 cộng · 2 đảo.
  int _filter = 0;

  void _retry() => ref
    ..invalidate(kpiPlanProvider(widget.planId))
    ..invalidate(kpiEvidenceProvider(widget.planId));

  @override
  Widget build(BuildContext context) {
    final plan = ref.watch(kpiPlanProvider(widget.planId));
    final refs = ref.watch(kpiEvidenceProvider(widget.planId));
    final catalog = ref.watch(kpiMetricsProvider).valueOrNull ?? const {};
    final detail = plan.valueOrNull;
    final key = widget.metric ?? detail?.lead?.metric ?? '';
    final metric = KpiFormat.metric(key, catalog);
    final error = plan.hasError ? plan.error : refs.error;

    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: key.isEmpty ? 'Bằng chứng' : metric.label,
        subtitle: detail == null
            ? null
            : KpiFormat.monthLabel(detail.period) +
                  (detail.closed ? ' · đã chốt' : ''),
        showAccount: false,
      ),
      body: OmniTopBarOverlap.wrap(
        child: Builder(
          builder: (context) {
            final top = OmniTopBarOverlap.of(context);
            final List<Widget> children;
            if (error != null && !plan.isLoading && !refs.isLoading) {
              children = [
                // Chủ chỉ tiêu / thành viên đội với `kpi.self` đọc được
                // (API #161) — 403 ở đây là bị từ chối thật (chỉ tiêu của
                // người khác), không phải "thiếu kpi.read".
                if (kpiIsDenied(error))
                  const KpiDeniedState(
                    title: 'Bạn chưa có quyền xem bằng chứng',
                  )
                else
                  KpiErrorState(
                    title: 'Không tải được bằng chứng',
                    onRetry: _retry,
                  ),
              ];
            } else if (detail == null || !refs.hasValue) {
              children = const [KpiSkeleton(hero: 170)];
            } else {
              children = _content(detail, refs.requireValue, metric);
            }
            return RefreshIndicator.adaptive(
              edgeOffset: top,
              onRefresh: () async {
                _retry();
                await ref
                    .read(kpiEvidenceProvider(widget.planId).future)
                    .then((_) {}, onError: (_) {});
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: kpiListPadding(context, top),
                children: children,
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _content(KpiPlanDetail plan, KpiEvidence ev, KpiMetric metric) {
    final goal = plan.goal(metric.key);
    final rows = [
      for (final r in ev.items)
        if (r.metric == metric.key) r,
    ]..sort(_newestFirst);
    final plus = rows.where((r) => !r.isReversal).toList();
    final minus = rows.where((r) => r.isReversal).toList();
    final shown = switch (_filter) {
      1 => plus,
      2 => minus,
      _ => rows,
    };
    final value = goal?.value ?? rows.fold<double>(0, (s, r) => s + r.value);
    final target = goal?.target ?? 0;
    final gap = target - value;
    final unit = metric.unit;

    return [
      OmniTotalCard(
        key: const ValueKey('kpi-evidence-hero'),
        label: 'Đã tính · ${rows.length} dòng',
        trailingLabel: goal == null ? null : KpiFormat.pct(goal.pct),
        amount: KpiFormat.withNoun(value, metric),
        stats: [
          if (goal != null)
            OmniTotalStat(
              value: KpiFormat.withNoun(target, metric),
              label: 'Chỉ tiêu',
            ),
          if (goal != null)
            OmniTotalStat(
              value: KpiFormat.value(gap.abs(), unit),
              label: gap > 0 ? 'Còn thiếu' : 'Đã vượt',
            ),
        ],
        child: goal == null ? null : KpiBar(pct: goal.pct),
      ),
      const SizedBox(height: OmniSpacing.md),
      OmniPillFilter(
        padding: EdgeInsets.zero,
        items: [
          OmniPillFilterItem('Tất cả', tally: rows.length),
          OmniPillFilterItem('Cộng', tally: plus.length),
          OmniPillFilterItem('Đảo', tally: minus.length),
        ],
        index: _filter,
        onChanged: (i) => setState(() => _filter = i),
      ),
      const SizedBox(height: OmniSpacing.sm),
      if (shown.isEmpty)
        OmniEmptyState(
          key: const ValueKey('kpi-evidence-empty'),
          compact: true,
          tone: OmniEmptyTone.neutral,
          icon: LucideIcons.listChecks,
          title: _filter == 2
              ? 'Không có dòng đảo'
              : 'Chưa có dòng nào được tính',
        )
      else
        for (final day in _byDay(shown)) ...[
          OmniGroupSection(
            title: KpiFormat.dayMonth(day.first.occurredAt ?? DateTime.now()),
            trailingTitle: _DaySum(
              total: day.fold<double>(0, (s, r) => s + r.value),
              unit: unit,
            ),
            children: [for (final r in day) _RefRow(ref: r, unit: unit)],
          ),
          const SizedBox(height: OmniSpacing.sm),
        ],
    ];
  }

  static int _newestFirst(KpiRef a, KpiRef b) {
    final x = a.occurredAt, y = b.occurredAt;
    if (x == null || y == null) return x == null ? 1 : -1;
    return y.compareTo(x);
  }

  static List<List<KpiRef>> _byDay(List<KpiRef> rows) {
    final out = <List<KpiRef>>[];
    DateTime? current;
    for (final r in rows) {
      final d = r.occurredAt == null ? null : VnTime.day(r.occurredAt!);
      if (out.isEmpty || d != current) {
        out.add([]);
        current = d;
      }
      out.last.add(r);
    }
    return out;
  }
}

class _DaySum extends StatelessWidget {
  const _DaySum({required this.total, required this.unit});

  final double total;
  final String unit;

  @override
  Widget build(BuildContext context) => Text(
    KpiFormat.signedValue(total, unit),
    style: OmniType.caption.copyWith(
      fontWeight: FontWeight.w600,
      color: total < 0
          ? OmniColors.dangerTextOf(context)
          : Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: OmniType.tabular,
    ),
  );
}

/// Một dòng sổ: ô icon theo nguồn, tên, giá trị có dấu, nguồn · giờ.
class _RefRow extends StatelessWidget {
  const _RefRow({required this.ref, required this.unit});

  final KpiRef ref;
  final String unit;

  /// Tên route + tham số cho nguồn mở được trong app (việc, đơn).
  (String, Map<String, String>)? get _target {
    final id = ref.id;
    if (id == null) return null;
    return switch (ref.type) {
      'task' => (TaskRoutes.detail, {'id': id}),
      'order' || 'sales_order' => (OrdersRoutes.detail, {'orderId': id}),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final target = _target;
    final icon = ref.isReversal
        ? LucideIcons.undo2
        : ref.type == 'task'
        ? LucideIcons.squareCheck
        : LucideIcons.receiptText;
    final at = ref.occurredAt;
    return OmniMoneyRow(
      key: ValueKey('kpi-ref-${ref.entryId}'),
      leading: OmniIconTile(
        icon,
        color: ref.isReversal ? OmniColors.dangerTextOf(context) : null,
      ),
      title: ref.label ?? KpiFormat.sourceLabel(ref.type),
      amount: KpiFormat.signedValue(ref.value, unit),
      amountColor: ref.value < 0 ? OmniColors.dangerTextOf(context) : null,
      subtitle: Text(
        ref.isReversal
            ? 'Dòng đảo · ${KpiFormat.sourceLabel(ref.type)}'
            : KpiFormat.sourceLabel(ref.type),
      ),
      status: ref.isReversal
          ? const OmniStatusLabel(label: 'Đảo', tone: OmniTone.danger)
          : at == null
          ? null
          : Text(
              KpiFormat.time(at),
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
      onTap: target == null
          ? null
          : () => context.pushNamed(target.$1, pathParameters: target.$2),
    );
  }
}
