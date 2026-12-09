import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/config/app_config.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/data/org_units_api.dart';
import 'package:omni_app/modules/plans/data/plans_api.dart';
import 'package:omni_app/modules/plans/domain/org_unit.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/plans/domain/plan_permissions.dart';
import 'package:omni_app/modules/plans/domain/team.dart';
import 'package:omni_app/modules/plans/domain/trashed_item.dart';
import 'package:omni_app/modules/plans/plans.dart';
import 'package:omni_app/modules/plans/presentation/archived_tasks_page.dart';
import 'package:omni_app/modules/plans/presentation/edit_plan_page.dart';
import 'package:omni_app/modules/plans/presentation/org_structure_page.dart';
import 'package:omni_app/modules/plans/presentation/plan_statuses_page.dart';
import 'package:omni_app/modules/plans/presentation/projects/project_menu_sheet.dart';
import 'package:omni_app/modules/plans/presentation/teams_page.dart';
import 'package:omni_app/modules/plans/presentation/widgets/transfer_owner_sheet.dart';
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

/// VIEC-6 — Dự án + thành viên + tổ chức + việc của tôi + lưu trữ (artifact
/// viec-du-an … viec-luu-tru; D2 Đóng / Mở lại `PUT /projects/{id} {status}`).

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

const _team = Team(id: 't1', name: 'Kỹ thuật – giao lắp');
const _sales = Team(id: 't2', name: 'Kinh doanh & CSKH');

List<Plan> _seed() => [
  _p('p1', 'Giao lắp tháng 12', favorite: true, overdue: 3),
  _p('p2', 'Bảo hành 2026', roles: const {'u-me': 'member'}),
  _p('p3', 'Giao lắp tháng 11', status: 'done'),
  _p('p4', 'Bảo hành 2025', status: 'archived'),
  _p('pa', 'Đàn cơ', kind: 'ap_refurb'),
  _p('p5', 'Chương trình Tết', team: 't2', teamName: 'Kinh doanh & CSKH'),
];

class _Plans implements PlansApi {
  _Plans({List<Plan>? plans, this.fail}) : list = plans ?? _seed();

  final List<Plan> list;
  final AppException? fail;
  final patches = <(String, PlanPatch)>[];
  final copies = <(String, bool)>[];
  final transfers = <(String, String, PlanRole?)>[];
  final deletedTeams = <String>[];
  AppException? teamDeleteFail;

  @override
  Future<List<Team>> teams({String? search}) async => const [_team, _sales];

  @override
  Future<List<Plan>> plans({String? teamId, String? search}) async => list;

  @override
  Future<List<Plan>> templates() async => [
    _p('tpl', 'Mẫu giao lắp', template: true),
  ];

  @override
  Future<Plan> plan(String id) async => list.firstWhere((p) => p.id == id);

  @override
  Future<Plan> updatePlan(String planId, PlanPatch patch) async {
    if (fail case final e?) throw e;
    patches.add((planId, patch));
    return list.firstWhere((p) => p.id == planId);
  }

  @override
  Future<Plan> copyPlan(
    String planId, {
    String? name,
    bool copyTasks = true,
    bool asTemplate = false,
    DateTime? startDate,
  }) async {
    copies.add((planId, asTemplate));
    return _p('copy', 'Bản sao');
  }

  @override
  Future<Plan> transferOwner(
    String planId, {
    required String ownerId,
    PlanRole? previousOwnerRole,
  }) async {
    if (fail case final e?) throw e;
    transfers.add((planId, ownerId, previousOwnerRole));
    return list.firstWhere((p) => p.id == planId);
  }

  @override
  Future<void> deleteTeam(String teamId) async {
    if (teamDeleteFail case final e?) throw e;
    deletedTeams.add(teamId);
  }

