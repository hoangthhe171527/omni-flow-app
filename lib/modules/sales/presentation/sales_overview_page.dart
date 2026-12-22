import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/platform/omni_motion_scope.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../customers/routes.dart';
import '../../inventory/inventory.dart';
import '../../kpi/kpi.dart';
import '../../orders/orders.dart';
import '../../quotes/routes.dart';
import '../application/sales_providers.dart';
import '../domain/sales_summary.dart';
import 'sales_month_bars.dart';
import 'sales_today_section.dart';

/// Tổng quan bán hàng (artifact KAsVDob54ibCKkgLi4yErT, duyệt 13/12/2026; web
/// `/crm/overview`): doanh số theo mốc đơn (`GET /sales/summary`) + chỉ tiêu
/// KPI dùng chung. Hai chế độ như web: một người (của tôi, hoặc người đang
/// chọn) và Cả đội. Số do API tính; màn chỉ chọn dòng, xếp hạng, đổi ra %.
class SalesOverviewPage extends ConsumerWidget {
  const SalesOverviewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(salesOverviewMonthProvider);
    final me = ref.watch(sessionProvider.select((s) => s.user?.id));
    // Bước 1: số cả phạm vi (biết có chọn người được không). Bước 2: chi tiết
    // một người (chuỗi + đơn gần đây của người đó).
    final base = ref.watch(salesSummaryProvider((month: month, userId: null)));
    final pickable = base.valueOrNull?.canPickPeople ?? false;
    final who = ref.watch(salesOverviewWhoProvider);
    final personId = base.valueOrNull == null
        ? null
        : pickable
        ? who
        : me;
    final res = personId == null
        ? base
        : ref.watch(salesSummaryProvider((month: month, userId: personId)));
    final data = res.valueOrNull;
    final kpi = ref.watch(salesOverviewKpiProvider(month));
    final key = (month: month, userId: personId);

    final Widget body = switch (res) {
      AsyncValue(:final error?) when data == null => OmniErrorView(
        error: error,
        onRetry: () => ref.invalidate(salesSummaryProvider(key)),
      ),
      _ when data == null || base.valueOrNull == null => const OmniSkeletonList(
        count: 6,
        height: 64,
        inline: true,
      ),
      _ => AnimatedOpacity(
        // Đang tải tháng / người mới → số cũ mờ đi cho tới khi có số đúng.
        opacity: res.isLoading ? .5 : 1,
        duration: OmniMotion.enabled(context)
            ? OmniDuration.fast
            : Duration.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Bản Chính 6B: việc cần làm theo hàng đợi + khối Hôm nay.
            SalesTodaySection(userId: personId),
            if (personId == null)
              _TeamView(summary: data, kpi: kpi)
            else
              _PersonView(
                summary: data,
                people: base.valueOrNull!,
                userId: personId,
                isMe: personId == me,
                kpi: kpi,
              ),
          ],
        ),
      ),
    };

    return Scaffold(
      appBar: const OmniAppBar(title: 'Tổng quan bán hàng'),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(salesSummaryProvider);
          ref.invalidate(salesTodayProvider);
          ref.invalidate(kpiOverviewProvider(month));
          ref.invalidate(kpiMyProvider(month));
          await ref.read(salesSummaryProvider(key).future);
        },
        child: ListView(
          key: const ValueKey('sales-overview-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.sm,
            OmniSpacing.lg,
            ShellBarInset.coveredBottom(context) + OmniSpacing.xxl,
          ),
          children: [
            const _QuickActions(),
            if (pickable)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _WhoChip(summary: base.valueOrNull!, who: who, me: me),
              ),
            body,
          ],
        ),
      ),
    );
  }
}

/// Thanh tháng ở đầu thẻ tổng (Lọc gọn 09/12/2026); không đi tới tương lai.
class _Month extends ConsumerWidget {
  const _Month();

  @override
  Widget build(BuildContext context, WidgetRef ref) => KpiMonthBar(
    period: ref.watch(salesOverviewMonthProvider),
    thisMonth: ref.watch(kpiThisMonthProvider),
    onChanged: (m) => ref.read(salesOverviewMonthProvider.notifier).state = m,
  );
}

