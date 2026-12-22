import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';
import 'sales_process.dart';

/// Việc còn lại của một người / cả đội (`todo` của `GET /sales/summary`):
/// chờ duyệt, chưa giao, chưa thu đủ, giữ hàng quá hạn chưa cọc.
typedef SalesSummaryTodo = ({int wait, int ship, int owe, int hold});

SalesSummaryTodo _todo(Object? v) {
  final j = v is Map ? v.cast<String, dynamic>() : const <String, dynamic>{};
  return (
    wait: j.intOr('wait'),
    ship: j.intOr('ship'),
    owe: j.intOr('owe'),
    hold: j.intOr('hold'),
  );
}

int _money(Map<String, dynamic> j, String k) => (j.dbl(k) ?? 0).round();

/// Một người bán trong tháng: doanh thu / lợi nhuận GỒM VAT ([revenue],
/// [profit]) và tiền hàng ([revenueNet], [profitNet] — chỉ tiêu KPI tính trên
/// tiền hàng, quyết định VAT 06/12/2026).
@immutable
class SalesSummaryPerson {
  const SalesSummaryPerson({
    required this.userId,
    this.name,
    this.membershipId,
    this.revenue = 0,
    this.revenueNet = 0,
    this.profit = 0,
    this.profitNet = 0,
    this.orders = 0,
    this.oweAmount = 0,
    this.pendingDeliveryRevenue = 0,
    this.pendingDeliveryProfit = 0,
    this.todo = (wait: 0, ship: 0, owe: 0, hold: 0),
  });

  factory SalesSummaryPerson.fromJson(Map<String, dynamic> j) =>
      SalesSummaryPerson(
        userId: j.str('user_id') ?? '',
        name: j.str('name'),
        membershipId: j.str('membership_id'),
        revenue: _money(j, 'revenue'),
        revenueNet: _money(j, 'revenue_net'),
        profit: _money(j, 'profit'),
        profitNet: _money(j, 'profit_net'),
        orders: j.intOr('orders'),
        oweAmount: _money(j, 'owe_amount'),
        pendingDeliveryRevenue: _money(j, 'pending_delivery_revenue'),
        pendingDeliveryProfit: _money(j, 'pending_delivery_profit'),
        todo: _todo(j['todo']),
      );

  final String userId;
  final String? name;

  /// Người của chỉ tiêu KPI (`subject.id` của `/kpi/overview`, `/kpi/my`).
  final String? membershipId;
  final int revenue;
  final int revenueNet;
  final int profit;
  final int profitNet;
  final int orders;
  final int oweAmount;
  final int pendingDeliveryRevenue;
  final int pendingDeliveryProfit;
  final SalesSummaryTodo todo;

  String get displayName {
    final n = name?.trim() ?? '';
    return n.isEmpty ? 'Không rõ tên' : n;
  }
}

/// Tổng đơn không gắn Sale (`company` của `GET /sales/summary`, Đợt 3).
@immutable
class SalesSummaryCompany {
  const SalesSummaryCompany({
    this.revenue = 0,
    this.revenueNet = 0,
    this.profit = 0,
    this.profitNet = 0,
    this.orders = 0,
    this.oweAmount = 0,
    this.pendingDeliveryRevenue = 0,
    this.todo = (wait: 0, ship: 0, owe: 0, hold: 0),
  });

  factory SalesSummaryCompany.fromJson(Map<String, dynamic> j) =>
      SalesSummaryCompany(
        revenue: _money(j, 'revenue'),
        revenueNet: _money(j, 'revenue_net'),
        profit: _money(j, 'profit'),
        profitNet: _money(j, 'profit_net'),
        orders: j.intOr('orders'),
        oweAmount: _money(j, 'owe_amount'),
        pendingDeliveryRevenue: _money(j, 'pending_delivery_revenue'),
        todo: _todo(j['todo']),
      );

