import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/nav/shell_tab_routes.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/presentation/kho_adjust_page.dart';
import 'package:omni_app/modules/inventory/routes.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Điều chỉnh kho trên app (KHO-5, artifact kho-adjust · kho-adjust-doc ·
/// kho-confirm-doc; Đợt 3a KH-16): khối tổng theo lý do, lọc lý do ở máy
/// chủ, Chờ duyệt / Chờ duyệt huỷ / Tất cả, Duyệt / Từ chối, Huỷ / Yêu cầu
/// huỷ, Duyệt huỷ / Bác huỷ (`kho.close`), tháng khoá sổ, Idempotency-Key.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Map<String, dynamic> doc(
    String id,
    String status, {
    String reason = 'damaged',
    String date = '2026-12-03',
    Map<String, dynamic> meta = const {},
    Map<String, dynamic>? voidRequest,
  }) => {
    'id': id,
    'code': 'DC-00$id',
    'type': 'DC',
    'status': status,
    'date': date,
    'reason': reason,
    'by_name': 'Lan',
    'lines': [
      {
        'unit_id': 'u$id',
        'name': 'YAMAHA U1H',
        'serial': '31568$id',
        'cost': 28900000,
      },
    ],
    'qty_lines': [],
    'meta': meta,
    'void_request': ?voidRequest,
  };

  Future<_Server> pump(
    WidgetTester t, {
    bool approve = true,
    bool close = true,
    String start = InventoryRoutes.khoAdjustPath,
    int approveCode = 200,
    int rejectCode = 200,
    int cancelCode = 200,
    String? lockedThrough,
    Set<String> caps = const {'kho', 'kho.dot3a'},
    Set<String>? shellRoutes,
  }) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = _Server(
      approve: approve,
      approveCode: approveCode,
      rejectCode: rejectCode,
      cancelCode: cancelCode,
      lockedThrough: lockedThrough,
      canClose: close,
      docs: [
        doc('12', 'pending'),
        doc('11', 'pending', reason: 'liquidated', meta: {'amount': 6000000}),
        doc(
          '10',
          'rejected',
          reason: 'lost',
          meta: {
            'rejected': {'reason': 'Đã tìm thấy'},
          },
        ),
        doc('09', 'posted', reason: 'internal'),
        doc(
          '08',
          'posted',
          reason: 'lost',
          date: '2026-11-20',
          voidRequest: {
            'status': 'pending',
            'by': 'u-lan',
            'reason': 'Tìm thấy ở Q7',
          },
        ),
      ],
    );
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = server;
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(
          path: InventoryRoutes.khoAdjustPath,
          name: InventoryRoutes.khoAdjust,
          builder: (_, _) => const KhoAdjustPage(),
          routes: [
            GoRoute(
              path: InventoryRoutes.khoAdjustDocPath,
              name: InventoryRoutes.khoAdjustDoc,
              builder: (_, s) =>
                  KhoAdjustDocPage(docId: s.pathParameters['docId']!),
            ),
          ],
        ),
        GoRoute(
          path: '/count',
          builder: (_, _) => Consumer(
            builder: (_, ref, _) =>
                Text('đếm ${ref.watch(khoAdjustPendingCountProvider)}'),
          ),
        ),
        GoRoute(
          path: InventoryRoutes.khoStockPath,
          name: InventoryRoutes.khoStock,
          builder: (_, _) => const SizedBox(),
        ),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          khoApiProvider.overrideWithValue(KhoApi(ApiClient(dio))),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              policy: AccessPolicy({
                'kho.read',
                'kho.adjust',
                'kho.cost',
                if (approve) 'kho.adjust.approve',
                if (close) 'kho.close',
              }),
              apiCapabilities: caps,
            ),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          // Khung ứng dụng: màn là mục của ngăn ☰ đang mở.
          builder: (_, child) => shellRoutes == null
              ? child!
              : ShellTabRoutes(routes: shellRoutes, child: child!),
        ),
      ),
    );
    await t.pumpAndSettle();
    return server;
  }

  group('KhoAdjustDoc', () {
    test('đọc phiếu chờ duyệt, từ chối, thiếu giá vốn, chờ duyệt huỷ', () {
      final p = KhoAdjustDoc.fromJson(
        doc(
          '1',
          'pending',
          meta: {
            'requested': {'by': 'u-lan'},
          },
        ),
      );
      expect(p.pending, isTrue);
      expect(p.status.label, 'Chờ duyệt');
      expect(p.reasonLabel, 'Hỏng');
      expect(p.cost, 28900000);
      expect(p.byId, 'u-lan');
      expect(p.byName, 'Lan');
      final r = KhoAdjustDoc.fromJson(
        doc(
          '2',
          'rejected',
          meta: {
            'rejected': {'reason': 'Sai cây'},
          },
        ),
      );
      expect(r.status, KhoAdjustStatus.rejected);
      expect(r.rejectReason, 'Sai cây');
      // Thiếu kho.cost: API bỏ `cost` → không có tổng.
      final noCost = KhoAdjustDoc.fromJson({
        'id': '3',
        'status': 'posted',
        'lines': [
          {'name': 'A', 'serial': 'x'},
        ],
        'qty_lines': [
          {'name': 'Ghế', 'qty': 2, 'item_id': 'i1', 'warehouse_id': 'w2'},
        ],
      });
      expect(noCost.cost, isNull);
      expect(noCost.pieces, 3);
      expect(noCost.warehouseId, 'w2', reason: 'kho của dòng hàng mới');
      final asked = KhoAdjustDoc.fromJson(
        doc(
          '4',
          'posted',
          voidRequest: {'status': 'pending', 'reason': 'Nhầm'},
        ),
      );
      expect(asked.cancelPending, isTrue);
      expect(asked.statusLabel, 'Chờ duyệt huỷ');
      expect(asked.cancelReason, 'Nhầm');
      // Bản sao `meta.cancel_request` kiểu cũ không còn được đọc (đợt 7B).
      final legacy = KhoAdjustDoc.fromJson(
        doc(
          '5',
          'posted',
          meta: {
            'cancel_request': {'reason': 'Nhầm'},
          },
        ),
      );
      expect(legacy.cancelPending, isFalse);
      final bac = KhoAdjustDoc.fromJson(
        doc(
          '6',
          'posted',
          voidRequest: {
            'status': 'rejected',
            'reason': 'Nhầm',
            'decide_note': 'Cây đúng là hỏng',
          },
        ),
      );
      expect(bac.cancelPending, isFalse);
      expect(bac.cancelRejected, isTrue);
      expect(bac.cancelRejectReason, 'Cây đúng là hỏng');
    });

    test('thân phiếu: tiền + tài khoản chỉ thanh lý; ngày / người mua / tệp '
        'chỉ khi kho.dot4', () {
      const u = (id: 'u1', name: 'YAMAHA U1H', serial: '1');
      const ghe = (id: 'i1', name: 'Ghế', qty: 2, left: 5);
      expect(khoAdjustPieces([u], [ghe]), 3);
      expect(
        khoAdjustBody(
          reason: 'damaged',
          units: [u],
          items: [ghe],
          warehouseId: 'w1',
          amount: 500000,
          accountId: 'tm',
          note: '  ',
          date: '2026-12-04',
          buyer: 'An',
        ),
        {
          'reason': 'damaged',
          'unit_ids': ['u1'],
          'items': [
            {'item_id': 'i1', 'warehouse_id': 'w1', 'qty': 2},
          ],
          'note': null,
        },
      );
      expect(
        khoAdjustBody(
          reason: 'liquidated',
          units: [u],
          amount: 500000,
          accountId: 'tm',
          dot4: true,
          date: '2026-12-04',
          buyer: ' An ',
        ),
        {
          'reason': 'liquidated',
          'unit_ids': ['u1'],
          'items': <Object>[],
          'amount': 500000,
          'account_id': 'tm',
          'note': null,
          'date': '2026-12-04',
          'buyer': 'An',
        },
      );
    });

    test(
      'khối tổng theo lý do: món = cây + chiếc; vốn null khi thiếu cost',
      () {
        final s = KhoAdjustSummary.fromJson({
          'by_reason': {
            'damaged': {'docs': 2, 'units': 1, 'qty': 2, 'cost': 1000},
            'liquidated': {'docs': 1, 'units': 1, 'qty': 0, 'cost': 500},
          },
        });
        expect(s.piecesOf('damaged'), 3);
        expect(s.pieces, 4);
        expect(s.cost, 1500);
        final noCost = KhoAdjustSummary.fromJson({
          'by_reason': {
            'lost': {'docs': 1, 'units': 1, 'qty': 0},
          },
        });
        expect(noCost.cost, isNull);
      },
    );
  });

  testWidgets(
    'danh sách: khối tổng, Chờ duyệt mặc định, Chờ duyệt huỷ, Tất cả',
    (t) async {
      final server = await pump(t);
      expect(find.byKey(const ValueKey('kho-adjust-hero')), findsOneWidget);
      expect(find.text('Vốn rời kho'), findsOneWidget);
      expect(find.text('3 món đã ghi'), findsOneWidget);
      expect(find.text('DC-0012 · Hỏng'), findsOneWidget);
      expect(find.text('DC-0011 · Thanh lý'), findsOneWidget);
      expect(find.text('+6.000.000đ'), findsOneWidget);
      expect(find.text('DC-0010 · Mất'), findsNothing);
      await t.ensureVisible(find.text('Chờ duyệt huỷ'));
      await t.pumpAndSettle();
      await t.tap(find.text('Chờ duyệt huỷ'));
      await t.pumpAndSettle();
      expect(find.text('DC-0008 · Mất'), findsOneWidget);
      expect(find.text('DC-0009 · Dùng nội bộ'), findsNothing);
      await t.ensureVisible(find.text('Tất cả'));
      await t.pumpAndSettle();
      await t.tap(find.text('Tất cả'));
      await t.pumpAndSettle();
      expect(find.text('DC-0010 · Mất'), findsOneWidget);
      expect(find.textContaining('“Đã tìm thấy”'), findsOneWidget);
      expect(find.text('Từ chối'), findsOneWidget);
      // Lọc lý do gửi lên máy chủ (API #278), cả khối tổng.
      await t.ensureVisible(find.byKey(const ValueKey('kho-adjust-reason')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-adjust-reason')));
      await t.pumpAndSettle();
      await t.tap(find.text('Mất').last);
      await t.pumpAndSettle();
      expect(server.queries.where((q) => q['reason'] == 'lost'), isNotEmpty);
      expect(
        server.summaryQueries.where((q) => q['reason'] == 'lost'),
        isNotEmpty,
      );
      expect(find.text('DC-0012 · Hỏng'), findsNothing);
      expect(find.text('DC-0010 · Mất'), findsOneWidget);
    },
  );

  testWidgets(
    'khay: người duyệt "Lập phiếu điều chỉnh", người khác "Đề xuất"',
    (t) async {
      await pump(t);
      expect(find.text('Lập phiếu điều chỉnh'), findsOneWidget);
    },
  );

  // KHO-7: mở từ ngăn ☰ của Kho là màn gốc trong khung ứng dụng như Chuyển
  // kho / Kiểm kê — không ←; mở ngoài khung (lối phụ) thì có ← về Tồn kho.
  testWidgets('trong khung ứng dụng: không nút Quay lại', (t) async {
    await pump(t, shellRoutes: {InventoryRoutes.khoAdjust});
    expect(find.byTooltip('Quay lại'), findsNothing);
    expect(find.byKey(const ValueKey('kho-adjust-hero')), findsOneWidget);
  });

  testWidgets('ngoài khung ứng dụng: có nút Quay lại', (t) async {
    await pump(t);
    expect(find.byTooltip('Quay lại'), findsOneWidget);
  });

  testWidgets('người không duyệt được: khay "Đề xuất điều chỉnh"', (t) async {
    await pump(t, approve: false);
    expect(find.text('Đề xuất điều chỉnh'), findsOneWidget);
  });

  testWidgets('duyệt: hỏi lại, bấm hai lần chỉ một lượt, có Idempotency-Key', (
    t,
  ) async {
    final server = await pump(t);
    await t.tap(find.text('DC-0012 · Hỏng'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('kho-adjust-dock')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('kho-adjust-approve')));
    await t.pumpAndSettle();
    expect(find.text('Duyệt phiếu DC-0012 · Hỏng?'), findsOneWidget);
    expect(find.text('1 món rời khỏi tồn kho.'), findsOneWidget);
    final ok = find.text('Duyệt').last;
    await t.tap(ok);
    await t.tap(ok, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(server.posts.map((p) => p.$1), ['/kho/adjustments/12/approve']);
    expect(server.keys.single, isNotEmpty);
    expect(find.text('Đã duyệt · DC-0012'), findsOneWidget);
    // Về danh sách.
    expect(find.byType(KhoAdjustPage), findsOneWidget);
  });

  testWidgets('duyệt bị 422: báo câu của máy chủ, ở lại phiếu', (t) async {
    final server = await pump(
      t,
      start: '${InventoryRoutes.khoAdjustPath}/12',
      approveCode: 422,
    );
    await t.tap(find.byKey(const ValueKey('kho-adjust-approve')));
    await t.pumpAndSettle();
    await t.tap(find.text('Duyệt').last);
    await t.pumpAndSettle();
    expect(server.posts.length, 1);
    expect(find.text('Tháng 12/2026 đã khoá sổ.'), findsOneWidget);
    expect(find.byType(KhoAdjustDocPage), findsOneWidget);
    expect(find.byKey(const ValueKey('kho-adjust-approve')), findsOneWidget);
  });

  testWidgets(
    'từ chối: bắt buộc lý do ≥ 3 ký tự (Bản Chính 5B), gửi kèm lý do',
    (t) async {
      final server = await pump(
        t,
        start: '${InventoryRoutes.khoAdjustPath}/12',
      );
      await t.tap(find.byKey(const ValueKey('kho-adjust-reject')));
      await t.pumpAndSettle();
      expect(find.text('Từ chối đề xuất DC-0012?'), findsOneWidget);
      expect(find.text('Hàng giữ nguyên trong tồn kho.'), findsOneWidget);
      final save = find.byKey(const ValueKey('kho-adjust-reject-save'));
      final field = find.byKey(const ValueKey('kho-adjust-reject-reason'));
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.enterText(field, 'ok');
      await t.pump();
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.enterText(field, 'Sai cây');
      await t.pump();
      await t.tap(save);
      await t.tap(save, warnIfMissed: false);
      await t.pumpAndSettle();
      expect(server.posts.map((p) => p.$1), ['/kho/adjustments/12/reject']);
      expect(server.posts.single.$2, {'reason': 'Sai cây'});
      expect(find.text('Đã từ chối · DC-0012'), findsOneWidget);
    },
  );

  testWidgets('từ chối bị 403: câu lỗi trong sheet, sheet ở lại', (t) async {
    await pump(
      t,
      start: '${InventoryRoutes.khoAdjustPath}/12',
      rejectCode: 403,
    );
    await t.tap(find.byKey(const ValueKey('kho-adjust-reject')));
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const ValueKey('kho-adjust-reject-reason')),
      'Sai cây',
    );
    await t.pump();
    await t.tap(find.byKey(const ValueKey('kho-adjust-reject-save')));
    await t.pumpAndSettle();
    expect(find.text('Bạn không có quyền duyệt.'), findsOneWidget);
    expect(find.text('Từ chối đề xuất DC-0012?'), findsOneWidget);
  });

  testWidgets('không có quyền duyệt: chỉ xem, không khay đáy', (t) async {
    await pump(t, approve: false, start: '${InventoryRoutes.khoAdjustPath}/12');
    expect(find.byKey(const ValueKey('kho-adjust-dock')), findsNothing);
    expect(
      find.text('Chờ quản trị duyệt. Hàng chỉ rời tồn kho khi được duyệt.'),
      findsOneWidget,
    );
  });

  group('Huỷ phiếu đã ghi (kho-confirm-doc)', () {
    Future<void> openCancel(WidgetTester t) async {
      await t.tap(find.byKey(const ValueKey('kho-adjust-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-adjust-cancel')));
      await t.pumpAndSettle();
    }

    testWidgets('kho.close: "Huỷ phiếu" huỷ ngay', (t) async {
      final server = await pump(
        t,
        start: '${InventoryRoutes.khoAdjustPath}/09',
      );
      await openCancel(t);
      expect(find.text('Huỷ phiếu DC-0009?'), findsOneWidget);
      expect(find.text('1 món quay lại tồn.'), findsOneWidget);
      // Bản Chính 5B-2: bắt buộc lý do ≥ 3 ký tự.
      await t.tap(find.byKey(const ValueKey('kho-void-save')));
      await t.pumpAndSettle();
      expect(server.posts, isEmpty);
      await t.enterText(
        find.byKey(const ValueKey('kho-void-reason')),
        'Ghi nhầm cây',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-void-save')));
      await t.pumpAndSettle();
      expect(server.posts.single.$1, '/kho/docs/09/void-request');
      expect(server.posts.single.$2, {'reason': 'Ghi nhầm cây'});
      expect(find.text('Đã huỷ DC-0009.'), findsOneWidget);
    });

    testWidgets('không kho.close: "Gửi yêu cầu huỷ" (202)', (t) async {
      final server = await pump(
        t,
        close: false,
        start: '${InventoryRoutes.khoAdjustPath}/09',
      );
      await openCancel(t);
      expect(find.text('Xin huỷ DC-0009'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('kho-void-reason')),
        'Ghi nhầm cây',
      );
      await t.pump();
      await t.tap(find.text('Gửi yêu cầu huỷ'));
      await t.pumpAndSettle();
      expect(server.posts.single.$1, '/kho/docs/09/void-request');
      expect(find.text('Đã gửi yêu cầu huỷ DC-0009.'), findsOneWidget);
    });

    testWidgets('tháng đã khoá sổ: không có Huỷ, nêu câu khoá sổ', (t) async {
      await pump(
        t,
        lockedThrough: '2026-12',
        start: '${InventoryRoutes.khoAdjustPath}/09',
      );
      expect(find.byKey(const ValueKey('kho-adjust-more')), findsNothing);
      expect(
        find.textContaining('Sổ đã khóa đến hết tháng 12/2026'),
        findsOneWidget,
      );
    });
  });

  group('Yêu cầu huỷ (web #274, kho.close)', () {
    testWidgets('Duyệt huỷ: hỏi lại → void-request/approve', (t) async {
      final server = await pump(
        t,
        start: '${InventoryRoutes.khoAdjustPath}/08',
      );
      expect(find.textContaining('Tìm thấy ở Q7'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-adjust-cancel-approve')));
      await t.pumpAndSettle();
      expect(find.text('Duyệt huỷ phiếu DC-0008?'), findsOneWidget);
      await t.tap(find.text('Duyệt huỷ').last);
      await t.pumpAndSettle();
      expect(server.posts.single.$1, '/kho/docs/08/void-request/approve');
      expect(server.keys.single, isNotEmpty);
      expect(find.text('Đã huỷ · DC-0008'), findsOneWidget);
    });

    testWidgets('Bác huỷ: lý do không bắt buộc → void-request/reject', (
      t,
    ) async {
      final server = await pump(
        t,
        start: '${InventoryRoutes.khoAdjustPath}/08',
      );
      await t.tap(find.byKey(const ValueKey('kho-adjust-cancel-reject')));
      await t.pumpAndSettle();
      expect(find.text('Bác yêu cầu huỷ phiếu DC-0008?'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('kho-adjust-cancel-reject-reason')),
        'Đã kiểm lại',
      );
      await t.tap(find.byKey(const ValueKey('kho-adjust-cancel-reject-save')));
      await t.pumpAndSettle();
      expect(server.posts.single.$1, '/kho/docs/08/void-request/reject');
      expect(server.posts.single.$2, {'note': 'Đã kiểm lại'});
      expect(find.text('Đã bác yêu cầu huỷ · DC-0008'), findsOneWidget);
    });

    testWidgets('không kho.close: không có khay Duyệt huỷ', (t) async {
      await pump(t, close: false, start: '${InventoryRoutes.khoAdjustPath}/08');
      expect(
        find.byKey(const ValueKey('kho-adjust-cancel-dock')),
        findsNothing,
      );
    });
  });

  group('khoAdjustPendingCountProvider (dải + chấm "Thêm")', () {
    Future<void> count(
      WidgetTester t, {
      required bool approve,
      Set<String> caps = const {'kho', 'kho.dot3a'},
    }) async {
      await pump(t, approve: approve, caps: caps, start: '/count');
      // Meta và danh sách chờ về sau lượt dựng đầu: bơm thêm vài nhịp.
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('người duyệt: số phiếu chờ', (t) async {
      await count(t, approve: true);
      expect(find.text('đếm 2'), findsOneWidget);
    });

    testWidgets('người không duyệt được: 0', (t) async {
      await count(t, approve: false);
      expect(find.text('đếm 0'), findsOneWidget);
    });

    testWidgets('API chưa có kho.dot3a: 0', (t) async {
      await count(t, approve: true, caps: const {'kho'});
      expect(find.text('đếm 0'), findsOneWidget);
    });
  });
}

class _Server implements HttpClientAdapter {
  _Server({
    required this.approve,
    required this.docs,
    this.approveCode = 200,
    this.rejectCode = 200,
    this.cancelCode = 200,
    this.lockedThrough,
    this.canClose = true,
  });
  final bool approve;
  final bool canClose;
  final List<Map<String, dynamic>> docs;
  final int approveCode;
  final int rejectCode;
  final int cancelCode;
  final String? lockedThrough;
  final posts = <(String, Object?)>[];
  final keys = <String>[];
  final queries = <Map<String, dynamic>>[];
  final summaryQueries = <Map<String, dynamic>>[];

  ResponseBody _json(Object body, [int code = 200]) => ResponseBody.fromString(
    jsonEncode(body),
    code,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    if (options.method == 'POST') {
      posts.add((path, options.data));
      if (options.headers['Idempotency-Key'] case final String k) keys.add(k);
      if (path.endsWith('/approve') && approveCode != 200) {
        return _json({
          'success': false,
          'message': 'Tháng 12/2026 đã khoá sổ.',
          'errors': {
            'id': ['Tháng 12/2026 đã khoá sổ.'],
          },
        }, approveCode);
      }
      if (path.endsWith('/reject') && rejectCode != 200) {
        return _json({
          'success': false,
          'message': 'Bạn không có quyền duyệt.',
        }, rejectCode);
      }
      if (path.endsWith('/void-request')) {
        final id = path.split('/')[3];
        final requested = !canClose;
        return _json({
          'success': true,
          'data': {
            'doc': docs.firstWhere((d) => d['id'] == id),
            'requested': requested,
          },
        }, requested ? 202 : 200);
      }
      return _json({'success': true, 'data': <String, dynamic>{}});
    }
    final q = Map<String, dynamic>.of(options.queryParameters);
    final Object data = switch (path) {
      '/kho/meta' => {
        'warehouses': [],
        'kinds': [],
        'can': {'adjust': true, 'adjust.approve': approve},
        'doc_types': [],
        'locked_through': lockedThrough,
      },
      '/kho/money-accounts' => const <Object>[],
      '/kho/docs/summary' => () {
        summaryQueries.add(q);
        return {
          'by_reason': {
            'internal': {'docs': 1, 'units': 1, 'qty': 0, 'cost': 28900000},
            'lost': {'docs': 1, 'units': 1, 'qty': 0, 'cost': 28900000},
            'damaged': {'docs': 1, 'units': 0, 'qty': 1, 'cost': 900000},
          },
        };
      }(),
      '/kho/docs' => () {
        queries.add(q);
        return [
          for (final d in docs)
            if ((q['status'] == null || d['status'] == q['status']) &&
                (q['reason'] == null || d['reason'] == q['reason']))
              d,
        ];
      }(),
      _ when path.startsWith('/kho/docs/') => docs.firstWhere(
        (d) => d['id'] == path.split('/').last,
      ),
      _ => throw StateError('Chưa giả lập: GET $path'),
    };
    return _json({'success': true, 'data': data});
  }

  @override
  void close({bool force = false}) {}
}
