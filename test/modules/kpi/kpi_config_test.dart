import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/kpi/domain/kpi_config.dart';
import 'package:omni_app/modules/kpi/domain/kpi_rules.dart';
import 'package:omni_app/modules/kpi/domain/kpi_models.dart';

KpiOverviewRow row(
  String plan,
  String who, {
  String type = 'person',
  String? source = 'crm',
  String? template,
  KpiRewardCfg? reward,
  double target = 100000000,
  double score = 50,
}) => KpiOverviewRow(
  planId: plan,
  subject: KpiSubject(type: type, id: who, name: who.toUpperCase()),
  score: score,
  goals: [
    KpiGoal.fromJson({
      'metric': 'sales.profit',
      'target': target,
      'weight': 100,
    }),
  ],
  source: source,
  templateId: template,
  rewardRule: reward,
);

void main() {
  group('hoa hồng ↔ cấu hình thưởng (port commission.ts)', () {
    test('x% tối đa C = một mốc tăng dần, đọc lại đúng', () {
      const rule = CommissionRate(
        metric: 'sales.profit',
        ratePct: 3,
        cap: 6000000,
      );
      final r = rewardOfCommission(rule);
      expect(r.enabled, isTrue);
      expect(r.tiers.single.at, 200000000);
      expect(r.tiers.single.amount, 6000000);
      expect(r.tiers.single.ramp, isTrue);
      expect(commissionOfReward(r), rule);
    });

    test('không giới hạn: mốc ở trần, đọc lại cap = null', () {
      const rule = CommissionRate(metric: 'sales.revenue', ratePct: 2.5);
      final back = commissionOfReward(rewardOfCommission(rule));
      expect(back, rule);
    });

    test('theo mức đạt và không có', () {
      const tiers = CommissionTiers(
        metric: 'sales.profit',
        tiers: [
          KpiTierCfg(at: 100, amount: 10),
          KpiTierCfg(at: 200, amount: 30),
        ],
      );
      expect(commissionOfReward(rewardOfCommission(tiers)), tiers);
      expect(
        commissionOfReward(rewardOfCommission(const CommissionNone())),
        const CommissionNone(),
      );
      expect(commissionOfReward(null), const CommissionNone());
    });

    test('tạm tính: % có trần, mức đạt bậc thang', () {
      const rate = CommissionRate(
        metric: 'sales.profit',
        ratePct: 3,
        cap: 5000000,
      );
      expect(commissionFor(rate, 100000000), 3000000);
      expect(commissionFor(rate, 300000000), 5000000);
      expect(commissionFor(rate, -1), 0);
      const tiers = CommissionTiers(
        metric: 'sales.profit',
        tiers: [
          KpiTierCfg(at: 100, amount: 10),
          KpiTierCfg(at: 200, amount: 30),
        ],
      );
      expect(commissionFor(tiers, 150), 10);
      expect(commissionFor(tiers, 250), 30);
    });
  });

  group('Bán hàng › Chỉ tiêu & hoa hồng (port sales-rows.ts)', () {
    final tpl = KpiTemplate.fromJson({
      'id': 't1',
      'name': 'Hoa hồng · Ad Canvas',
      'subject_type': 'person',
      'version': 2,
      'reward': rewardOfCommission(
        const CommissionRate(metric: 'sales.profit', ratePct: 3),
      ).toJson(),
    });

    test('gom nhóm theo mẫu, đánh dấu mức riêng, người lẻ, bỏ nguồn khác', () {
      final group = rewardOfCommission(
        const CommissionRate(metric: 'sales.profit', ratePct: 3),
      );
      final own = rewardOfCommission(
        const CommissionRate(metric: 'sales.profit', ratePct: 5),
      );
      final entries = salesEntries(
        [
          row('p1', 'a', template: 't1', reward: group),
          row('p2', 'b', template: 't1', reward: own),
          row('p3', 'c'),
          row('p4', 'team1', type: 'team'),
          row('p5', 'd', source: 'tasks'),
        ],
        [tpl],
      );
      expect(entries.map((e) => e.key), ['g:t1', 'p:p3', 't:p4']);
      final g = entries.first as SalesGroup;
      expect(groupNameOf(g.template), 'Ad Canvas');
      expect([for (final m in g.members) m.own], [false, true]);
    });

    test('mẫu hoa hồng không có ai trong tháng thì không hiện', () {
      expect(salesEntries([row('p3', 'c')], [tpl]).single, isA<SalesPerson>());
    });

    test('tổng chỉ tiêu cộng từng người, mức đạt trung bình', () {
      final rows = [row('a', 'a', score: 40), row('b', 'b', score: 80)];
      expect(targetTotals(rows), [('sales.profit', 200000000.0)]);
      expect(avgScore(rows), 60);
    });
  });

  test('KPI đội thợ: chỉ nguồn tasks, đội trước người', () {
    final rows = workshopRows([
      row('1', 'nam', source: 'tasks'),
      row('2', 'to-a', type: 'team', source: 'tasks'),
      row('3', 'x'),
    ]);
    expect(rows.map((r) => r.planId), ['2', '1']);
  });

  test('sửa chỉ tiêu giữ nguyên khoá không đổi (counting, hệ số, lỗi)', () {
    final p = KpiPlanConfig.fromJson({
      'plan': {
        'id': 'p1',
        'version': 7,
        'subject': {'type': 'team', 'id': 'u1'},
        'subject_name': 'Tổ A',
        'title': null,
        'goals': [
          {'metric': 'work.trees_approved', 'target': 100, 'weight': 100},
        ],
        'reward': {
          'enabled': true,
          'mode': 'tiers',
          'metric': 'x',
          'tiers': [],
        },
        'penalties': {
          'rules': [
            {'kind': 'late', 'amount': 50000},
          ],
          'pct_on': false,
          'pct': [],
          'cap_pct': 30,
        },
        'split': {
          'mode': 'percent',
          'members': [
            {'membership_id': 'm1', 'weight': 60},
          ],
        },
        'show': {'mine': true, 'rank_names': false},
        'counting': {
          'approvers': ['m9'],
        },
        'period': '2026-12',
      },
    });
    expect(p.version, 7);
    expect(p.config.containsKey('period'), isFalse);
    final out = KpiRules(p.config, subjectType: 'team')
        .withTarget(120)
        .withSplit(
          KpiSplitCfg.fromJson(
            p.config['split'] as Map<String, dynamic>,
          ).copyWith(mode: 'coefficient'),
        )
        .withPenalties(
          KpiPenaltiesCfg.fromJson(
            p.config['penalties'] as Map<String, dynamic>,
          ).withCap(20),
        )
        .config;
    expect(out['counting'], {
      'approvers': ['m9'],
    });
    expect((out['goals'] as List).first['target'], 120);
    expect(out['split']['mode'], 'coefficient');
    expect(out['split']['members'], hasLength(1));
    expect(out['penalties']['cap_pct'], 20);
    expect(out['penalties']['rules'], hasLength(1));
    // Bản gốc không bị đổi theo.
    expect((p.config['goals'] as List).first['target'], 100);
  });

  test('chỉ tiêu CRM: ô trống giữ số đang có, giữ Liên hệ / Báo giá', () {
    const cur = CrmTarget({
      'owner_user_id': 'u1',
      'period_month': '2026-12',
      'target_contacted_new': 20,
      'target_quotes_new': 5,
      'target_revenue_new': 90,
      'target_revenue_old': 10,
      'target_profit_new': 30,
    });
    final keep = crmTargetItem(
      userId: 'u1',
      current: cur,
      split: false,
      revenue: (n: null, o: null),
      profit: (n: 50, o: null),
      withProfit: true,
    );
    expect(keep['target_contacted_new'], 20);
    expect(keep['target_quotes_new'], 5);
    expect(keep['target_revenue_new'], 90);
    expect(keep['target_revenue_old'], 10);
    expect(keep['target_profit_new'], 50);
    expect(keep['target_profit_old'], isNull);
    final noProfit = crmTargetItem(
      userId: 'u1',
      current: null,
      split: false,
      revenue: (n: 100, o: 7),
      profit: (n: 1, o: null),
      withProfit: false,
    );
    expect(noProfit.containsKey('target_profit_new'), isFalse);
    // Không tách khách mới / cũ: ô cũ không gửi số.
    expect(noProfit['target_revenue_old'], isNull);
  });

  test('áp mẫu: ánh xạ đối tượng → chỉ tiêu (tạo + đè thưởng), đếm bỏ qua', () {
    final r = KpiApplyResult.fromJson({
      'created': [
        {
          'id': 'p1',
          'subject': {'type': 'person', 'id': 'm1'},
          'period': 'x',
        },
      ],
      'updated': [
        {
          'id': 'p2',
          'subject': {'type': 'person', 'id': 'm2'},
          'period': 'x',
        },
      ],
      'skipped': [
        {
          'subject': {'type': 'person', 'id': 'm3'},
          'reason': 'closed',
        },
      ],
    });
    expect(r.planOf, {'m1': 'p1', 'm2': 'p2'});
    expect(r.skipped, 1);
  });
}