  final int revenue;
  final int revenueNet;
  final int profit;
  final int profitNet;
  final int orders;
  final int oweAmount;
  final int pendingDeliveryRevenue;
  final SalesSummaryTodo todo;

  bool get hasData => orders > 0 || revenue > 0;
}

/// Tổng cả phạm vi đang xem.
@immutable
class SalesSummaryTeam {
  const SalesSummaryTeam({
    this.revenue = 0,
    this.profit = 0,
    this.orders = 0,
    this.oweAmount = 0,
    this.belowCost = 0,
    this.pendingDeliveryRevenue = 0,
    this.pendingDeliveryProfit = 0,
    this.todo = (wait: 0, ship: 0, owe: 0, hold: 0),
  });

  factory SalesSummaryTeam.fromJson(Map<String, dynamic> j) => SalesSummaryTeam(
    revenue: _money(j, 'revenue'),
    profit: _money(j, 'profit'),
    orders: j.intOr('orders'),
    oweAmount: _money(j, 'owe_amount'),
    belowCost: j.intOr('below_cost'),
    pendingDeliveryRevenue: _money(j, 'pending_delivery_revenue'),
    pendingDeliveryProfit: _money(j, 'pending_delivery_profit'),
    todo: _todo(j['todo']),
  );

  final int revenue;
  final int profit;
  final int orders;
  final int oweAmount;

  /// Số đơn bán dưới giá vốn trong tháng.
  final int belowCost;
  final int pendingDeliveryRevenue;
  final int pendingDeliveryProfit;
  final SalesSummaryTodo todo;
}

/// Đơn gần đây (`recent_orders`).
@immutable
class SalesSummaryOrder {
  const SalesSummaryOrder({
    required this.id,
    this.code,
    this.status = '',
    this.customerName,
    this.total = 0,
    this.outstanding = 0,
    this.createdAt,
    this.costProvisional = false,
  });

  factory SalesSummaryOrder.fromJson(Map<String, dynamic> j) =>
      SalesSummaryOrder(
        id: j.str('id') ?? '',
        code: j.str('code'),
        status: j.str('status') ?? '',
        customerName: j.str('customer_name'),
        total: _money(j, 'total'),
        outstanding: _money(j, 'outstanding'),
        createdAt: _date(j['closed_at']) ?? _date(j['created_at']),
        costProvisional: j['cost_provisional'] == true,
      );

  final String id;
  final String? code;
  final String status;
  final String? customerName;
  final int total;
  final int outstanding;
  final DateTime? createdAt;
  final bool costProvisional;
}

DateTime? _date(Object? v) =>
    v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toLocal() : null;

/// `GET /sales/summary` (Tổng quan bán hàng, ban-hang-moi 12/12/2026): doanh
/// số theo mốc đơn từ sổ KPI, việc cần làm, chuỗi 6 tháng, đơn gần đây.
/// `cash` = tháng trước khi chuyển sổ (tiền thực thu). App không tự cộng
/// tiền: chỉ chọn dòng, xếp hạng, đổi chỉ tiêu ra % (như web `sales-home.ts`).
@immutable
class SalesSummary {
  const SalesSummary({
    required this.month,
    this.cash = false,
    this.countWhen,
    this.scopeUserIds,
    this.people = const [],
    this.company,
    this.team = const SalesSummaryTeam(),
    this.series = const [],
    this.recentOrders = const [],
  });