String _pctOf(SalesProgress? g) => g == null ? '' : '${g.pct}%';

double _bar(SalesProgress g) => (g.pct / 100).clamp(0, 1).toDouble();

/// Thẻ tổng: doanh thu + vạch % chỉ tiêu.
Widget _revenueCard(
  BuildContext context, {
  required String label,
  required int revenue,
  required SalesProgress? goal,
  required String meta,
}) {
  final muted = Theme.of(context).colorScheme.onSurfaceVariant;
  return OmniTotalCard(
    key: const ValueKey('sales-overview-revenue'),
    header: const _Month(),
    label: label,
    trailingLabel: _pctOf(goal),
    amount: Formatters.money(revenue),
    child: Padding(
      padding: const EdgeInsets.only(top: OmniSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (goal != null) ...[
            OmniProgressBar(value: _bar(goal)),
            const SizedBox(height: 6),
          ],
          Text(meta, style: OmniType.caption.copyWith(color: muted)),
        ],
      ),
    ),
  );
}

/// Dòng phụ có vạch tiến độ (Lợi nhuận).
Widget _goalSub(BuildContext context, SalesProgress? g) {
  final text = Text(
    g == null
        ? 'Chưa đặt chỉ tiêu'
        : '${g.pct}% chỉ tiêu ${Formatters.money(g.target)}',
  );
  if (g == null) return text;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      text,
      const SizedBox(height: 6),
      OmniProgressBar(value: _bar(g)),
    ],
  );
}

Color? _neg(BuildContext context, int v) =>
    v < 0 ? OmniColors.dangerTextOf(context) : null;

String _money(int v) => Formatters.money(v, trueMinus: true);

class _PersonView extends ConsumerWidget {
  const _PersonView({
    required this.summary,
    required this.people,
    required this.userId,
    required this.isMe,
    required this.kpi,
  });

  final SalesSummary summary;

  /// Số cả phạm vi (xếp hạng thi đua).
  final SalesSummary people;
  final String userId;
  final bool isMe;
  final Map<String, SalesPersonKpi> kpi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = summary.person(userId);
    final k = p?.membershipId == null ? null : kpi[p!.membershipId];
    final orders = p?.orders ?? 0;
    final level = k?.level;
    final payoutSub = [
      [
        k?.score != null ? 'KPI ${k!.score}%' : 'Chưa đặt chỉ tiêu',
        '$orders đơn',
        if (level != null) 'Mức ${level.tier} · ${_rate(level.rate)}%',
      ].join(' · '),
      if (level != null)
        level.toNext == null
            ? 'Đang ở mức cao nhất'
            : 'Còn ${Formatters.money(level.toNext!)} ${level.family.noun} '
                  'để lên mức ${level.tier + 1}',
    ].join('\n');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _revenueCard(
          context,
          label: 'Doanh thu · ${summary.basisLabel}',
          revenue: p?.revenue ?? 0,
          goal: k?.revenue,
          meta: [
            k?.revenue == null
                ? 'Chưa đặt chỉ tiêu · $orders đơn'
                : 'Chỉ tiêu ${Formatters.money(k!.revenue!.target)}',
            if ((p?.pendingDeliveryRevenue ?? 0) > 0)
              '+${Formatters.money(p!.pendingDeliveryRevenue)} đã chốt, chờ giao',
          ].join(' · '),
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniMoneyRow(
              key: const ValueKey('sales-overview-profit'),
              title: 'Lợi nhuận',
              amount: _money(p?.profit ?? 0),
              amountColor: _neg(context, p?.profit ?? 0),
              subtitle: _goalSub(context, k?.profit),
              subtitleMaxLines: 3,
            ),
            OmniMoneyRow(
              key: const ValueKey('sales-overview-payout'),
              title: 'Hoa hồng và thưởng tạm tính',
              amount: Formatters.money(k?.payout ?? 0),
              subtitle: Text(payoutSub),
              subtitleMaxLines: 3,
            ),
          ],
        ),
        if (k?.detail case final rows? when rows.isNotEmpty)
          _DetailGroup(rows: rows, score: k!.score),
        const SizedBox(height: OmniGroupSection.gap),
        SalesMonthBars(
          key: const ValueKey('sales-overview-chart'),
          title: 'Doanh thu theo tháng',
          series: summary.series,
        ),
        _RankGroup(people: people, meId: isMe ? userId : null),
        _RecentGroup(orders: summary.recentOrders, team: false),
      ],
    );
  }
}

