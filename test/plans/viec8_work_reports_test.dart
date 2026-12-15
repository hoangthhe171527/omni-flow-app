import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/app/apps/app_rail.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/core/net/idempotency.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/application/work_services_providers.dart';
import 'package:omni_app/modules/plans/data/org_units_api.dart';
import 'package:omni_app/modules/plans/data/work_reports_api.dart';
import 'package:omni_app/modules/plans/domain/org_unit.dart';
import 'package:omni_app/modules/plans/domain/work_reports.dart';
import 'package:omni_app/modules/plans/domain/workshop_reports.dart';
import 'package:omni_app/modules/plans/presentation/bonus_tiers_page.dart';
import 'package:omni_app/modules/plans/presentation/work_allocation_page.dart';
import 'package:omni_app/modules/plans/presentation/work_productivity_page.dart';
import 'package:omni_app/modules/plans/presentation/work_reports_page.dart';
import 'package:omni_app/modules/plans/presentation/work_settings_page.dart';
import 'package:omni_app/modules/plans/presentation/work_team_page.dart';
import 'package:omni_app/modules/plans/routes.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';
import 'package:omni_app/modules/team/team.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// VIEC-8 — nhóm Báo cáo + Cài đặt của ứng dụng Công việc: Tiến độ (Tổng
/// hợp việc · KPI điểm + chỉ tiêu), Năng suất xưởng, Phân bổ chi phí tân
/// trang (cách chia, chốt / mở chốt), Cài đặt công việc (Nhóm làm việc, Mốc
/// thưởng bằng ĐỒNG), mục menu.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  const today = '2026-12-08';
  const month = '2026-12';
  const all = {
    'tasks.read',
    'tasks.projects.manage.all',
    'kho.read',
    'kho.cost',
    'hr.payroll.lock',
    'organization.org_units.read',
    'organization.org_units.create',
    'organization.org_units.update',
    'membership.members.read',
    'system_options.read',
    'system_options.write',
    'tenant.tenants.update',
  };

  late _FakeApi api;
  late _FakeOrg org;

  setUp(() {
    api = _FakeApi();
    org = _FakeOrg();
  });

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Set<String> perms = all,
    bool teamKpi = false,
    String start = '/p',
  }) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(path: '/p', builder: (_, _) => page),
        GoRoute(
          path: '/work/settings',
          builder: (_, _) => const WorkSettingsPage(),
          routes: [
            GoRoute(
              path: PlanRoutes.workTeamPath,
              builder: (_, s) =>
                  WorkTeamPage(teamId: s.uri.queryParameters['id'] ?? ''),
            ),
            GoRoute(
              path: PlanRoutes.bonusTiersPath,
              builder: (_, _) => const BonusTiersPage(),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workReportsApiProvider.overrideWithValue(api),
          orgUnitsApiProvider.overrideWithValue(org),
          workTodayProvider.overrideWithValue(today),
          teamDirectoryProvider.overrideWith((ref) async => _people),
          systemPlansProvider.overrideWith((ref) async => const []),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              user: const SessionUser(
                id: 'u-me',
                fullName: 'Tôi',
                email: 'a@b',
              ),
              policy: AccessPolicy(perms),
              features: {'kpi_team_v2': teamKpi},
              apiCapabilities: const {
                'tasks.points',
                'kho.productivity',
                'kho.allocation',
              },
            ),
          ),
        ],
        child: MaterialApp.router(
          theme: OmniTheme.light(TargetPlatform.iOS),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // ------------------------------------------------------------ tính toán

  group('tính toán', () {
    Task t(
      String id, {
      String status = 'todo',
      List<String> who = const [],
      String? project,
      String priority = 'med',
      int rating = 0,
      DateTime? due,
    }) => Task(
      id: id,
      title: id,
      status: status,
      assigneeIds: who,
      projectId: project,
      projectName: project == null ? null : 'Dự án $project',
      priority: priority,
      rating: rating,
      dueDate: due,
    );

    test(
      'Tổng hợp việc: nhiều người tính cho mỗi người, %, quá hạn, điểm TB',
      () {
        final past = DateTime.now().subtract(const Duration(days: 3));
        final tasks = [
          t('1', status: 'done', who: ['a', 'b'], rating: 5, project: 'x'),
          t('2', who: ['a'], due: past, project: 'x'),
          t('3', status: 'done', who: ['a'], rating: 4),
          t('4'),
          t('5', status: 'done', who: ['b'], due: past, priority: 'high'),
        ];
        final rows = summarizeTasks(
          tasks,
          ReportGroupBy.assignee,
          personName: (id) => {'a': 'Hằng Ni', 'b': 'Tuấn'}[id],
        );
        expect(
          [for (final r in rows) r.label],
          ['Hằng Ni', 'Tuấn', 'Chưa giao'],
        );
        final a = rows.first;
        expect((a.total, a.done, a.overdue, a.pct), (3, 2, 1, 67));
        expect(formatScore(a.avgScore), '4,5');
        // Việc đã xong không tính quá hạn dù hạn đã qua.
        expect(rows[1].overdue, 0);
        expect(rows.last.isNone, isTrue);
        final total = reportTotals(rows);
        expect((total.total, total.done, total.pct), (6, 4, 67));

        final byProject = summarizeTasks(tasks, ReportGroupBy.project);
        expect(
          [for (final r in byProject) r.label],
          ['Ngoài dự án', 'Dự án x'],
        );
        final byPriority = summarizeTasks(tasks, ReportGroupBy.priority);
        expect(byPriority.map((r) => r.label), ['TB', 'Cao']);
        final byStatus = summarizeTasks(tasks, ReportGroupBy.status);
        expect(byStatus.map((r) => r.label), ['Hoàn thành', 'Cần làm']);

        expect(
          filterReportTasks(tasks, project: reportNoProject).map((x) => x.id),
          ['3', '4', '5'],
        );
        expect(
          filterReportTasks(
            tasks,
            project: 'x',
            status: 'done',
          ).map((x) => x.id),
          ['1'],
        );
      },
    );

    test('KPI điểm: 86 / 80 = 108%, chỉ tiêu đội = người có chỉ tiêu', () {
      final r = PointsReport.fromJson(_pointsJson());
      expect(r.totalPoints, 86);
      expect(r.totalTarget, 80);
      expect(pointsPct(r.totalPoints, r.totalTarget), 108);
      expect(pointsPct(5, 0), 100);
      expect(pointsPct(5, null), isNull);
      expect(pointsStatus(34, 40), 'Còn 6 điểm');
      expect(pointsStatus(40, 40), 'Đã đạt chỉ tiêu');
      expect(pointsStatus(12, null), 'Chưa giao chỉ tiêu');
      expect(r.people[1].tasks.first.splitLabel, '(chia 2: 3 điểm)');
      expect(shiftYm('2026-01', -1), '2025-12');
      expect(shiftYm('2026-12', 1), '2027-01');
      expect(ymLabel('2026-11'), '11/2026');
    });

    test('Mốc thưởng: đọc bảng đồng, bảng cũ × 1.000.000, thân gửi', () {
      expect(
        bonusTiersFromSettings({
          'workshop': {
            'bonus_tiers_vnd': {'50': 8000000, '20': 2000000},
            'bonus_tiers': {'35': 3},
          },
        }).map((r) => (r.count, r.bonus)),
        [(20, 2000000), (50, 8000000)],
      );
      expect(
        bonusTiersFromSettings({
          'workshop': {
            'bonus_tiers': {'35': 3, '0': 1},
          },
        }).map((r) => (r.count, r.bonus)),
        [(35, 3000000)],
      );
      // Có bảng đồng RỖNG thì đọc nó (không rơi về bảng cũ), như web.
      expect(
        bonusTiersFromSettings({
          'workshop': {
            'bonus_tiers_vnd': <String, int>{},
            'bonus_tiers': {'35': 3},
          },
        }),
        isEmpty,
      );
      expect(
        bonusTiersBody(const [
          BonusTierDraft(count: 35, bonus: 5000000),
          BonusTierDraft(count: 20, bonus: 2000000),
          BonusTierDraft(count: 35, bonus: 4000000),
          BonusTierDraft(count: 0, bonus: 1),
          BonusTierDraft(count: 40),
        ]),
        {'20': 2000000, '35': 5000000},
      );
    });

    test(
      'Năng suất: tháng cũ ở trên; Phân bổ: đọc + cảnh báo đúng chữ web',
      () {
        final p = ProductivityReport.fromJson(_prodJson());
        expect(p.months.map((m) => m.month), ['2026-11', '2026-12']);
        expect(avgDaysHint(p.current.acoustic), 'Trung bình 11,5 ngày mỗi cây');
        expect(avgCostText(p.current.acoustic), '3.420.000đ');
        expect(avgCostText(const ProductivityCell()), '—');

        final v = AllocView.fromJson(_allocJson());
        expect(v.total, 84600000);
        expect(v.poolOf('acoustic'), 52300000);
        expect(v.doneUnits, 3);
        expect(v.acoustic.items.first.title, 'YAMAHA U1 · 2210457');
        expect(
          allocWarningText(v.warnings.first, v.month),
          'Bảng lương tháng 11/2026 chưa duyệt nên tiền lương đang là số tạm '
          'tính. Nên duyệt bảng lương rồi mới chốt.',
        );
      },
    );

    test('Nhóm làm việc: cờ trong metadata, leader_scope mặc định bật', () {
      final u = OrgUnit.fromJson(const {
        'id': 't1',
        'name': 'Đội đàn cơ',
        'type': 'team',
        'member_ids': ['a'],
        'metadata': {'leader_user_id': 'a', 'use_inbox': true},
      });
      expect(u.leaderUserId, 'a');
      expect((u.useSales, u.useInbox, u.leaderScope), (false, true, true));
    });

    test('Idempotency-Key: cách chia, chốt, mở chốt gửi khoá riêng', () async {
      final seen = <String, String?>{};
      final dio = Dio(BaseOptions(baseUrl: 'http://x.local'))
        ..httpClientAdapter = _Capture(seen);
      final real = WorkReportsApi(ApiClient(dio));
      await real.saveAllocOptions(const AllocOptions(co: 'eq'));
      await real.lockAllocation('2026-11');
      await real.unlockAllocation('2026-11');
      for (final k in [
        'PUT /kho/workshop/allocation/options',
        'POST /kho/workshop/allocation/2026-11/lock',
        'POST /kho/workshop/allocation/2026-11/unlock',
      ]) {
        expect(seen[k], matches(RegExp(r'^[0-9a-f-]{36}$')), reason: k);
      }
      expect(seen.values.toSet(), hasLength(3));
      expect(idempotencyHeader, 'Idempotency-Key');
    });
  });

  // -------------------------------------------------------------- Tiến độ

  group('Tiến độ', () {
    testWidgets('Tổng hợp việc theo người; đổi nhóm theo; không Dòng việc', (
      tester,
    ) async {
      await pump(tester, const WorkReportsPage());
      expect(find.text('Tiến độ'), findsOneWidget);
      expect(find.text('Dòng việc'), findsNothing);
      expect(find.text('Tổng hợp việc'), findsOneWidget);
      final row = find.byKey(const ValueKey('rep-row-u-ha'));
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('50%')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('1 quá hạn')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('rep-total')), findsOneWidget);

      // Lọc gọn (duyệt 09/12/2026): "Theo …" ở đầu nhóm, chạm mở menu.
      await tester.ensureVisible(find.byKey(const ValueKey('rep-group')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('rep-group')),
          matching: find.byType(InkWell),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rep-by-priority')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rep-row-high')), findsOneWidget);
    });

    testWidgets('công ty bật KPI đội: không có tab KPI điểm', (tester) async {
      await pump(tester, const WorkReportsPage(), teamKpi: true);
      expect(find.byKey(const ValueKey('rep-tabs')), findsNothing);
    });

    testWidgets('không quyền đọc việc: báo, không gọi mạng', (tester) async {
      await pump(tester, const WorkReportsPage(), perms: const {});
      expect(find.byKey(const ValueKey('rep-denied')), findsOneWidget);
      expect(api.calls, isEmpty);
    });

    testWidgets('KPI điểm: 86 / 80 điểm, 108%; giao chỉ tiêu lưu đúng thân', (
      tester,
    ) async {
      await pump(tester, const WorkReportsPage());
      await tester.tap(find.text('KPI điểm'));
      await tester.pumpAndSettle();
      expect(find.text('86 / 80 điểm'), findsOneWidget);
      expect(find.text('108%'), findsWidgets);
      expect(find.text('Còn 6 điểm'), findsOneWidget);
      expect(find.text('Đã đạt chỉ tiêu'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pts-assign-u-mi')));
      await tester.pumpAndSettle();
      expect(find.text('Chỉ tiêu điểm'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byTooltip('Thêm 1 điểm'));
        await tester.pump();
      }
      expect(find.text('Đã đạt 12 điểm'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pts-target-save')));
      await tester.pumpAndSettle();
      expect(api.targets, [(month, 'u-mi', 3)]);
      expect(find.text('Chỉ tiêu điểm'), findsNothing);
    });

    testWidgets('KPI điểm: 422 hiện dưới số, sheet giữ nguyên', (tester) async {
      api.targetError = const ValidationException(
        'Dữ liệu không hợp lệ',
        errors: {
          'items.0.target_points': ['Chỉ tiêu tối đa 1.000.000 điểm.'],
        },
      );
      await pump(tester, const WorkReportsPage());
      await tester.tap(find.text('KPI điểm'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pts-assign-u-mi')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pts-target-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pts-target-error')), findsOneWidget);
      expect(find.text('Chỉ tiêu tối đa 1.000.000 điểm.'), findsOneWidget);
    });

    testWidgets('không quản lý mọi kế hoạch: không giao chỉ tiêu', (
      tester,
    ) async {
      await pump(
        tester,
        const WorkReportsPage(),
        perms: {...all}..remove('tasks.projects.manage.all'),
      );
      await tester.tap(find.text('KPI điểm'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pts-add')), findsNothing);
      expect(find.byKey(const ValueKey('pts-assign-u-mi')), findsNothing);
      expect(find.text('Chưa giao chỉ tiêu'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------ Năng suất

  group('Năng suất xưởng', () {
    testWidgets('bốn ô đúng chữ web, bảng tháng cũ ở trên', (tester) async {
      await pump(tester, const WorkProductivityPage());
      expect(find.text('Đàn cơ xong tháng này'), findsOneWidget);
      expect(find.text('Trung bình 11,5 ngày mỗi cây'), findsOneWidget);
      expect(find.text('Chi phí trung bình đàn cơ'), findsOneWidget);
      expect(find.text('11 cây'), findsOneWidget);
      final nov = tester.getTopLeft(
        find.byKey(const ValueKey('prod-month-2026-11')),
      );
      final dec = tester.getTopLeft(
        find.byKey(const ValueKey('prod-month-2026-12')),
      );
      expect(nov.dy, lessThan(dec.dy));
    });

    testWidgets('không kho.cost: không ô / cột chi phí', (tester) async {
      await pump(
        tester,
        const WorkProductivityPage(),
        perms: {...all}..remove('kho.cost'),
      );
      expect(find.text('Chi phí trung bình đàn cơ'), findsNothing);
      expect(find.text('Chi phí TB'), findsNothing);
    });
  });

  // -------------------------------------------------------------- Phân bổ

  group('Phân bổ chi phí tân trang', () {
    testWidgets('tạm tính + cảnh báo; Chốt hỏi lại kèm tiền, số cây', (
      tester,
    ) async {
      await pump(tester, const WorkAllocationPage());
      expect(find.text('Chưa chốt · đang tạm tính'), findsOneWidget);
      expect(find.text('84.600.000đ'), findsWidgets);
      expect(find.textContaining('Bảng lương tháng 12/2026'), findsOneWidget);
      expect(find.text('YAMAHA U1 · 2210457'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('alloc-lock')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('84.600.000đ cộng vào chi phí tân trang của 3 cây'),
        findsOneWidget,
      );
      await tester.tap(find.text('Chốt phân bổ').last);
      await tester.pumpAndSettle();
      expect(api.calls, contains('lock:2026-12'));
      expect(find.text('Đã chốt phân bổ'), findsOneWidget);
    });

    testWidgets('đã chốt: Mở chốt hỏi lại', (tester) async {
      api.locked = true;
      await pump(tester, const WorkAllocationPage());
      await tester.tap(find.byKey(const ValueKey('alloc-unlock')));
      await tester.pumpAndSettle();
      expect(find.text('Mở chốt phân bổ tháng 12/2026?'), findsOneWidget);
      await tester.tap(find.text('Mở chốt').last);
      await tester.pumpAndSettle();
      expect(api.calls, contains('unlock:2026-12'));
    });

    testWidgets('Cách chia: áp mọi tháng chưa chốt; 422 dưới nhóm', (
      tester,
    ) async {
      api.optionsError = const ValidationException(
        'Dữ liệu không hợp lệ',
        errors: {
          'cats': ['Nhóm chi phí không còn.'],
        },
      );
      await pump(tester, const WorkAllocationPage());
      await tester.tap(find.byKey(const ValueKey('alloc-options')));
      await tester.pumpAndSettle();
      expect(find.text('Áp cho mọi tháng chưa chốt'), findsOneWidget);
      await tester.tap(find.text('Chia đều mỗi cây'));
      await tester.tap(find.byKey(const ValueKey('alloc-cat-eg-vc')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('alloc-opt-save')));
      await tester.pumpAndSettle();
      expect(api.lastOptions?.co, 'eq');
      expect(api.lastOptions?.cats, ['eg-dien', 'eg-vc']);
      expect(find.text('Nhóm chi phí không còn.'), findsOneWidget);
    });

    testWidgets('thiếu quyền kỳ lương: nói cần quyền, không gọi mạng', (
      tester,
    ) async {
      await pump(
        tester,
        const WorkAllocationPage(),
        perms: {...all}..remove('hr.payroll.lock'),
      );
      expect(find.byKey(const ValueKey('alloc-denied')), findsOneWidget);
      expect(api.calls, isEmpty);
    });

    testWidgets('không hr.payroll.lock nhưng xem được: không nút chốt', (
      tester,
    ) async {
      await pump(
        tester,
        const WorkAllocationPage(),
        perms: {...all, 'hr.payroll.read'}..remove('hr.payroll.lock'),
      );
      expect(find.byKey(const ValueKey('alloc-dock')), findsNothing);
    });
  });

  // ------------------------------------------------- Cài đặt công việc

  group('Cài đặt công việc', () {
    testWidgets('nhóm làm việc + mốc thưởng đồng; bật KPI đội thì ẩn mốc', (
      tester,
    ) async {
      await pump(tester, const SizedBox(), start: '/work/settings');
      expect(find.text('Đội đàn cơ'), findsOneWidget);
      expect(find.text('Trưởng: Hằng Ni · 2 người'), findsOneWidget);
      expect(find.text('20 việc xong'), findsOneWidget);
      expect(find.text('2.000.000đ'), findsOneWidget);

      await pump(
        tester,
        const SizedBox(),
        start: '/work/settings',
        teamKpi: true,
      );
      expect(find.text('Mốc thưởng'), findsNothing);
    });

    testWidgets('Nhóm làm việc: bỏ trưởng nhóm gỡ luôn trưởng + Hoàn tác', (
      tester,
    ) async {
      await pump(tester, const SizedBox(), start: '/work/settings');
      await tester.tap(find.text('Đội đàn cơ'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('team-member-u-ha')), findsOneWidget);
      expect(find.byKey(const ValueKey('team-member-u-tu')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('team-remove-u-ha')));
      await tester.pumpAndSettle();
      expect(org.bodies.last, {
        'member_ids': ['u-tu'],
        'metadata': {'leader_user_id': null},
      });
      expect(find.text('Đã bỏ Hằng Ni khỏi nhóm'), findsOneWidget);
      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();
      expect(org.bodies.last, {
        'member_ids': ['u-ha', 'u-tu'],
        'metadata': {'leader_user_id': 'u-ha'},
      });
    });

    testWidgets('Nhóm làm việc: công tắc + 422 trưởng nhóm', (tester) async {
      await pump(tester, const SizedBox(), start: '/work/settings');
      await tester.tap(find.text('Đội đàn cơ'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('team-switch-use_inbox')));
      await tester.pumpAndSettle();
      expect(org.bodies.last, {
        'metadata': {'use_inbox': true},
      });

      org.error = const ValidationException(
        'Dữ liệu không hợp lệ',
        errors: {
          'metadata.leader_user_id': ['x'],
        },
      );
      await tester.tap(find.byKey(const ValueKey('team-leader')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('team-pick-u-tu')));
      await tester.pumpAndSettle();
      expect(
        find.text('Trưởng nhóm phải là thành viên của nhóm.'),
        findsOneWidget,
      );
    });

    testWidgets('không quyền sửa nhóm: không Bỏ, công tắc khoá', (
      tester,
    ) async {
      await pump(
        tester,
        const SizedBox(),
        start: '/work/settings',
        perms: {...all}..remove('organization.org_units.update'),
      );
      await tester.tap(find.text('Đội đàn cơ'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('team-remove-u-ha')), findsNothing);
      final sw = tester.widget<Switch>(
        find.byKey(const ValueKey('team-switch-use_inbox')),
      );
      expect(sw.onChanged, isNull);
    });

    testWidgets('Mốc thưởng: bỏ dòng ⊖ rồi lưu bảng đồng; 422 dưới dòng', (
      tester,
    ) async {
      await pump(tester, const SizedBox(), start: '/work/settings');
      await tester.tap(find.byKey(const ValueKey('ws-bonus-edit')));
      await tester.pumpAndSettle();
      expect(find.text('5.000.000đ'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bonus-remove-1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('bonus-save')));
      await tester.pumpAndSettle();
      expect(api.savedTiers, [
        {'20': 2000000, '50': 8000000},
      ]);

      api.tiersError = const ValidationException(
        'Dữ liệu không hợp lệ',
        errors: {
          'settings.workshop.bonus_tiers_vnd.20': ['Tiền thưởng không hợp lệ.'],
        },
      );
      // Toast "Đã lưu" che khay đáy: gỡ trước khi bấm lần hai.
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bonus-save')));
      await tester.pumpAndSettle();
      expect(find.text('Tiền thưởng không hợp lệ.'), findsOneWidget);
    });

    testWidgets('Mốc thưởng: chỉ xem khi thiếu tenant.tenants.update', (
      tester,
    ) async {
      await pump(
        tester,
        const BonusTiersPage(),
        perms: {...all}..remove('tenant.tenants.update'),
      );
      expect(find.text('2.000.000đ'), findsOneWidget);
      expect(find.byKey(const ValueKey('bonus-save')), findsNothing);
      expect(find.byKey(const ValueKey('bonus-remove-0')), findsNothing);
    });
  });

  // ------------------------------------------------------------------ menu

  test(
    'menu Công việc: Tiến độ mở màn thật; Báo cáo 3 trang; Cài đặt cuối',
    () {
      expect(appItemSpecs['work_reports']?.routeName, PlanRoutes.workReports);
      expect(appItemSpecs['work_reports']?.label, 'Tiến độ');
      expect(appItemSpecs['work_productivity']?.capabilities, [
        'kho.productivity',
      ]);
      expect(appItemSpecs['work_allocation']?.capabilities, ['kho.allocation']);
      expect(appItemSpecs['work_settings']?.routeName, PlanRoutes.workSettings);
      expect(settingsInAppMenu, contains('work_settings'));
      ShellItem item(String key) => ShellItem(
        key: key,
        entry: ModuleNavEntry(
          moduleId: 't',
          label: appItemSpecs[key]!.label ?? key,
          icon: LucideIcons.circle,
          selectedIcon: LucideIcons.circle,
          routeName: appItemSpecs[key]!.routeName,
          area: NavArea.work,
        ),
      );
      final rail = railEntriesOf(
        ShellApp(
          key: 'work',
          name: 'Công việc',
          icon: LucideIcons.circle,
          items: [item('ap_refurb'), item('work_settings'), item('documents')],
          reports: [
            item('work_reports'),
            item('work_productivity'),
            item('work_allocation'),
          ],
        ),
      );
      expect(
        [for (final e in rail) e.label],
        ['Đàn cơ', 'Tài liệu', 'Báo cáo', 'Cài đặt công việc'],
      );
      expect(rail[2].items.map((i) => i.entry.label), [
        'Tiến độ',
        'Năng suất xưởng',
        'Phân bổ chi phí tân trang',
      ]);
      expect(rail.last.divider, isTrue);
    },
  );
}

const _people = [
  TeamMember(membershipId: 'm1', userId: 'u-me', name: 'Tôi'),
  TeamMember(
    membershipId: 'm2',
    userId: 'u-ha',
    name: 'Hằng Ni',
    email: 'hangni@viomni.vn',
  ),
  TeamMember(membershipId: 'm3', userId: 'u-tu', name: 'Tuấn'),
  TeamMember(membershipId: 'm4', userId: 'u-mi', name: 'Minh'),
];

Map<String, dynamic> _pointsJson() => {
  'month': '2026-12',
  'scope': 'all',
  'people': [
    {
      'user_id': 'u-ha',
      'name': 'Hằng Ni',
      'points': 34,
      'target_points': 40,
      'tasks_count': 12,
      'tasks': const [],
    },
    {
      'user_id': 'u-tu',
      'name': 'Tuấn',
      'points': 40,
      'target_points': 40,
      'tasks_count': 15,
      'tasks': [
        {
          'task_id': 'tk-1',
          'title': 'YAMAHA U1',
          'project_name': 'Đàn cơ',
          'points': 3,
          'assignee_count': 2,
          'share': 1.5,
        },
      ],
    },
    {
      'user_id': 'u-mi',
      'name': 'Minh',
      'points': 12,
      'target_points': null,
      'tasks_count': 5,
      'tasks': const [],
    },
  ],
  'totals': {'points': 86, 'target_points': 80},
};

Map<String, dynamic> _prodJson() => {
  'months': [
    {
      'month': '2026-12',
      'acoustic': {'done': 6, 'avg_days': 11.5, 'avg_cost': 3420000},
      'electric': {'done': 14, 'avg_days': 2.1, 'avg_cost': 620000},
    },
    {
      'month': '2026-11',
      'acoustic': {'done': 9, 'avg_days': 12.8, 'avg_cost': 3150000},
      'electric': {'done': 21, 'avg_days': 2.1, 'avg_cost': 590000},
    },
  ],
  'current': {
    'month': '2026-12',
    'acoustic': {'done': 6, 'avg_days': 11.5, 'avg_cost': 3420000},
    'electric': {'done': 14, 'avg_days': 2.1, 'avg_cost': 620000},
  },
  'waiting': 11,
};

Map<String, dynamic> _allocJson({
  String month = '2026-11',
  bool locked = false,
  Map<String, dynamic>? opt,
}) => {
  'month': month,
  'locked': locked
      ? {'at': '2026-12-01T03:00:00Z', 'by': 'u-me', 'by_name': 'Tôi'}
      : null,
  'opt':
      opt ??
      {
        'co': 'pts',
        'cats': ['eg-dien'],
      },
  'groups': [
    {'id': 'eg-dien', 'name': 'Điện nước xưởng'},
    {'id': 'eg-vc', 'name': 'Vận chuyển'},
  ],
  'pool': {
    'labor': {'acoustic': 44800000, 'electric': 27200000},
    'mat': {'acoustic': 1900000, 'electric': 1100000},
    'exp': {'acoustic': 5600000, 'electric': 4000000},
    'people': {'acoustic': 5, 'electric': 3},
  },
  'total': 84600000,
  'acoustic': {
    'n': 2,
    'pool': 52300000,
    'avg': 6535000,
    'items': [
      {
        'unit_id': 'u1',
        'name': 'YAMAHA U1',
        'serial': '2210457',
        'finished_at': '2026-11-24T03:00:00Z',
        'points': 6,
        'share': 7840000,
        'cost': 9120000,
      },
      {
        'unit_id': 'u2',
        'name': 'KAWAI KU-1',
        'serial': '1093312',
        'finished_at': '2026-11-27T03:00:00Z',
        'points': 4,
        'share': 5230000,
        'cost': 6010000,
      },
    ],
  },
  'electric': {
    'n': 1,
    'pool': 32300000,
    'avg': 1540000,
    'items': [
      {
        'unit_id': 'e1',
        'name': 'ROLAND HP704',
        'serial': 'Z0391177',
        'finished_at': '2026-11-12T03:00:00Z',
        'points': null,
        'share': 1540000,
        'cost': 2310000,
      },
    ],
  },
  'warnings': locked
      ? const []
      : [
          {'code': 'payroll_draft'},
        ],
};

class _FakeApi extends WorkReportsApi {
  _FakeApi() : super(ApiClient(Dio()));

  final calls = <String>[];
  final targets = <(String, String, int?)>[];
  final savedTiers = <Map<String, int>>[];
  bool locked = false;
  AllocOptions? lastOptions;
  Object? targetError;
  Object? optionsError;
  Object? tiersError;
  Map<String, dynamic> settings = {
    'workshop': {
      'bonus_tiers_vnd': {'20': 2000000, '35': 5000000, '50': 8000000},
    },
  };

  @override
  Future<({List<Task> tasks, bool truncated, int total})> allTasks({
    String? projectId,
  }) async {
    calls.add('tasks');
    final past = DateTime.now().subtract(const Duration(days: 2));
    return (
      tasks: [
        Task(
          id: 't1',
          title: 'A',
          status: 'done',
          assigneeIds: const ['u-ha'],
          rating: 5,
        ),
        Task(id: 't2', title: 'B', assigneeIds: const ['u-ha'], dueDate: past),
        const Task(
          id: 't3',
          title: 'C',
          assigneeIds: ['u-tu'],
          priority: 'high',
        ),
      ],
      truncated: false,
      total: 3,
    );
  }

  @override
  Future<PointsReport> pointsReport(String month) async {
    calls.add('points:$month');
    return PointsReport.fromJson(_pointsJson());
  }

  @override
  Future<void> setTarget({
    required String month,
    required String userId,
    required int? target,
  }) async {
    if (targetError != null) throw targetError!;
    targets.add((month, userId, target));
  }

  @override
  Future<ProductivityReport> productivity() async {
    calls.add('productivity');
    return ProductivityReport.fromJson(_prodJson());
  }

  @override
  Future<AllocView> allocation(String month) async {
    calls.add('alloc:$month');
    return AllocView.fromJson(_allocJson(month: month, locked: locked));
  }

  @override
  Future<AllocOptions> saveAllocOptions(AllocOptions opt) async {
    lastOptions = opt;
    if (optionsError != null) throw optionsError!;
    return opt;
  }

  @override
  Future<AllocView> lockAllocation(String month) async {
    calls.add('lock:$month');
    locked = true;
    return AllocView.fromJson(_allocJson(month: month, locked: true));
  }

  @override
  Future<AllocView> unlockAllocation(String month) async {
    calls.add('unlock:$month');
    locked = false;
    return AllocView.fromJson(_allocJson(month: month));
  }

  @override
  Future<Map<String, dynamic>> tenantSettings() async => settings;

  @override
  Future<Map<String, dynamic>> saveBonusTiers(Map<String, int> tiers) async {
    if (tiersError != null) throw tiersError!;
    savedTiers.add(tiers);
    settings = {
      'workshop': {'bonus_tiers_vnd': tiers},
    };
    return settings;
  }
}

class _FakeOrg extends OrgUnitsApi {
  _FakeOrg() : super(ApiClient(Dio()));

  final bodies = <Map<String, Object?>>[];
  Object? error;
  var units = <OrgUnit>[
    const OrgUnit(id: 'd1', name: 'Phòng Kỹ thuật', type: OrgUnit.department),
    const OrgUnit(
      id: 't1',
      name: 'Đội đàn cơ',
      type: OrgUnit.team,
      parentId: 'd1',
      memberIds: ['u-ha', 'u-tu'],
      leaderUserId: 'u-ha',
    ),
  ];

  @override
  Future<List<OrgUnit>> list() async => units;

  @override
  Future<OrgUnit> update(String id, Map<String, Object?> body) async {
    bodies.add(body);
    if (error != null) throw error!;
    final old = units.firstWhere((u) => u.id == id);
    final meta = (body['metadata'] as Map?) ?? const {};
    final next = OrgUnit(
      id: old.id,
      name: body['name'] as String? ?? old.name,
      type: old.type,
      parentId: old.parentId,
      memberIds: body['member_ids'] is List
          ? [for (final m in body['member_ids']! as List) '$m']
          : old.memberIds,
      leaderUserId: meta.containsKey('leader_user_id')
          ? meta['leader_user_id'] as String?
          : old.leaderUserId,
      useSales: meta['use_sales'] as bool? ?? old.useSales,
      useInbox: meta['use_inbox'] as bool? ?? old.useInbox,
      leaderScope: meta['leader_scope'] as bool? ?? old.leaderScope,
    );
    units = [
      for (final u in units)
        if (u.id == id) next else u,
    ];
    return next;
  }
}

/// Ghi lại `Idempotency-Key` của từng lượt gửi.
class _Capture implements HttpClientAdapter {
  _Capture(this.seen);

  final Map<String, String?> seen;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path.replaceFirst(RegExp(r'^.*?/kho'), '/kho');
    seen['${options.method} $path'] =
        options.headers[idempotencyHeader] as String?;
    return ResponseBody.fromString(
      jsonEncode({
        'success': true,
        'data': {'month': '2026-11', 'co': 'eq', 'cats': <String>[]},
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