  factory SalesSummary.fromJson(Map<String, dynamic> j) {
    final scope = j['scope_user_ids'];
    final companyRaw = j['company'];
    return SalesSummary(
      month: j.str('month') ?? '',
      cash: j.str('basis') == 'cash',
      countWhen: SalesCountWhen.parse(j['count_when']),
      scopeUserIds: scope is List ? [for (final s in scope) '$s'] : null,
      people: j.mapList('people').map(SalesSummaryPerson.fromJson).toList(),
      company: companyRaw is Map
          ? SalesSummaryCompany.fromJson(companyRaw.cast<String, dynamic>())
          : null,
      team: SalesSummaryTeam.fromJson(
        j['team'] is Map
            ? (j['team'] as Map).cast<String, dynamic>()
            : const {},
      ),
      series: [
        for (final s in j.mapList('series'))
          (month: s.str('month') ?? '', revenue: _money(s, 'revenue')),
      ],
      recentOrders: j
          .mapList('recent_orders')
          .map(SalesSummaryOrder.fromJson)
          .toList(),
    );
  }

  /// `yyyy-MM`.
  final String month;

  /// Tháng tính theo tiền đã thu (trước khi chuyển sang tính theo đơn).
  final bool cash;
  final SalesCountWhen? countWhen;

  /// Người trong phạm vi xem; null = cả công ty.
  final List<String>? scopeUserIds;
  final List<SalesSummaryPerson> people;

  /// Tổng đơn không gắn Sale (`__company__`); null = API cũ không gửi.
  final SalesSummaryCompany? company;
  final SalesSummaryTeam team;
  final List<({String month, int revenue})> series;
  final List<SalesSummaryOrder> recentOrders;

  /// Chọn được "Cả đội" / từng người khi phạm vi > 1 người.
  bool get canPickPeople => scopeUserIds == null || scopeUserIds!.length > 1;

  /// Xếp hạng thi đua: lợi nhuận tiền hàng rồi doanh thu tiền hàng (như API).
  List<SalesSummaryPerson> get ranked => [...people]
    ..sort(
      (a, b) => b.profitNet != a.profitNet
          ? b.profitNet.compareTo(a.profitNet)
          : b.revenueNet.compareTo(a.revenueNet),
    );

  SalesSummaryPerson? person(String userId) =>
      people.where((p) => p.userId == userId).firstOrNull;

  /// "theo đơn đã giao" — cách tháng này được tính.
  String get basisLabel {
    if (cash) return 'theo tiền đã thu';
    return switch (countWhen) {
      SalesCountWhen.confirm => 'theo đơn đã chốt',
      SalesCountWhen.paid => 'theo đơn đã thu đủ',
      _ => 'theo đơn đã giao',
    };
  }
}

/// Tiến độ một họ chỉ số so với chỉ tiêu.
typedef SalesProgress = ({double target, double value, int pct});

/// Gộp mục tiêu cùng họ (`sales.revenue`, `_new`, `_old`); bỏ `*_gross`.
/// Null khi chưa đặt chỉ tiêu (như web `goalProgress`).
SalesProgress? salesProgress(List<SalesGoal> goals, SalesFamily family) {
  final prefix = 'sales.${family.name}';
  final mine = goals.where(
    (g) =>
        (g.metric == prefix || g.metric.startsWith('${prefix}_')) &&
        !g.metric.endsWith('_gross'),
  );
  final target = mine.fold(0.0, (s, g) => s + g.target);
  if (mine.isEmpty || target <= 0) return null;
  final value = mine.fold(0.0, (s, g) => s + g.value);
  return (target: target, value: value, pct: (value / target * 100).round());
}

/// Mức hoa hồng đang đứng ("Mức 2 · 3%"); [toNext] null = mức cao nhất.
typedef SalesLevel = ({
  SalesFamily family,
  int tier,
  double rate,
  double? toNext,
});

/// Mức từ bậc đã lưu + giá trị của họ chỉ số (web `tierLevel`): bậc đầu tiên
/// có `to` > giá trị, không có thì bậc cuối.
SalesLevel? salesLevel(SalesCommissionLine line, double base) {
  final ts = line.tiers;
  if (ts.isEmpty) return null;
  var i = ts.indexWhere((t) => t.to != null && t.to! > base);
  if (i < 0) i = ts.length - 1;
  final last = i == ts.length - 1 || ts[i].to == null;
  return (
    family: line.family,
    tier: i + 1,
    rate: ts[i].rate,
    toNext: last ? null : ts[i].to! - base,
  );
}

