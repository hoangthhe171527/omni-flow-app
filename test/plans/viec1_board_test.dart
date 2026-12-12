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
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/core/utils/formatters.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/modules/plans/data/plans_api.dart';
import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/domain/board_filter.dart';
import 'package:omni_app/modules/plans/domain/board_person.dart';
import 'package:omni_app/modules/plans/domain/board_unit.dart';
import 'package:omni_app/modules/plans/domain/board_views.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/plans/domain/trashed_item.dart';
import 'package:omni_app/modules/plans/plans.dart';
import 'package:omni_app/modules/plans/presentation/board/kanban_view.dart';
import 'package:omni_app/modules/plans/presentation/plan_board_page.dart';
import 'package:omni_app/modules/plans/presentation/sections_page.dart';
import 'package:omni_app/modules/plans/presentation/trash_page.dart';
import 'package:omni_app/modules/plans/presentation/widgets/add_task_sheet.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/data/tasks_api.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';
import 'package:omni_app/modules/tasks/routes.dart';
import 'package:omni_app/modules/team/team.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// VIEC-1 — bảng việc của kế hoạch trên điện thoại (artifact viec-daco …
/// viec-dua-xuong) + bảng kiểu cũ (09/12): ảnh nền, cột lướt ngang, kéo-thả,
/// menu ⋮, Cổng chất lượng, Bộ lọc, ⋯ bảng theo quyền, Nhóm việc và điểm,
/// Thùng rác, Đưa vào xưởng, menu Công việc.