String _rate(double r) =>
    r == r.roundToDouble() ? r.toInt().toString() : r.toString();

class _TeamView extends StatelessWidget {
  const _TeamView({required this.summary, required this.kpi});

  final SalesSummary summary;
  final Map<String, SalesPersonKpi> kpi;

  @override
  Widget build(BuildContext context) {
    final team = summary.team;
    final goals = salesTeamTargets(summary.people, kpi);
    final router = GoRouter.maybeOf(context);
    final danger = OmniColors.dangerTextOf(context);
    Widget alert(String key, String text, Color color, String route) =>
        OmniGroupRow(
          key: ValueKey('sales-overview-alert-$key'),
          leading: Icon(LucideIcons.circleAlert, color: color, size: 20),
          title: text,
          chevron: true,
          onTap: router == null ? null : () => router.pushNamed(route),
        );
    final alerts = [
      if (team.belowCost > 0)
        alert(
          'below',
          '${team.belowCost} đơn bán dưới giá vốn',
          danger,
          OrdersRoutes.list,
        ),
    ];
    final ranked = summary.ranked;
    final company = summary.company;
    final hasCompany = company != null && company.hasData;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (alerts.isNotEmpty) ...[
          OmniGroupSection(
            key: const ValueKey('sales-overview-alerts'),
            title: 'Cần xử lý',
            children: alerts,
          ),
          const SizedBox(height: OmniGroupSection.gap),
        ],
        _revenueCard(
          context,
          label: 'Doanh thu cả đội · ${summary.basisLabel}',
          revenue: team.revenue,
          goal: goals.revenue,
          meta: [
            if (goals.revenue != null)
              'Chỉ tiêu ${Formatters.money(goals.revenue!.target)}'
            else
              'Chưa đặt chỉ tiêu',
            '${team.orders} đơn',
            if (team.pendingDeliveryRevenue > 0)
              '+${Formatters.money(team.pendingDeliveryRevenue)} đã chốt, chờ giao',
          ].join(' · '),
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniMoneyRow(
              title: 'Lợi nhuận cả đội',
              amount: _money(team.profit),
              amountColor: _neg(context, team.profit),
              subtitle: _goalSub(context, goals.profit),
              subtitleMaxLines: 3,
            ),
            OmniMoneyRow(
              title: 'Hoa hồng và thưởng tạm tính',
              amount: Formatters.money(goals.payout),
              subtitle: Text(
                goals.payees > 0
                    ? 'Phải trả cho ${goals.payees} người'
                    : 'Chưa ai có hoa hồng',
              ),
            ),
            OmniMoneyRow(
              key: const ValueKey('sales-overview-open'),
              title: 'Đơn đang tồn',
              amount: '${team.todo.ship} chưa giao',
              subtitle: Text(
                '${team.todo.owe} đơn chưa thu đủ · công nợ '
                '${Formatters.money(team.oweAmount)}',
              ),
              subtitleMaxLines: 2,
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        if (ranked.isEmpty && !hasCompany)
          const OmniEmptyState(
            compact: true,
            icon: LucideIcons.chartColumn,
            title: 'Chưa có số của ai trong tháng này',
          )
        else
          OmniGroupSection(
            key: const ValueKey('sales-overview-people'),
            title: 'Từng người · ${ranked.length + (hasCompany ? 1 : 0)}',
            trailingTitle: const _Muted('theo lợi nhuận'),
            dividerIndent: 16,
            children: [
              for (final p in ranked) _PersonRow(person: p, kpi: kpi),
              if (hasCompany) _CompanyRow(company: company),
            ],
          ),
        const SizedBox(height: OmniGroupSection.gap),
        SalesMonthBars(
          title: 'Doanh thu cả đội theo tháng',
          series: summary.series,
        ),
        _RecentGroup(orders: summary.recentOrders, team: true),
      ],
    );
  }
}

