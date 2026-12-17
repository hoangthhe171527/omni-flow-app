import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../inventory/fake_inventory_api.dart';

/// Ghi chú nội bộ và "Giá vốn đổi" ở màn đơn (Bản Chính đợt 4B), phản hồi như
/// `GET /orders/{id}` và `/orders/{id}/notes`.
Map<String, dynamic> _note(
  String id,
  String body, {
  bool mine = true,
  bool deleted = false,
  List<Map<String, String>> mentions = const [],
}) => {
  'id': id,
  'body': deleted ? null : body,
  'deleted': deleted,
  'mentions': mentions,
  'created_by_name': mine ? 'Tôi' : 'Trần Minh',
  'created_at': '2026-12-17T02:00:00Z',
  'mine': mine,
  'from_order': null,
};

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Server> pump(WidgetTester t, {void Function(_Server)? setUp}) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = _Server();
    setUp?.call(s);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          ordersApiProvider.overrideWithValue(OrdersApi(ApiClient(s.dio))),
          inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
          orderMoneyAccountsProvider.overrideWith((ref) async => const []),
          inventoryPermsProvider.overrideWithValue(
            const InventoryPerms(read: true),
          ),
          inventoryTodayProvider.overrideWithValue(DateTime(2026, 12, 18, 9)),
          accessProvider.overrideWithValue(
            const AccessPolicy({'orders.read.all'}),
          ),
        ],
        child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
      ),
    );
    await t.pumpAndSettle();
    return s;
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  Finder inKey(String k, String text) =>
      find.descendant(of: key(k), matching: find.textContaining(text));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('cũ trên mới dưới; chỉ ghi chú của mình có nút xoá', (t) async {
    await pump(
      t,
      setUp: (s) => s.notes = [
        _note('n3', '', deleted: true),
        _note(
          'n2',
          'gọi khách nhé',
          mentions: [
            {'id': 'p1', 'name': 'Lê Bảo'},
          ],
        ),
        _note('n1', 'Đã giao đợt 1', mine: false),
      ],
    );
    expect(
      t.getTopLeft(key('order-note-n1')).dy,
      lessThan(t.getTopLeft(key('order-note-n2')).dy),
    );
    expect(inKey('order-note-n2', '@Lê Bảo gọi khách nhé'), findsOneWidget);
    expect(inKey('order-note-n3', 'Đã xoá'), findsOneWidget);
    expect(key('order-note-remove-n2'), findsOneWidget);
    expect(key('order-note-remove-n1'), findsNothing);
    expect(key('order-note-remove-n3'), findsNothing);
  });

  testWidgets('viết và nhắc người; người không xem được đơn thì báo', (
    t,
  ) async {
    final s = await pump(
      t,
      setUp: (s) => s.skipped = [
        {'id': 'p2', 'name': 'Phạm Hà'},
      ],
    );
    await t.enterText(key('order-note-text'), '  Giao sáng thứ bảy ');
    await tap(t, key('order-note-mention-p2'));
    await tap(t, key('order-note-send'));
    final (path, body) = s.writes.single;
    expect(path, 'POST /orders/o1/notes');
    expect(body, {
      'body': 'Giao sáng thứ bảy',
      'mentions': ['p2'],
    });
    expect(s.keys.single, isNotEmpty);
    expect(find.textContaining('Phạm Hà: không xem được'), findsOneWidget);
    expect(inKey('order-notes', 'Giao sáng thứ bảy'), findsOneWidget);
    expect(
      t.widget<TextField>(key('order-note-text')).controller!.text,
      isEmpty,
    );
  });

  testWidgets('gửi lỗi: giữ nguyên chữ đã gõ', (t) async {
    await pump(t, setUp: (s) => s.postStatus = 500);
    await t.enterText(key('order-note-text'), 'Giữ chữ này');
    await tap(t, key('order-note-send'));
    expect(
      t.widget<TextField>(key('order-note-text')).controller!.text,
      'Giữ chữ này',
    );
  });

  testWidgets('xoá ghi chú phải xác nhận', (t) async {
    final s = await pump(t, setUp: (s) => s.notes = [_note('n1', 'Nhầm đơn')]);
    await tap(t, key('order-note-remove-n1'));
    expect(find.text('Xoá ghi chú?'), findsOneWidget);
    await tap(t, find.text('Giữ lại'));
    expect(s.writes, isEmpty);
    await tap(t, key('order-note-remove-n1'));
    await tap(t, find.text('Xoá'));
    expect(s.writes.single.$1, 'DELETE /orders/o1/notes/n1');
  });

  testWidgets('trang cũ hơn nối lên trên', (t) async {
    await pump(
      t,
      setUp: (s) => s
        ..notes = [_note('n2', 'Mới')]
        ..older = [_note('n1', 'Cũ')],
    );
    await tap(t, key('order-notes-older'));
    expect(key('order-note-n1'), findsOneWidget);
    expect(key('order-notes-older'), findsNothing);
    expect(
      t.getTopLeft(key('order-note-n1')).dy,
      lessThan(t.getTopLeft(key('order-note-n2')).dy),
    );
  });

  testWidgets('đơn đã gộp: chỉ đọc', (t) async {
    await pump(
      t,
      setUp: (s) => s
        ..order['status'] = 'merged'
        ..notes = [_note('n1', 'Ghi chú cũ')],
    );
    expect(key('order-note-n1'), findsOneWidget);
    expect(key('order-note-text'), findsNothing);
  });

  testWidgets('giá vốn đổi: lợi nhuận sau, số trước gạch ngang', (t) async {
    await pump(
      t,
      setUp: (s) => s.order['cost_changes'] = [
        {
          'at': '2026-12-14T03:00:00Z',
          'lot_code': 'EP 61',
          'profit_before': 52400000,
          'profit_after': 49100000,
        },
      ],
    );
    expect(inKey('order-cost-changes', 'Tính lại 14/12/2026'), findsOneWidget);
    expect(inKey('order-cost-changes', '49.100.000'), findsOneWidget);
    final before = t.widget<Text>(inKey('order-cost-changes', '52.400.000'));
    expect(before.style?.decoration, TextDecoration.lineThrough);
  });

  testWidgets('không được xem giá vốn: API không gửi lợi nhuận, ẩn cả nhóm', (
    t,
  ) async {
    await pump(
      t,
      setUp: (s) => s.order['cost_changes'] = [
        {'at': '2026-12-14T03:00:00Z', 'lot_code': 'EP 61'},
      ],
    );
    expect(key('order-cost-changes'), findsNothing);
  });
}

