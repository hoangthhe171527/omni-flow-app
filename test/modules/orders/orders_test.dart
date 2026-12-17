import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/modules/orders/presentation/orders_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/pick_order_units_sheet.dart';
import 'package:omni_app/modules/orders/presentation/widgets/record_payment_sheet.dart';

import '../inventory/fake_inventory_api.dart';

/// Danh sách đơn, ghi thu, chọn đàn tạo đơn (bản mẫu NWUQNP).
class _OrdersApi extends OrdersApi {
  _OrdersApi(this.rows) : super(ApiClient(Dio()));
  final List<OrderRow> rows;
  final payments = <Map<String, Object?>>[];

  /// Đặt trước lượt ghi thu: lỗi ném ra, hoặc chờ để thử bấm hai lần.
  Object? payError;
  Completer<void>? payGate;
  final orderCalls = <Map<String, String?>>[];
  final updates = <Map<String, Object?>>[];

  @override
  Future<Paged<OrderRow>> listOrders({
    String? search,
    String? group,
    String? payStatus,
    DateTime? closedFrom,
    DateTime? closedTo,
    int page = 1,
    int perPage = 50,
  }) async {
    orderCalls.add({
      'search': search,
      'group': group,
      'pay_status': payStatus,
      'closed_from': closedFrom?.toIso8601String().substring(0, 10),
      'closed_to': closedTo?.toIso8601String().substring(0, 10),
      'page': '$page',
    });
    final start = (page - 1) * perPage;
    final slice = rows.skip(start).take(perPage).toList();
    final last = rows.isEmpty ? 1 : (rows.length + perPage - 1) ~/ perPage;
    return Paged(
      items: slice,
      pagination: ApiPagination(
        currentPage: page,
        lastPage: last,
        perPage: perPage,
        total: rows.length,
      ),
    );
  }

  @override
  Future<OrderTabCounts> tabCounts({
    String? payStatus,
    DateTime? closedFrom,
    DateTime? closedTo,
  }) async => {
    ...const {
      OrderListFilter.live: 8,
      OrderListFilter.ship: 3,
      OrderListFilter.owe: 2,
    },
    OrderListFilter.wait: rows.where((o) => o.waiting).length,
  };

  @override
  Future<void> update(
    String orderId, {
    OrderStatus? status,
    OrderSettlement? settlement,
    DateTime? deliverOn,
    bool clearDeliverOn = false,
    DateTime? holdUntil,
  }) async {
    updates.add({
      'order': orderId,
      'status': ?status?.wire,
      'settlement': ?settlement?.toJson(),
      'deliver_on': ?deliverOn,
    });
  }

  @override
  Future<void> recordPayment(
    String orderId, {
    required int amount,
    required DateTime paidAt,
    required PaymentMethod method,
    String? accountId,
    String? note,
  }) async {
    payments.add({
      'order': orderId,
      'amount': amount,
      'paid_at': paidAt,
      'method': method.wire,
      'account_id': ?accountId,
    });
    await payGate?.future;
    if (payError case final e?) throw e;
  }
}

OrderRow _row(String id, Map<String, dynamic> x) =>
    OrderRow.fromJson({'id': id, 'code': 'DH-$id', ...x});

