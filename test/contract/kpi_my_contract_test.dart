import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/kpi/domain/kpi_models.dart';

/// `GET /kpi/my` (omni-flow-api `KpiOverviewService::my`, K1 #156). Bản ghi
/// dựng theo đúng khoá của service + `KpiPlanFlowTest` (chưa có tenant thật
/// chạy K1 để chép phản hồi); khoá nào đổi tên ở API thì bài này đỏ trước khi
/// màn "KPI của tôi" im lặng hiện 0.
void main() {
  late Map<String, dynamic> data;

  setUpAll(() {
    final file = File('test/contract/fixtures/kpi_my.json');
    expect(file.existsSync(), isTrue, reason: 'Thiếu bản ghi kpi_my.json.');
    data = ((jsonDecode(file.readAsStringSync()) as Map)['data'] as Map)
        .cast<String, dynamic>();
  });

  test('mỗi mục có đủ khoá app đọc (KpiOverviewService::my)', () {
    const itemKeys = {
      'plan_id',
      'subject',
      'title',
      'closed',
      'goals',
      'score',
      'reward',
      'deducted',
      'pool',
      'mine',
    };
    const rewardKeys = {
      'enabled',
      'mode',
      'n',
      'gross',
      'next',
      'next_tier',
      'tiers',
    };
    const goalKeys = {'metric', 'target', 'weight', 'value', 'pct'};
    const mineKeys = {'amount', 'expected', 'weight', 'workdays'};

    final items = (data['items'] as List).cast<Map<String, dynamic>>();
    expect(items, hasLength(2));
    for (final i in items) {
      expect(i.keys.toSet(), itemKeys);
      expect((i['reward'] as Map).keys.toSet(), rewardKeys);
      for (final g in (i['goals'] as List).cast<Map>()) {
        expect(g.keys.toSet(), goalKeys);
      }
      expect((i['mine'] as Map).keys.toSet(), mineKeys);
      expect((i['subject'] as Map).keys, containsAll(['type', 'id', 'name']));
    }
  });

  test('đọc ra đúng số: điểm, mốc, thưởng tạm tính, phần của tôi', () {
    final my = KpiMy.fromJson(data, '2026-11');
    expect(my.period, '2026-11');
    expect(my.items, hasLength(2));

    final me = my.primary!;
    expect(me.isTeam, isFalse);
    expect(me.goals.map((g) => g.metric), ['sales.revenue', 'sales.profit']);
    expect(me.goals.first.value, 412500000);
    expect(me.goals.last.pct, closeTo(109.11, .001));
    expect(me.score, closeTo(96.9, .001));
    expect(me.reward.byPercent, isTrue);
    expect(me.reward.gross, 6500000);
    expect(me.reward.reached?.at, 95);
    expect(me.reward.nextTier?.at, 100);
    expect(me.reward.nextTier?.gain, 1500000);
    expect(me.mine?.amount, 6500000);

    final team = my.teams.single;
    expect(team.subject.name, 'Đội đàn điện');
    expect(team.reward.byPercent, isFalse);
    expect(team.reward.tiers.map((t) => t.at), [30, 40, 50]);
    expect(team.deducted, 300000);
    expect(team.pool, 5600000);
    expect(team.mine?.workdays, 26);
    expect(my.closed, isFalse);
  });

  test('khoá thiếu / null không làm vỡ (API cũ, show.mine tắt)', () {
    final my = KpiMy.fromJson({
      'items': [
        {
          'plan_id': 'p',
          'subject': {'type': 'team', 'id': 't'},
          'goals': [],
          'reward': {'enabled': false},
          'mine': null,
        },
      ],
    }, '2026-10');
    expect(my.period, '2026-10');
    expect(my.items.single.mine, isNull);
    expect(my.items.single.reward.tiers, isEmpty);
    expect(my.primary?.planId, 'p');
  });
}
