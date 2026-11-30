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
      'closed_at',
      'goals',
      'score',
      'rank',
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

    final team = my.teamItems.single;
    expect(team.subject.name, 'Đội đàn điện');
    expect(team.reward.byPercent, isFalse);
    expect(team.reward.tiers.map((t) => t.at), [30, 40, 50]);
    expect(team.deducted, 300000);
    expect(team.pool, 5600000);
    expect(team.mine?.workdays, 26);
    expect(my.closed, isFalse);
    expect(my.closedAt, isNull);

    // K5b (API #161): hạng trong đội, mọi đội của tôi.
    expect(me.rank, isNull);
    final rank = team.rank!;
    expect(rank.position, 2);
    expect(rank.size, 4);
    expect(rank.board.map((r) => r.position), [1, 2, 3, 3]);
    expect(rank.board.where((r) => r.me).single.score, closeTo(98.4, .001));
    expect(rank.board.every((r) => r.name == null), isTrue);
    expect(my.teams.map((t) => t.name), ['Đội đàn điện', 'Tổ kho']);
    expect(my.teamsWithoutPlan.map((t) => t.name), ['Tổ kho']);
  });

  test('kỳ đã chốt: closed_at → lúc chốt của kỳ', () {
    final my = KpiMy.fromJson({
      'items': [
        {
          'plan_id': 'a',
          'subject': {'type': 'person', 'id': 'm'},
          'closed': true,
          'closed_at': '2026-12-01T01:00:00Z',
        },
        {
          'plan_id': 'b',
          'subject': {'type': 'team', 'id': 't'},
          'closed': true,
          'closed_at': '2026-12-02T03:00:00Z',
        },
      ],
    }, '2026-11');
    expect(my.closed, isTrue);
    expect(my.closedAt, DateTime.utc(2026, 12, 2, 3));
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
    expect(my.items.single.rank, isNull);
    expect(my.items.single.closedAt, isNull);
    expect(my.teams, isEmpty);
    expect(my.primary?.planId, 'p');
  });
}