/// Một chỉ số của bảng "Chi tiết KPI" (web `DETAIL_METRICS` +
/// `salesTargets.detail.metric`).
enum SalesDetailMetric {
  revenue('sales.revenue', 'Doanh thu', SalesUnit.money),
  profit('sales.profit', 'Lợi nhuận gộp', SalesUnit.money),
  margin('sales.margin', 'Biên lợi nhuận', SalesUnit.percent),
  orders('sales.orders', 'Số đơn hàng', SalesUnit.count),
  aov('sales.aov', 'Giá trị trung bình mỗi đơn', SalesUnit.money),
  dealer('sales.first_buyers_dealer', 'Khách mới có đơn · Đại lý'),
  retail('sales.first_buyers_retail', 'Khách mới có đơn · Khách lẻ'),
  ctv('sales.first_buyers_ctv', 'Khách mới có đơn · Giáo viên, CTV'),
  repeat('sales.repeat_buyers', 'Khách cũ mua lại'),
  collect(
    'sales.collect_rate',
    'Tỉ lệ thu tiền đơn đã giao',
    SalesUnit.percent,
  ),
  leads('sales.leads', 'Tiềm năng mới'),
  quotes('sales.quotes', 'Báo giá đã lập'),
  quoteRate('sales.quote_rate', 'Tỉ lệ chốt báo giá', SalesUnit.percent),
  contacted('sales.contacted_old', 'Lượt chăm sóc sau bán'),
  belowFloor(
    'sales.below_floor',
    'Đơn bán dưới giá sàn',
    SalesUnit.count,
    true,
  ),
  holdOverdue(
    'sales.hold_overdue',
    'Đơn giữ hàng quá hạn chưa cọc',
    SalesUnit.count,
    true,
  );

  const SalesDetailMetric(
    this.key,
    this.label, [
    this.unit = SalesUnit.count,
    this.down = false,
  ]);

  final String key;
  final String label;
  final SalesUnit unit;

  /// "Càng ít càng tốt": chỉ tiêu là mức tối đa.
  final bool down;

  /// Chỉ số của bảng cho một mục tiêu (gộp ô `_new` / `_old`).
  static SalesDetailMetric? of(String metric) {
    final family = metric.replaceFirst(RegExp(r'_(new|old)$'), '');
    return values.where((m) => m.key == family).firstOrNull;
  }
}

enum SalesUnit { money, count, percent }

/// Một dòng "Chi tiết KPI": mức đạt [pct] do API tính (trung bình theo trọng
/// số khi gộp ô), [points] = mức đạt × trọng số ÷ tổng trọng số.
typedef SalesDetailRow = ({
  SalesDetailMetric metric,
  double target,
  double value,
  double pct,
  double weight,
  double points,
});

/// Bảng chi tiết từ mục tiêu của chỉ tiêu (web `detailResult`); null khi chỉ
/// có Doanh thu / Lợi nhuận.
List<SalesDetailRow>? salesDetail(
  List<
    ({String metric, double target, double value, double weight, double pct})
  >
  goals,
) {
  final totalW = goals.fold(0.0, (s, g) => s + g.weight);
  final by = <SalesDetailMetric, List<int>>{};
  for (var i = 0; i < goals.length; i++) {
    final m = SalesDetailMetric.of(goals[i].metric);
    if (m != null) (by[m] ??= []).add(i);
  }
  if (!by.keys.any(
    (m) => m != SalesDetailMetric.revenue && m != SalesDetailMetric.profit,
  )) {
    return null;
  }
  return [
    for (final m in SalesDetailMetric.values)
      if (by[m] case final idx?)
        _row(m, [for (final i in idx) goals[i]], totalW),
  ];
}

