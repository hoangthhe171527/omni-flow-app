import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/presentation/kho_unit_page.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Chi tiết cây Kho mới (treo C, artifact Kho › App › Chi tiết cây): giá sàn
/// ở khối đầu, hạn tân trang ở dòng việc, "…" Chuyển kho / Lập phiếu điều
/// chỉnh (KHO-5: form phiếu điều chỉnh đủ).
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Server> pump(
    WidgetTester t, {
    bool write = true,
    bool? approve,
    String adjustStatus = 'posted',
    int adjustCode = 200,
    bool delivered = false,
    bool manager = false,
    int defectCode = 201,
    List<Map<String, String>> accounts = const [],
    int accountsCode = 200,
    String adjustMessage = 'Bạn không có quyền điều chỉnh kho.',
    String? fault,
  }) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = _Server(
      write: write,
      approve: approve,
      adjustStatus: adjustStatus,
      adjustCode: adjustCode,
      delivered: delivered,
      defectCode: defectCode,
      accounts: accounts,
      accountsCode: accountsCode,
      adjustMessage: adjustMessage,
      fault: fault,
    );
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = server;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          khoApiProvider.overrideWithValue(KhoApi(ApiClient(dio))),
          khoPermsProvider.overrideWithValue(
            const KhoPerms(read: true, adjust: true),
          ),
          inventoryPermsProvider.overrideWithValue(
            const InventoryPerms(read: true),
          ),
          accessProvider.overrideWithValue(
            AccessPolicy({
              'tasks.read',
              if (manager) TaskPermissions.manageAllProjects,
            }),
          ),
        ],
        child: const MaterialApp(home: KhoUnitPage(unitId: 'u2')),
      ),
    );
    await t.pumpAndSettle();
    return server;
  }

  testWidgets('giá sàn + hạn tân trang', (t) async {
    await pump(t);
    expect(find.text('sàn 30.000.000đ'), findsOneWidget);
    expect(find.text('Đội đàn cơ · hạn 05/12'), findsOneWidget);
  });

  testWidgets('… Chuyển kho: chọn kho → xác nhận → POST /kho/transfers', (
    t,
  ) async {
    final server = await pump(t);
    await t.tap(find.byKey(const ValueKey('kho-unit-more')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('kho-unit-transfer')));
    await t.pumpAndSettle();
    await t.tap(find.text('Showroom Cầu Giấy'));
    await t.pumpAndSettle();
    expect(find.text('Chuyển YAMAHA U1H sang Showroom Cầu Giấy?'), findsOne);
    await t.tap(find.text('Chuyển kho').last);
    await t.pumpAndSettle();
    expect(server.posts.single.$1, '/kho/transfers');
    // Thân như web `StockTransferDialog` (KHO-1): kèm `items` rỗng + ghi chú.
    expect(server.posts.single.$2, {
      'to_warehouse_id': 'w2',
      'unit_ids': ['u2'],
      'items': <Object>[],
      'note': null,
    });
  });

  // KHO-5: "Lập phiếu điều chỉnh" mở form phiếu điều chỉnh đủ (artifact
  // kho-adjust-new) với cây chọn sẵn.
  Future<void> openAdjust(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('kho-unit-more')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('kho-unit-adjust')));
    await t.pumpAndSettle();
  }

  testWidgets('… Lập phiếu điều chỉnh: form có cây → POST /kho/adjustments', (
    t,
  ) async {
    final server = await pump(t, approve: true);
    await openAdjust(t);
    expect(find.text('Lập phiếu điều chỉnh'), findsOneWidget);
    expect(find.byKey(const ValueKey('kho-adj-new-unit-u2')), findsOneWidget);
    expect(find.text('Ghi 1 món'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('kho-adj-new-save')));
    await t.pumpAndSettle();
    expect(server.posts.single.$1, '/kho/adjustments');
    expect(server.posts.single.$2, {
      'reason': 'damaged',
      'unit_ids': ['u2'],
      'items': <Object>[],
      'note': null,
    });
    expect(server.keys.single, isNotEmpty, reason: 'gửi Idempotency-Key');
    expect(find.text('Đã ghi · DC-0032'), findsOneWidget);
    expect(find.byKey(const ValueKey('kho-adj-new-save')), findsNothing);
  });

  group('Sổ quỹ APP-1: thanh lý có tài khoản nhận', () {
    const two = [
      {'id': 'tm', 'name': 'Tiền mặt quầy'},
      {'id': 'vcb', 'name': 'VCB công ty'},
    ];

    Future<void> liquidate(WidgetTester t, String amount) async {
      await openAdjust(t);
      await t.tap(find.byKey(const ValueKey('kho-adj-reason-liquidated')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-adj-new-amount')));
      await t.pumpAndSettle();
      for (final d in amount.split('')) {
        await t.tap(find.byKey(ValueKey('inv-key-$d')));
      }
      await t.pump();
      await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
      await t.pumpAndSettle();
    }

    FilledButton save(WidgetTester t) =>
        t.widget<FilledButton>(find.byKey(const ValueKey('kho-adj-new-save')));

    testWidgets('nhiều tài khoản: chưa chọn thì khoá nút; chọn → account_id', (
      t,
    ) async {
      final server = await pump(t, approve: true, accounts: two);
      await liquidate(t, '9500000');
      expect(find.text('9.500.000đ'), findsOneWidget);
      expect(save(t).onPressed, isNull);
      await t.tap(find.byKey(const ValueKey('kho-adj-new-account')));
      await t.pumpAndSettle();
      await t.tap(find.text('Tiền mặt quầy'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-adj-new-save')));
      await t.pumpAndSettle();
      expect(server.posts.single.$2, {
        'reason': 'liquidated',
        'unit_ids': ['u2'],
        'items': <Object>[],
        'amount': 9500000,
        'account_id': 'tm',
        'note': null,
      });
    });

    testWidgets('một tài khoản: chọn sẵn', (t) async {
      final server = await pump(t, approve: true, accounts: [two.first]);
      await liquidate(t, '9500000');
      expect(find.text('Tiền mặt quầy'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-adj-new-save')));
      await t.pumpAndSettle();
      expect((server.posts.single.$2! as Map)['account_id'], 'tm');
    });

    testWidgets('thu về 0: không hỏi tài khoản', (t) async {
      final server = await pump(t, approve: true, accounts: two);
      await liquidate(t, '0');
      expect(find.byKey(const ValueKey('kho-adj-new-account')), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-adj-new-save')));
      await t.pumpAndSettle();
      expect((server.posts.single.$2! as Map).containsKey('account_id'), false);
    });

    testWidgets('không quyền xem tài khoản (403): ghi không kèm tài khoản', (
      t,
    ) async {
      final server = await pump(t, approve: true, accountsCode: 403);
      await liquidate(t, '9500000');
      expect(find.byKey(const ValueKey('kho-adj-new-account')), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-adj-new-save')));
      await t.pumpAndSettle();
      final body = server.posts.single.$2! as Map;
      expect(body['amount'], 9500000);
      expect(body.containsKey('account_id'), isFalse);
    });

    testWidgets('422 theo ô: câu của server dưới ô, form ở lại', (t) async {
      await pump(
        t,
        approve: true,
        accounts: [two.first],
        adjustCode: 422,
        adjustMessage: 'Cây YAMAHA U1H không ở trạng thái Còn bán.',
      );
      await liquidate(t, '9500000');
      await t.tap(find.byKey(const ValueKey('kho-adj-new-save')));
      await t.pumpAndSettle();
      expect(
        find.text('Cây YAMAHA U1H không ở trạng thái Còn bán.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('kho-adj-new-save')), findsOneWidget);
      expect(find.textContaining('Đã ghi'), findsNothing);
    });
  });

  group('Đợt 3a KH-16: phiếu điều chỉnh chờ duyệt', () {
    testWidgets(
      'không có quyền duyệt: "Gửi đề xuất", một phiếu, báo chờ duyệt',
      (t) async {
        final server = await pump(t, approve: false, adjustStatus: 'pending');
        await openAdjust(t);
        expect(find.text('Đề xuất điều chỉnh kho'), findsOneWidget);
        expect(
          find.text(
            'Phiếu chờ quản trị duyệt. Hàng chỉ rời tồn kho khi được duyệt.',
          ),
          findsOneWidget,
        );
        final send = find.byKey(const ValueKey('kho-adj-new-save'));
        expect(find.text('Gửi đề xuất 1 món'), findsOneWidget);
        await t.tap(send);
        await t.tap(send, warnIfMissed: false);
        await t.pumpAndSettle();
        expect(server.posts.where((p) => p.$1 == '/kho/adjustments').length, 1);
        expect(
          find.text('Đã gửi đề xuất DC-0032 cho quản trị duyệt.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('403 (không quyền): báo câu của server, không báo đã ghi', (
      t,
    ) async {
      await pump(t, approve: false, adjustCode: 403);
      await openAdjust(t);
      await t.tap(find.byKey(const ValueKey('kho-adj-new-save')));
      await t.pumpAndSettle();
      expect(find.text('Bạn không có quyền điều chỉnh kho.'), findsOneWidget);
      expect(find.textContaining('Đã gửi đề xuất'), findsNothing);
    });
  });

  group('Đợt 3b DD-07: Khách báo lỗi (cây đàn điện đã giao)', () {
    Future<void> openDefect(WidgetTester t) async {
      await t.tap(find.byKey(const ValueKey('kho-unit-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-unit-defect')));
      await t.pumpAndSettle();
    }

    testWidgets('ghi lỗi: phản hồi bắt buộc, một lượt dù bấm hai lần', (
      t,
    ) async {
      final server = await pump(t, delivered: true, manager: true);
      await openDefect(t);
      expect(find.text('Khách báo lỗi'), findsWidgets);
      final save = find.byKey(const ValueKey('kho-defect-save'));
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.enterText(
        find.byKey(const ValueKey('kho-defect-note')),
        'Loa trái rè sau 2 tuần',
      );
      await t.pump();
      await t.tap(save);
      await t.tap(save, warnIfMissed: false);
      await t.pumpAndSettle();
      expect(server.posts.map((p) => p.$1), ['/tasks/ep/defect']);
      expect(server.posts.single.$2, {
        'unit_id': 'u2',
        'note': 'Loa trái rè sau 2 tuần',
      });
      expect(
        find.textContaining('Đã ghi lỗi khách báo vào KPI đội đàn điện'),
        findsOneWidget,
      );
    });

    testWidgets('422 (cây chưa có việc duyệt): câu lỗi trong sheet', (t) async {
      await pump(t, delivered: true, manager: true, defectCode: 422);
      await openDefect(t);
      await t.enterText(find.byKey(const ValueKey('kho-defect-note')), 'Rè');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-defect-save')));
      await t.pumpAndSettle();
      expect(find.text('Cây chưa có việc Đàn điện đã duyệt.'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-defect-save')), findsOneWidget);
    });

    testWidgets('không quyền quản lý kế hoạch: không có mục', (t) async {
      await pump(t, delivered: true);
      await t.tap(find.byKey(const ValueKey('kho-unit-more')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-unit-defect')), findsNothing);
    });

    testWidgets('cây còn trong kho: không có mục', (t) async {
      await pump(t, manager: true);
      await t.tap(find.byKey(const ValueKey('kho-unit-more')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-unit-defect')), findsNothing);
    });
  });

  group('Bản Chính W4-c — cây lỗi', () {
    testWidgets('… Báo lỗi: bắt buộc nhập, gửi một khoá fault_note', (t) async {
      final server = await pump(t);
      await t.tap(find.byKey(const ValueKey('kho-unit-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-unit-fault')));
      await t.pumpAndSettle();
      final save = find.byKey(const ValueKey('kho-unit-fault-save'));
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.enterText(
        find.byKey(const ValueKey('kho-unit-fault-note')),
        ' kẹt 3 phím bổng ',
      );
      await t.pump();
      await t.tap(save);
      await t.pumpAndSettle();
      expect(server.puts, [
        {'fault_note': 'kẹt 3 phím bổng'},
      ]);
      expect(find.text('Đã ghi lỗi.'), findsOneWidget);
    });

    testWidgets('cây có lỗi: băng đỏ, không Thêm vào đơn, không Báo lỗi; '
        'Đã sửa xong gửi null', (t) async {
      final server = await pump(t, fault: 'kẹt 3 phím bổng');
      expect(find.byKey(const ValueKey('kho-unit-fault-band')), findsOneWidget);
      expect(
        find.textContaining('kẹt 3 phím bổng', findRichText: true),
        findsWidgets,
      );
      expect(find.byKey(const ValueKey('kho-unit-sell')), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-unit-more')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-unit-fault')), findsNothing);
      await t.tapAt(Offset.zero);
      await t.pumpAndSettle();
      await t.tap(find.text('Đã sửa xong'));
      await t.pumpAndSettle();
      expect(server.puts, [
        {'fault_note': null},
      ]);
    });
  });

  testWidgets('… Sửa thông tin (treo D) mở màn sửa', (t) async {
    await pump(t);
    await t.tap(find.byKey(const ValueKey('kho-unit-more')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('kho-unit-edit')));
    await t.pumpAndSettle();
    expect(find.text('Sửa thông tin cây'), findsOneWidget);
    expect(find.byKey(const ValueKey('kho-edit-save')), findsOneWidget);
  });

  testWidgets('thiếu kho.write: … chỉ còn Điều chỉnh', (t) async {
    await pump(t, write: false);
    await t.tap(find.byKey(const ValueKey('kho-unit-more')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('kho-unit-transfer')), findsNothing);
    expect(find.byKey(const ValueKey('kho-unit-adjust')), findsOneWidget);
  });
}

class _Server implements HttpClientAdapter {
  _Server({
    required this.write,
    this.approve,
    this.adjustStatus = 'posted',
    this.adjustCode = 200,
    this.delivered = false,
    this.defectCode = 201,
    this.accounts = const [],
    this.accountsCode = 200,
    this.adjustMessage = 'Bạn không có quyền điều chỉnh kho.',
    this.fault,
  });
  final bool write;
  final String? fault;
  final puts = <Object?>[];
  final bool? approve;
  final String adjustStatus;
  final int adjustCode;
  final bool delivered;
  final int defectCode;
  final List<Map<String, String>> accounts;
  final int accountsCode;
  final String adjustMessage;
  final posts = <(String, Object?)>[];
  final gets = <String>[];

  /// `Idempotency-Key` của từng lượt POST.
  final keys = <String>[];

  Object? _get(String path) => switch (path) {
    '/kho/meta' => {
      'warehouses': [
        {'id': 'w1', 'name': 'Kho chính'},
        {'id': 'w2', 'name': 'Showroom Cầu Giấy'},
      ],
      'kinds': [
        {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
      ],
      'can': {'write': write, 'adjust': true, 'adjust.approve': ?approve},
      'doc_types': [],
    },
    '/kho/units/u2' => {
      'id': 'u2',
      'serial': '3156821',
      'kind_id': 'k-up',
      'brand': 'YAMAHA',
      'model': 'U1H',
      'warehouse_id': 'w1',
      'received_at': '2026-11-28',
      'sale': delivered ? 'delivered' : 'available',
      'fault_note': ?fault,
      'rt': 38500000,
      'ws': 32000000,
      'floor': 30000000,
      'work': [
        if (delivered)
          {
            'task_id': 't9',
            'title': 'YAMAHA U1H',
            'state': 'done',
            'project_name': 'Tân trang đàn điện',
            'ep': {'mark': 'ready', 'checked': false, 'done': true},
          },
        {
          'task_id': 't1',
          'title': 'Lấy đàn ra khỏi thùng',
          'state': 'todo',
          'project_name': 'Đội đàn cơ',
          'due_date': '2026-12-05T00:00:00+00:00',
        },
      ],
      'ledger': [],
    },
    '/kho/reports/card' => {'rows': [], 'closing_qty': 1},
    '/kho/money-accounts' => accounts,
    '/kho/items' => const <Object>[],
    _ => throw StateError('Chưa giả lập: GET $path'),
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final Object? out;
    if (options.method == 'POST') {
      posts.add((path, options.data));
      if (options.headers['Idempotency-Key'] case final String k) keys.add(k);
      if (path == '/tasks/ep/defect' && defectCode != 201) {
        return ResponseBody.fromString(
          jsonEncode({
            'success': false,
            'message': 'Cây chưa có việc Đàn điện đã duyệt.',
            'reason': 'no_ep_task',
          }),
          defectCode,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      if (path == '/kho/adjustments' && adjustCode != 200) {
        return ResponseBody.fromString(
          jsonEncode({'success': false, 'message': adjustMessage}),
          adjustCode,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      out = path == '/kho/adjustments'
          ? {'id': 'dc1', 'code': 'DC-0032', 'status': adjustStatus}
          : {'ok': true};
    } else {
      if (options.method == 'PUT') puts.add(options.data);
      gets.add(path);
      if (path == '/kho/money-accounts' && accountsCode != 200) {
        return ResponseBody.fromString(
          jsonEncode({'success': false, 'message': 'Không có quyền.'}),
          accountsCode,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      out = _get(path);
    }
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': out}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