final _today = DateTime(2026, 11, 12);

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('OrderRow', () {
    test('còn phải thu: đơn huỷ / đã thu đủ = 0', () {
      expect(_row('1', {'value': 100, 'paid': 40}).remaining, 60);
      expect(_row('2', {'value': 100, 'paid': 100}).remaining, 0);
      expect(
        _row('3', {'value': 100, 'paid': 0, 'status': 'cancelled'}).remaining,
        0,
      );
      expect(_row('4', {'pay_status': 'lạ'}).payStatus, OrderPayStatus.unpaid);
    });

    test(
      'trạng thái một trục (API #184): cũ awaiting/partial → Đã xác nhận',
      () {
        OrderStatus st(Object? raw) => _row('s', {'status': raw}).status;
        expect(st('new'), OrderStatus.newOrder);
        expect(st('pending'), OrderStatus.newOrder);
        expect(st(null), OrderStatus.newOrder);
        expect(st('processing'), OrderStatus.processing);
        expect(st('awaiting'), OrderStatus.processing);
        expect(st('partial'), OrderStatus.processing);
        expect(st('delivered').label, 'Đã giao');
        expect(st('completed').label, 'Hoàn tất');
        expect(st('cancelled').label, 'Đã huỷ');
        expect(st('awaiting').label, 'Đã xác nhận');
        // Không bao giờ ghi awaiting/partial (API trả 422).
        expect(
          OrderStatus.values.map((s) => s.wire),
          everyElement(
            isIn([
              'new',
              'processing',
              'delivered',
              'completed',
              'cancelled',
              'merged',
            ]),
          ),
        );
        expect(OrderStatus.processing.open, isTrue);
        expect(OrderStatus.delivered.open, isFalse);
        expect(OrderStatus.delivered.shipped, isTrue);
        expect(OrderStatus.cancelled.open, isFalse);
        // Đã gộp (Bản Chính 16/12): đơn chết, không rơi về "Chờ duyệt".
        expect(st('merged').label, 'Đã gộp');
        expect(OrderStatus.merged.open, isFalse);
        expect(OrderStatus.merged.dead, isTrue);
        expect(
          _row('m', {'value': 100, 'paid': 0, 'status': 'merged'}).remaining,
          0,
        );
      },
    );

    test('sổ thu đọc hình thức; hình thức lạ → Khác', () {
      final p = OrderPayment.fromJson(const {
        'id': 'p',
        'amount': 5000000,
        'paid_at': '2026-11-09T03:00:00Z',
        'method': 'cash',
      });
      expect(p.method, PaymentMethod.cash);
      expect(
        OrderPayment.fromJson(const {'id': 'x', 'method': 'zalo'}).method,
        PaymentMethod.other,
      );
    });
  });

  test('chọn đàn tạo đơn: chỉ cây trong kho, chưa vào đơn, chưa bán', () {
    InventoryUnit u({
      UnitPlace place = UnitPlace.inStock,
      UnitSale sale = UnitSale.available,
      String? orderId,
    }) => InventoryUnit(
      id: 'u',
      lotId: 'l',
      maker: 'YAMAHA',
      model: 'U3H',
      place: place,
      sale: sale,
      orderId: orderId,
    );
    expect(pickableForOrder(u()), isTrue);
    expect(pickableForOrder(u(sale: UnitSale.reserved)), isTrue);
    expect(pickableForOrder(u(sale: UnitSale.sold)), isFalse);
    expect(pickableForOrder(u(orderId: 'o1')), isFalse);
    expect(pickableForOrder(u(place: UnitPlace.incoming)), isFalse);
  });

  Future<_OrdersApi> pumpList(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = _OrdersApi([
      _row('A', {
        'customer_name': 'Phạm Minh Đức',
        'product': '5 cây',
        'status': 'processing',
        'value': 303500000,
        'paid': 100000000,
        'pay_status': 'partial',
        'created_at': '2026-11-12T03:00:00Z',
      }),
      _row('B', {
        'customer_name': 'Lê Thu Hà',
        'status': 'processing',
        'value': 58000000,
        'paid': 58000000,
        'pay_status': 'paid',
        'created_at': '2026-11-12T02:00:00Z',
      }),
      _row('C', {
        'customer_name': 'Nguyễn Hoàng Long',
        'value': 58000000,
        'paid': 0,
        'pay_status': 'unpaid',
        'created_at': '2026-10-20T03:00:00Z',
        'flags': [
          {'code': 'below_floor', 'line_name': 'KAWAI BL-71'},
        ],
      }),
    ]);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          ordersApiProvider.overrideWithValue(api),
          inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
          inventoryPermsProvider.overrideWithValue(
            const InventoryPerms(read: true),
          ),
          inventoryTodayProvider.overrideWithValue(_today),
        ],
        child: const MaterialApp(home: OrdersPage()),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  testWidgets('danh sách: tab do máy chủ lọc và đếm, gom theo ngày', (t) async {
    final api = await pumpList(t);
    expect(api.orderCalls.single['group'], 'live');
    // Số đếm vẽ riêng cạnh nhãn; trình đọc màn hình nghe "Tất cả, 8".
    expect(find.bySemanticsLabel('Tất cả, 8'), findsOneWidget);
    expect(find.bySemanticsLabel('Chờ duyệt, 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Cần giao, 3'), findsOneWidget);
    expect(find.text('HÔM NAY'), findsOneWidget);
    expect(find.text('20/10/2026'), findsOneWidget);

    expect(find.text('DH-A · 5 cây\nCòn thu 203.500.000 ₫'), findsOneWidget);
    expect(find.text('DH-B'), findsOneWidget);
    // Đơn chờ duyệt: cảnh báo thay cho "Còn thu".
    expect(find.text('DH-C\nDưới giá sàn'), findsOneWidget);

    await t.tap(find.text('Chờ duyệt').first);
    await t.pumpAndSettle();
    expect(api.orderCalls.last['group'], 'wait');
  });

  testWidgets('tấm lọc: thanh toán + ngày chốt gửi lên máy chủ, bỏ được', (
    t,
  ) async {
    final api = await pumpList(t);
    await t.tap(find.byKey(const ValueKey('orders-filter-open')));
    await t.pumpAndSettle();
    await t.tap(find.text('Thu một phần'));
    await t.tap(find.text('Tháng trước'));
    await t.pumpAndSettle();
    await t.tap(find.text('Áp dụng'));
    await t.pumpAndSettle();
    expect(api.orderCalls.last, {
      'search': null,
      'group': 'live',
      'pay_status': 'partial',
      'closed_from': '2026-10-01',
      'closed_to': '2026-10-31',
      'page': '1',
    });

    await t.tap(find.byKey(const ValueKey('orders-active-when')));
    await t.pumpAndSettle();
    expect(api.orderCalls.last['closed_from'], isNull);
    expect(api.orderCalls.last['pay_status'], 'partial');
  });

  testWidgets('không có quyền bán: không có nút tạo đơn', (t) async {
    await pumpList(t);
    expect(find.byTooltip('Tạo đơn'), findsNothing);
  });

  testWidgets('ghi thu: mặc định thu đủ, đổi hình thức, gửi đúng', (t) async {
    t.view.physicalSize = const Size(390, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = _OrdersApi(const []);
    bool? done;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          ordersApiProvider.overrideWithValue(api),
          inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
          inventoryTodayProvider.overrideWithValue(_today),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => done = await openRecordPaymentSheet(
                  context,
                  orderId: 'o1',
                  orderCode: 'DH-2611-014',
                  remaining: 203500000,
                ),
                child: const Text('mở'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();

    expect(find.text('203.500.000 ₫'), findsOneWidget);
    expect(find.text('Hôm nay, 12/11'), findsOneWidget);
    await t.tap(find.text('Tiền mặt'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('pay-save')));
    await t.pumpAndSettle();

    expect(done, isTrue);
    expect(api.payments.single, {
      'order': 'o1',
      'amount': 203500000,
      'paid_at': _today,
      'method': 'cash',
    });
  });

  group('ghi thu · tài khoản nhận (Sổ quỹ APP-1)', () {
    const tm = MoneyAccount(id: 'tm', name: 'Tiền mặt quầy');
    const vcb = MoneyAccount(id: 'vcb', name: 'VCB công ty');

    Future<({_OrdersApi api, bool? Function() done})> open(
      WidgetTester t, {
      FakeInventoryApi? inventory,
      _OrdersApi? orders,
    }) async {
      t.view.physicalSize = const Size(390, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final api = orders ?? _OrdersApi(const []);
      bool? done;
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            ordersApiProvider.overrideWithValue(api),
            inventoryApiProvider.overrideWithValue(
              inventory ?? FakeInventoryApi(accounts: const [tm, vcb]),
            ),
            inventoryTodayProvider.overrideWithValue(_today),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async => done = await openRecordPaymentSheet(
                    context,
                    orderId: 'o1',
                    orderCode: 'DH-2611-014',
                    remaining: 12500000,
                  ),
                  child: const Text('mở'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      return (api: api, done: () => done);
    }

    FilledButton saveButton(WidgetTester t) =>
        t.widget<FilledButton>(find.byKey(const ValueKey('pay-save')));

    testWidgets('nhiều tài khoản: bắt buộc chọn, gửi account_id', (t) async {
      final r = await open(t);
      expect(find.text('Tài khoản nhận'), findsOneWidget);
      expect(saveButton(t).onPressed, isNull);

      await t.tap(find.byKey(const ValueKey('pay-account')));
      await t.pumpAndSettle();
      await t.tap(find.text('VCB công ty'));
      await t.pumpAndSettle();
      expect(find.text('VCB công ty'), findsOneWidget);
      expect(find.text('Ghi thu · 12.500.000 ₫'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('pay-save')));
      await t.pumpAndSettle();

      expect(r.done(), isTrue);
      expect(r.api.payments.single['account_id'], 'vcb');
      expect(r.api.payments.single['amount'], 12500000);
    });

    testWidgets('một tài khoản: chọn sẵn', (t) async {
      final r = await open(t, inventory: FakeInventoryApi(accounts: [tm]));
      expect(find.text('Tiền mặt quầy'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('pay-save')));
      await t.pumpAndSettle();
      expect(r.api.payments.single['account_id'], 'tm');
    });

    testWidgets('không quyền xem tài khoản (403): ẩn dòng, ghi không kèm', (
      t,
    ) async {
      final r = await open(t, inventory: _DeniedAccounts());
      expect(find.byKey(const ValueKey('pay-account')), findsNothing);
      await t.tap(find.byKey(const ValueKey('pay-save')));
      await t.pumpAndSettle();
      expect(r.done(), isTrue);
      expect(r.api.payments.single.containsKey('account_id'), isFalse);
    });

    testWidgets('cờ so_quy tắt / công ty chưa có tài khoản: như cũ', (t) async {
      // Cờ `so_quy` chỉ chặn /finance/cash; ghi thu đơn không đọc cờ (như
      // web). Danh sách rỗng → không có dòng, không bắt buộc.
      final r = await open(t, inventory: FakeInventoryApi());
      expect(find.byKey(const ValueKey('pay-account')), findsNothing);
      expect(saveButton(t).onPressed, isNotNull);
      await t.tap(find.byKey(const ValueKey('pay-save')));
      await t.pumpAndSettle();
      expect(r.api.payments.single.containsKey('account_id'), isFalse);
    });

    testWidgets('đang tải danh sách tài khoản: chưa cho ghi', (t) async {
      final slow = _SlowAccounts();
      await open(t, inventory: slow);
      expect(saveButton(t).onPressed, isNull);
      slow.gate.complete([tm]);
      await t.pumpAndSettle();
      expect(saveButton(t).onPressed, isNotNull);
    });

    testWidgets('tháng đã khoá sổ (422): báo câu của server, ở lại tấm', (
      t,
    ) async {
      final api = _OrdersApi(const [])
        ..payError = const ValidationException(
          'Sổ đã khóa đến hết tháng 11/2026.',
          errors: {
            'paid_at': ['Sổ đã khóa đến hết tháng 11/2026.'],
          },
        );
      final r = await open(
        t,
        orders: api,
        inventory: FakeInventoryApi(accounts: [tm]),
      );
      await t.tap(find.byKey(const ValueKey('pay-save')));
      await t.pumpAndSettle();
      expect(find.text('Sổ đã khóa đến hết tháng 11/2026.'), findsOneWidget);
      expect(r.done(), isNull);
      expect(find.byKey(const ValueKey('pay-save')), findsOneWidget);
      expect(saveButton(t).onPressed, isNotNull);
    });

    testWidgets('bấm hai lần: chỉ một đợt thu', (t) async {
      final api = _OrdersApi(const [])..payGate = Completer<void>();
      final r = await open(
        t,
        orders: api,
        inventory: FakeInventoryApi(accounts: [tm]),
      );
      final save = find.byKey(const ValueKey('pay-save'));
      await t.tap(save);
      await t.tap(save, warnIfMissed: false);
      await t.pump();
      expect(saveButton(t).onPressed, isNull);
      api.payGate!.complete();
      await t.pumpAndSettle();
      expect(api.payments, hasLength(1));
      expect(r.done(), isTrue);
    });
  });

  test('đợt hoàn khi khách trả hàng: âm, chỉ đọc, không chọn được', () {
    final p = OrderPayment.fromJson(const {
      'id': 'r1',
      'amount': -5000000,
      'paid_at': '2026-11-20T03:00:00Z',
      'method': 'return_refund',
      'source': {'type': 'kho_return', 'id': 'd1', 'code': 'TH-0012'},
    });
    expect(p.method, PaymentMethod.returnRefund);
    expect(p.method.label, 'Hoàn tiền');
    expect(p.sourceCode, 'TH-0012');
    expect(p.fromKho, isTrue);
    expect(
      PaymentMethod.recordable,
      isNot(contains(PaymentMethod.returnRefund)),
    );
  });

  test('chi tiết đơn: còn phải thu, đơn huỷ', () {
    const d = OrderUnits(
      code: 'DH',
      customerName: 'A',
      units: [],
      value: 300,
      paid: 100,
    );
    expect(d.remaining, 200);
  });

  Future<void> pumpDetail(WidgetTester t, Set<String> perms) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final d = OrderUnits(
      code: 'DH-2611-014',
      customerName: 'Phạm Minh Đức',
      value: 303500000,
      paid: 100000000,
      units: const [],
      payments: [
        OrderPayment.fromJson(const {
          'id': 'p1',
          'amount': 50000000,
          'paid_at': '2026-11-05T03:00:00Z',
          'method': 'transfer',
          'note': 'Cọc',
        }),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          orderUnitsProvider('o1').overrideWith((ref) async => d),
          accessProvider.overrideWithValue(AccessPolicy(perms)),
          ordersApiProvider.overrideWithValue(_OrdersApi(const [])),
          inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
          inventoryTodayProvider.overrideWithValue(_today),
        ],
        child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('chi tiết đơn: sổ thu, chạm "còn …" mở Ghi thu', (t) async {
    await pumpDetail(t, {'orders.write'});
    expect(find.text('Đã thu'), findsWidgets);
    expect(find.text('50.000.000 ₫'), findsOneWidget);
    expect(find.text('05/11/2026 · Chuyển khoản · Cọc'), findsOneWidget);
    expect(find.text('303.500.000 ₫'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('order-due')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('pay-save')), findsOneWidget);
  });

  testWidgets('chi tiết đơn: không quyền ghi đơn → không có Ghi thu', (
    t,
  ) async {
    await pumpDetail(t, const {});
    expect(find.byKey(const ValueKey('order-due')), findsNothing);
    expect(find.byKey(const ValueKey('order-pay-add')), findsNothing);
  });

  group('phân trang (sửa 27/11/2026: trước chỉ có 100 đơn mới nhất)', () {
    // 120 đơn mới nhất trước.
    final many = [
      for (var i = 1; i <= 120; i++)
        _row('$i', {
          'customer_name': 'Khách $i',
          'value': 1000,
          'paid': 1000,
          'created_at': '2026-11-11T03:00:00Z',
        }),
    ];

    ProviderContainer containerFor(OrdersApi api) {
      final c = ProviderContainer(
        overrides: [
          ordersApiProvider.overrideWithValue(api),
          inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
          inventoryPermsProvider.overrideWithValue(
            const InventoryPerms(read: true),
          ),
          inventoryTodayProvider.overrideWithValue(_today),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('Tất cả: trang 50 đơn, tải thêm tới hết', () async {
      final api = _OrdersApi(many);
      final c = containerFor(api);
      const q = (filter: OrderListFilter.live, q: '', pay: null, when: null);
      final sub = c.listen(ordersListProvider(q), (_, _) {});
      addTearDown(sub.close);

      var s = await c.read(ordersListProvider(q).future);
      expect(s.rows, hasLength(50));
      expect(s.hasMore, isTrue);

      await c.read(ordersListProvider(q).notifier).loadMore();
      s = c.read(ordersListProvider(q)).requireValue;
      expect(s.rows, hasLength(100));

      await c.read(ordersListProvider(q).notifier).loadMore();
      s = c.read(ordersListProvider(q)).requireValue;
      expect(s.rows, hasLength(120));
      expect(s.hasMore, isFalse);
      expect(s.rows.last.id, '120');
      expect(api.orderCalls.map((e) => e['page']), ['1', '2', '3']);
    });

    test('tải thêm hỏng: giữ đơn cũ, đánh dấu để không tự gọi lại', () async {
      final api = _FlakyOrdersApi(many);
      final c = containerFor(api);
      const q = (filter: OrderListFilter.live, q: '', pay: null, when: null);
      final sub = c.listen(ordersListProvider(q), (_, _) {});
      addTearDown(sub.close);

      await c.read(ordersListProvider(q).future);
      await c.read(ordersListProvider(q).notifier).loadMore();
      final s = c.read(ordersListProvider(q)).requireValue;
      expect(s.rows, hasLength(50));
      expect(s.loadFailed, isTrue);
      expect(s.hasMore, isTrue);
    });
  });
}

/// Trang 2 trở đi hỏng mạng.
class _FlakyOrdersApi extends _OrdersApi {
  _FlakyOrdersApi(super.rows);

  @override
  Future<Paged<OrderRow>> listOrders({
    String? search,
    String? group,
    String? payStatus,
    DateTime? closedFrom,
    DateTime? closedTo,
    int page = 1,
    int perPage = 50,
  }) {
    if (page > 1) throw Exception('mất mạng');
    return super.listOrders(
      search: search,
      group: group,
      page: page,
      perPage: perPage,
    );
  }
}

/// `GET /orders/money-accounts` bị 403 (người ghi thu không có quyền xem).
class _DeniedAccounts extends FakeInventoryApi {
  @override
  Future<List<MoneyAccount>> orderMoneyAccounts() async =>
      throw const ForbiddenException('Bạn không có quyền.');
}

/// `GET /orders/money-accounts` chưa trả về.
class _SlowAccounts extends FakeInventoryApi {
  final gate = Completer<List<MoneyAccount>>();
  @override
  Future<List<MoneyAccount>> orderMoneyAccounts() => gate.future;
}
