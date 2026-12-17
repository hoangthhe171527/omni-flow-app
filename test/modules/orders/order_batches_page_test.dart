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

/// Màn đơn chia đợt giao (Bản Chính đợt 3, artifact A1) trên phản hồi thật của
/// `GET /orders/{id}`: nhóm từng đợt, nút đáy, tấm chia đợt, bỏ giao, chứng từ.
Map<String, dynamic> _order() => {
  'id': 'o1',
  'code': 'DH-2412',
  'customer_name': 'Nguyễn Hà',
  'status': 'processing',
  'value': 100000000,
  'vat_amount': 8000000,
  'total': 108000000,
  'paid': 43200000,
  'pay_status': 'partial',
  'deliver_on': '2026-12-12',
  'metadata': {'note': 'Giao giờ hành chính'},
  'lines': [
    _line('l1', 'YAMAHA U1H', 'unit', 40000000, 1, deliveredOn: '2026-12-10'),
    _line('l2', 'Ghế đàn', 'sku', 1000000, 2, qty: 20),
    _line('l3', 'KAWAI K-300', 'lot', 40000000, 3),
  ],
  'batches': [
    {
      'no': 1,
      'due_on': '2026-12-10',
      'delivered_on': '2026-12-10',
      'doc_code': 'XK-0098',
      'total': 43200000,
      'paid': 43200000,
      'due': 0,
      'can_deliver': false,
      'blocked_reason': 'delivered',
    },
    {
      'no': 2,
      'due_on': '2026-12-12',
      'total': 21600000,
      'due': 21600000,
      'can_deliver': true,
    },
    {
      'no': 3,
      'due_on': '2026-12-26',
      'total': 43200000,
      'due': 43200000,
      'can_deliver': false,
      'blocked_reason': 'lines_pending',
    },
  ],
  'pending_lines': [
    {'line_id': 'l3', 'kind': 'lot', 'name': 'KAWAI K-300', 'qty': 1},
  ],
  'prints': {
    'invoice': {'count': 2},
  },
};

