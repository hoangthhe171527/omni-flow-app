import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../hr/hr.dart';
import '../application/kpi_providers.dart';
import '../domain/kpi_format.dart';
import '../domain/kpi_models.dart';
import '../routes.dart';
import 'widgets/kpi_ui.dart';

/// Màn **KPI của tôi** (artifact K0 `kpi-app.html` màn 1): tháng + "Tạm
/// tính", vòng % tổng + thưởng dự kiến + mốc kế, từng mục tiêu (chạm → bằng
/// chứng), đội của tôi với xếp hạng ẩn danh; người đọc được bảng kỳ thấy
/// thêm các đội (→ Trưởng đội).
class KpiMyPage extends ConsumerStatefulWidget {
  const KpiMyPage({super.key, this.initialPeriod});

  final String? initialPeriod;

  @override
  ConsumerState<KpiMyPage> createState() => _KpiMyPageState();
}

class _KpiMyPageState extends ConsumerState<KpiMyPage> {
  String? _period;

  Future<void> _refresh(String period) async {
    ref
      ..invalidate(kpiMyProvider(period))
      ..invalidate(kpiOverviewProvider(period))
      ..invalidate(kpiRankProvider);
    await ref.read(kpiMyProvider(period).future).then((_) {}, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final thisMonth = ref.watch(kpiThisMonthProvider);
    final period = _period ?? widget.initialPeriod ?? thisMonth;
    final data = ref.watch(kpiMyProvider(period));
    final my = data.valueOrNull;
    final badge = switch (data) {
      AsyncData(:final value) when value != null => kpiPeriodBadge(
        closed: value.closed,
        empty: value.items.isEmpty,
      ),
      _ => null,
    };

    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: const OmniTopBar(allowBack: true, semanticsTitle: 'KPI của tôi'),
      body: OmniTopBarOverlap.wrap(
        child: Builder(
          builder: (context) {
            final top = OmniTopBarOverlap.of(context);
            return RefreshIndicator.adaptive(
              edgeOffset: top,
              onRefresh: () => _refresh(period),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: kpiListPadding(context, top),
                children: [
                  KpiMonthBar(
                    period: period,
                    thisMonth: thisMonth,
                    badge: badge,
                    onChanged: (p) => setState(() => _period = p),
                  ),
                  const SizedBox(height: OmniSpacing.sm),
                  ...switch (data) {
                    AsyncData(:final value) when value == null => const [
                      KpiDeniedState(title: 'Bạn chưa có quyền xem KPI'),
                    ],
                    AsyncData() when my!.items.isEmpty => [
                      _Empty(
                        period: period,
                        onPrev: () => setState(
                          () => _period = KpiFormat.shift(period, -1),
                        ),
                      ),
                    ],
                    AsyncData() => _content(my!, period),
                    AsyncError(:final error) when !data.isLoading =>
                      kpiIsDenied(error)
                          ? const [
                              KpiDeniedState(
                                title: 'Bạn chưa có quyền xem KPI',
                              ),
                            ]
                          : [
                              KpiErrorState(
                                onRetry: () =>
                                    ref.invalidate(kpiMyProvider(period)),
                              ),
                              const _LastSeen(),
                            ],
                    _ => const [KpiSkeleton()],
                  },
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _content(KpiMy my, String period) {
    final catalog = ref.watch(kpiMetricsProvider).valueOrNull ?? const {};
    final lead = my.primary!;
    final access = ref.watch(kpiAccessProvider);
    final overview = access.read
        ? ref.watch(kpiOverviewProvider(period)).valueOrNull
        : null;
    final hr = ref.watch(hrAccessProvider);

    void evidence(KpiItem item, KpiGoal g) => context.pushNamed(
      KpiRoutes.evidence,
      pathParameters: {'planId': item.planId},
      queryParameters: {'metric': g.metric},
    );

    List<Widget> goals(KpiItem item) => [
      for (final g in item.goals)
        KpiGoalTile(
          key: ValueKey('kpi-goal-${item.planId}-${g.metric}'),
          goal: g,
          metric: KpiFormat.metric(g.metric, catalog),
          showWeight: item.goals.length > 1,
          onTap: () => evidence(item, g),
        ),
    ];

    return [
      _Hero(item: lead),
      const SizedBox(height: OmniSpacing.lg),
      OmniGroupSection(
        title: 'Mục tiêu',
        trailingTitle: _Count('${lead.goals.length}'),
        dividerIndent: OmniSpacing.lg,
        children: goals(lead),
      ),
      for (final team in my.teams) ...[
        const SizedBox(height: OmniSpacing.lg),
        _TeamSection(item: team, period: period, goals: goals(team)),
      ],
      if (overview != null && overview.teams.isNotEmpty) ...[
        const SizedBox(height: OmniSpacing.lg),
        OmniGroupSection(
          title: 'Đội bạn quản lý',
          children: [
            for (final t in overview.teams)
              OmniGroupRow(
                key: ValueKey('kpi-team-${t.subject.id}'),
                icon: LucideIcons.users,
                title: t.subject.name.isEmpty ? 'Đội' : t.subject.name,
                subtitle: t.pool > 0
                    ? '${KpiFormat.pct(t.score)} · Quỹ ${KpiFormat.money(t.pool)}'
                    : KpiFormat.pct(t.score),
                onTap: () => context.pushNamed(
                  KpiRoutes.team,
                  pathParameters: {'teamId': t.subject.id},
                  queryParameters: {'period': period},
                ),
              ),
          ],
        ),
      ],
      if (my.closed && hr.payslips) ...[
        const SizedBox(height: OmniSpacing.lg),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              icon: LucideIcons.receiptText,
              title: 'Trong Kỳ lương ${KpiFormat.monthShort(period)}',
              onTap: () => context.goNamed(
                HrRoutes.payslip,
                queryParameters: {'period': period},
              ),
            ),
          ],
        ),
      ],
    ];
  }
}

class _Count extends StatelessWidget {
  const _Count(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: OmniType.caption.copyWith(
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// Khối đầu: vòng % | thưởng dự kiến (tiền đủ số) + mốc đang đứng; dưới là
/// mốc kế và TỔNG thưởng khi tới mốc đó.
class _Hero extends StatelessWidget {
  const _Hero({required this.item});

  final KpiItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = item.reward;
    final amount = item.mine?.amount ?? item.pool;
    final reached = r.reached;
    final next = r.nextTier;
    final showNext = !item.closed && r.enabled && next != null && next.gain > 0;
    return OmniGroupSection(
      key: const ValueKey('kpi-hero'),
      dividerIndent: OmniSpacing.lg,
      children: [
        Padding(
          padding: const EdgeInsets.all(OmniSpacing.lg),
          child: Row(
            children: [
              KpiRing(percent: item.score),
              const SizedBox(width: OmniSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.closed ? 'Thưởng đã chốt' : 'Thưởng dự kiến',
                      style: OmniType.caption.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    // Tiền đủ số, không thu nhỏ: chữ lớn thì xuống dòng ở
                    // dấu ngăn nghìn (như OmniTotalCard).
                    omniMoneyText(
                      KpiFormat.money(amount),
                      key: const ValueKey('kpi-hero-amount'),
                      unitColor: scheme.onSurfaceVariant,
                      style: OmniType.moneyHero.copyWith(
                        height: 1.25,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (r.enabled && reached != null)
                      Text(
                        KpiFormat.tier(reached.at, r),
                        style: OmniType.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (showNext)
          OmniGroupRow(
            title: KpiFormat.nextStep(next, r),
            trailing: Text(
              KpiFormat.money(r.gross + next.gain),
              style: OmniType.money.copyWith(color: scheme.onSurface),
            ),
          ),
      ],
    );
  }
}

/// Chỉ tiêu của một đội tôi thuộc: mục tiêu đội, xếp hạng ẩn danh, phần của
/// tôi.
class _TeamSection extends ConsumerWidget {
  const _TeamSection({
    required this.item,
    required this.period,
    required this.goals,
  });

  final KpiItem item;
  final String period;
  final List<Widget> goals;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final rank = ref
        .watch(kpiRankProvider((period: period, teamPlanId: item.planId)))
        .valueOrNull;
    final myRank = rank == null ? null : rank.indexWhere((r) => r.me) + 1;
    final mine = item.mine;
    return OmniGroupSection(
      key: ValueKey('kpi-team-section-${item.planId}'),
      title: item.subject.name.isEmpty ? 'Đội của tôi' : item.subject.name,
      trailingTitle: myRank == null
          ? null
          : _Count('Hạng $myRank/${rank!.length}'),
      dividerIndent: OmniSpacing.lg,
      children: [
        ...goals,
        if (rank != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: OmniSpacing.xs),
            child: Column(
              children: [
                for (var i = 0; i < rank.length; i++)
                  KpiRankTile(rank: i + 1, row: rank[i]),
              ],
            ),
          ),
        if (mine != null && mine.amount > 0)
          OmniGroupRow(
            title: item.closed
                ? 'Phần thưởng của bạn'
                : 'Phần của bạn (tạm tính)',
            trailing: Text(
              KpiFormat.money(mine.amount),
              style: OmniType.money.copyWith(color: scheme.onSurface),
            ),
          ),
      ],
    );
  }
}

/// Chưa có chỉ tiêu: một câu + nút xem tháng trước.
class _Empty extends StatelessWidget {
  const _Empty({required this.period, required this.onPrev});

  final String period;
  final VoidCallback onPrev;

  @override
  Widget build(BuildContext context) {
    final prev = KpiFormat.shift(period, -1);
    return OmniEmptyState(
      key: const ValueKey('kpi-empty'),
      icon: LucideIcons.target,
      title: '${_cap(KpiFormat.monthWord(period))} chưa có chỉ tiêu',
      message: 'Quản lý giao xong, mục tiêu hiện ở đây.',
      actionLabel: 'Xem ${KpiFormat.monthWord(prev)}',
      onAction: onPrev,
    );
  }

  static String _cap(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}

/// "Số gần nhất" dưới trạng thái lỗi — số đã đọc được trong phiên.
class _LastSeen extends ConsumerWidget {
  const _LastSeen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(kpiLastSeenProvider);
    if (last == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: OmniSpacing.sm),
      child: Text(
        'Số gần nhất: ${KpiFormat.pct(last.score)} · '
        '${KpiFormat.money(last.amount)} · ${KpiFormat.time(last.at)}',
        textAlign: TextAlign.center,
        style: OmniType.caption.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
