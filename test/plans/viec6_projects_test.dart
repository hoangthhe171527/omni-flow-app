import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/config/app_config.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/data/plans_api.dart';
import 'package:omni_app/modules/plans/domain/org_unit.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/plans/domain/plan_permissions.dart';
import 'package:omni_app/modules/plans/plans.dart';
import 'package:omni_app/modules/plans/presentation/archived_tasks_page.dart';
import 'package:omni_app/modules/tasks/application/task_bulk_actions.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/data/tasks_api.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';
import 'package:omni_app/modules/tasks/presentation/my_tasks_page.dart';
import 'package:omni_app/modules/tasks/routes.dart';
import 'package:omni_app/modules/team/team.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// VIEC-6 sau khi bỏ mục Dự án (15/12/2026): luật quyền trên bảng, việc đã
/// lưu trữ (lọc ba bảng hệ thống), việc của tôi chọn nhiều.

Plan _p(
  String id,
  String name, {
  String status = 'active',
  String? team = 't1',
  String? teamName = 'Kỹ thuật – giao lắp',
  String? owner = 'u-ha',
  Map<String, String> roles = const {'u-me': 'manager'},
  List<String> members = const ['u-me', 'u-ha', 'u-tu'],
  String? kind,
  bool template = false,
  bool favorite = false,
  int overdue = 0,
  List<Map<String, dynamic>> statuses = const [],
}) => Plan.fromJson({
  'id': id,
  'name': name,
  'status': status,
  'team_id': team,
  'team_name': teamName,
  'owner_id': owner,
  'member_ids': members,
  'member_roles': roles,
  'kind': kind,
  'is_template': template,
  'is_favorite': favorite,
  'statuses': statuses,
  'sections': [
    {'id': 's1', 'name': 'Chờ xếp lịch', 'order': 0},
  ],
  'stats': {'total': 9, 'done': 2, 'overdue': overdue},
});

class _Plans implements PlansApi {
  _Plans({List<Plan>? plans}) : list = plans ?? const [];

  final List<Plan> list;

  @override
  Future<List<Plan>> plans() async => list;