class _Server {
  final order = <String, dynamic>{
    'id': 'o1',
    'code': 'DH-2412',
    'customer_name': 'Nguyễn Hà',
    'status': 'processing',
    'value': 100000000,
    'total': 100000000,
    'paid': 0,
  };
  List<Map<String, dynamic>> notes = [];
  List<Map<String, dynamic>>? older;
  List<Map<String, String>> skipped = [];
  int postStatus = 201;
  final writes = <(String, Object?)>[];
  final keys = <Object?>[];

  late final Dio dio = Dio(BaseOptions(baseUrl: 'http://t'))
    ..httpClientAdapter = _Adapter(_reply);

  (int, Object) _reply(RequestOptions o) {
    final path = o.path.replaceFirst('/api/v1', '');
    if (o.method != 'GET') writes.add(('${o.method} $path', o.data));
    if (o.method == 'POST') {
      if (postStatus >= 400) return (postStatus, {'success': false});
      keys.add(o.headers['Idempotency-Key']);
      final row = _note('moi', '${(o.data as Map)['body']}');
      notes = [row, ...notes];
      return (201, {'success': true, 'data': row, 'skipped_mentions': skipped});
    }
    return (
      200,
      switch (path) {
        '/orders/o1' => {'success': true, 'data': order},
        '/orders/o1/units' => {
          'success': true,
          'data': {'units': <Object>[]},
        },
        '/orders/o1/notes' => {
          'success': true,
          'data': o.queryParameters['cursor'] == null ? notes : older,
          'next_cursor': o.queryParameters['cursor'] == null && older != null
              ? 'c1'
              : null,
        },
        '/orders/o1/note-people' => {
          'success': true,
          'data': [
            {'id': 'p1', 'name': 'Lê Bảo'},
            {'id': 'p2', 'name': 'Phạm Hà'},
          ],
        },
        _ => {'success': true, 'data': <Object>[]},
      },
    );
  }
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.reply);

  final (int, Object) Function(RequestOptions) reply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, body) = reply(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
