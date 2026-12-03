import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/kho_moi_providers.dart';
import 'package:omni_app/modules/inventory/presentation/kho_adjust_page.dart';
import 'package:omni_app/modules/inventory/routes.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Phiếu điều chỉnh trên app (Kho Đợt 3a KH-16, artifact `artifact-app-3ab`
/// duyệt 03/12/2026): danh sách Chờ duyệt / Tất cả, chi tiết Duyệt / Từ chối,
/// dải chờ duyệt chỉ cho người duyệt được.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Map<String, dynamic> doc(
    String id,
    String status, {
    String reason = 'damaged',
    Map<String, dynamic> meta = const {},
  }) => {
    'id': id,
    'code': 'DC-00$id',
    'type': 'DC',
    'status': status,
    'date': '2026-12-03',
    'reason': reason,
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
  };

  Future<_Server> pump(
    WidgetTester t, {
    bool approve = true,
    String start = InventoryRoutes.khoAdjustPath,
    int approveCode = 200,
    int rejectCode = 200,
    Set<String> caps = const {'kho', 'kho.dot3a'},
  }) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = _Server(
      approve: approve,
      approveCode: approveCode,
      rejectCode: rejectCode,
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
              path: ':docId',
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
          khoMoiApiProvider.overrideWithValue(KhoMoiApi(ApiClient(dio))),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              policy: AccessPolicy({
                'kho.read',
                'kho.adjust',
                if (approve) 'kho.adjust.approve',
              }),
              apiCapabilities: caps,
            ),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
    return server;
  }

  group('KhoAdjustDoc', () {
    test('đọc phiếu chờ duyệt, từ chối, thiếu giá vốn', () {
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
          {'name': 'Ghế', 'qty': 2},
        ],
      });
      expect(noCost.cost, isNull);
      expect(noCost.pieces, 3);
    });
  });

  testWidgets('danh sách: Chờ duyệt mặc định, Tất cả có Từ chối kèm lý do', (
    t,
  ) async {
    await pump(t);
    expect(find.text('DC-0012 · Hỏng'), findsOneWidget);
    expect(find.text('DC-0011 · Thanh lý'), findsOneWidget);
    expect(find.text('Chờ duyệt'), findsWidgets);
    expect(find.text('DC-0010 · Mất'), findsNothing);
    await t.tap(find.text('Tất cả'));
    await t.pumpAndSettle();
    expect(find.text('DC-0010 · Mất'), findsOneWidget);
    expect(find.textContaining('“Đã tìm thấy”'), findsOneWidget);
    expect(find.text('Từ chối'), findsOneWidget);
  });

  testWidgets('duyệt: hỏi lại, bấm hai lần chỉ một lượt, báo đã duyệt', (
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

  testWidgets('từ chối: lý do không bắt buộc, gửi kèm lý do khi có', (t) async {
    final server = await pump(t, start: '${InventoryRoutes.khoAdjustPath}/12');
    await t.tap(find.byKey(const ValueKey('kho-adjust-reject')));
    await t.pumpAndSettle();
    expect(find.text('Từ chối đề xuất'), findsOneWidget);
    expect(find.text('Hàng giữ nguyên trong tồn kho.'), findsOneWidget);
    await t.enterText(
      find.byKey(const ValueKey('kho-adjust-reject-reason')),
      'Sai cây',
    );
    final save = find.byKey(const ValueKey('kho-adjust-reject-save'));
    await t.tap(save);
    await t.tap(save, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(server.posts.map((p) => p.$1), ['/kho/adjustments/12/reject']);
    expect(server.posts.single.$2, {'reason': 'Sai cây'});
    expect(find.text('Đã từ chối · DC-0012'), findsOneWidget);
  });

  testWidgets('từ chối bị 403: câu lỗi trong sheet, sheet ở lại', (t) async {
    await pump(
      t,
      start: '${InventoryRoutes.khoAdjustPath}/12',
      rejectCode: 403,
    );
    await t.tap(find.byKey(const ValueKey('kho-adjust-reject')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('kho-adjust-reject-save')));
    await t.pumpAndSettle();
    expect(find.text('Bạn không có quyền duyệt.'), findsOneWidget);
    expect(find.text('Từ chối đề xuất'), findsOneWidget);
  });

  testWidgets('không có quyền duyệt: chỉ xem, không khay đáy', (t) async {
    await pump(t, approve: false, start: '${InventoryRoutes.khoAdjustPath}/12');
    expect(find.byKey(const ValueKey('kho-adjust-dock')), findsNothing);
    expect(
      find.text('Chờ quản trị duyệt. Hàng chỉ rời tồn kho khi được duyệt.'),
      findsOneWidget,
    );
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
  });
  final bool approve;
  final List<Map<String, dynamic>> docs;
  final int approveCode;
  final int rejectCode;
  final posts = <(String, Object?)>[];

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
      return _json({'success': true, 'data': <String, dynamic>{}});
    }
    final Object data = switch (path) {
      '/kho/meta' => {
        'warehouses': [],
        'kinds': [],
        'can': {'adjust': true, 'adjust.approve': approve},
        'doc_types': [],
      },
      '/kho/docs' =>
        options.queryParameters['status'] == 'pending'
            ? docs.where((d) => d['status'] == 'pending').toList()
            : docs,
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