/// Dải thao tác nhanh ở đầu Tổng quan bán hàng (artifact Nhóm 2).
class _QuickActions extends ConsumerWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = GoRouter.maybeOf(context);
    final canSell = ref.watch(inventoryPermsProvider).sell;
    final session = ref.watch(sessionProvider);
    final canQuotes =
        router != null &&
        session.featureEnabled('quotes') &&
        session.policy.can('quotes.read');
    final canCustomers =
        router != null &&
        session.featureEnabled('customers') &&
        session.policy.can('customers.read');
    final buttons = <Widget>[
      if (canSell)
        Expanded(
          child: FilledButton.icon(
            key: const ValueKey('sales-overview-quick-order'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.sm),
            ),
            onPressed: () => openCreateOrder(context, ref),
            icon: const Icon(LucideIcons.plus, size: 16),
            label: const Text('Tạo đơn', maxLines: 1),
          ),
        ),
      if (canQuotes)
        Expanded(
          child: OutlinedButton(
            key: const ValueKey('sales-overview-quick-quotes'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.sm),
            ),
            onPressed: () => router.pushNamed(QuotesRoutes.list),
            child: const Text('Báo giá', maxLines: 1),
          ),
        ),
      if (canCustomers)
        Expanded(
          child: OutlinedButton(
            key: const ValueKey('sales-overview-quick-customers'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.sm),
            ),
            onPressed: () => router.pushNamed(CustomerRoutes.list),
            child: const Text('Khách hàng', maxLines: 1),
          ),
        ),
    ];
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: OmniSpacing.sm),
      child: Row(
        key: const ValueKey('sales-overview-quick-actions'),
        children: [
          for (var i = 0; i < buttons.length; i++) ...[
            if (i > 0) const SizedBox(width: OmniSpacing.sm),
            buttons[i],
          ],
        ],
      ),
    );
  }
}

/// Dòng tổng hợp đơn không gắn Sale (`Đơn công ty`, đồng bộ Web Đợt 3).
class _CompanyRow extends StatelessWidget {
  const _CompanyRow({required this.company});

  final SalesSummaryCompany company;

  @override
  Widget build(BuildContext context) {
    final c = company;
    final danger = OmniColors.dangerTextOf(context);
    final line2 = [
      '${c.orders} đơn',
      if (c.todo.ship > 0) '${c.todo.ship} chưa giao',
      if (c.todo.owe > 0) '${c.todo.owe} chưa thu đủ',
    ];
    return OmniMoneyRow(
      key: const ValueKey('sales-overview-company'),
      title: 'Đơn công ty',
      amount: Formatters.money(c.revenue),
      status: const OmniStatusLabel(
        label: 'Không gắn Sale',
        tone: OmniTone.info,
      ),
      subtitle: Text.rich(
        TextSpan(
          children: [
            const TextSpan(text: 'lợi nhuận '),
            TextSpan(
              text: _money(c.profit),
              style: c.profit < 0 ? TextStyle(color: danger) : null,
            ),
            TextSpan(text: '\n${line2.join(' · ')}'),
          ],
        ),
      ),
      subtitleMaxLines: 2,
    );
  }
}

/// Một người trong bảng cả đội: số lớn là doanh thu; dòng phụ % chỉ tiêu,
/// KPI, lợi nhuận, hoa hồng, đơn tồn. Chạm → xem số của người đó.
class _PersonRow extends ConsumerWidget {
  const _PersonRow({required this.person, required this.kpi});

