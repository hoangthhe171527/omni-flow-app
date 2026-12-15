import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/demo/modules/kpi_demo.dart';
import 'package:omni_app/modules/kpi/domain/board_kpi.dart';
import 'package:omni_app/modules/kpi/kpi.dart';

import 'kpi_harness.dart';

/// KPI bảng (artifact Nc9dy1vNvmgpSBH4QvL4Gk, duyệt 15/12/2026): thanh KPI
/// tháng thay ô tìm + sheet "KPI tháng ↔ Giao KPI" dùng chung cho mọi bảng.
/// Không tên bảng / loại hàng nào viết cứng: bảng truyền giai đoạn, đơn vị.
const _acoustic = '01900000-0000-7000-8000-00000000b005';
const _stages = [
  (id: 's1', name: 'Chưa làm'),
  (id: 's4', name: 'Đã hoàn thiện'),
  (id: 's5', name: 'Đã xác nhận'),
];
const _caps = {'kpi.core', 'kpi.board'};

void main() {
  setUpAll(kpiInit);

  group('nháp Giao KPI (domain)', () {
    final plan = <String, dynamic>{
      'goals': [
        {'metric': 'work.trees_approved', 'target': 60, 'weight': 100},
      ],
      'reward': {
        'enabled': true,
        'mode': 'tiers',
        'metric': 'work.trees_approved',
        'tiers': [
          {'at': 40, 'amount': 4500000, 'ramp': false},
          {'at': 20, 'amount': 2000000, 'ramp': false},
        ],
        'cap': null,
      },
      'penalties': {
        'rules': [
          {'kind': 'qc_error', 'amount': 500000},
          {'kind': 'late', 'amount': 100000},
        ],
        'pct_on': false,
        'pct': <Object>[],
        'cap_pct': 25,
      },
      'split': {
        'mode': 'coefficient',
        'workday': true,
        'std_days': 24,
        'round': 1000,
        'squads': <Object>[],
        'members': [
          {'membership_id': 'm1', 'weight': 2},
        ],
      },
      'show': {'mine': true, 'rank_names': false},
      'counting': {
        'project_ids': ['other-board', _acoustic],
        'section_ids': ['other-stage', 's5'],
        'confirmers': {'admin': true, 'qc': false, 'worker': false},
        'unit': 'points',
        'kinds': [
          {'name': 'Loại A', 'points': 10},
        ],
        'default_points': 5,
      },
    };

    test(
      'đọc chỉ tiêu: giai đoạn của bảng này, đơn vị, loại, mốc, chia, trừ',
      () {
        final d = BoardDraft.of(
          plan,
          teamId: 't1',
          boardStageIds: [for (final s in _stages) s.id],
          fallbackStage: 's1',
        );
        expect(d.teamId, 't1');
        expect(d.stageId, 's5', reason: 'không lấy cột của bảng khác');
        expect(d.unit, BoardUnit.points);
        expect(d.kinds.single.name, 'Loại A');
        expect(d.defaultPoints, 5);
        expect(d.target, 60);
        expect(d.tiers.map((t) => t.at), [40, 20]);
        expect(d.splitMode, 'coefficient');
        expect(d.workday, isTrue);
        expect(d.qc, 500000);
        expect(d.defect, 0);
        expect(d.capPct, 25);
        expect(d.problems(plan), isEmpty);
      },
    );

    test('dựng TRỌN cấu hình: giữ bảng khác, phạt khác, người chia', () {
      final d = BoardDraft.of(
        plan,
        boardStageIds: const ['s1', 's4', 's5'],
        fallbackStage: 's1',
      ).copyWith(stageId: 's4', target: 70, defect: 1000000);
      final c = d.configFor(
        plan,
        projectId: _acoustic,
        boardStageIds: const ['s1', 's4', 's5'],
      );
      final counting = c['counting'] as Map;
      expect(counting['project_ids'], ['other-board', _acoustic]);
      expect(counting['section_ids'], ['other-stage', 's4']);
      expect(counting['confirmers'], {
        'admin': true,
        'qc': false,
        'worker': false,
      });
      expect(counting['kinds'], [
        {'name': 'Loại A', 'points': 10},
      ]);
      expect((c['goals'] as List).single['target'], 70);
      expect(
        ((c['reward'] as Map)['tiers'] as List).map((t) => (t as Map)['at']),
        [20, 40],
        reason: 'mốc gửi theo thứ tự tăng',
      );
      final rules = (c['penalties'] as Map)['rules'] as List;
      expect(rules.map((r) => (r as Map)['kind']), [
        'late',
        'qc_error',
        'customer_defect',
      ]);
      expect((c['split'] as Map)['members'], hasLength(1));
      expect((c['split'] as Map)['std_days'], 24);
    });

    test('chưa có chỉ tiêu: tạo mới, "theo tổ" chưa có tổ → %; theo cây '
        'không gửi loại', () {
      const d = BoardDraft(
        teamId: 't1',
        stageId: 's5',
        target: 20,
        splitMode: 'squad',
        tiers: [(at: 20, amount: 2000000, ramp: false)],
      );
      final c = d.configFor(
        null,
        projectId: 'board-x',
        boardStageIds: const ['s5'],
      );
      expect((c['split'] as Map)['mode'], 'percent');
      expect((c['reward'] as Map)['enabled'], isTrue);
      final counting = c['counting'] as Map;
      expect(counting['unit'], 'trees');
      expect(counting['kinds'], isEmpty);
      expect(counting['project_ids'], ['board-x']);
    });

    test('lỗi trước khi gửi', () {
      const bad = BoardDraft(
        unit: BoardUnit.points,
        kinds: [(name: 'A', points: 1), (name: ' a ', points: 2)],
        tiers: [
          (at: 20, amount: 3000000, ramp: false),
          (at: 40, amount: 1000000, ramp: false),
        ],
      );
      expect(bad.problems(), [
        BoardDraftProblem.team,
        BoardDraftProblem.stage,
        BoardDraftProblem.target,
        BoardDraftProblem.tiers,
        BoardDraftProblem.kinds,
      ]);
      const other = BoardDraft(teamId: 't', stageId: 's', target: 1);
      expect(
        other.problems({
          'goals': [
            {'metric': 'sales.revenue', 'target': 1},
          ],
        }),
        [BoardDraftProblem.otherGoals],
      );
    });
  });

  group('thanh KPI + sheet', () {
    // `editAssigned`: mở thẳng mặt Giao KPI cả khi bảng đã giao — sheet trên
    // bảng không còn nút "Giao KPI" (Đợt C, 15/12/2026), mặt sửa vẫn dùng.
    Widget bar(
      String projectId, {
      DemoRoutes? routes,
      Set<String>? caps,
      bool editAssigned = false,
    }) => kpiApp(
      routes: routes,
      caps: caps ?? _caps,
      home: Scaffold(
        body: Builder(
          builder: (context) => Padding(
            padding: const EdgeInsets.all(16),
            child: BoardKpiBar(
              projectId: projectId,
              onOpen: ({bool assign = false}) => showBoardKpiSheet(
                context,
                projectId: projectId,
                boardName: 'Bảng thử',
                stages: _stages,
                defaultStageId: 's5',
                defaultUnit: BoardUnit.points,
                assign: assign || editAssigned,
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('đã giao: số / mục tiêu, mốc kế; chạm → KPI tháng', (t) async {
      phone(t);
      await t.pumpWidget(bar(_acoustic));
      await settle(t);
      expect(find.text('34'), findsOneWidget);
      expect(find.text('/ 60 điểm'), findsOneWidget);
      expect(find.text('còn 6 · mốc 40'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('34 trên 60 điểm, còn 6 điểm tới mốc 40')),
        findsOneWidget,
      );
      await t.tap(find.byKey(const Key('board-kpi-bar')));
      await settle(t);
      expect(find.text('Bảng thử'), findsOneWidget);
      expect(find.byKey(const Key('board-kpi-tier-40')), findsOneWidget);
      expect(rich('còn 6 điểm'), findsOneWidget);
      expect(rich('7.000.000'), findsOneWidget);
      expect(rich('412.000'), findsOneWidget);
      // Đợt C: giao / sửa KPI ở Công việc › Cài đặt, sheet chỉ để xem.
      expect(find.byKey(const Key('board-kpi-open-assign')), findsNothing);
      expect(find.byKey(const Key('board-kpi-copy')), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('API chưa có kpi.board / cờ tắt: không vẽ thanh', (t) async {
      phone(t);
      await t.pumpWidget(bar(_acoustic, caps: const {'kpi.core'}));
      await settle(t);
      expect(find.byKey(const Key('board-kpi-bar')), findsNothing);
    });

    testWidgets('chưa giao, người không giao được: không vẽ gì', (t) async {
      phone(t);
      final routes = DemoRoutes()
        ..get(
          '/projects/{id}/kpi',
          (req) => DemoResponse(200, {
            'success': true,
            'data': {
              'period': thisMonth,
              'plan_id': null,
              'unit': 'trees',
              'achieved': 0,
              'today': 0,
              'target': 0,
              'closed': false,
              'tiers': const <Object>[],
              'can_manage': false,
            },
          }),
        );
      await t.pumpWidget(bar('p-ep', routes: routes));
      await settle(t);
      expect(find.byKey(const Key('board-kpi-bar')), findsNothing);
      expect(find.byKey(const Key('board-kpi-assign')), findsNothing);
    });

    testWidgets('chưa giao, quản lý: Giao KPI → tạo chỉ tiêu đội theo điểm', (
      t,
    ) async {
      phone(t);
      final posted = <Map<String, dynamic>>[];
      final routes = DemoRoutes()
        ..get(
          '/org-units',
          (req) => DemoResponse(200, {
            'success': true,
            'data': [
              {'id': 'team-1', 'name': 'Tổ hoàn thiện', 'status': 'active'},
            ],
          }),
        )
        ..post('/kpi/plans', (req) {
          posted.add(req.json);
          return DemoResponse(201, {'success': true, 'data': req.json});
        });
      registerKpiDemo(routes);
      await t.pumpWidget(bar('p-ep', routes: routes));
      await settle(t);
      await t.tap(find.byKey(const Key('board-kpi-bar')));
      await settle(t);
      expect(find.text('Giao KPI'), findsWidgets);

      // Lưu khi thiếu: báo lỗi tại chỗ, không gửi.
      await t.tap(find.byKey(const Key('board-kpi-save')));
      await settle(t);
      expect(find.text('Chọn đội nhận.'), findsOneWidget);
      expect(posted, isEmpty);

      await t.tap(find.byKey(const Key('board-kpi-team')));
      await settle(t);
      await t.tap(find.text('Tổ hoàn thiện').last);
      await settle(t);
      await t.enterText(find.byKey(const Key('board-kpi-target')), '50');
      await t.tap(find.byKey(const Key('board-kpi-add-kind')));
      await settle(t);
      await t.enterText(
        find.byKey(const Key('board-kpi-kind-name-0')),
        'Loại lớn',
      );
      await t.enterText(find.byKey(const Key('board-kpi-kind-points-0')), '15');
      await t.ensureVisible(find.byKey(const Key('board-kpi-add-tier')));
      await t.tap(find.byKey(const Key('board-kpi-add-tier')));
      await settle(t);
      await t.enterText(
        find.byKey(const Key('board-kpi-tier-amount-0')),
        '3000000',
      );
      await t.tap(find.byKey(const Key('board-kpi-save')));
      await settle(t);

      expect(posted, hasLength(1));
      final body = posted.single;
      expect(body['subject'], {'type': 'team', 'id': 'team-1'});
      expect(body['period'], thisMonth);
      final counting = body['counting'] as Map;
      expect(counting['project_ids'], ['p-ep']);
      expect(counting['section_ids'], ['s5']);
      expect(counting['unit'], 'points');
      expect(counting['kinds'], [
        {'name': 'Loại lớn', 'points': 15},
      ]);
      expect((body['goals'] as List).single['target'], 50);
      expect((body['reward'] as Map)['tiers'], [
        {'at': 50, 'amount': 3000000, 'ramp': false},
      ]);
      expect(find.text('Đã lưu KPI tháng'), findsOneWidget);
    });

    testWidgets('đã giao: Giao KPI nạp chỉ tiêu, PUT giữ bảng khác + phiên '
        'bản', (t) async {
      phone(t);
      final put = <Map<String, dynamic>>[];
      final routes = DemoRoutes()
        ..put('/kpi/plans/{id}', (req) {
          put.add(req.json);
          return DemoResponse(200, {'success': true, 'data': req.json});
        });
      registerKpiDemo(routes);
      await t.pumpWidget(bar(_acoustic, routes: routes, editAssigned: true));
      await settle(t);
      await t.tap(find.byKey(const Key('board-kpi-bar')));
      await settle(t);
      expect(find.byKey(const Key('board-kpi-copy')), findsNothing);
      // Nạp từ chỉ tiêu: theo điểm, loại hàng, mục tiêu 60.
      expect(find.text('Piano upright'), findsOneWidget);
      await t.enterText(find.byKey(const Key('board-kpi-target')), '64');
      await t.tap(find.byKey(const Key('board-kpi-save')));
      await settle(t);
      expect(put, hasLength(1));
      expect(put.single['version'], 3);
      expect((put.single['goals'] as List).single['target'], 64);
      final counting = put.single['counting'] as Map;
      expect(counting['project_ids'], [_acoustic]);
      expect(counting['default_points'], 20);
      // Tổ của chia thưởng giữ nguyên (có tổ nên "theo tổ" không bị đổi).
      expect((put.single['split'] as Map)['mode'], 'squad');
      // Mục trừ có sẵn giữ tên / cách tính (API #327) khi sửa tiền.
      final rules = (put.single['penalties'] as Map)['rules'] as List;
      expect(
        rules.firstWhere((r) => (r as Map)['kind'] == 'qc_error'),
        containsPair('name', 'Lỗi QC sau hoàn thiện'),
      );
      expect(
        rules.firstWhere((r) => (r as Map)['kind'] == 'c_phanhoi1'),
        containsPair('per', 'pct'),
      );
      // Lưu xong về mặt KPI tháng.
      expect(find.byKey(const Key('board-kpi-tier-40')), findsOneWidget);
    });
  });
}
