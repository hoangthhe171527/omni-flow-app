import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/plans/application/ep_refurb_providers.dart';
import 'package:omni_app/modules/plans/data/ep_refurb_api.dart';
import 'package:omni_app/modules/plans/domain/ep_refurb.dart';
import 'package:omni_app/modules/plans/presentation/ep_refurb_detail_page.dart';
import 'package:omni_app/modules/plans/presentation/ep_refurb_page.dart';
import 'package:omni_app/modules/plans/routes.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// Màn Đàn điện: lọc theo tình trạng, chạm dòng mở chi tiết; quản lý duyệt cây
/// thợ đã xong (cần ảnh), thợ chỉ đánh dấu.
void main() {
  late _FakeApi api;

  const rows = [
    EpRow(
      id: 't1',
      title: 'a',
      maker: 'ROLAND',
      model: 'HP704',
      mark: EpMark.ready,
      photoCount: 1,
      customerName: 'Nguyễn Thanh Hùng',
    ),
    EpRow(
      id: 't2',
      title: 'b',
      maker: 'KAWAI',
      model: 'CA49',
      mark: EpMark.ready,
    ),
    EpRow(
      id: 't3',
      title: 'c',
      maker: 'CASIO',
      model: 'AP-470',
      mark: EpMark.error,
    ),
  ];

  Future<void> pump(
    WidgetTester tester, {
    bool manager = true,
    String start = '/',
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api = _FakeApi();
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(path: '/', builder: (_, _) => const EpRefurbPage()),
        GoRoute(
          path: '/work/electric/:id',
          name: PlanRoutes.electricDetail,
          builder: (_, s) =>
              EpRefurbDetailPage(taskId: s.pathParameters['id']!),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          epRefurbApiProvider.overrideWithValue(api),
          epListProvider.overrideWith(
            (ref, done) async => EpList(
              rows: done ? const [] : rows,
              counts: const EpCounts(
                all: 3,
                ready: 2,
                issue: 1,
                doneMonth: 7,
                doneToday: 2,
              ),
            ),
          ),
          epKpiProvider.overrideWith(
            (ref) async => const EpKpi(
              teamName: 'Xử lí đàn điện',
              trees: 9,
              gross: 1000000,
              next: EpNextTier(at: 12, need: 3, gain: 1500000),
            ),
          ),
          taskAccessProvider.overrideWithValue(
            TaskAccess.of(
              AccessPolicy({
                'tasks.read',
                'tasks.write',
                if (manager) TaskPermissions.manageAllProjects,
              }),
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

  testWidgets('danh sách: KPI, lọc Có vấn đề, chạm dòng mở chi tiết', (
    tester,
  ) async {
    await pump(tester);
    // Có đội KPI: số cây của KPI đội + mốc kế + thưởng đội (quản lý).
    expect(find.text('9 cây', findRichText: true), findsOneWidget);
    expect(
      find.textContaining('Còn 3 cây tới mốc 12', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('Thưởng đội', findRichText: true),
      findsOneWidget,
    );
    expect(find.byType(OmniGroupRow), findsNWidgets(3));
    expect(find.text('Chờ duyệt'), findsWidgets);

    final pill = find.text('Có vấn đề');
    await tester.dragUntilVisible(
      pill,
      find.byType(ListView),
      const Offset(-120, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(pill);
    await tester.pumpAndSettle();
    expect(find.byType(OmniGroupRow), findsOneWidget);
    expect(find.text('CASIO AP-470'), findsOneWidget);

    await tester.tap(find.text('CASIO AP-470'));
    await tester.pumpAndSettle();
    expect(find.byType(EpRefurbDetailPage), findsOneWidget);
  });

  testWidgets('chi tiết: quản lý duyệt cây có ảnh; cây chưa ảnh khoá nút', (
    tester,
  ) async {
    await pump(tester, start: '/work/electric/t2');
    final btn = find.byKey(const ValueKey('ep-confirm'));
    expect(btn, findsOneWidget);
    expect(tester.widget<FilledButton>(btn).onPressed, isNull);
    expect(find.text('Cần ảnh hoàn thành'), findsOneWidget);

    // ↑ sang cây trước (t1, có ảnh) → duyệt được.
    await tester.tap(find.byKey(const ValueKey('ep-prev')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(btn).onPressed, isNotNull);
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(api.confirmed, ['t1']);
  });

  testWidgets('chi tiết: thợ đổi tình trạng, không có nút duyệt', (
    tester,
  ) async {
    await pump(tester, manager: false, start: '/work/electric/t3');
    expect(find.byKey(const ValueKey('ep-confirm')), findsNothing);
    await tester.tap(find.text('Đã xong'));
    await tester.pumpAndSettle();
    expect(api.marks, [('t3', EpMark.ready)]);
  });
}

class _FakeApi implements EpRefurbApi {
  final confirmed = <String>[];
  final marks = <(String, EpMark)>[];

  @override
  Future<({int confirmed, List<String> skippedReasons})> confirm(
    List<String> taskIds,
  ) async {
    confirmed.addAll(taskIds);
    return (confirmed: taskIds.length, skippedReasons: const <String>[]);
  }

  @override
  Future<void> update(
    String taskId, {
    EpMark? mark,
    String? note,
    EpRequest? request,
  }) async {
    if (mark != null) marks.add((taskId, mark));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