SalesDetailRow _row(
  SalesDetailMetric m,
  List<
    ({String metric, double target, double value, double weight, double pct})
  >
  gs,
  double totalW,
) {
  final weight = gs.fold(0.0, (s, g) => s + g.weight);
  final pct = weight > 0
      ? gs.fold(0.0, (s, g) => s + g.pct * g.weight) / weight
      : gs.first.pct;
  return (
    metric: m,
    target: gs.fold(0.0, (s, g) => s + g.target),
    value: gs.fold(0.0, (s, g) => s + g.value),
    pct: pct,
    weight: (weight * 100).round() / 100,
    points: totalW > 0 ? pct * weight / totalW : 0,
  );
}

/// Chỉ tiêu Bán hàng của một người, ghép từ chỉ tiêu KPI dùng chung.
@immutable
class SalesPersonKpi {
  const SalesPersonKpi({
    this.revenue,
    this.profit,
    this.score,
    this.payout = 0,
    this.level,
    this.detail,
    this.scoreCap,
  });

  /// Từ mục tiêu + công thức đã lưu của chỉ tiêu (dòng `/kpi/overview` hoặc
  /// mục `/kpi/my`). [payout] = hoa hồng + thưởng tạm tính (đã trừ phạt; phần
  /// của mình khi chia đội).
  factory SalesPersonKpi.of({
    required List<
      ({String metric, double target, double value, double weight, double pct})
    >
    goals,
    required double score,
    required int payout,
    Map<String, dynamic>? rule,
    double? scoreCap,
  }) {
    final plain = [
      for (final g in goals)
        (metric: g.metric, target: g.target, value: g.value, weight: g.weight),
    ];
    final revenue = salesProgress(plain, SalesFamily.revenue);
    final profit = salesProgress(plain, SalesFamily.profit);
    final detail = salesDetail(goals);
    // Lợi nhuận trước doanh thu (`SalaryRules.lines` đã xếp), như web.
    final line = SalaryRules.of(goals: plain, rule: rule).lines.firstOrNull;
    final base = line == null ? null : salesProgress(plain, line.family)?.value;
    return SalesPersonKpi(
      revenue: revenue,
      profit: profit,
      score: revenue != null || profit != null || detail != null
          ? score.round()
          : null,
      payout: payout,
      level: line == null || base == null ? null : salesLevel(line, base),
      detail: detail,
      scoreCap: scoreCap,
    );
  }

  final SalesProgress? revenue;
  final SalesProgress? profit;

  /// Điểm KPI (%); null = chưa đặt chỉ tiêu.
  final int? score;
  final int payout;
  final SalesLevel? level;
  final List<SalesDetailRow>? detail;
  final double? scoreCap;

  bool get isEmpty => revenue == null && profit == null && detail == null;
}

/// Tổng chỉ tiêu cả đội = cộng chỉ tiêu từng người đang xem (web
/// `teamTargets`).
({SalesProgress? revenue, SalesProgress? profit, int payout, int payees})
salesTeamTargets(
  List<SalesSummaryPerson> people,
  Map<String, SalesPersonKpi> kpi,
) {
  SalesProgress? sum(SalesProgress? Function(SalesPersonKpi) pick) {
    var target = 0.0;
    var value = 0.0;
    for (final p in people) {
      final k = p.membershipId == null ? null : kpi[p.membershipId];
      final g = k == null ? null : pick(k);
      if (g == null) continue;
      target += g.target;
      value += g.value;
    }
    return target > 0
        ? (target: target, value: value, pct: (value / target * 100).round())
        : null;
  }

  final payouts = [
    for (final p in people)
      if (p.membershipId != null) kpi[p.membershipId]?.payout ?? 0,
  ];
  return (
    revenue: sum((k) => k.revenue),
    profit: sum((k) => k.profit),
    payout: payouts.fold(0, (s, v) => s + v),
    payees: payouts.where((v) => v > 0).length,
  );
}
