import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:omni_app/core/error/app_exception.dart';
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
    List<EpRow> open = rows,
    List<EpRow> done = const [],
    EpCounts counts = const EpCounts(
      all: 3,
      ready: 2,
      issue: 1,
      doneMonth: 7,
      doneToday: 2,
    ),
    bool doneList = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api = _FakeApi();
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const EpRefurbPage(),
          routes: [
            GoRoute(
              path: 'work/electric/:id',
              name: PlanRoutes.electricDetail,
              builder: (_, s) => EpRefurbDetailPage(
                taskId: s.pathParameters['id']!,
                done: doneList,
              ),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          epRefurbApiProvider.overrideWithValue(api),
          epListProvider.overrideWith(
            (ref, isDone) async =>
                EpList(rows: isDone ? done : open, counts: counts),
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

  group('Đợt 3b', () {
    const flagged = [
      EpRow(
        id: 'e1',
        title: 'e',
        maker: 'CASIO',
        model: 'AP-470',
        mark: EpMark.error,
        note: 'loa rè',
        order: EpOrderRef(id: 'o1', code: 'DH-9', ready: 0, total: 2),
      ),
      EpRow(
        id: 'e2',
        title: 'f',
        maker: 'YAMAHA',
        model: 'CLP-645',
        mark: EpMark.missing,
        flagConfirmedAt: '2026-12-03T02:00:00Z',
      ),
      EpRow(
        id: 'e3',
        title: 'g',
        maker: 'KAWAI',
        model: 'CN29',
        mark: EpMark.todo,
      ),
    ];
    const counts3b = EpCounts(
      all: 3,
      todo: 1,
      issue: 2,
      check: 1,
      unchecked: 1,
    );

    testWidgets('ô "Chờ admin kiểm tra" lọc cờ chưa xác nhận', (tester) async {
      await pump(tester, open: flagged, counts: counts3b);
      final pill = find.text('Chờ admin kiểm tra');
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
    });

    testWidgets('API cũ (không counts.check): không có ô kiểm tra', (
      tester,
    ) async {
      await pump(tester, open: flagged);
      expect(find.text('Chờ admin kiểm tra'), findsNothing);
    });

    testWidgets('quản lý xác nhận Lỗi: một lượt dù bấm hai lần', (
      tester,
    ) async {
      await pump(
        tester,
        open: flagged,
        counts: counts3b,
        start: '/work/electric/e1',
      );
      expect(find.text('Thợ báo Lỗi'), findsOneWidget);
      expect(find.textContaining('Chờ admin xác nhận'), findsOneWidget);
      api.flag = true;
      api.gate = Completer<void>();
      final btn = find.byKey(const ValueKey('ep-confirm'));
      await tester.tap(btn);
      await tester.pump();
      await tester.tap(btn, warnIfMissed: false);
      await tester.pump();
      api.gate!.complete();
      await tester.pumpAndSettle();
      expect(api.confirmed, ['e1']);
      expect(
        find.text(
          'Đã xác nhận “Lỗi”. Tồn kho và đơn DH-9 đã hiện tình trạng này.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('xác nhận lỗi bị từ chối (403): báo chưa lưu', (tester) async {
      await pump(
        tester,
        open: flagged,
        counts: counts3b,
        start: '/work/electric/e1',
      );
      api.fail = const ForbiddenException('Không có quyền.');
      await tester.tap(find.byKey(const ValueKey('ep-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Chưa lưu được. Thử lại.'), findsOneWidget);
    });

    testWidgets('cờ đã xác nhận: không còn nút, ghi đã xác nhận', (
      tester,
    ) async {
      await pump(
        tester,
        open: flagged,
        counts: counts3b,
        start: '/work/electric/e2',
      );
      expect(find.byKey(const ValueKey('ep-confirm')), findsNothing);
      expect(find.textContaining('Admin đã xác nhận'), findsOneWidget);
    });

    testWidgets('thợ (không quyền duyệt): chỉ thấy "Chờ admin xác nhận"', (
      tester,
    ) async {
      await pump(
        tester,
        manager: false,
        open: flagged,
        counts: counts3b,
        start: '/work/electric/e1',
      );
      expect(find.byKey(const ValueKey('ep-confirm')), findsNothing);
      expect(find.textContaining('Chờ admin xác nhận'), findsOneWidget);
    });

    testWidgets('mở lại không cần lý do', (tester) async {
      const doneRow = EpRow(
        id: 'd1',
        title: 'd',
        maker: 'ROLAND',
        model: 'F701',
        done: true,
      );
      await pump(
        tester,
        open: const [],
        done: const [doneRow],
        counts: counts3b,
        doneList: true,
        start: '/work/electric/d1',
      );
      await tester.tap(find.byKey(const ValueKey('ep-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mở lại'));
      await tester.pumpAndSettle();
      expect(find.text('Mở lại để sửa'), findsOneWidget);
      await tester.tap(find.text('Mở lại').last);
      await tester.pumpAndSettle();
      expect(api.reopened, [('d1', '')]);
    });
  });
}

class _FakeApi implements EpRefurbApi {
  final confirmed = <String>[];
  final marks = <(String, EpMark)>[];
  final reopened = <(String, String)>[];

  /// Kết quả trả cho lượt xác nhận: cờ Lỗi / Không thấy hay duyệt.
  bool flag = false;

  /// Lỗi ném ra ở lượt xác nhận (vd 403 thiếu quyền).
  Object? fail;

  /// Lượt xác nhận chờ tới khi hoàn tất (thử bấm hai lần).
  Completer<void>? gate;

  @override
  Future<EpConfirmResult> confirm(List<String> taskIds) async {
    confirmed.addAll(taskIds);
    await gate?.future;
    if (fail case final e?) throw e;
    return (
      confirmed: flag ? 0 : taskIds.length,
      flagConfirmed: flag ? taskIds.length : 0,
      skippedReasons: const <String>[],
    );
  }

  @override
  Future<void> reopen(String taskId, String reason) async {
    reopened.add((taskId, reason));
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
