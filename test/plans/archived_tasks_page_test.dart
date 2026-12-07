import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/plans/domain/team.dart';
import 'package:omni_app/modules/plans/presentation/archived_tasks_page.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/data/tasks_api.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/modules/tasks/tasks_module.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// Việc đã lưu trữ của một kế hoạch (Task 7): danh sách `archived=archived`,
/// "Khôi phục" gửi `archived:false` rồi dòng biến mất, chạm mở chi tiết.
void main() {
  const planId = 'p1';

  Task task(String id, String title) =>
      Task.fromJson({'id': id, 'title': title, 'archived': true});

  late _ArchiveApi api;

  Future<void> pump(
    WidgetTester tester, {
    bool canRestore = true,
    List<Task>? archived,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api = _ArchiveApi(archived ?? [task('t1', 'Đàn A'), task('t2', 'Đàn B')]);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              ArchivedTasksPage(planId: planId, canRestore: canRestore),
        ),
        GoRoute(
          path: '/tasks/:id',
          name: TasksModule.detail,
          builder: (_, state) =>
              Scaffold(body: Text('chi tiet ${state.pathParameters['id']}')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tasksApiProvider.overrideWithValue(api),
          planTasksProvider.overrideWith(
            (ref, id) async => (tasks: <Task>[], truncated: false),
          ),
        ],
        child: MaterialApp.router(
          theme: OmniTheme.light(TargetPlatform.android),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'liệt kê việc lưu trữ trong nhóm lười OmniSliverGroup, gọi list(archived)',
    (tester) async {
      await pump(tester);

      expect(find.text('Việc đã lưu trữ'), findsOneWidget);
      expect(find.byType(OmniSliverGroup), findsOneWidget);
      expect(find.byType(OmniGroupRow), findsNWidgets(2));
      expect(find.text('Đàn A'), findsOneWidget);
      expect(api.lists.first, (planId, TaskArchiveScope.archived, 1));
    },
  );

  testWidgets('(a) "Bỏ lưu trữ" gửi archived:false và dòng biến mất', (
    tester,
  ) async {
    await pump(tester);

    final restore = find.bySemanticsLabel('Bỏ lưu trữ Đàn A');
    expect(restore, findsOneWidget);
    expect(tester.getSize(restore).height, greaterThanOrEqualTo(44));
    await tester.tap(restore);
    await tester.pumpAndSettle();

    expect(api.archives, [('t1', false)]);
    expect(find.text('Đàn A'), findsNothing);
    expect(find.text('Đàn B'), findsOneWidget);
    expect(find.text('Đã bỏ lưu trữ “Đàn A”.'), findsOneWidget);
  });

  testWidgets('khôi phục lỗi: giữ dòng, hiện câu server', (tester) async {
    await pump(tester);
    api.fail = true;

    await tester.tap(find.bySemanticsLabel('Bỏ lưu trữ Đàn A'));
    await tester.pumpAndSettle();

    expect(find.text('Đàn A'), findsOneWidget);
    expect(find.text('Việc đã khoá.'), findsOneWidget);
  });

  testWidgets('(d) không có quyền ghi: không có "Bỏ lưu trữ"', (tester) async {
    await pump(tester, canRestore: false);

    expect(find.byType(OmniGroupRow), findsNWidgets(2));
    expect(find.text('Bỏ lưu trữ'), findsNothing);
  });

  testWidgets('chạm thẻ mở chi tiết việc', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Đàn B'));
    await tester.pumpAndSettle();
    expect(find.text('chi tiet t2'), findsOneWidget);
  });

  testWidgets('rỗng: lời nhắn trống', (tester) async {
    await pump(tester, archived: const []);

    expect(find.text('Chưa có việc nào được lưu trữ'), findsOneWidget);
  });

  test('archivedTasksProvider đi hết các trang', () async {
    final many = [for (var i = 0; i < 103; i++) task('t$i', 'Việc $i')];
    final fake = _ArchiveApi(many);
    final container = ProviderContainer(
      overrides: [
        tasksApiProvider.overrideWithValue(fake),
        taskRealtimeSignalProvider.overrideWith(_Silent.new),
      ],
    );
    addTearDown(container.dispose);

    final sub = container.listen(archivedTasksProvider(planId), (_, _) {});
    addTearDown(sub.close);
    final result = await container.read(archivedTasksProvider(planId).future);

    expect(result.tasks, hasLength(103));
    expect(result.truncated, isFalse);
    expect(fake.lists.map((c) => c.$3), [1, 2]);
  });

  Future<ArchivedTasks> load(int count, _ArchiveApi Function(List<Task>) f) {
    final fake = f([for (var i = 0; i < count; i++) task('t$i', 'Việc $i')]);
    final container = ProviderContainer(
      overrides: [
        tasksApiProvider.overrideWithValue(fake),
        taskRealtimeSignalProvider.overrideWith(_Silent.new),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(archivedTasksProvider(planId), (_, _) {});
    addTearDown(sub.close);
    return container.read(archivedTasksProvider(planId).future);
  }

  test('đúng 500: dò một việc sau trần, không báo cắt', () async {
    late _ArchiveApi fake;
    final result = await load(500, (l) => fake = _ArchiveApi(l));

    expect(result.tasks, hasLength(500));
    expect(result.truncated, isFalse);
    expect(fake.lists.map((c) => c.$3), [1, 2, 3, 4, 5, 501]);
  });

  test('hơn 500: giữ 500 việc và báo cắt', () async {
    final result = await load(520, _ArchiveApi.new);

    expect(result.tasks, hasLength(500));
    expect(result.truncated, isTrue);
  });

  testWidgets('hơn 500: trang báo "Chỉ hiện 500 việc đầu"', (tester) async {
    await pump(
      tester,
      archived: [for (var i = 0; i < 520; i++) task('t$i', 'Việc $i')],
    );

    expect(
      find.text(
        'Chỉ hiện 500 việc lưu trữ đầu tiên. Tìm việc cũ hơn trên web.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'mở từ menu Vận hành (không planId): xem tất cả và lọc theo kế hoạch',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final allArchived = [
        Task.fromJson({
          'id': 't1',
          'title': 'Đàn A',
          'project_id': 'p1',
          'section_name': 'Sơn',
          'archived': true,
        }),
        Task.fromJson({
          'id': 't2',
          'title': 'Đàn B',
          'project_id': 'p2',
          'archived': true,
        }),
      ];
      final fakeApi = _ArchiveApi(allArchived);
      final p1 = Plan.fromJson({'id': 'p1', 'name': 'Kế hoạch 1'});
      final p2 = Plan.fromJson({'id': 'p2', 'name': 'Kế hoạch 2'});

      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const ArchivedTasksPage()),
          GoRoute(
            path: '/tasks/:id',
            name: TasksModule.detail,
            builder: (_, state) =>
                Scaffold(body: Text('chi tiet ${state.pathParameters['id']}')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tasksApiProvider.overrideWithValue(fakeApi),
            taskAccessProvider.overrideWithValue(
              TaskAccess.of(const AccessPolicy({'tasks.read', 'tasks.write'})),
            ),
            teamsWithPlansProvider.overrideWith(
              (ref) async => [
                TeamWithPlans(
                  team: Team.fromJson({'id': 'tm1', 'name': 'Xưởng'}),
                  plans: [p1, p2],
                ),
              ],
            ),
          ],
          child: MaterialApp.router(
            theme: OmniTheme.light(TargetPlatform.android),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tất cả dự án'), findsOneWidget);
      expect(find.text('Đàn A'), findsOneWidget);
      // VIEC-6: dòng phụ mở đầu bằng trạng thái (lọc trạng thái như web).
      expect(find.text('Cần làm · Kế hoạch 1 · Sơn'), findsOneWidget);
      expect(find.text('Đàn B'), findsOneWidget);

      await tester.tap(find.text('Dự án'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kế hoạch 1').last);
      await tester.pumpAndSettle();

      expect(fakeApi.lists.any((c) => c.$1 == 'p1'), isTrue);
    },
  );
}

class _ArchiveApi implements TasksApi {
  _ArchiveApi(this._archived);

  final List<Task> _archived;
  final lists = <(String, TaskArchiveScope, int)>[];
  final archives = <(String, bool)>[];
  bool fail = false;

  @override
  Future<Paged<Task>> list({
    required String projectId,
    String? search,
    TaskArchiveScope archived = TaskArchiveScope.active,
    int page = 1,
    int perPage = 100,
  }) async {
    lists.add((projectId, archived, page));
    final live = [
      for (final t in _archived)
        if (!archives.any((a) => a.$1 == t.id)) t,
    ];
    final start = (page - 1) * perPage;
    return Paged(
      items: start >= live.length
          ? const []
          : live.sublist(start, (start + perPage).clamp(0, live.length)),
      pagination: const ApiPagination.empty(),
    );
  }

  @override
  Future<Paged<Task>> archived({
    String? projectId,
    int page = 1,
    int perPage = 100,
  }) async {
    final filtered = [
      for (final t in _archived)
        if (!archives.any((a) => a.$1 == t.id) &&
            (projectId == null ||
                projectId.isEmpty ||
                t.projectId == projectId))
          t,
    ];
    final start = (page - 1) * perPage;
    return Paged(
      items: start >= filtered.length
          ? const []
          : filtered.sublist(
              start,
              (start + perPage).clamp(0, filtered.length),
            ),
      pagination: const ApiPagination.empty(),
    );
  }

  @override
  Future<Task> setArchived(String taskId, bool archived) async {
    if (fail) {
      throw const ValidationException('Việc đã khoá.');
    }
    archives.add((taskId, archived));
    return Task.fromJson({'id': taskId, 'title': 'x', 'archived': archived});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Silent extends TaskRealtimeSignal {
  @override
  int build() => 0;
}