String _day(int offset) {
  final d = VnTime.today().add(Duration(days: offset));
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

Map<String, dynamic> _unit(String serial, String model) => {
  'id': 'u-$serial',
  'maker': 'KAWAI',
  'model': model,
  'serial': serial,
  'place': 'in_shop',
};

List<Map<String, dynamic>> _steps(int total, int done) => [
  for (var i = 0; i < total; i++)
    {'id': 'c$i', 'title': 'Công đoạn $i', 'done': i < done},
];

Task _task(
  String id, {
  required String section,
  String status = 'doing',
  int? due,
  int? start,
  List<String> who = const [],
  List<String> names = const [],
  Map<String, dynamic>? unit,
  List<Map<String, dynamic>> steps = const [],
  double order = 1,
  String title = 'Việc',
}) => Task.fromJson({
  'id': id,
  'title': title,
  'status': status,
  'priority': 'med',
  'project_id': 'p1',
  'section_id': section,
  'assignee_ids': who,
  'assignee_names': names,
  'due_date': ?(due == null ? null : _day(due)),
  'start_date': ?(start == null ? null : _day(start)),
  'checklist': steps,
  'unit': ?unit,
  'subject': ?(unit == null
      ? null
      : {'type': 'kho_unit', 'id': unit['id'], 'role': 'refurbish'}),
  'order': order,
});

Plan _plan({Map<String, String> roles = const {'u-me': 'manager'}}) =>
    Plan.fromJson({
      'id': 'p1',
      'name': 'Đàn cơ',
      'owner_id': 'u-own',
      'member_ids': ['u-me', 'u-ha'],
      'member_roles': roles,
      'default_points': 3,
      'sections': [
        {'id': 's1', 'name': 'Hàng chưa bán', 'order': 0},
        {'id': 's2', 'name': 'Tháo máy', 'order': 1},
        {'id': 's3', 'name': 'Vệ sinh', 'order': 2},
        {
          'id': 's4',
          'name': 'Lên dây, kiểm tra',
          'order': 3,
          'requires_checklist': true,
          'counts_for_kpi': true,
        },
      ],
      'stats': {'total': 3, 'done': 0, 'overdue': 1},
    });

final _tasks = [
  _task(
    't1',
    section: 's2',
    due: -2,
    start: -5,
    who: ['u-ha'],
    names: ['Hằng Ni'],
    unit: _unit('1873320', 'KU-2'),
    steps: _steps(10, 7),
    order: 1,
  ),
  _task(
    't2',
    section: 's2',
    due: 5,
    who: ['u-me'],
    names: ['Tôi'],
    unit: _unit('3561208', 'UX3'),
    steps: _steps(10, 9),
    order: 2,
  ),
  _task('t3', section: 's1', status: 'todo', title: 'Mua nỉ búa', order: 3),
];

class _Plans implements PlansApi {
  _Plans({Plan? plan, List<Task>? tasks})
    : plan_ = plan ?? _plan(),
      tasks = tasks ?? _tasks;

  Plan plan_;
  final List<Task> tasks;
  List<PlanSection>? savedSections;
  PlanPatch? patched;
  final deleted = <String>[];
  final restored = <String>[];
  ({String planId, List<String> unitIds, String? sectionId})? fromUnits;

  @override
  Future<Plan> plan(String id) async => plan_;

  @override
  Future<Paged<Task>> tasksInPlan(
    String planId, {
    int page = 1,
    int perPage = 30,
    String archived = 'active',
  }) async => Paged(
    items: page == 1 ? tasks : const [],
    pagination: const ApiPagination.empty(),
  );

  @override
  Future<Plan> updateSections(String planId, List<PlanSection> s) async {
    savedSections = s;
    return plan_;
  }

  @override
  Future<Plan> updatePlan(String planId, PlanPatch patch) async {
    patched = patch;
    return plan_;
  }

  @override
  Future<void> deletePlan(String planId) async => deleted.add(planId);

  @override
  Future<List<TrashedItem>> trashedTasks({String? planId}) async => [
    TrashedItem.task({
      'id': 'x1',
      'title': 'Chụp ảnh lô NK43827 lần 2',
      'project_name': 'Đàn cơ',
    }),
  ];

  @override
  Future<List<TrashedItem>> trashedPlans() async => const [];

  @override
  Future<void> restoreTask(String taskId) async => restored.add(taskId);

  @override
  Future<List<Plan>> plans({String? teamId, String? search}) async => [plan_];

  @override
  Future<UnitTasksResult> tasksFromUnits({
    required String planId,
    required List<String> unitIds,
    String? sectionId,
  }) async {
    fromUnits = (planId: planId, unitIds: unitIds, sectionId: sectionId);
    return (created: unitIds.length, skipped: const <String>[]);
  }

  @override
  Future<List<BoardUnit>> searchUnits(String q, {int limit = 20}) async => [
    BoardUnit(id: 'k1', maker: 'YAMAHA', model: 'U1H', serial: '3301174'),
    const BoardUnit(
      id: 'k2',
      maker: 'YAMAHA',
      model: 'U1H',
      serial: '4410047',
      busy: true,
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Tasks implements TasksApi {
  _Tasks({this.fail});

  final AppException? fail;
  final moves = <(String, String, double?)>[];
  final created = <String>[];

  @override
  Future<Task> moveOnBoard(
    String taskId, {
    required String sectionId,
    double? order,
  }) async {
    if (fail case final e?) throw e;
    moves.add((taskId, sectionId, order));
    return _tasks.firstWhere((t) => t.id == taskId);
  }

  @override
  Future<Task> create({
    required String title,
    String? projectId,
    String? sectionId,
    double? order,
    List<String> assigneeIds = const [],
    DateTime? dueDate,
    TaskRecurrence? recurrence,
  }) async {
    if (fail case final e?) throw e;
    created.add(title);
    return _tasks.first;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _write = {'tasks.read', 'tasks.write'};

Future<void> _pump(
  WidgetTester t,
  Widget home, {
  required _Plans plans,
  _Tasks? tasks,
  Set<String> perms = _write,
  List<Override> extra = const [],
}) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final policy = AccessPolicy(perms);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      GoRoute(
        path: '/teams',
        name: PlanRoutes.teams,
        builder: (_, _) => const Text('tab Việc'),
      ),
      GoRoute(
        path: '/tasks/:id',
        name: TaskRoutes.detail,
        builder: (_, s) => Text('việc ${s.pathParameters['id']}'),
      ),
    ],
  );
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        plansApiProvider.overrideWithValue(plans),
        tasksApiProvider.overrideWithValue(tasks ?? _Tasks()),
        sessionProvider.overrideWithValue(
          Session(
            status: SessionStatus.authenticated,
            user: const SessionUser(id: 'u-me', fullName: 'Tôi', email: 'a@b'),
            policy: policy,
            apiCapabilities: const {'tasks.points', 'tasks.pin'},
          ),
        ),
        teamMembersProvider.overrideWith((ref) async => const []),
        taskLabelsProvider.overrideWith((ref) async => const []),
        ...extra,
      ],
      child: MaterialApp.router(
        theme: OmniTheme.light(TargetPlatform.iOS),
        routerConfig: router,
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('miền: bộ lọc, cổng chất lượng, tổng quan', () {
    test('Bộ lọc: quá hạn, người (kể cả chưa giao), trạng thái, đếm mặt', () {
      expect(
        const BoardFilter(
          due: BoardDuePreset.overdue,
        ).apply(_tasks).map((t) => t.id),
        ['t1'],
      );
      expect(
        const BoardFilter(
          assignees: {BoardFilter.unassignedKey},
        ).apply(_tasks).map((t) => t.id),
        ['t3'],
      );
      expect(
        const BoardFilter(statuses: {'todo'}).apply(_tasks).map((t) => t.id),
        ['t3'],
      );
      expect(
        const BoardFilter(
          due: BoardDuePreset.unscheduled,
        ).apply(_tasks).map((t) => t.id),
        ['t3'],
      );
      expect(
        const BoardFilter(query: 'nỉ bua').apply(_tasks).map((t) => t.id),
        ['t3'],
      );
      const f = BoardFilter(
        due: BoardDuePreset.week,
        archive: BoardArchive.all,
        statuses: {'doing'},
      );
      expect(f.activeCount, 3);
      expect(BoardFilter.empty.isEmpty, isTrue);
    });

    test('Cổng chất lượng: nhóm khoá + việc con còn mở → lý do', () {
      final gate = _plan().sections.last;
      expect(
        qualityGateReason(gate, _tasks.first),
        'Chưa qua được QC: còn 3 công đoạn',
      );
      expect(qualityGateReason(_plan().sections[2], _tasks.first), isNull);
      // Việc không có việc con thì không bị chặn (API `QualityGate`).
      expect(qualityGateReason(gate, _tasks.last), isNull);
    });

    test('Tổng quan: ô số, phân bổ trạng thái, theo nhóm, theo người', () {
      final o = BoardOverview.of(_tasks, _plan().sections);
      expect((o.total, o.open, o.overdue, o.done), (3, 3, 1, 0));
      expect(o.byStatus['doing'], 2);
      expect(o.bySection.map((s) => (s.name, s.total)), [
        ('Hàng chưa bán', 1),
        ('Tháo máy', 2),
      ]);
      expect(o.byMember.map((m) => m.name), containsAll(['Hằng Ni', 'Tôi']));
      expect(boardPeople(_tasks).last, (id: '', name: 'Chưa giao', count: 1));
    });

    test('Dòng thời gian: thanh trong cửa sổ, việc chưa đặt lịch null', () {
      final start = boardWindowStart(BoardZoom.month, VnTime.today());
      final bar = boardBar(_tasks.first, start, BoardZoom.month.days);
      expect(bar, isNotNull);
      expect(bar!.width, greaterThan(0));
      expect(boardBar(_tasks.last, start, 28), isNull);
      expect(boardUnscheduled(_tasks.last), isTrue);
    });

    test('Sắp xếp Bảng biểu theo hạn: gần trước, không hạn cuối', () {
      expect(boardSorted(_tasks, BoardSort.due).map((t) => t.id), [
        't1',
        't2',
        't3',
      ]);
    });
  });

  // Bảng Đàn cơ kiểu cũ (duyệt 09/12/2026): ảnh bìa làm nền, dải cột 300
  // lướt ngang, kéo-thả thẻ; mọi thao tác vào ⋮ (kiểu xem, Lọc, Tìm, Xem tất
  // cả nhóm, Xếp thẻ theo, Tuỳ chọn dự án).
  Future<void> more(WidgetTester t, String item) async {
    await t.tap(find.byKey(const Key('board-more')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key(item)));
    await t.pumpAndSettle();
  }

  Future<void> jump(WidgetTester t, String sectionId) async {
    await more(t, 'board-more-columns');
    await t.tap(find.byKey(ValueKey('board-jump-$sectionId')));
    await t.pumpAndSettle();
  }

  /// Giữ thẻ 0,5 giây rồi kéo tới [to] và thả.
  Future<void> dragCard(WidgetTester t, String taskId, Offset to) async {
    final from = t.getCenter(find.byKey(ValueKey('board-card-$taskId')));
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 500));
    await g.moveBy(const Offset(20, 0));
    await t.pump();
    await g.moveTo(to);
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
  }

  group('bảng Kanban', () {
    testWidgets('ảnh nền, cột lướt ngang: tên + số việc, quá hạn, ổ khoá', (
      t,
    ) async {
      await _pump(t, const PlanBoardPage(planId: 'p1'), plans: _Plans());
      expect(find.byKey(const Key('board-background')), findsOneWidget);
      expect(find.byKey(const Key('board-track')), findsOneWidget);
      expect(find.byType(OmniSegmented), findsNothing);
      // Cột đầu đủ, cột kế hé ở mép phải.
      expect(find.byKey(const ValueKey('board-card-t3')), findsOneWidget);
      final next = t.getRect(find.byKey(const ValueKey('board-column-s2')));
      expect(next.left, lessThan(390));
      expect(next.left, greaterThan(300));
      expect(
        t
            .widget<Text>(find.byKey(const ValueKey('board-column-count-s2')))
            .data,
        '2',
      );
      expect(
        find.byKey(const ValueKey('board-column-overdue-s2')),
        findsOneWidget,
      );
    });

    testWidgets('Xem tất cả nhóm: chạm nhóm → lướt tới cột', (t) async {
      await _pump(t, const PlanBoardPage(planId: 'p1'), plans: _Plans());
      await jump(t, 's2');
      final col = t.getRect(find.byKey(const ValueKey('board-column-s2')));
      expect(col.center.dx, closeTo(195, 2));
      expect(find.byKey(const ValueKey('board-card-t1')), findsOneWidget);
    });

    testWidgets('kéo thẻ sang cột kế → gửi nhóm mới, toast Hoàn tác', (
      t,
    ) async {
      final tasks = _Tasks();
      await _pump(
        t,
        const PlanBoardPage(planId: 'p1'),
        plans: _Plans(),
        tasks: tasks,
      );
      await jump(t, 's2');
      final s3 = t.getRect(find.byKey(const ValueKey('board-column-s3')));
      await dragCard(t, 't1', Offset(s3.left + 20, s3.top + 30));
      expect(tasks.moves.single.$1, 't1');
      expect(tasks.moves.single.$2, 's3');
      expect(find.text('Đã chuyển sang Vệ sinh.'), findsOneWidget);
    });

    testWidgets('server từ chối (422) → hiện đúng câu của server', (t) async {
      await _pump(
        t,
        const PlanBoardPage(planId: 'p1'),
        plans: _Plans(),
        tasks: _Tasks(
          fail: const ValidationException('Chưa qua được QC. Chưa xong: X'),
        ),
      );
      await jump(t, 's2');
      final s3 = t.getRect(find.byKey(const ValueKey('board-column-s3')));
      await dragCard(t, 't2', Offset(s3.left + 20, s3.top + 30));
      expect(find.text('Chưa qua được QC. Chưa xong: X'), findsOneWidget);
    });

    test(
      'Cổng chất lượng: cột Lên dây không nhận việc chưa xong công đoạn',
      () {
        final board = BoardBuckets.build(
          (tasks: _tasks, truncated: false),
          _plan().sections,
          BoardPerson.everyone,
        );
        final t1 = _tasks.first;
        expect(
          boardDropBlockReason(board, t1, 3),
          'Chưa qua được QC: còn 3 công đoạn',
        );
        expect(boardDropBlockReason(board, t1, 2), isNull);
      },
    );

    testWidgets('chỉ đọc (không tasks.write): không kéo được, không +', (
      t,
    ) async {
      await _pump(
        t,
        const PlanBoardPage(planId: 'p1'),
        plans: _Plans(),
        perms: const {'tasks.read'},
      );
      expect(find.byType(LongPressDraggable<Task>), findsNothing);
      expect(find.byKey(const Key('board-add')), findsNothing);
    });

    testWidgets('⋮ › Lọc việc: Quá hạn → chỉ việc trễ, thanh Đang lọc, Xoá', (
      t,
    ) async {
      await _pump(t, const PlanBoardPage(planId: 'p1'), plans: _Plans());
      await more(t, 'board-more-filter');
      await t.tap(find.byKey(const ValueKey('board-filter-due-overdue')));
      await t.pumpAndSettle();
      expect(find.text('Xem 1 việc'), findsOneWidget);
      await t.tap(find.byKey(const Key('board-filter-apply')));
      await t.pumpAndSettle();
      await jump(t, 's2');
      expect(find.byKey(const ValueKey('board-card-t1')), findsOneWidget);
      expect(find.byKey(const ValueKey('board-card-t2')), findsNothing);
      expect(find.byKey(const Key('board-filter-bar')), findsOneWidget);
      await t.tap(find.byKey(const Key('board-filter-bar-clear')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('board-card-t2')), findsOneWidget);
    });

    testWidgets('⋮ › Tìm việc: gõ lọc thẻ, Huỷ trả lại bảng', (t) async {
      await _pump(t, const PlanBoardPage(planId: 'p1'), plans: _Plans());
      await more(t, 'board-more-search');
      await t.enterText(
        find.descendant(
          of: find.byKey(const Key('board-search')),
          matching: find.byType(TextField),
        ),
        'nỉ búa',
      );
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('board-card-t3')), findsOneWidget);
      expect(
        t
            .widget<Text>(find.byKey(const ValueKey('board-column-count-s2')))
            .data,
        '0',
      );
      await t.tap(find.byKey(const Key('board-search-cancel')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('board-search')), findsNothing);
      expect(
        t
            .widget<Text>(find.byKey(const ValueKey('board-column-count-s2')))
            .data,
        '2',
      );
    });
  });

  testWidgets('gốc (Đàn cơ): không hàng lọc; ⋮ dòng dưới header, chọn Lịch', (
    t,
  ) async {
    await _pump(
      t,
      const PlanBoardPage(planId: 'p1', root: true),
      plans: _Plans(),
    );
    expect(find.byType(OmniSegmented), findsNothing);
    expect(find.byType(OmniPillFilter), findsNothing);
    // ⋮ không dồn vào thanh trên cạnh chuông: đứng một dòng ngay dưới.
    final more = t.getRect(find.byKey(const Key('board-more')));
    final column = t.getRect(find.byKey(const ValueKey('board-column-s1')));
    expect(more.bottom, lessThanOrEqualTo(column.top));
    expect(more.right, greaterThan(330));
    expect(find.byIcon(LucideIcons.ellipsisVertical), findsOneWidget);
    await t.tap(find.byKey(const Key('board-more')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('board-more-menu')), findsOneWidget);
    await t.tap(find.byKey(const Key('board-view-calendar')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('board-more-menu')), findsNothing);
    expect(find.byKey(const Key('board-calendar-mode')), findsOneWidget);
    expect(find.byKey(const Key('board-background')), findsNothing);
  });

  group('⋯ bảng theo quyền', () {
    Future<void> open(WidgetTester t) => more(t, 'board-more-project');

    testWidgets('quản lý kế hoạch: đủ mục, không Xoá dự án (chỉ chủ)', (
      t,
    ) async {
      await _pump(t, const PlanBoardPage(planId: 'p1'), plans: _Plans());
      await open(t);
      for (final k in [
        'board-menu-sections',
        'board-menu-export',
        'board-menu-edit',
        'board-menu-duplicate',
        'board-menu-template',
        'board-menu-trash',
      ]) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      expect(find.byKey(const Key('board-menu-delete')), findsNothing);
      expect(find.text('3 điểm · 1 nhóm'), findsOneWidget);
    });

    testWidgets('thành viên thường: chỉ Xuất Excel/CSV', (t) async {
      await _pump(
        t,
        const PlanBoardPage(planId: 'p1'),
        plans: _Plans(plan: _plan(roles: const {'u-me': 'member'})),
      );
      await open(t);
      expect(find.byKey(const Key('board-menu-export')), findsOneWidget);
      expect(find.byKey(const Key('board-menu-sections')), findsNothing);
      expect(find.byKey(const Key('board-menu-delete')), findsNothing);
      // Thành viên không thêm việc (web: ô thêm việc chỉ cho quản lý).
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('board-add')), findsNothing);
    });

    testWidgets('chủ dự án: Xoá dự án hỏi lại rồi xoá', (t) async {
      final plans = _Plans(
        plan: Plan.fromJson({
          'id': 'p1',
          'name': 'Đàn cơ',
          'owner_id': 'u-me',
          'sections': [
            {'id': 's1', 'name': 'Hàng chưa bán'},
          ],
        }),
      );
      await _pump(t, const PlanBoardPage(planId: 'p1'), plans: plans);
      await open(t);
      await t.tap(find.byKey(const Key('board-menu-delete')));
      await t.pumpAndSettle();
      expect(find.text('Xoá dự án “Đàn cơ”?'), findsOneWidget);
      expect(
        find.text('3 công việc cũng bị xoá. Khôi phục được ở Thùng rác.'),
        findsOneWidget,
      );
      await t.tap(find.text('Xoá dự án').last);
      await t.pumpAndSettle();
      expect(plans.deleted, ['p1']);
    });

    testWidgets('Xếp thẻ theo Theo người / Bảng biểu', (t) async {
      await _pump(t, const PlanBoardPage(planId: 'p1'), plans: _Plans());
      await more(t, 'board-more-layout');
      await t.tap(find.byKey(const ValueKey('board-layout-people')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('board-people-strip')), findsOneWidget);
      expect(find.byKey(const ValueKey('board-assign-t1')), findsOneWidget);
      await more(t, 'board-more-layout');
      await t.tap(find.byKey(const ValueKey('board-layout-table')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('board-table-row-t1')), findsOneWidget);
      await more(t, 'board-more-sort');
      expect(find.byKey(const ValueKey('board-sort-due')), findsOneWidget);
    });
  });

  group('thêm cây / thêm việc / menu thẻ', () {
    testWidgets('giữ rồi thả tại chỗ: menu nhanh, Chuyển lên trên', (t) async {
      final tasks = _Tasks();
      await _pump(
        t,
        const PlanBoardPage(planId: 'p1'),
        plans: _Plans(),
        tasks: tasks,
      );
      await jump(t, 's2');
      await t.longPress(find.byKey(const ValueKey('board-card-t2')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('board-card-menu')), findsOneWidget);
      expect(find.text('Mở việc'), findsOneWidget);
      await t.tap(find.text('Chuyển lên trên'));
      await t.pumpAndSettle();
      expect(tasks.moves.single.$1, 't2');
      expect(tasks.moves.single.$2, 's2');
      expect(tasks.moves.single.$3, lessThan(1));
    });

    testWidgets('Thêm cây: tick cây trong kho, cây ở xưởng mờ, from-units', (
      t,
    ) async {
      final plans = _Plans();
      await _pump(
        t,
        const PlanBoardPage(planId: 'p1'),
        plans: plans,
        extra: [canPickUnitsProvider.overrideWithValue(true)],
      );
      await t.tap(find.byKey(const Key('board-add')));
      await t.pumpAndSettle();
      expect(find.text('Thêm vào Hàng chưa bán'), findsOneWidget);
      await t.enterText(find.byKey(const Key('add-task-unit-input')), 'U1H');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('Đang ở xưởng'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('add-task-unit-k1')));
      await t.pumpAndSettle();
      await t.tap(find.text('Thêm 1 cây'));
      await t.pumpAndSettle();
      expect(plans.fromUnits?.unitIds, ['k1']);
      expect(plans.fromUnits?.sectionId, 's1');
      expect(find.text('Đã thêm 1 việc.'), findsOneWidget);
    });

    testWidgets('Thêm việc mới: 422 hiện dưới ô Tiêu đề, không đóng sheet', (
      t,
    ) async {
      final tasks = _Tasks(
        fail: const ValidationException(
          'Dữ liệu không hợp lệ.',
          errors: {
            'title': ['Tiêu đề tối đa 255 ký tự.'],
          },
        ),
      );
      await _pump(
        t,
        const PlanBoardPage(planId: 'p1'),
        plans: _Plans(),
        tasks: tasks,
        extra: [canPickUnitsProvider.overrideWithValue(false)],
      );
      await t.tap(find.byKey(const Key('board-add')));
      await t.pumpAndSettle();
      expect(find.text('Thêm việc mới'), findsOneWidget);
      await t.enterText(find.byKey(const Key('quick-task-title')), 'Thay nỉ');
      await t.tap(find.byKey(const ValueKey('quick-task-due-Ngày mai')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('quick-task-submit')));
      await t.pumpAndSettle();
      expect(find.text('Tiêu đề tối đa 255 ký tự.'), findsOneWidget);
      expect(find.text('Thêm việc mới'), findsOneWidget);
    });
  });

  testWidgets('Lịch tháng, Dòng thời gian, Tổng quan', (t) async {
    await _pump(t, const PlanBoardPage(planId: 'p1'), plans: _Plans());
    await more(t, 'board-view-calendar');
    final today = VnTime.today();
    expect(find.text('Tháng ${today.month}, ${today.year}'), findsOneWidget);
    await t.tap(find.text('Dòng thời gian'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('board-gantt-bar-t1')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('board-gantt-unscheduled-t3')),
      findsOneWidget,
    );
    await more(t, 'board-view-overview');
    expect(find.text('Tổng việc'), findsOneWidget);
    expect(find.text('Tiến độ tổng'), findsOneWidget);
  });

  group('Nhóm việc và điểm', () {
    testWidgets('sửa nhóm: bật Cổng chất lượng, Lưu giữ id', (t) async {
      final plans = _Plans();
      await _pump(t, const PlanSectionsPage(planId: 'p1'), plans: plans);
      expect(find.text('Tính KPI'), findsOneWidget);
      expect(find.text('3 điểm'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('section-row-s2')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('section-edit-gate')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('section-edit-save')));
      await t.pumpAndSettle();
      final saved = plans.savedSections!;
      expect(saved.map((s) => s.id), ['s1', 's2', 's3', 's4']);
      expect(saved[1].requiresChecklist, isTrue);
      expect(saved[3].countsForKpi, isTrue);
    });

    testWidgets('điểm mặc định ngoài 0–100.000 → lỗi dưới ô, không gửi', (
      t,
    ) async {
      final plans = _Plans();
      await _pump(t, const PlanSectionsPage(planId: 'p1'), plans: plans);
      await t.tap(find.byKey(const Key('sections-points')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('sections-points-input')),
        '200000',
      );
      await t.tap(find.byKey(const Key('sections-points-save')));
      await t.pumpAndSettle();
      expect(
        find.text('Điểm KPI mặc định phải là số nguyên từ 0 đến 100.000'),
        findsOneWidget,
      );
      expect(plans.patched, isNull);
    });
  });

  testWidgets('Thùng rác: Khôi phục một chạm', (t) async {
    final plans = _Plans();
    await _pump(t, const PlanTrashPage(planId: 'p1'), plans: plans);
    expect(find.text('Chụp ảnh lô NK43827 lần 2'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('trash-restore-x1')));
    await t.pumpAndSettle();
    expect(plans.restored, ['x1']);
    expect(find.text('Đã khôi phục công việc'), findsOneWidget);
  });

  testWidgets('Đưa vào xưởng: chọn kế hoạch, nhóm đầu, cây bận bị bỏ qua', (
    t,
  ) async {
    final plans = _Plans();
    await _pump(
      t,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSendToWorkshopSheet(
              context,
              units: const [
                (
                  id: 'a',
                  label: 'YAMAHA U1H · 3301174',
                  note: null,
                  busy: false,
                ),
                (
                  id: 'b',
                  label: 'KAWAI KU-2 · 1873320',
                  note: null,
                  busy: true,
                ),
              ],
            ),
            child: const Text('mở'),
          ),
        ),
      ),
      plans: plans,
      perms: const {'tasks.read', 'tasks.write', 'tasks.projects.manage.all'},
    );
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();
    expect(find.text('Đang ở xưởng · bỏ qua'), findsOneWidget);
    await t.tap(find.byKey(const Key('workshop-plan')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('workshop-plan-p1')));
    await t.pumpAndSettle();
    expect(find.text('Hàng chưa bán'), findsOneWidget);
    await t.tap(find.text('Tạo 1 việc'));
    await t.pumpAndSettle();
    expect(plans.fromUnits?.sectionId, 's1');
    expect(plans.fromUnits?.unitIds, ['a', 'b']);
  });

  test('menu Công việc: Đàn cơ mở bảng hệ thống, nhóm như web', () {
    expect(appItemSpecs['ap_refurb']?.routeName, 'plans.acoustic');
    // Việc lẻ, Phiếu dịch vụ bật ở VIEC-4, Vật tư xưởng ở VIEC-5, Tài liệu ở
    // VIEC-7 — ghim ở `viec4_work_services_test.dart`,
    // `viec5_work_materials_test.dart`, `viec7_work_documents_test.dart`. Tệp
    // (`drive`) là phân đoạn của Tài liệu, không bao giờ thành dòng riêng.
    expect(appItemSpecs.containsKey('drive'), isFalse);
    ShellItem item(String key) => ShellItem(
      key: key,
      entry: ModuleNavEntry(
        moduleId: 't',
        label: key,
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
        items: [
          item('ap_refurb'),
          item('ep_refurb'),
          item('projects'),
          item('archived_tasks'),
        ],
      ),
    );
    expect(rail.map((e) => e.label), ['Tân trang', 'Dự án và tài liệu']);
    expect(rail.first.items.map((i) => i.key), ['ap_refurb', 'ep_refurb']);
  });
}