  @override
  Future<List<TrashedItem>> trashedPlans() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Org implements OrgUnitsApi {
  _Org({this.deleteFail});

  final AppException? deleteFail;
  final deleted = <String>[];
  final created = <(String, String, String?, List<String>)>[];

  @override
  Future<List<OrgUnit>> list() async => const [
    OrgUnit(id: 'd1', name: 'Phòng Kỹ thuật', type: 'department'),
    OrgUnit(id: 'd2', name: 'Phòng Dự án cũ', type: 'department'),
    OrgUnit(
      id: 't1',
      name: 'Kỹ thuật – giao lắp',
      type: 'team',
      parentId: 'd1',
    ),
  ];

  @override
  Future<OrgUnit> create({
    required String type,
    required String name,
    String? parentId,
    List<String> memberIds = const [],
  }) async {
    created.add((type, name, parentId, memberIds));
    return OrgUnit(id: 'new', name: name, type: type, parentId: parentId);
  }

  @override
  Future<void> delete(String id) async {
    if (deleteFail case final e?) throw e;
    deleted.add(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _people = [
  TeamMember(membershipId: 'm1', userId: 'u-me', name: 'Tôi'),
  TeamMember(membershipId: 'm2', userId: 'u-ha', name: 'Hằng Ni'),
  TeamMember(membershipId: 'm3', userId: 'u-tu', name: 'Tuấn'),
];

const _write = {'tasks.read', 'tasks.write', 'system_options.read'};
const _org = {
  'organization.org_units.read',
  'organization.org_units.create',
  'organization.org_units.update',
  'organization.org_units.delete',
};

Future<void> _pump(
  WidgetTester t,
  Widget home, {
  _Plans? plans,
  _Org? org,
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
        orgUnitsApiProvider.overrideWithValue(org ?? _Org()),
        if (tasks != null) tasksApiProvider.overrideWithValue(tasks),
        sessionProvider.overrideWithValue(
          Session(
            status: SessionStatus.authenticated,
            user: const SessionUser(id: 'u-me', fullName: 'Tôi', email: 'a@b'),
            policy: AccessPolicy(perms),
            apiCapabilities: const {
              'projects.favorite',
              'projects.transfer_owner',
              'tasks.points',
            },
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

/// Viên phân đoạn cuộn ngang: cuộn tới rồi chạm.
Future<void> _tab(WidgetTester t, String name) async {
  final pill = find.byKey(ValueKey('projects-tab-$name'));
  await t.ensureVisible(pill);
  await t.pumpAndSettle();
  await t.tap(pill);
  await t.pumpAndSettle();
}

Future<void> _openMenu(WidgetTester t, String planId) async {
  await t.tap(find.byKey(ValueKey('project-menu-$planId')).first);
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

    test('chuyển chủ: chủ hiện tại hoặc manage.all; chưa có chủ chỉ admin', () {
      expect(me.canTransferOwner(_p('a', 'A')), isFalse);
      expect(me.canTransferOwner(_p('a', 'A', owner: 'u-me')), isTrue);
      expect(me.canTransferOwner(_p('a', 'A', owner: null)), isFalse);
    });
  });

  group('miền trang Dự án', () {
    final groups = groupTeamsWithPlans(const [_team, _sales], _seed());

    test('bỏ kế hoạch hệ thống; Đang chạy theo team; Yêu thích đứng đầu', () {
      final s = buildProjectSections(
        groups,
        tab: ProjectTab.active,
        isFavorite: (p) => p.isFavorite ?? false,
      );
      expect(s.map((e) => e.title), [
        'Yêu thích',
        'Kỹ thuật – giao lắp',
        'Kinh doanh & CSKH',
      ]);
      expect(s[1].plans.map((p) => p.id), ['p1', 'p2']);
      expect(s.expand((e) => e.plans).any((p) => p.isSystem), isFalse);
    });

    test('Đã xong / Lưu trữ / lọc team / tìm bỏ dấu', () {
      expect(
        buildProjectSections(
          groups,
          tab: ProjectTab.done,
        ).expand((e) => e.plans).map((p) => p.id),
        ['p3'],
      );
      expect(
        buildProjectSections(
          groups,
          tab: ProjectTab.archived,
        ).expand((e) => e.plans).map((p) => p.id),
        ['p4'],
      );
      expect(
        buildProjectSections(
          groups,
          tab: ProjectTab.active,
          team: 't2',
        ).expand((e) => e.plans).map((p) => p.id),
        ['p5'],
      );
      expect(
        buildProjectSections(
          groups,
          tab: ProjectTab.active,
          query: 'bao hanh',
        ).expand((e) => e.plans).map((p) => p.id),
        ['p2'],
      );
      final counts = projectTabCounts(groups);
      expect(counts[ProjectTab.active], 3);
      expect(counts[ProjectTab.done], 1);
      expect(counts[ProjectTab.archived], 1);
    });

    test('⋯ dự án theo quyền: quản lý, thành viên, Mẫu, đã đóng', () {
      const manager = ProjectMenuRights(
        canManage: true,
        canDelete: false,
        canTransfer: false,
        canWrite: true,
        favorite: false,
        canViewLabels: true,
      );
      final active = projectMenuGroups(_p('a', 'A'), manager).expand((g) => g);
      expect(active, contains(ProjectMenuAction.close));
      expect(active, contains(ProjectMenuAction.moveTeam));
      expect(active, contains(ProjectMenuAction.archive));
      expect(active, isNot(contains(ProjectMenuAction.delete)));
      final done = projectMenuGroups(
        _p('a', 'A', status: 'done'),
        manager,
      ).expand((g) => g);
      expect(done, contains(ProjectMenuAction.reopen));
      expect(done, isNot(contains(ProjectMenuAction.close)));
      const member = ProjectMenuRights(
        canManage: false,
        canDelete: false,
        canTransfer: false,
        canWrite: true,
      );
      expect(projectMenuGroups(_p('a', 'A'), member).expand((g) => g), [
        ProjectMenuAction.copyLink,
        ProjectMenuAction.report,
      ]);
      expect(projectMenuGroups(_p('a', 'A', template: true), member).first, [
        ProjectMenuAction.useTemplate,
      ]);
    });

    test('ứng viên chuyển chủ: thành viên đang làm, trừ chủ', () {
      final c = transferOwnerCandidates(_p('a', 'A'), {
        for (final m in _people) m.userId: m,
      });
      expect(c.map((e) => e.name), ['Tôi', 'Tuấn']);
    });

    test('mã đơn vị: bỏ dấu, gạch nối, 4 ký tự ngẫu nhiên', () {
      expect(
        orgCodeFrom('Phòng Kỹ thuật – đàn', random: math.Random(1)),
        matches(RegExp(r'^phong-ky-thuat-dan-[0-9a-z]{4}$')),
      );
      expect(orgCodeFrom('!!!'), startsWith('unit-'));
    });

    test('trạng thái: ↑↓ đổi chỗ, bỏ dòng chưa tên, gửi đủ thứ tự', () {
      final list = PlanTaskStatus.defaults;
      final moved = moveStatus(list, 0, 1);
      expect(moved.map((s) => s.id), ['doing', 'todo', 'waiting', 'done']);
      expect(moveStatus(list, 0, -1), same(list));
      final clean = cleanStatuses([
        ...moved,
        const PlanTaskStatus(id: 'x', name: '  ', color: '#000000'),
      ]);
      expect(clean.length, 4);
      final json = PlanPatch(statuses: clean).toJson()['statuses'] as List;
      expect(json.first, {
        'id': 'doing',
        'name': 'Đang làm',
        'color': '#3b82f6',
        'order': 0,
      });
      expect(PlanPatch(status: PlanStatus.done).toJson(), {'status': 'done'});
    });

    test('điểm KPI mặc định 0–100.000', () {
      expect(parseDefaultPoints('2'), 2);
      expect(parseDefaultPoints('100.000'), 100000);
      expect(parseDefaultPoints('100001'), isNull);
      expect(parseDefaultPoints('-1'), isNull);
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

    test('menu Công việc: mục Dự án mang tên "Dự án"', () {
      expect(appItemSpecs['projects']?.routeName, 'plans.teams');
      expect(appItemSpecs['projects']?.label, 'Dự án');
      expect(appItemSpecs['archived_tasks']?.label, 'Việc đã lưu trữ');
      expect(tabLabels['plans.teams'], 'Dự án');
    });
  });

  group('trang Dự án (viec-du-an)', () {
    testWidgets('phân đoạn có số, ẩn Đàn cơ, dòng phụ "Chủ dự án"', (t) async {
      await _pump(t, const TeamsPage());
      expect(find.text('Dự án'), findsWidgets);
      expect(find.text('Đàn cơ'), findsNothing);
      expect(find.text('Giao lắp tháng 12'), findsNWidgets(2));
      expect(find.text('Chủ dự án: Hằng Ni'), findsWidgets);
      expect(find.textContaining('3 quá hạn'), findsWidgets);

      await _tab(t, 'done');
      await t.pumpAndSettle();
      expect(find.text('Giao lắp tháng 11'), findsOneWidget);
      expect(find.text('Bảo hành 2026'), findsNothing);

      await _tab(t, 'templates');
      await t.pumpAndSettle();
      expect(find.text('Mẫu giao lắp'), findsOneWidget);
    });

    testWidgets('quản lý: ⋯ dự án có Đóng dự án → PUT {status: done} (D2)', (
      t,
    ) async {
      final plans = _Plans();
      await _pump(t, const TeamsPage(), plans: plans);
      await _openMenu(t, 'p1');
      for (final label in [
        'Bỏ yêu thích',
        'Sửa dự án',
        'Nhân bản',
        'Lưu thành mẫu',
        'Đóng dự án',
        'Lưu trữ dự án',
        'Chuyển team',
        'Nhãn màu',
        'Sao chép liên kết',
        'Báo cáo kế hoạch',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // Chỉ chủ / manage.all xoá được (API DeleteProject).
      expect(find.text('Xoá dự án'), findsNothing);
      expect(find.text('Chuyển chủ…'), findsNothing);
      await t.tap(find.text('Đóng dự án'));
      await t.pumpAndSettle();
      expect(plans.patches.single.$1, 'p1');
      expect(plans.patches.single.$2.toJson(), {'status': 'done'});
      expect(find.textContaining('Đã đóng dự án'), findsOneWidget);
    });

    testWidgets('thành viên thường: chỉ Sao chép liên kết / Báo cáo', (
      t,
    ) async {
      await _pump(t, const TeamsPage());
      await _openMenu(t, 'p2');
      expect(find.text('Sửa dự án'), findsNothing);
      expect(find.text('Đóng dự án'), findsNothing);
      expect(find.text('Sao chép liên kết'), findsOneWidget);
      await t.tap(find.text('Báo cáo kế hoạch'));
      await t.pumpAndSettle();
      expect(find.text('bảng p2 overview'), findsOneWidget);
    });

    testWidgets('đã xong: Mở lại dự án → PUT {status: active}', (t) async {
      final plans = _Plans();
      await _pump(t, const TeamsPage(), plans: plans);
      await _tab(t, 'done');
      await t.pumpAndSettle();
      await _openMenu(t, 'p3');
      await t.tap(find.text('Mở lại dự án'));
      await t.pumpAndSettle();
      expect(plans.patches.single.$2.toJson(), {'status': 'active'});
    });

    testWidgets('chuyển team: chọn team khác → PUT {team_id}', (t) async {
      final plans = _Plans();
      await _pump(t, const TeamsPage(), plans: plans);
      await _openMenu(t, 'p1');
      await t.tap(find.text('Chuyển team'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('move-team-t2')));
      await t.pumpAndSettle();
      expect(plans.patches.single.$2.toJson(), {'team_id': 't2'});
    });

    testWidgets('chủ: Chuyển chủ… chọn người + vai Chỉ xem → transfer-owner', (
      t,
    ) async {
      final plans = _Plans(
        plans: [_p('p1', 'Giao lắp tháng 12', owner: 'u-me', roles: const {})],
      );
      await _pump(t, const TeamsPage(), plans: plans);
      await _openMenu(t, 'p1');
      expect(find.text('Xoá dự án'), findsOneWidget);
      await t.tap(find.text('Chuyển chủ…'));
      await t.pumpAndSettle();
      expect(find.text('Vai của bạn sau khi chuyển'), findsOneWidget);
      await t.tap(find.byKey(const Key('transfer-owner-pick')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('transfer-candidate-u-tu')));
      await t.pumpAndSettle();
      await t.tap(find.text('Chỉ xem'));
      await t.pumpAndSettle();
      expect(find.text('Chuyển cho Tuấn'), findsOneWidget);
      await t.tap(find.byKey(const Key('transfer-submit')));
      await t.pumpAndSettle();
      expect(plans.transfers.single, ('p1', 'u-tu', PlanRole.viewer));
    });

    testWidgets('chuyển chủ 422: lỗi dưới ô Chủ mới', (t) async {
      final plans = _Plans(
        plans: [_p('p1', 'Giao lắp tháng 12', owner: 'u-me', roles: const {})],
        fail: const ValidationException(
          'Dữ liệu chưa hợp lệ.',
          errors: {
            'owner_id': ['Chủ mới phải là thành viên đang làm.'],
          },
        ),
      );
      await _pump(t, const TeamsPage(), plans: plans);
      await _openMenu(t, 'p1');
      await t.tap(find.text('Chuyển chủ…'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('transfer-owner-pick')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('transfer-candidate-u-tu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('transfer-submit')));
      await t.pumpAndSettle();
      expect(find.text('Chủ mới phải là thành viên đang làm.'), findsOneWidget);
    });

    testWidgets('Mẫu: Dùng mẫu này → copy {as_template:false}', (t) async {
      final plans = _Plans();
      await _pump(t, const TeamsPage(), plans: plans);
      await _tab(t, 'templates');
      await t.pumpAndSettle();
      await _openMenu(t, 'tpl');
      await t.tap(find.text('Dùng mẫu này'));
      await t.pumpAndSettle();
      expect(plans.copies.single, ('tpl', false));
      expect(find.text('Đã tạo dự án từ mẫu'), findsOneWidget);
    });

    testWidgets('⋯ trang: Cơ cấu tổ chức chỉ khi có org_units.read', (t) async {
      await _pump(t, const TeamsPage());
      await t.tap(find.byKey(const Key('projects-more')));
      await t.pumpAndSettle();
      expect(find.text('Việc của tôi'), findsOneWidget);
      expect(find.text('Dòng thời gian'), findsOneWidget);
      expect(find.text('Thùng rác'), findsOneWidget);
      expect(find.text('Cơ cấu tổ chức'), findsNothing);
    });

    testWidgets('chỉ đọc (không tasks.write): không nút Tạo dự án', (t) async {
      await _pump(t, const TeamsPage(), perms: const {'tasks.read'});
      expect(find.byKey(const Key('projects-create')), findsNothing);
    });

    testWidgets('tối: dựng được', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            plansApiProvider.overrideWithValue(_Plans()),
            sessionProvider.overrideWithValue(
              Session(
                status: SessionStatus.authenticated,
                user: const SessionUser(
                  id: 'u-me',
                  fullName: 'Tôi',
                  email: 'a@b',
                ),
                policy: AccessPolicy(_write),
              ),
            ),
            teamDirectoryProvider.overrideWith((ref) async => _people),
          ],
          child: MaterialApp(
            theme: OmniTheme.dark(TargetPlatform.iOS),
            home: const TeamsPage(),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Giao lắp tháng 12'), findsNWidgets(2));
      expect(t.takeException(), isNull);
    });
  });

  group('Cơ cấu tổ chức (viec-to-chuc)', () {
    testWidgets('phòng còn team: không gọi API, nêu lý do', (t) async {
      final org = _Org();
      await _pump(
        t,
        const OrgStructurePage(),
        org: org,
        perms: {..._write, ..._org},
      );
      expect(find.text('Kỹ thuật – giao lắp'), findsOneWidget);
      // Đếm mọi dự án của team (cả đã đóng, lưu trữ, hệ thống) như API.
      expect(find.text('5 dự án'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('org-dept-delete-d1')));
      await t.pumpAndSettle();
      expect(find.text('Chưa xoá được “Phòng Kỹ thuật”'), findsOneWidget);
      expect(org.deleted, isEmpty);
    });

    testWidgets('xoá phòng trống: hỏi lại; API 409 → lời API', (t) async {
      final org = _Org(
        deleteFail: const RequestRejectedException(
          'Phòng ban còn nhóm làm việc. Chuyển các nhóm sang phòng khác hoặc '
          'xoá nhóm trước rồi xoá phòng ban.',
          code: '409',
        ),
      );
      await _pump(
        t,
        const OrgStructurePage(),
        org: org,
        perms: {..._write, ..._org},
      );
      await t.tap(find.byKey(const ValueKey('org-dept-delete-d2')));
      await t.pumpAndSettle();
      expect(find.text('Xoá phòng ban “Phòng Dự án cũ”?'), findsOneWidget);
      await t.tap(find.text('Xoá phòng').last);
      await t.pumpAndSettle();
      expect(find.text('Chưa xoá được “Phòng Dự án cũ”'), findsOneWidget);
      expect(
        find.textContaining('Phòng ban còn nhóm làm việc'),
        findsOneWidget,
      );
    });

    testWidgets('Thêm team: tên + phòng + người → POST /org-units', (t) async {
      final org = _Org();
      await _pump(
        t,
        const OrgStructurePage(),
        org: org,
        perms: {..._write, ..._org},
      );
      await t.tap(find.text('Thêm team').first);
      await t.pumpAndSettle();
      expect(find.text('Tạo nhóm làm việc'), findsOneWidget);
      await t.enterText(
        find.byKey(const Key('team-create-name')),
        'Đội lên dây',
      );
      await t.tap(find.byKey(const ValueKey('team-member-u-tu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('team-create-submit')));
      await t.pumpAndSettle();
      final c = org.created.single;
      expect((c.$1, c.$2, c.$3), ('team', 'Đội lên dây', 'd1'));
      expect(c.$4, ['u-tu']);
    });

    testWidgets('thiếu org_units.read: không gọi /org-units', (t) async {
      await _pump(t, const OrgStructurePage());
      expect(find.text('Bạn chưa có quyền xem cơ cấu tổ chức'), findsOneWidget);
    });
  });

  group('Sửa dự án + Trạng thái công việc', () {
    testWidgets('Sửa dự án có điểm, team phụ trách, trạng thái công việc', (
      t,
    ) async {
      await _pump(t, const EditPlanPage(planId: 'p1'));
      expect(find.text('Sửa dự án'), findsOneWidget);
      expect(find.text('Điểm KPI mặc định mỗi việc'), findsOneWidget);
      expect(find.text('Team phụ trách'), findsOneWidget);
      expect(find.text('Trạng thái công việc'), findsOneWidget);
    });

    testWidgets('↓ rồi Lưu: gửi cả mảng statuses theo thứ tự mới', (t) async {
      final plans = _Plans();
      await _pump(t, const PlanStatusesPage(planId: 'p1'), plans: plans);
      expect(find.text('Hoàn thành'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('status-down-todo')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('plan-save')));
      await t.pumpAndSettle();
      final sent = plans.patches.single.$2.toJson()['statuses'] as List;
      expect(sent.map((s) => (s as Map)['id']), [
        'doing',
        'todo',
        'waiting',
        'done',
      ]);
    });

    testWidgets('"Hoàn thành" không có Xoá; 422 lỗi dưới dòng', (t) async {
      final plans = _Plans(
        fail: const ValidationException(
          'Dữ liệu chưa hợp lệ.',
          errors: {
            'statuses.0.name': ['Tên trạng thái quá dài.'],
          },
        ),
      );
      await _pump(t, const PlanStatusesPage(planId: 'p1'), plans: plans);
      await t.tap(find.text('Hoàn thành'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('status-sheet-remove')), findsNothing);
      await t.tap(find.byKey(const Key('status-sheet-done')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('status-down-todo')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('plan-save')));
      await t.pumpAndSettle();
      expect(find.text('Tên trạng thái quá dài.'), findsOneWidget);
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
          teamsWithPlansProvider.overrideWith(
            (ref) async => [
              TeamWithPlans(
                team: _team,
                plans: [
                  _p('p1', 'Giao lắp tháng 12'),
                  _p('p2', 'Bảo hành 2026', roles: const {'u-me': 'member'}),
                ],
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
