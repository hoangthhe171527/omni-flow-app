import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../kpi/kpi.dart';
import '../application/sales_providers.dart';
import '../domain/sales_process.dart';

/// "Quy trình bán hàng" (artifact Bán hàng Đợt 3 `qt` + `luong`, web
/// `/crm/sales-process`): các bước của công ty (`GET /sales/process`, chạm
/// một bước mở sheet chi tiết) + "Quy định lương" đọc từ chỉ tiêu KPI dùng
/// chung của tháng. Chỉ để xem (câu chốt 2): sửa bước và hoa hồng làm trên
/// web. Người xem bảng KPI chọn được từng sale; người khác thấy của mình.
class SalesProcessPage extends ConsumerStatefulWidget {
  const SalesProcessPage({super.key});

  @override
  ConsumerState<SalesProcessPage> createState() => _SalesProcessPageState();
}

/// Một người có chỉ tiêu cá nhân trong tháng + quy định lương của họ.
typedef _Plan = ({String id, String name, SalaryRules rules});

class _SalesProcessPageState extends ConsumerState<SalesProcessPage> {
  String? _who;

  List<SalesGoal> _goals(List<KpiGoal> goals) => [
    for (final g in goals)
      (metric: g.metric, target: g.target, value: g.value, weight: g.weight),
  ];