Map<String, dynamic> _line(
  String id,
  String name,
  String kind,
  int price,
  int? batchNo, {
  num qty = 1,
  String? deliveredOn,
}) => {
  'id': id,
  'name': name,
  'kind': kind,
  'quantity': qty,
  'unit_price': price,
  'batch_no': batchNo,
  'delivered_on': deliveredOn,
  if (kind == 'unit') 'unit_id': 'U1',
};

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Server> pump(
    WidgetTester t,
    Map<String, dynamic> order, {
    Set<String> perms = const {'orders.write', 'orders.read.all'},
  }) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = _Server(order);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          ordersApiProvider.overrideWithValue(OrdersApi(ApiClient(s.dio))),
          inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
          orderMoneyAccountsProvider.overrideWith((ref) async => const []),
          inventoryPermsProvider.overrideWithValue(
            const InventoryPerms(read: true, reserve: true),
          ),
          inventoryTodayProvider.overrideWithValue(DateTime(2026, 12, 15, 9)),
          accessProvider.overrideWithValue(AccessPolicy(perms)),
        ],
        child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
      ),
    );
    await t.pumpAndSettle();
    return s;
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  Finder inKey(String k, String text) =>
      find.descendant(of: key(k), matching: find.text(text));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('mỗi đợt một nhóm: hàng, tiền gồm VAT, trạng thái', (t) async {
    await pump(t, _order());
    expect(key('order-batch-progress'), findsOneWidget);
    expect(find.textContaining('đã giao 1/3 đợt'), findsWidgets);

    expect(inKey('order-batch-1', 'Đã giao'), findsOneWidget);
    expect(inKey('order-batch-1', 'XK-0098'), findsOneWidget);
    expect(inKey('order-batch-1', '10/12/2026'), findsOneWidget);
    expect(key('order-batch-due-1'), findsNothing);

    expect(inKey('order-batch-2', 'Trễ 3 ngày'), findsOneWidget);
    expect(inKey('order-batch-2', '20 × 1.000.000 ₫'), findsOneWidget);
    expect(inKey('order-batch-due-2', '21.600.000 ₫'), findsOneWidget);

    expect(inKey('order-batch-3', 'Chờ lô về'), findsOneWidget);
    expect(key('order-batch-deliver-3'), findsNothing);

    // Hàng xếp theo đợt, không lặp ở các nhóm theo trạng thái cây.
    for (final name in ['YAMAHA U1H', 'Ghế đàn', 'KAWAI K-300']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(key('order-group-delivered'), findsNothing);
    expect(key('order-group-pending'), findsNothing);

    // Nút đáy là đợt giao được đầu tiên.
    expect(
      find.descendant(of: key('order-dock'), matching: find.text('Giao đợt 2')),
      findsOneWidget,
    );
  });

  testWidgets('VAT nằm trong số còn phải thu của đơn', (t) async {
    await pump(t, _order());
    expect(find.textContaining('64.800.000 ₫'), findsWidgets);
    expect(find.textContaining('56.800.000 ₫'), findsNothing);
  });

  testWidgets('người chỉ xem: không giao, không bỏ giao, không chia đợt', (
    t,
  ) async {
    await pump(t, _order(), perms: const {'orders.read.all'});
    for (final k in [
      'order-dock',
      'order-batch-deliver-2',
      'order-batch-undeliver-1',
      'order-batches-edit',
    ]) {
      expect(key(k), findsNothing, reason: k);
    }
    expect(key('order-batch-doc-1'), findsOneWidget);
  });

  testWidgets('bỏ giao đợt gần nhất: hỏi một bước rồi gửi', (t) async {
    final s = await pump(t, _order());
    expect(key('order-batch-undeliver-2'), findsNothing);
    await tap(t, key('order-batch-undeliver-1'));
    expect(find.text('Bỏ giao đợt 1?'), findsOneWidget);
    expect(find.textContaining('Phiếu xuất XK-0098 bị huỷ.'), findsOneWidget);
    expect(s.writes, isEmpty);
    await tap(t, find.text('Bỏ giao'));
    expect(s.writes.single.$1, 'POST /orders/o1/batches/1/undeliver');
    expect(find.text('Đã bỏ giao đợt 1.'), findsOneWidget);
  });

  testWidgets('sửa đợt: món đã giao chỉ đọc, gửi đủ ba đợt với số cũ', (
    t,
  ) async {
    final s = await pump(t, _order());
    await tap(t, key('order-batches-edit'));
    expect(key('batches-move-l1-2'), findsNothing);
    // Đã giao một đợt: không còn "Giao một lần".
    expect(key('batches-once'), findsNothing);
    expect(inKey('batches-money', '21.600.000 ₫'), findsOneWidget);

    // Tách một cái ghế sang đợt 3.
    await tap(t, key('batches-split-l2'));
    await tap(t, key('batches-save'));
    final (path, body) = s.writes.single;
    expect(path, 'PUT /orders/o1/batches');
    expect((body! as Map)['batches'], [
      {
        'no': 1,
        'due_on': '2026-12-10',
        'lines': [
          {'line_id': 'l1'},
        ],
      },
      {
        'no': 2,
        'due_on': '2026-12-12',
        'lines': [
          {'line_id': 'l2', 'qty': 19},
        ],
      },
      {
        'no': 3,
        'due_on': '2026-12-26',
        'lines': [
          {'line_id': 'l2', 'qty': 1},
          {'line_id': 'l3'},
        ],
      },
    ]);
    expect(find.text('Đã lưu 3 đợt giao.'), findsOneWidget);
  });

  testWidgets('máy chủ từ chối chia đợt: câu của máy chủ, tấm ở lại', (
    t,
  ) async {
    final s = await pump(t, _order())
      ..reject = 'Đợt 2 vừa được giao, mở lại đơn để sửa.';
    await tap(t, key('order-batches-edit'));
    await tap(t, key('batches-save'));
    expect(s.writes, hasLength(1));
    expect(find.text(s.reject!), findsOneWidget);
    expect(key('batches-save'), findsOneWidget);
  });

  testWidgets('đơn chưa chia: đợt trống thì báo và khoá nút lưu', (t) async {
    final o = _order()
      ..['batches'] = <Object>[]
      ..remove('pending_lines');
    o['lines'] = [
      _line('l1', 'YAMAHA U1H', 'unit', 40000000, null),
      _line('l2', 'Ghế đàn', 'sku', 1000000, null, qty: 2),
    ];
    final s = await pump(t, o);
    expect(key('order-batch-progress'), findsNothing);
    expect(
      find.descendant(of: key('order-dock'), matching: find.text('Đã giao')),
      findsOneWidget,
    );
    await tap(t, key('order-batches-edit'));
    FilledButton save() => t.widget<FilledButton>(key('batches-save'));
    expect(save().onPressed, isNotNull);
    await tap(t, key('batches-move-l2-1'));
    expect(inKey('batches-error', 'Đợt 2 chưa có món nào.'), findsOneWidget);
    expect(save().onPressed, isNull);
    await tap(t, key('batches-move-l1-2'));
    expect(key('batches-error'), findsNothing);
    await tap(t, key('batches-save'));
    expect(find.text('Đã lưu 2 đợt giao.'), findsOneWidget);
    expect(s.writes, hasLength(1));
  });

  testWidgets('bỏ chia đợt khi chưa giao đợt nào: gửi danh sách rỗng', (
    t,
  ) async {
    final o = _order();
    final first = (o['batches'] as List).first as Map;
    first
      ..remove('delivered_on')
      ..remove('doc_code')
      ..remove('blocked_reason')
      ..['can_deliver'] = true;
    ((o['lines'] as List).first as Map).remove('delivered_on');
    final s = await pump(t, o);
    await tap(t, key('order-batches-edit'));
    await tap(t, key('batches-once'));
    final (path, body) = s.writes.single;
    expect(path, 'PUT /orders/o1/batches');
    expect(body, {'batches': isEmpty});
    expect(find.text('Đơn giao một lần.'), findsOneWidget);
  });

  testWidgets('chứng từ: mỗi đợt một phiếu, số lần in; không bảo hành → khoá', (
    t,
  ) async {
    await pump(t, _order(), perms: const {'orders.read.all'});
    await tap(t, key('order-more'));
    await tap(t, key('order-print'));
    expect(inKey('order-doc-invoice', 'Đã in 2 lần'), findsOneWidget);
    expect(
      inKey('order-doc-delivery-1', 'XK-0098 · giao 10/12/2026'),
      findsOneWidget,
    );
    expect(inKey('order-doc-delivery-3', 'Hẹn 26/12/2026'), findsOneWidget);
    expect(key('order-doc-delivery'), findsNothing);
    expect(
      inKey('order-doc-warranty', 'Không có món nào được bảo hành'),
      findsOneWidget,
    );
  });
}

/// API giả: trả đơn cho mọi `GET`, ghi lại lệnh ghi, [reject] = 422.
class _Server implements HttpClientAdapter {
  _Server(this.order);

  final Map<String, dynamic> order;
  String? reject;
  final writes = <(String, Object?)>[];

  Dio get dio =>
      Dio(BaseOptions(baseUrl: 'http://api.test'))..httpClientAdapter = this;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final write = options.method != 'GET';
    if (write) writes.add(('${options.method} $path', options.data));
    final failed = write && reject != null;
    final Object data = path.endsWith('/units')
        ? {
            'units': [
              {'id': 'U1', 'label': 'YAMAHA U1H', 'bucket': 'delivered'},
            ],
          }
        : order;
    return ResponseBody.fromString(
      jsonEncode(
        failed
            ? {
                'success': false,
                'message': reject,
                'errors': {
                  'batches': [reject],
                },
              }
            : {'success': true, 'data': data},
      ),
      failed ? 422 : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