  @override
  Future<Plan> plan(String id) async => list.firstWhere((p) => p.id == id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _people = [
  TeamMember(membershipId: 'm1', userId: 'u-me', name: 'Tôi'),
  TeamMember(membershipId: 'm2', userId: 'u-ha', name: 'Hằng Ni'),
  TeamMember(membershipId: 'm3', userId: 'u-tu', name: 'Tuấn'),
];

const _write = {'tasks.read', 'tasks.write', 'system_options.read'};

Future<void> _pump(
  WidgetTester t,
  Widget home, {
  _Plans? plans,
  TasksApi? tasks,
  Set<String> perms = _write,
  List<Override> extra = const [],
}) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      GoRoute(
        path: '/plans/:id',
        name: PlanRoutes.board,
        builder: (_, s) => Text(
          'bảng ${s.pathParameters['id']} ${s.uri.queryParameters['view'] ?? ''}',
        ),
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
        plansApiProvider.overrideWithValue(plans ?? _Plans()),
        if (tasks != null) tasksApiProvider.overrideWithValue(tasks),
        sessionProvider.overrideWithValue(
          Session(
            status: SessionStatus.authenticated,
            user: const SessionUser(id: 'u-me', fullName: 'Tôi', email: 'a@b'),
            policy: AccessPolicy(perms),
            apiCapabilities: const {'tasks.points'},
          ),
        ),
        teamDirectoryProvider.overrideWith((ref) async => _people),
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

  group('luật quyền dự án (API ProjectAccessService / DeleteProject)', () {
    const me = PlanPermissions(
      userId: 'u-me',
      canWrite: true,
      manageAll: false,
    );
    test('quản lý dự án sửa được, thành viên thì không; thiếu tasks.write thì '
        'không ai', () {
      expect(me.canManage(_p('a', 'A')), isTrue);
      expect(
        me.canManage(_p('a', 'A', roles: const {'u-me': 'member'})),
        isFalse,
      );
      expect(
        me.canManage(_p('a', 'A', owner: 'u-me', roles: const {})),
        isTrue,
      );
      // Dự án cũ chưa có chủ: API không mở quyền quản lý (web mở — lệch).
      expect(me.canManage(_p('a', 'A', owner: null, roles: const {})), isFalse);
      const ro = PlanPermissions(
        userId: 'u-me',
        canWrite: false,
        manageAll: true,
      );
      expect(ro.canManage(_p('a', 'A')), isFalse);
    });

    test('xoá: chủ / chưa có chủ / manage.all; quản lý KHÔNG xoá được', () {
      expect(me.canDelete(_p('a', 'A')), isFalse);
      expect(me.canDelete(_p('a', 'A', owner: 'u-me')), isTrue);
      expect(me.canDelete(_p('a', 'A', owner: null)), isTrue);
      const admin = PlanPermissions(
        userId: 'u-me',
        canWrite: true,
        manageAll: true,
      );
      expect(admin.canDelete(_p('a', 'A')), isTrue);
    });
  });

  group('miền Công việc', () {
    test('mã đơn vị: bỏ dấu, gạch nối, 4 ký tự ngẫu nhiên', () {
      expect(
        orgCodeFrom('Phòng Kỹ thuật – đàn', random: math.Random(1)),
        matches(RegExp(r'^phong-ky-thuat-dan-[0-9a-z]{4}$')),
      );
      expect(orgCodeFrom('!!!'), startsWith('unit-'));
    });

    test('làm hàng loạt: quản lý nơi chứa và việc không khoá', () {
      Task t({String? project = 'p1', bool locked = false}) => Task.fromJson({
        'id': 'x',
        'title': 'X',
        'project_id': project,
        'created_by': 'u-me',
        'locked': locked,
      });
      expect(
        canBulkManage(t(), me: 'u-me', manageAll: false, projectManage: true),
        isTrue,
      );
      expect(
        canBulkManage(t(), me: 'u-me', manageAll: false, projectManage: false),
        isFalse,
      );
      expect(
        canBulkManage(
          t(project: null),
          me: 'u-me',
          manageAll: false,
          projectManage: null,
        ),
        isTrue,
      );
      expect(
        canBulkManage(
          t(locked: true),
          me: 'u-me',
          manageAll: true,
          projectManage: true,
        ),
        isFalse,
      );
    });

    test('menu Công việc: không còn mục Dự án, nhóm "Lưu trữ và tài liệu"', () {
      expect(appItemSpecs.containsKey('projects'), isFalse);
      expect(appItemSpecs['archived_tasks']?.label, 'Việc đã lưu trữ');
      expect(tabLabels.containsKey('plans.teams'), isFalse);
    });
  });

  group('Việc đã lưu trữ (viec-luu-tru)', () {
    testWidgets('Bỏ lưu trữ chỉ quản lý + việc không khoá; lọc trạng thái', (
      t,
    ) async {
      await _pump(
        t,
        const ArchivedTasksPage(),
        tasks: _Archive(),
        extra: [
          systemPlansProvider.overrideWith(
            (ref) async => [
              _p('p1', 'Việc lẻ', kind: 'loose_tasks'),
              _p(
                'p2',
                'Đàn điện',
                kind: 'ep_refurb',
                roles: const {'u-me': 'member'},
              ),
            ],
          ),
        ],
      );
      expect(find.bySemanticsLabel('Bỏ lưu trữ Lắp K-300'), findsOneWidget);
      // Việc khoá và việc ở dự án mình chỉ là thành viên: không có nút.
      expect(find.bySemanticsLabel('Bỏ lưu trữ Chụp ảnh lô'), findsNothing);
      expect(find.bySemanticsLabel('Bỏ lưu trữ Bảo dưỡng U1H'), findsNothing);
      await t.tap(find.text('Cần làm').first);
      await t.pumpAndSettle();
      expect(find.text('Lắp K-300'), findsOneWidget);
      expect(find.text('Bảo dưỡng U1H'), findsNothing);
    });
  });

  group('Việc của tôi — chọn nhiều (viec-cua-toi)', () {
    testWidgets('chạm giữ chọn; Hoàn thành gửi từng việc rồi tải lại', (
      t,
    ) async {
      final api = _MyTasks();
      await _pump(
        t,
        const MyTasksPage(),
        tasks: api,
        perms: const {'tasks.read', 'tasks.write', 'tasks.projects.manage.all'},
        extra: [taskOverdueCountProvider.overrideWith((ref) async => 0)],
      );
      expect(find.byKey(const Key('my-tasks-bulk')), findsNothing);
      await t.longPress(find.text('Thay búa nốt La3'));
      await t.pumpAndSettle();
      await t.tap(find.text('Bàn giao ROLAND HP704'));
      await t.pumpAndSettle();
      expect(find.text('2 đã chọn'), findsOneWidget);
      await t.tap(find.byKey(const Key('my-tasks-bulk-done')));
      await t.pumpAndSettle();
      expect(api.statuses, {'a': 'done', 'b': 'done'});
      expect(find.text('Đã hoàn thành'), findsOneWidget);
      expect(find.byKey(const Key('my-tasks-bulk')), findsNothing);
    });

    testWidgets('không quản lý kế hoạch: nút khoá, nói vì sao', (t) async {
      final api = _MyTasks();
      await _pump(
        t,
        const MyTasksPage(),
        tasks: api,
        extra: [taskOverdueCountProvider.overrideWith((ref) async => 0)],
      );
      await t.longPress(find.text('Thay búa nốt La3'));
      await t.pumpAndSettle();
      expect(
        find.text('Chỉ quản lý kế hoạch làm được, việc không khoá'),
        findsOneWidget,
      );
      final done = t.widget<FilledButton>(
        find.byKey(const Key('my-tasks-bulk-done')),
      );
      expect(done.onPressed, isNull);
    });
  });
}

class _MyTasks implements TasksApi {
  final statuses = <String, String>{};

  @override
  Future<Paged<Task>> mine({
    required TaskBucket bucket,
    int page = 1,
    int perPage = AppConfig.defaultPerPage,
  }) async => Paged(
    items: [
      Task.fromJson({
        'id': 'a',
        'title': 'Thay búa nốt La3',
        'status': 'doing',
        'project_id': 'p9',
        'project_name': 'Việc lẻ',
      }),
      Task.fromJson({
        'id': 'b',
        'title': 'Bàn giao ROLAND HP704',
        'status': 'todo',
        'project_id': 'p9',
        'project_name': 'Việc lẻ',
      }),
    ],
    pagination: const ApiPagination.empty(),
  );

  @override
  Future<Task> setStatus(String taskId, String status) async {
    statuses[taskId] = status;
    return Task.fromJson({'id': taskId, 'title': 'x', 'status': status});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Archive implements TasksApi {
  @override
  Future<Paged<Task>> archived({
    String? projectId,
    int page = 1,
    int perPage = 100,
  }) async => Paged(
    items: [
      Task.fromJson({
        'id': 'a1',
        'title': 'Lắp K-300',
        'status': 'todo',
        'project_id': 'p1',
        'archived': true,
      }),
      Task.fromJson({
        'id': 'a2',
        'title': 'Chụp ảnh lô',
        'status': 'done',
        'project_id': 'p1',
        'archived': true,
        'locked': true,
      }),
      Task.fromJson({
        'id': 'a3',
        'title': 'Bảo dưỡng U1H',
        'status': 'done',
        'project_id': 'p2',
        'archived': true,
      }),
    ],
    pagination: const ApiPagination.empty(),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
