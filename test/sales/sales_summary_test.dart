import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/sales/domain/sales_process.dart';
import 'package:omni_app/modules/sales/domain/sales_summary.dart';

typedef _G = ({
  String metric,
  double target,
  double value,
  double weight,
  double pct,
});

_G _g(String m, double target, double value, {double w = 0, double? pct}) => (
  metric: m,
  target: target,
  value: value,
  weight: w,
  pct: pct ?? (target > 0 ? value / target * 100 : 0),
);

const _rule = {
  'lines': [
    {
      'metric': 'sales.profit',
      'mode': 'prog',
      'tiers': [
        {'from': 0, 'to': 20000000, 'rate': 2},
        {'from': 20000000, 'to': 35000000, 'rate': 3},
        {'from': 35000000, 'to': null, 'rate': 5},
      ],
    },
  ],
};

void main() {
  test('đọc /sales/summary: tiền đủ số, phạm vi, cách tính, xếp hạng', () {
    final s = SalesSummary.fromJson({
      'month': '2026-12',
      'basis': 'credit',
      'count_when': 'deliver',
      'scope_user_ids': ['u1'],
      'people': [
        {
          'user_id': 'u1',
          'name': 'Trang',
          'membership_id': 'm1',
          'revenue': 108500000,
          'revenue_net': 98636364,
          'profit': 21400000,
          'profit_net': 19454545,
          'orders': 6,
          'owe_amount': 20500000,
          'todo': {'wait': 0, 'ship': 2, 'owe': 1, 'hold': 0},
        },
        {
          'user_id': 'u2',
          'name': 'Khoa',
          'revenue': 142000000,
          'revenue_net': 129090909,
          'profit': 28900000,
          'profit_net': 26272727,
          'orders': 8,
          'owe_amount': 0,
          'todo': {'wait': 0, 'ship': 0, 'owe': 0, 'hold': 0},
        },
      ],
      'team': {
        'revenue': 250500000,
        'profit': 50300000,
        'orders': 14,
        'owe_amount': 20500000,
        'below_cost': 1,
        'todo': {'wait': 2, 'ship': 2, 'owe': 1, 'hold': 1},
      },
      'series': [
        {'month': '2026-11', 'revenue': 134000000},
        {'month': '2026-12', 'revenue': 108500000},
      ],
      'recent_orders': [
        {
          'id': 'o1',
          'code': 'DH-1',
          'status': 'delivered',
          'customer_name': 'Lê Thu Hà',
          'total': 68000000,
          'outstanding': 0,
          'closed_at': '2026-12-12T03:00:00Z',
        },
      ],
    });
    expect(s.canPickPeople, isFalse);
    expect(s.basisLabel, 'theo đơn đã giao');
    expect(s.person('u1')!.todo.ship, 2);
    expect(s.ranked.map((p) => p.userId), ['u2', 'u1']);
    expect(s.team.belowCost, 1);
    expect(s.series.last.revenue, 108500000);
    expect(s.recentOrders.single.createdAt, isNotNull);
    expect(
      SalesSummary.fromJson({'month': '2026-06', 'basis': 'cash'}).basisLabel,
      'theo tiền đã thu',
    );
    expect(SalesSummary.fromJson({'month': 'x'}).canPickPeople, isTrue);
  });

  test('tiến độ gộp ô _new / _old, bỏ _gross; chưa đặt chỉ tiêu → null', () {
    final goals = [
      (metric: 'sales.revenue_new', target: 100.0, value: 50.0, weight: 0.0),
      (metric: 'sales.revenue_old', target: 50.0, value: 58.0, weight: 0.0),
      (metric: 'sales.revenue_gross', target: 999.0, value: 999.0, weight: 0.0),
    ];
    expect(salesProgress(goals, SalesFamily.revenue), (
      target: 150.0,
      value: 108.0,
      pct: 72,
    ));
    expect(salesProgress(goals, SalesFamily.profit), isNull);
  });

  test('mức hoa hồng: giữa bậc còn bao nhiêu; bậc cuối là cao nhất', () {
    final line = SalaryRules.of(goals: const [], rule: _rule).lines.single;
    final mid = salesLevel(line, 21400000)!;
    expect((mid.tier, mid.rate, mid.toNext), (2, 3.0, 13600000.0));
    final top = salesLevel(line, 50000000)!;
    expect((top.tier, top.toNext), (3, null));
  });

  test(
    'bảng chi tiết: null khi chỉ Doanh thu / Lợi nhuận; điểm theo trọng số',
    () {
      expect(
        salesDetail([
          _g('sales.revenue', 100, 72, w: 50),
          _g('sales.profit', 10, 6, w: 50),
        ]),
        isNull,
      );
      final rows = salesDetail([
        _g('sales.revenue', 150, 108, w: 40),
        _g('sales.profit', 35, 21.35, w: 40),
        _g('sales.first_buyers_retail_new', 3, 1, w: 10, pct: 33.33),
        _g('sales.first_buyers_retail_old', 2, 2, w: 10, pct: 100),
      ])!;
      expect(rows.map((r) => r.metric), [
        SalesDetailMetric.revenue,
        SalesDetailMetric.profit,
        SalesDetailMetric.retail,
      ]);
      final retail = rows.last;
      expect((retail.target, retail.value, retail.weight), (5.0, 3.0, 20.0));
      expect(retail.pct, closeTo(66.67, .01));
      expect(rows.first.points, closeTo(28.8, .001));
    },
  );

  test('chỉ tiêu một người + tổng cả đội', () {
    final k = SalesPersonKpi.of(
      goals: [
        _g('sales.revenue', 150000000, 108500000, w: 50),
        _g('sales.profit', 35000000, 21400000, w: 50),
      ],
      score: 65.4,
      payout: 3210000,
      rule: _rule,
    );
    expect(k.revenue!.pct, 72);
    expect(k.score, 65);
    expect(k.level!.family, SalesFamily.profit);
    expect(k.level!.toNext, 13600000);
    expect(k.detail, isNull);

    final none = SalesPersonKpi.of(goals: const [], score: 0, payout: 0);
    expect((none.isEmpty, none.score, none.level), (true, null, null));

    final team = salesTeamTargets(
      const [
        SalesSummaryPerson(userId: 'u1', membershipId: 'm1'),
        SalesSummaryPerson(userId: 'u2', membershipId: 'm2'),
        SalesSummaryPerson(userId: 'u3'),
      ],
      {'m1': k, 'm2': none},
    );
    expect(team.revenue!.target, 150000000);
    expect(team.profit!.pct, 61);
    expect(team.payout, 3210000);
    expect(team.payees, 1);
  });
}