  final SalesSummaryPerson person;
  final Map<String, SalesPersonKpi> kpi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = person;
    final k = p.membershipId == null ? null : kpi[p.membershipId];
    final danger = OmniColors.dangerTextOf(context);
    final line1 = [
      if (k?.revenue != null) '${k!.revenue!.pct}% chỉ tiêu',
      if (k?.score != null) 'KPI ${k!.score}%',
    ];
    final line2 = [
      '${p.orders} đơn',
      if (k != null && k.payout > 0)
        'hoa hồng ${Formatters.money(k.payout)}'
      else
        'chưa có hoa hồng',
      if (p.todo.ship > 0) '${p.todo.ship} chưa giao',
      if (p.todo.owe > 0) '${p.todo.owe} chưa thu đủ',
    ];
    return OmniMoneyRow(
      key: ValueKey('sales-overview-person-${p.userId}'),
      title: p.displayName,
      amount: Formatters.money(p.revenue),
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: [...line1, 'lợi nhuận '].join(' · ')),
            TextSpan(
              text: _money(p.profit),
              style: p.profit < 0 ? TextStyle(color: danger) : null,
            ),
            TextSpan(text: '\n${line2.join(' · ')}'),
          ],
        ),
      ),
      subtitleMaxLines: 3,
      onTap: () => ref.read(salesOverviewWhoProvider.notifier).state = p.userId,
    );
  }
}

class _DetailGroup extends StatelessWidget {
  const _DetailGroup({required this.rows, required this.score});

  final List<SalesDetailRow> rows;
  final int? score;

  static String _fmt(double v, SalesUnit u) => switch (u) {
    SalesUnit.money => Formatters.money(v),
    SalesUnit.percent => '${_dec(v)}%',
    SalesUnit.count => _dec(v),
  };

  static String _dec(double v) => v == v.roundToDouble()
      ? Formatters.number(v)
      : v.toStringAsFixed(1).replaceAll('.', ',');

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: OmniGroupSection.gap),
    child: OmniGroupSection(
      key: const ValueKey('sales-overview-detail'),
      title: 'Chi tiết KPI · ${rows.length} chỉ tiêu',
      trailingTitle: score == null ? null : _Muted('$score điểm', strong: true),
      dividerIndent: 16,
      children: [
        for (final r in rows)
          OmniMoneyRow(
            title: r.metric.label,
            amount: '${r.pct.round()}%',
            subtitle: Text(
              '${_fmt(r.value, r.metric.unit)} / '
              '${r.metric.down ? '≤ ' : ''}${_fmt(r.target, r.metric.unit)}'
              ' · trọng số ${_dec(r.weight)}%',
            ),
            subtitleMaxLines: 2,
          ),
      ],
    ),
  );
}

class _RankGroup extends StatelessWidget {
  const _RankGroup({required this.people, required this.meId});

  final SalesSummary people;
  final String? meId;

  @override
  Widget build(BuildContext context) {
    final ranked = people.ranked;
    final month = int.tryParse(people.month.split('-').last) ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: OmniGroupSection.gap),
      child: ranked.isEmpty
          ? OmniGroupSection(
              title: 'Thi đua tháng $month',
              children: const [
                OmniEmptyState(
                  compact: true,
                  icon: LucideIcons.chartColumn,
                  title: 'Chưa có số của ai trong tháng này',
                ),
              ],
            )
          : OmniGroupSection(
              key: const ValueKey('sales-overview-rank'),
              title: 'Thi đua tháng $month',
              trailingTitle: const _Muted('theo lợi nhuận'),
              dividerIndent: 56,
              children: [
                for (final (i, p) in ranked.indexed)
                  OmniMoneyRow(
                    leading: OmniNumberTile(i + 1, active: i == 0),
                    title:
                        '${p.displayName}${p.userId == meId ? ' (bạn)' : ''}',
                    amount: _money(p.profit),
                    amountColor: _neg(context, p.profit),
                    subtitle: Text(
                      '${p.orders} đơn · doanh thu '
                      '${Formatters.money(p.revenue)}',
                    ),
                  ),
              ],
            ),
    );
  }
}

class _RecentGroup extends StatelessWidget {
  const _RecentGroup({required this.orders, required this.team});

  final List<SalesSummaryOrder> orders;
  final bool team;

  static String _status(String s) => switch (s) {
    'new' || 'pending' => 'Chờ duyệt',
    'processing' => 'Chờ giao',
    'ready' => 'Sẵn sàng giao',
    'delivered' => 'Đã giao',
    'completed' => 'Hoàn tất',
    'cancelled' => 'Đã huỷ',
    'merged' => 'Đã gộp',
    _ => s,
  };