  @override
  Widget build(BuildContext context) {
    final process = ref.watch(salesProcessProvider);
    final access = ref.watch(kpiAccessProvider);
    final period = ref.watch(kpiThisMonthProvider);
    final meName =
        ref.watch(sessionProvider.select((s) => s.user?.fullName)) ?? '';
    final overview = access.read
        ? ref.watch(kpiOverviewProvider(period))
        : null;
    final my = access.self && !access.read
        ? ref.watch(kpiMyProvider(period))
        : null;

    final List<_Plan> plans = access.read
        ? [
            for (final r
                in overview?.valueOrNull?.rows ?? const <KpiOverviewRow>[])
              if (r.subject.type == 'person' &&
                  (r.source == null ||
                      r.source == 'crm' ||
                      r.source == 'mixed'))
                (
                  id: r.subject.id,
                  name: r.subject.name,
                  rules: SalaryRules.of(
                    goals: _goals(r.goals),
                    rule: r.commissionRule,
                    scoreCap: r.scoreCap,
                  ),
                ),
          ]
        : [
            for (final it in my?.valueOrNull?.items ?? const <KpiItem>[])
              if (it.subject.type == 'person')
                (
                  id: it.subject.id,
                  name: it.subject.name.isEmpty ? meName : it.subject.name,
                  rules: SalaryRules.of(
                    goals: _goals(it.goals),
                    rule: it.commissionRule,
                    scoreCap: it.scoreCap,
                  ),
                ),
          ];
    final picked =
        plans.where((p) => p.id == _who).firstOrNull ?? plans.firstOrNull;
    final kpiAsync = access.read ? overview : my;
    final steps =
        process.valueOrNull?.effectiveSteps ?? const <SalesProcessStep>[];
    final gap = const SliverToBoxAdapter(
      child: SizedBox(height: OmniGroupSection.gap),
    );

    return Scaffold(
      appBar: const OmniAppBar(title: 'Quy trình bán hàng'),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(salesProcessProvider);
          if (access.read) ref.invalidate(kpiOverviewProvider(period));
          if (access.self) ref.invalidate(kpiMyProvider(period));
        },
        child: CustomScrollView(
          key: const ValueKey('sales-process-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.sm,
                OmniSpacing.lg,
                ShellBarInset.coveredBottom(context) + OmniSpacing.xxl,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  if (process.isLoading && !process.hasValue)
                    const SliverToBoxAdapter(
                      child: OmniSkeletonList(
                        count: 6,
                        height: 56,
                        inline: true,
                      ),
                    )
                  else ...[
                    // Lỗi tải: nói rõ đang hiện mẫu (web `loadError`), không
                    // giả là quy trình của công ty.
                    if (process.hasError)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: OmniSpacing.md),
                          child: OmniBanner(
                            tone: OmniBannerTone.warning,
                            message:
                                'Không tải được quy trình của công ty, đang hiện quy trình mẫu.',
                          ),
                        ),
                      ),
                    OmniSliverGroup(
                      key: const ValueKey('sales-process-steps'),
                      title:
                          'Các bước · ${(process.hasError ? defaultSalesSteps() : steps).length}',
                      dividerIndent: 62,
                      itemCount:
                          (process.hasError ? defaultSalesSteps() : steps)
                              .length,
                      itemBuilder: (context, i) {
                        final list = process.hasError
                            ? defaultSalesSteps()
                            : steps;
                        final s = list[i];
                        return OmniGroupRow(
                          key: ValueKey('sales-process-step-$i'),
                          leading: _StepNo(i + 1),
                          title: s.name,
                          subtitle: [
                            s.owner,
                            s.deadline,
                          ].where((x) => x.isNotEmpty).join(' · '),
                          onTap: () => _openStep(context, list, i),
                        );
                      },
                    ),
                  ],
                  gap,
                  SliverToBoxAdapter(
                    child: OmniGroupHeader(
                      title: 'Quy định lương · ${_monthLabel(period)}',
                    ),
                  ),
                  if (access.read && plans.length > 1 && picked != null)
                    SliverToBoxAdapter(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Padding(
                          padding: const EdgeInsets.only(
                            bottom: OmniSpacing.sm,
                          ),
                          child: OmniMenuChip(
                            key: const ValueKey('sales-process-who'),
                            label: 'Của ${picked.name}',
                            icon: LucideIcons.user,
                            onTap: (rect) =>
                                _pickPerson(context, rect, plans, picked.id),
                          ),
                        ),
                      ),
                    ),
                  ..._pay(
                    context,
                    access: access,
                    async: kpiAsync,
                    picked: picked,
                    countWhen: process.valueOrNull?.countWhen,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _monthLabel(String ym) {
    final parts = ym.split('-');
    return parts.length == 2 ? '${parts[1]}/${parts[0]}' : ym;
  }

  Future<void> _pickPerson(
    BuildContext context,
    Rect rect,
    List<_Plan> plans,
    String current,
  ) async {
    final id = await showOmniAnchoredMenu<String>(
      context: context,
      anchor: rect,
      semanticsLabel: 'Xem quy định lương của',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final p in plans)
            OmniAnchoredMenuItem(
              icon: LucideIcons.user,
              label: p.name.isEmpty ? '(không rõ tên)' : p.name,
              trailing: p.id == current ? const Icon(LucideIcons.check) : null,
              onTap: () => Navigator.of(menu).pop(p.id),
            ),
        ],
      ),
    );
    if (id != null && mounted) setState(() => _who = id);
  }

  List<Widget> _pay(
    BuildContext context, {
    required KpiAccess access,
    required AsyncValue<Object?>? async,
    required _Plan? picked,
    required SalesCountWhen? countWhen,
  }) {
    Widget note(String text) => SliverToBoxAdapter(
      child: OmniEmptyState(
        compact: true,
        icon: LucideIcons.target,
        title: text,
      ),
    );
    if (!access.self && !access.read) {
      return [note('Bạn chưa có quyền xem chỉ tiêu KPI.')];
    }
    if (async == null || (async.isLoading && !async.hasValue)) {
      return const [
        SliverToBoxAdapter(
          child: OmniSkeletonList(count: 4, height: 56, inline: true),
        ),
      ];
    }
    if (async.hasError && !async.hasValue) {
      return [
        SliverToBoxAdapter(
          child: OmniErrorView(
            error: async.error!,
            onRetry: () {
              final period = ref.read(kpiThisMonthProvider);
              ref.invalidate(kpiOverviewProvider(period));
              ref.invalidate(kpiMyProvider(period));
            },
          ),
        ),
      ];
    }
    if (picked == null) return [note('Tháng này chưa có chỉ tiêu KPI.')];
    final r = picked.rules;
    final gap = const SliverToBoxAdapter(
      child: SizedBox(height: OmniGroupSection.gap),
    );
    String money(num v) => Formatters.money(v);
    String pct(double v) =>
        '${v == v.roundToDouble() ? v.round() : v.toStringAsFixed(1)}%';

    final commissionTitle = countWhen == null
        ? null
        : 'tính khi ${countWhen.label.toLowerCase()}';
    final lineGroups = r.lines.isEmpty
        ? [
            _group(
              key: 'sales-process-tiers-none',
              title: ['Hoa hồng', ?commissionTitle].join(' · '),
              rows: [_kv(context, 'Bậc hoa hồng', 'Không áp dụng')],
            ),
          ]
        : [
            for (var li = 0; li < r.lines.length; li++)
              _group(
                key: 'sales-process-tiers-${r.lines[li].family.name}',
                title: [
                  r.lines.length > 1
                      ? 'Hoa hồng theo ${r.lines[li].family.noun}'
                      : 'Hoa hồng',
                  if (li == 0) ?commissionTitle,
                ].join(' · '),
                rows: [
                  if (r.lines[li].tiers.isEmpty)
                    _kv(context, 'Bậc hoa hồng', 'Không áp dụng'),
                  for (var ti = 0; ti < r.lines[li].tiers.length; ti++)
                    _kv(
                      context,
                      'Mức ${ti + 1}',
                      pct(r.lines[li].tiers[ti].rate),
                      sub: r.lines[li].tiers[ti].to == null
                          ? '${money(r.lines[li].tiers[ti].from)} trở lên'
                          : '${money(r.lines[li].tiers[ti].from)} – '
                                '${money(r.lines[li].tiers[ti].to!)} '
                                '${r.lines[li].family.noun}',
                    ),
                  _kv(
                    context,
                    'Cách tính',
                    r.lines[li].progressive
                        ? 'Lũy tiến từng phần'
                        : 'Cả phần theo một mức',
                  ),
                ],
              ),
          ];

    final bonusRows = [
      for (final m in r.marks)
        _kv(context, 'Đạt ${pct(m.at)} chỉ tiêu', money(m.amount)),
      for (final b in r.targetBonus)
        _kv(context, 'Đạt chỉ tiêu ${b.family.noun}', money(b.amount)),
      if (r.lead case final l?)
        _kv(
          context,
          'Dẫn đầu thi đua tháng',
          money(l.amount),
          sub: [
            'theo ${l.family.noun}',
            if (l.needTarget) 'phải đạt chỉ tiêu',
          ].join(' · '),
        ),
    ];

    return [
      for (final g in lineGroups) ...[g, gap],
      _group(
        key: 'sales-process-kpi',
        title: 'Chỉ tiêu và điểm KPI',
        rows: [
          _kv(
            context,
            'Doanh thu tháng',
            r.revenueTarget == null ? 'Chưa đặt' : money(r.revenueTarget!),
          ),
          _kv(
            context,
            'Lợi nhuận tháng',
            r.profitTarget == null ? 'Chưa đặt' : money(r.profitTarget!),
          ),
          _kv(context, 'Điểm KPI', switch (r.score) {
            null => 'Chưa đặt',
            final s when s.table => 'Theo bảng chỉ tiêu',
            final s => '${s.revenue}% doanh thu + ${s.profit}% lợi nhuận',
          }),
          if (r.scoreCap case final cap?)
            _kv(context, 'Trần mức đạt mỗi chỉ tiêu', pct(cap)),
        ],
      ),
      gap,
      _group(
        key: 'sales-process-bonus',
        title: [
          'Thưởng KPI',
          if (r.marks.length > 1)
            r.marksSum ? 'cộng tất cả mốc đạt' : 'lấy mốc cao nhất',
        ].join(' · '),
        rows: bonusRows.isEmpty
            ? [_kv(context, 'Thưởng KPI', 'Không áp dụng')]
            : bonusRows,
      ),
      if (access.manage && r.marksAllZero)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              'Mốc thưởng đang để 0 đ. Sửa trên web ở Hoa hồng và KPI.',
              style: OmniType.caption.copyWith(
                color: OmniColors.warningTextOf(context),
              ),
            ),
          ),
        ),
    ];
  }

  static Widget _group({
    required String key,
    required String title,
    required List<Widget> rows,
  }) => OmniSliverGroup(
    key: ValueKey(key),
    title: title,
    dividerIndent: 16,
    itemCount: rows.length,
    itemBuilder: (_, i) => rows[i],
  );

  /// Dòng "nhãn — giá trị": giá trị màu mực (số đọc được, không phải phụ),
  /// nhãn phụ dưới nhãn khi có.
  static Widget _kv(
    BuildContext context,
    String label,
    String value, {
    String? sub,
  }) => OmniGroupRow(
    title: label,
    subtitle: sub,
    chevron: false,
    trailing: Text(
      value,
      textAlign: TextAlign.right,
      style: OmniType.body.copyWith(
        color: Theme.of(context).colorScheme.onSurface,
        fontWeight: FontWeight.w600,
        fontFeatures: OmniType.tabular,
      ),
    ),
  );

  void _openStep(BuildContext context, List<SalesProcessStep> steps, int i) {
    final s = steps[i];
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget field(String label, String value) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: OmniType.caption.copyWith(color: muted)),
          const SizedBox(height: 2),
          Text(value, style: OmniType.body),
        ],
      ),
    );
    showOmniSheet<void>(
      context: context,
      builder: (_) => OmniSheetBody(
        semanticsLabel: s.name,
        header: OmniSheetHeader(
          title: s.name,
          subtitle: 'Bước ${i + 1} / ${steps.length}',
        ),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              if (s.work.isNotEmpty) field('Việc cần làm', s.work),
              if (s.owner.isNotEmpty) field('Người phụ trách', s.owner),
              if (s.where.isNotEmpty) field('Cập nhật trong app', s.where),
              if (s.deadline.isNotEmpty) field('Thời hạn', s.deadline),
            ],
          ),
          if (s.note.isNotEmpty)
            OmniBanner(
              tone: OmniBannerTone.warning,
              icon: LucideIcons.lightbulb,
              message: 'Lưu ý: ${s.note}',
            ),
        ],
      ),
    );
  }
}

/// Số thứ tự bước trong ô tròn xám (artifact `.vq-no`).
class _StepNo extends StatelessWidget {
  const _StepNo(this.n);

  final int n;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        shape: BoxShape.circle,
      ),
      child: Text(
        '$n',
        style: OmniType.bodyStrong.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          fontFeatures: OmniType.tabular,
        ),
      ),
    );
  }
}
