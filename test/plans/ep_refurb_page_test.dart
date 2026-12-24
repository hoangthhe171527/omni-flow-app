import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/data/ep_refurb_api.dart';
import 'package:omni_app/modules/plans/domain/ep_refurb.dart';
import 'package:omni_app/modules/plans/presentation/ep_refurb_create_page.dart';
import 'package:omni_app/modules/plans/presentation/ep_refurb_detail_page.dart';
import 'package:omni_app/modules/plans/presentation/ep_refurb_page.dart';
import 'package:omni_app/modules/plans/routes.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// Màn Đàn điện (VIEC-3): lọc tách Lỗi / Không thấy, mở chi tiết trong nhánh,
/// thợ báo Lỗi kèm lý do, lỗi API hiện đúng câu (không nuốt), quản lý duyệt
/// cả / chọn nhiều / đổi yêu cầu, mở lại / khách báo lỗi, tạo việc.
void main() {
  late _FakeApi api;

  List<EpRow> seed() => const [
    EpRow(
      id: 't1',
      title: 'a',
      maker: 'ROLAND',
      model: 'HP704',
      mark: EpMark.ready,
      photoCount: 1,
      customerName: 'Nguyễn Thanh Hùng',
      position: 1000,
    ),
    EpRow(
      id: 't2',
      title: 'b',
      maker: 'KAWAI',
      model: 'CA49',
      mark: EpMark.ready,
      position: 2000,
    ),
    EpRow(
      id: 't3',
      title: 'c',
      maker: 'CASIO',
      model: 'AP-470',
      mark: EpMark.error,
      note: 'Mất tiếng phím La#5',
      markByName: 'Tuấn',
      markAt: '2026-12-07T03:00:00Z',
      order: EpOrderRef(id: 'o1', code: 'DH-9', ready: 0, total: 2),
      position: 3000,
    ),
    EpRow(
      id: 't4',
      title: 'd',
      maker: 'KORG',
      model: 'LP-380',
      mark: EpMark.missing,
      position: 4000,
    ),
    EpRow(
      id: 't5',
      title: 'e',
      maker: 'YAMAHA',
      model: 'P-145',
      mark: EpMark.todo,
      position: 5000,
    ),
  ];

  Future<void> pump(
    WidgetTester tester, {
    bool manager = true,
    String start = '/work/electric',
    List<EpRow>? open,
    List<EpRow> done = const [],
    List<EpRow> archived = const [],
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api = _FakeApi(open ?? seed(), done, archived);
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(
          path: '/work/electric',
          builder: (_, _) => const EpRefurbPage(),
          routes: [
            GoRoute(
              path: PlanRoutes.electricCreatePath,
              builder: (_, _) => const EpRefurbCreatePage(),
            ),
            GoRoute(
              path: PlanRoutes.electricDetailPath,
              builder: (_, s) => EpRefurbDetailPage(
                taskId: s.pathParameters['id']!,
                done: s.uri.queryParameters['done'] == '1',
                archived: s.uri.queryParameters['archived'] == '1',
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
          planRealtimeSignalProvider.overrideWith(_Silent.new),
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

  group('danh sách', () {
    testWidgets('thanh lọc đúng thứ tự web; Lỗi và Không thấy là hai tab', (
      tester,
    ) async {
      await pump(tester);
      // Thứ tự viên lọc như web (ghim ở bài domain); hai viên đầu.
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('ep-f-all'))).dx,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('ep-f-check'))).dx,
        ),
      );
      Future<void> reveal(String key) async {
        await tester.dragUntilVisible(
          find.byKey(ValueKey(key)),
          find.byKey(const ValueKey('ep-filters')),
          const Offset(-80, 0),
        );
        await tester.pumpAndSettle();
      }

      // Số riêng của API: 1 Lỗi (số đỏ), 1 Không thấy (không gộp "Có vấn đề").
      await reveal('ep-f-error');
      expect(
        tester.widget<OmniPill>(find.byKey(const ValueKey('ep-f-error'))).count,
        1,
      );
      await reveal('ep-f-missing');
      expect(
        tester
            .widget<OmniPill>(find.byKey(const ValueKey('ep-f-missing')))
            .tally,
        1,
      );
      expect(find.text('Có vấn đề'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('ep-f-missing')));
      await tester.pumpAndSettle();
      expect(find.byType(OmniGroupRow), findsOneWidget);
      expect(find.text('KORG LP-380'), findsOneWidget);

      await tester.dragUntilVisible(
        find.byKey(const ValueKey('ep-f-error')),
        find.byKey(const ValueKey('ep-filters')),
        const Offset(60, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ep-f-error')));
      await tester.pumpAndSettle();
      expect(find.byType(OmniGroupRow), findsOneWidget);
      expect(find.text('CASIO AP-470'), findsOneWidget);
      // Lý do lỗi (ghi chú) hiện lại trên dòng.
      expect(find.textContaining('Mất tiếng phím La#5'), findsOneWidget);

      await tester.tap(find.text('CASIO AP-470'));
      await tester.pumpAndSettle();
      expect(find.byType(EpRefurbDetailPage), findsOneWidget);
    });

    testWidgets('khay quản lý: báo trước cây thiếu ảnh, duyệt cả bỏ qua', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('1 cây cần ảnh, sẽ bỏ qua'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ep-approve-all')));
      await tester.pumpAndSettle();
      // Chỉ gửi cây có ảnh; cây thiếu ảnh báo riêng.
      expect(api.confirmed, [
        ['t1'],
      ]);
      expect(
        find.textContaining('1 cây bỏ qua vì chưa có ảnh'),
        findsOneWidget,
      );
    });

    testWidgets('thợ: không có khay, không chọn nhiều', (tester) async {
      await pump(tester, manager: false);
      expect(find.byKey(const ValueKey('ep-dock')), findsNothing);
      expect(find.byKey(const ValueKey('ep-select')), findsNothing);
    });

    testWidgets('chọn nhiều: đổi yêu cầu n cây (PATCH từng cây)', (
      tester,
    ) async {
      await pump(tester);
      // Bỏ icon chọn nhiều: nhấn giữ dòng đầu để vào chế độ chọn nhiều.
      expect(find.byKey(const ValueKey('ep-select')), findsNothing);
      await tester.longPress(find.text('ROLAND HP704'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('YAMAHA P-145'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Đã chọn 2 /'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ep-sel-request')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ep-req-kall')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ep-request-apply')));
      await tester.pumpAndSettle();
      expect(api.requests, {'t1': EpRequest.kall, 't5': EpRequest.kall});
      expect(find.text('Đã đổi yêu cầu 2 cây.'), findsOneWidget);
    });

    testWidgets('lọc cột: sắp xếp Z – A theo Cây đàn', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('ep-col-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ep-col-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Z – A'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ep-col-apply')));
      await tester.pumpAndSettle();
      final titles = tester
          .widgetList<OmniGroupRow>(find.byType(OmniGroupRow))
          .map((r) => r.title)
          .toList();
      expect(titles.first, 'YAMAHA P-145');
      expect(titles.last, 'CASIO AP-470');
    });
  });

  group('chi tiết', () {
    testWidgets('thợ báo Lỗi gửi KÈM lý do đang gõ trong cùng lượt', (
      tester,
    ) async {
      await pump(tester, manager: false, start: '/work/electric/t5');
      await tester.enterText(
        find.byKey(const ValueKey('ep-note')),
        'Phím Đô kẹt',
      );
      await tester.tap(find.byKey(const ValueKey('ep-mark-error')));
      await tester.pumpAndSettle();
      expect(api.updates.last, ('t5', EpMark.error, 'Phím Đô kẹt'));
      expect(find.byKey(const ValueKey('ep-confirm')), findsNothing);
    });

    testWidgets('lỗi API hiện đúng câu, không nuốt thành câu chung', (
      tester,
    ) async {
      await pump(tester, manager: false, start: '/work/electric/t5');
      api.fail = const ValidationException(
        'Cây đã được duyệt. Mở lại trước khi đổi tình trạng.',
      );
      await tester.tap(find.byKey(const ValueKey('ep-mark-ready')));
      await tester.pumpAndSettle();
      expect(
        find.text('Cây đã được duyệt. Mở lại trước khi đổi tình trạng.'),
        findsOneWidget,
      );
      expect(find.text('Chưa lưu được. Thử lại.'), findsNothing);
    });

    testWidgets('cờ Lỗi chưa xác nhận: câu Kho / đơn, nút Xác nhận Lỗi', (
      tester,
    ) async {
      await pump(tester, start: '/work/electric/t3');
      expect(find.text('Ghi chú, lỗi'.toUpperCase()), findsOneWidget);
      expect(
        find.textContaining('Kho và đơn hàng chưa hiện lỗi này'),
        findsOneWidget,
      );
      expect(find.textContaining('Tuấn đánh dấu Lỗi'), findsOneWidget);
      api.flag = true;
      api.gate = Completer<void>();
      final btn = find.byKey(const ValueKey('ep-confirm'));
      expect(find.text('Xác nhận Lỗi'), findsOneWidget);
      await tester.tap(btn);
      await tester.pump();
      await tester.tap(btn, warnIfMissed: false);
      await tester.pump();
      api.gate!.complete();
      await tester.pumpAndSettle();
      expect(api.confirmed, [
        ['t3'],
      ]);
      expect(
        find.text(
          'Đã xác nhận “Lỗi”. Tồn kho và đơn DH-9 đã hiện tình trạng này.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('duyệt bị từ chối (403): hiện câu của API', (tester) async {
      await pump(tester, start: '/work/electric/t1');
      api.fail = const ForbiddenException(
        'Chỉ admin hoặc quản lý mới làm được việc này.',
      );
      await tester.tap(find.byKey(const ValueKey('ep-confirm')));
      await tester.pumpAndSettle();
      expect(
        find.text('Chỉ admin hoặc quản lý mới làm được việc này.'),
        findsOneWidget,
      );
    });

    testWidgets('cây thiếu ảnh khoá nút Duyệt, "Cây sau" sang cây kế', (
      tester,
    ) async {
      await pump(tester, start: '/work/electric/t2');
      final btn = find.byKey(const ValueKey('ep-confirm'));
      expect(tester.widget<FilledButton>(btn).onPressed, isNull);
      expect(find.text('Cần ảnh hoàn thành'), findsOneWidget);
      expect(find.text('2 / 5'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ep-next')));
      await tester.pumpAndSettle();
      expect(find.text('3 / 5'), findsOneWidget);
    });

    testWidgets(
      '⋯ cây chưa duyệt: đổi tình trạng thay thợ + bỏ khỏi danh sách',
      (tester) async {
        await pump(tester, start: '/work/electric/t5');
        await tester.tap(find.byKey(const ValueKey('ep-more')));
        await tester.pumpAndSettle();
        expect(find.text('Đưa lên đầu'), findsOneWidget);
        expect(find.text('Khi cây đã duyệt'.toUpperCase()), findsNothing);
        // A17: không có "Đã xong / Sẵn sàng" trong đổi thay thợ.
        expect(find.byKey(const ValueKey('ep-menu-ready')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('ep-menu-missing')));
        await tester.pumpAndSettle();
        expect(api.updates.last, ('t5', EpMark.missing, null));
      },
    );

    testWidgets('mở lại: lý do tuỳ chọn; cây đã giao → câu API dưới ô', (
      tester,
    ) async {
      const doneRow = EpRow(
        id: 'd1',
        title: 'd',
        maker: 'YAMAHA',
        model: 'P-525',
        serial: 'BCZK01234',
        done: true,
      );
      await pump(
        tester,
        open: const [],
        done: const [doneRow],
        start: '/work/electric/d1?done=1',
      );
      api.reopenFail = const ValidationException(
        'Cây đã giao cho khách, không mở lại được.',
      );
      await tester.tap(find.byKey(const ValueKey('ep-reopen')));
      await tester.pumpAndSettle();
      expect(find.text('Mở lại YAMAHA P-525'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ep-reopen-submit')));
      await tester.pumpAndSettle();
      expect(api.reopened, [('d1', '')]);
      expect(
        find.text('Cây đã giao cho khách, không mở lại được.'),
        findsOneWidget,
      );
      // Sheet còn mở để sửa / đóng.
      expect(find.byKey(const ValueKey('ep-reopen-submit')), findsOneWidget);
    });

    testWidgets('khách báo lỗi: cần ≥ 2 ký tự, gửi ghi chú', (tester) async {
      const doneRow = EpRow(
        id: 'd1',
        title: 'd',
        maker: 'YAMAHA',
        model: 'P-525',
        done: true,
      );
      await pump(
        tester,
        open: const [],
        done: const [doneRow],
        start: '/work/electric/d1?done=1',
      );
      await tester.tap(find.byKey(const ValueKey('ep-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ep-menu-defect')));
      await tester.pumpAndSettle();
      final submit = find.byKey(const ValueKey('ep-defect-submit'));
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('ep-defect-note')),
        'Loa rè',
      );
      await tester.pump();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(api.defects, [('d1', 'Loa rè')]);
    });
  });

  group('tạo việc', () {
    testWidgets('chọn cả đơn (bỏ cây đã có việc), đổi yêu cầu, tạo', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('ep-create')));
      await tester.pumpAndSettle();
      expect(find.byType(EpRefurbCreatePage), findsOneWidget);
      await tester.tap(find.text('Từ đơn'));
      await tester.pumpAndSettle();
      expect(find.text('đã có việc'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ep-order-all-o1')));
      await tester.pumpAndSettle();
      expect(find.text('Tạo việc cho 2 cây'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ep-cand-req-u2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ep-req-k2')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ep-request-apply')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ep-create-submit')));
      await tester.pumpAndSettle();
      expect(api.created, {'u2': EpRequest.k2, 'u3': EpRequest.kall});
      expect(find.byType(EpRefurbCreatePage), findsNothing);
    });

    testWidgets('nhập thủ công: tạo việc không cần chọn cây trong kho', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('ep-create')));
      await tester.pumpAndSettle();
      expect(find.text('Tạo việc thủ công'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('ep-manual-title')),
        'YAMAHA CLP-645 vệ sinh',
      );
      await tester.enterText(
        find.byKey(const ValueKey('ep-manual-serial')),
        '998877',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ep-create-submit')));
      await tester.pumpAndSettle();
      expect(api.manualCreated?.title, 'YAMAHA CLP-645 vệ sinh');
      expect(api.manualCreated?.serial, '998877');
      expect(find.byType(EpRefurbCreatePage), findsNothing);
    });

    testWidgets('thợ mở Tạo việc: báo không quyền', (tester) async {
      await pump(tester, manager: false, start: '/work/electric/tao-viec');
      expect(
        find.text('Chỉ admin hoặc quản lý mới làm được việc này.'),
        findsOneWidget,
      );
    });
  });

  group('Lưu trữ đàn điện', () {
    const archRow = EpRow(
      id: 'a1',
      title: 'arch',
      maker: 'YAMAHA',
      model: 'CLP-430',
      archived: true,
      note: 'Chờ bo nguồn',
    );

    testWidgets('tab Lưu trữ hiện cây đã lưu trữ và bấm Bỏ lưu trữ nhanh', (
      tester,
    ) async {
      await pump(tester, archived: const [archRow]);
      final tab = find.byKey(const ValueKey('ep-f-archived'));
      await tester.dragUntilVisible(
        tab,
        find.byKey(const ValueKey('ep-filters')),
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(find.text('YAMAHA CLP-430'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ep-unarchive-a1')));
      await tester.pumpAndSettle();
      expect(api.archivedCalls, [('a1', false)]);
    });

    testWidgets('chi tiết có nút Lưu trữ lộ sẵn và gọi API lưu trữ', (
      tester,
    ) async {
      await pump(tester, start: '/work/electric/t5');
      final btn = find.byKey(const ValueKey('ep-detail-archive'));
      await tester.scrollUntilVisible(
        btn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(api.archivedCalls, [('t5', true)]);
    });

    testWidgets('chi tiết cây đã lưu trữ hiện banner và nút Bỏ lưu trữ', (
      tester,
    ) async {
      await pump(
        tester,
        archived: const [archRow],
        start: '/work/electric/a1?archived=1',
      );
      expect(find.byKey(const ValueKey('ep-archived-banner')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ep-detail-unarchive')));
      await tester.pumpAndSettle();
      expect(api.archivedCalls, [('a1', false)]);
    });
  });
}

class _Silent extends PlanRealtimeSignal {
  @override
  int build() => 0;
}

class _FakeApi implements EpRefurbApi {
  _FakeApi(this.open, this.done, [this.archived = const []]);

  List<EpRow> open;
  final List<EpRow> done;
  final List<EpRow> archived;

  final confirmed = <List<String>>[];
  final updates = <(String, EpMark?, String?)>[];
  final requests = <String, EpRequest>{};
  final reopened = <(String, String)>[];
  final defects = <(String, String)>[];
  final archivedCalls = <(String, bool)>[];
  Map<String, EpRequest>? created;
  ({String title, String? serial, String? color, EpRequest request})?
  manualCreated;

  bool flag = false;
  Object? fail;
  Object? reopenFail;
  Completer<void>? gate;

  @override
  Future<EpList> list({bool done = false}) async {
    final rows = done ? this.done : open;
    int n(EpMark m) => open.where((r) => r.mark == m).length;
    return EpList(
      rows: rows,
      counts: EpCounts(
        all: open.length,
        todo: n(EpMark.todo),
        ready: n(EpMark.ready),
        issue: n(EpMark.error) + n(EpMark.missing),
        error: n(EpMark.error),
        missing: n(EpMark.missing),
        check: open.where((r) => r.awaitingCheck).length,
        unchecked: 2,
        doneMonth: this.done.length,
        archived: archived.length,
      ),
    );
  }

  @override
  Future<EpList> listArchived() async => EpList(
    rows: archived,
    counts: EpCounts(all: open.length, archived: archived.length),
  );

  @override
  Future<void> setArchived(String taskId, bool archived) async {
    archivedCalls.add((taskId, archived));
  }

  @override
  Future<List<EpHistoryEntry>> history(String taskId) async => const [];

  @override
  Future<EpConfirmResult> confirm(List<String> taskIds) async {
    confirmed.add(taskIds);
    await gate?.future;
    if (fail case final e?) throw e;
    return (
      confirmed: flag ? 0 : taskIds.length,
      flagConfirmed: flag ? taskIds.length : 0,
      skippedReasons: const <String>[],
    );
  }

  @override
  Future<void> update(
    String taskId, {
    EpMark? mark,
    String? note,
    EpRequest? request,
  }) async {
    if (fail case final e?) throw e;
    if (request != null) requests[taskId] = request;
    if (mark != null) updates.add((taskId, mark, note));
  }

  @override
  Future<void> reopen(String taskId, String reason) async {
    reopened.add((taskId, reason));
    if (reopenFail case final e?) throw e;
  }

  @override
  Future<void> defect(String taskId, String note) async {
    defects.add((taskId, note));
  }

  @override
  Future<List<EpCandidate>> candidates(String q) async => const [
    EpCandidate(
      id: 'u1',
      maker: 'ROLAND',
      model: 'HP704',
      serial: 'R1',
      orderId: 'o1',
      orderCode: 'DH-9',
      orderCustomer: 'Lê Thu Hà',
      openTaskId: 't1',
    ),
    EpCandidate(
      id: 'u2',
      maker: 'KAWAI',
      model: 'CA48A',
      serial: 'K2',
      orderId: 'o1',
      orderCode: 'DH-9',
      orderCustomer: 'Lê Thu Hà',
      deliverOn: '2026-12-08',
    ),
    EpCandidate(
      id: 'u3',
      maker: 'CASIO',
      model: 'AP-550',
      serial: 'C3',
      orderId: 'o1',
      orderCode: 'DH-9',
      request: EpRequest.kall,
    ),
  ];

  @override
  Future<EpCreateResult> fromUnits(
    Map<String, EpRequest> units,
    EpRequest defaultRequest,
  ) async {
    created = units;
    return EpCreateResult(created: units.length, taskIds: const ['n1', 'n2']);
  }

  @override
  Future<String> createManual({
    required String title,
    String? serial,
    String? color,
    required EpRequest request,
    String? customerId,
    String? dueDate,
    String? note,
  }) async {
    manualCreated = (
      title: title,
      serial: serial,
      color: color,
      request: request,
    );
    return 'm1';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