  static OmniTone _tone(String s) => switch (s) {
    'new' || 'pending' => OmniTone.warning,
    'processing' || 'ready' => OmniTone.info,
    'cancelled' => OmniTone.danger,
    _ => OmniTone.neutral,
  };

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) return const SizedBox.shrink();
    final router = GoRouter.maybeOf(context);
    final shown = orders.take(3).toList();
    return Padding(
      padding: const EdgeInsets.only(top: OmniGroupSection.gap),
      child: OmniGroupSection(
        key: const ValueKey('sales-overview-recent'),
        title: 'Đơn hàng gần đây',
        trailingTitle: router == null
            ? null
            : TextButton(
                key: const ValueKey('sales-overview-recent-all'),
                onPressed: () => router.pushNamed(OrdersRoutes.list),
                child: const Text('Xem tất cả'),
              ),
        dividerIndent: 16,
        children: [
          for (final o in shown)
            OmniMoneyRow(
              key: ValueKey('sales-overview-order-${o.id}'),
              title: o.customerName ?? 'Khách lẻ',
              amount: Formatters.money(o.total),
              subtitle: Text(
                [
                  [
                    o.code ?? 'Đơn chưa có mã',
                    if (o.createdAt != null) Formatters.dayMonth(o.createdAt!),
                  ].join(' · '),
                  if (o.outstanding > 0)
                    'Còn nợ ${Formatters.money(o.outstanding)}',
                  if (o.costProvisional) 'Giá vốn tạm tính',
                ].join('\n'),
              ),
              subtitleMaxLines: 3,
              status: OmniStatusLabel(
                label: _status(o.status),
                tone: _tone(o.status),
              ),
              onTap: router == null || o.id.isEmpty
                  ? null
                  : () => router.pushNamed(
                      OrdersRoutes.detail,
                      pathParameters: {'orderId': o.id},
                    ),
            ),
        ],
      ),
    );
  }
}

class _Muted extends StatelessWidget {
  const _Muted(this.text, {this.strong = false});

  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      text,
      style: OmniType.caption.copyWith(
        color: strong ? scheme.onSurface : scheme.onSurfaceVariant,
        fontWeight: strong ? FontWeight.w600 : null,
        fontFeatures: OmniType.tabular,
      ),
    );
  }
}

/// "Xem của Cả đội ⌄" — cùng kiểu với Đơn cần xử lý; người xếp theo lợi
/// nhuận.
class _WhoChip extends ConsumerWidget {
  const _WhoChip({required this.summary, required this.who, required this.me});

  final SalesSummary summary;
  final String? who;
  final String? me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = summary.ranked;
    String nameOf(SalesSummaryPerson p) =>
        '${p.displayName}${p.userId == me ? ' (bạn)' : ''}';
    final current = who == null
        ? 'Cả đội'
        : people.where((p) => p.userId == who).map(nameOf).firstOrNull ??
              'Không rõ tên';
    return Padding(
      padding: const EdgeInsets.only(bottom: OmniSpacing.sm),
      child: OmniMenuChip(
        key: const ValueKey('sales-overview-who'),
        label: 'Xem của $current',
        icon: LucideIcons.users,
        onTap: (rect) async {
          final picked = await showOmniAnchoredMenu<String>(
            context: context,
            anchor: rect,
            semanticsLabel: 'Xem của',
            builder: (menu) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                OmniAnchoredMenuItem(
                  icon: LucideIcons.users,
                  label: 'Cả đội',
                  trailing: who == null ? const Icon(LucideIcons.check) : null,
                  onTap: () => Navigator.of(menu).pop(''),
                ),
                for (final p in people)
                  OmniAnchoredMenuItem(
                    icon: LucideIcons.user,
                    label: nameOf(p),
                    trailing: who == p.userId
                        ? const Icon(LucideIcons.check)
                        : null,
                    onTap: () => Navigator.of(menu).pop(p.userId),
                  ),
              ],
            ),
          );
          if (picked == null) return;
          ref.read(salesOverviewWhoProvider.notifier).state = picked.isEmpty
              ? null
              : picked;
        },
      ),
    );
  }
}
