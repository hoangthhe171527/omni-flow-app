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
  Map<String, dynamic>? commission,
  double? scoreCap,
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
  commissionRule: commission,
  scoreCap: scoreCap,
);

Map<String, dynamic> rate(double pct, {String mode = 'prog'}) => {
  'lines': [
    {
      'metric': 'sales.profit',
      'mode': mode,
      'tiers': [
        {'from': 0, 'to': null, 'rate': pct},
      ],
    },
  ],
  'score_bonus': null,
  'target_bonus': <Object>[],
  'lead_bonus': null,
};

void main() {
  group('Bán hàng › Chỉ tiêu & hoa hồng (port sales-rows.ts)', () {
    final tpl = KpiTemplate.fromJson({
      'id': 't1',
      'name': 'Hoa hồng · Ad Canvas',
      'subject_type': 'person',
      'version': 2,
      'commission': rate(3),
      'score_cap': 120,
    });

    test('gom nhóm theo mẫu, đánh dấu công thức riêng, người lẻ, bỏ nguồn '
        'khác', () {
      // Cùng công thức dù khác kiểu số (3 vs 3.0) và thứ tự khoá: theo nhóm.
      final same = {
        'target_bonus': <Object>[],
        'lead_bonus': null,
        'score_bonus': null,
        'lines': [
          {
            'tiers': [
              {'rate': 3.0, 'to': null, 'from': 0.0},
            ],
            'mode': 'prog',
            'metric': 'sales.profit',
          },
        ],
      };
      final entries = salesEntries(
        [
          row('p1', 'a', template: 't1', commission: same, scoreCap: 120),
          row('p2', 'b', template: 't1', commission: rate(5), scoreCap: 120),
          row('p6', 'e', template: 't1', commission: rate(3)),
          row('p3', 'c'),
          row('p4', 'team1', type: 'team'),
          row('p5', 'd', source: 'tasks'),
        ],
        [tpl],
      );
      expect(entries.map((e) => e.key), ['g:t1', 'p:p3', 't:p4']);
      final g = entries.first as SalesGroup;
      expect(groupNameOf(g.template), 'Ad Canvas');
      // Khác tỉ lệ, hoặc khác trần mức đạt → riêng.
      expect([for (final m in g.members) m.own], [false, true, true]);
    });

    test('cấu hình gửi lại giữ commission + score_cap', () {
      expect(kpiConfigKeys, containsAll(['commission', 'score_cap']));
      expect(tpl.commission, rate(3));
      expect(tpl.scoreCap, 120);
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

  test('carried_from: nhãn "Giống tháng 11" / "Đã sửa cho tháng 12"', () {
    KpiPlanConfig of(Object? carried) => KpiPlanConfig.fromJson({
      'plan': {
        'id': 'p',
        'period': '2026-12',
        'version': 1,
        'carried_from': carried,
        'counting': {'unit': 'points'},
      },
      'result': {
        'goals': [
          {'metric': 'work.trees_approved', 'target': 60, 'value': 34},
        ],
      },
    });
    final same = of({'plan_id': 'o', 'period': '2026-11', 'same': true});
    expect(same.carriedFrom!.label(same.period), 'Giống tháng 11');
    final edited = of({'plan_id': 'o', 'period': '2026-11', 'same': false});
    expect(edited.carriedFrom!.label(edited.period), 'Đã sửa cho tháng 12');
    expect(of(null).carriedFrom, isNull);
    expect(same.achieved, 34);
    expect(same.countUnit, 'điểm');
    // carried_from là khoá server: không gửi lại trong cấu hình.
    expect(same.config.containsKey('carried_from'), isFalse);
  });
}
