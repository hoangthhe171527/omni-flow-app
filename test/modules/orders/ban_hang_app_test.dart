import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_format.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/sell_sheet.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/modules/orders/presentation/orders_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../inventory/fake_inventory_api.dart';

/// Bán hàng trên app (rà soát Kho/NK/Bán Đợt 4c; artifact Bán hàng Đợt 2 ›
/// App): danh sách theo bước đơn một trục, chi tiết có Chốt / Đã giao / Mở
/// lại / Huỷ (Hoàn · Giữ lại), tấm Bán Kho mới có cọc đủ + hẹn giao.
class _Api extends OrdersApi {
  _Api({this.rows = const []}) : super(ApiClient(Dio()));
  final List<OrderRow> rows;
  final updates = <Map<String, Object?>>[];

  @override
  Future<Paged<OrderRow>> listOrders({
    String? search,
    String? status,
    int page = 1,
    int perPage = 50,
  }) async => Paged(
    items: rows,
    pagination: ApiPagination(
      currentPage: 1,
      lastPage: 1,
      perPage: perPage,
      total: rows.length,
    ),
  );

  @override
  Future<OrdersDue> ordersDue() async =>
      (outstanding: 28500000.0, awaiting: 1, toDeliver: 2);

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
      'status': ?status?.wire,
      'settlement': ?settlement?.toJson(),
      'deliver_on': ?deliverOn,
      'hold_until': ?holdUntil,
    });
  }

  @override
  Future<void> deliver(String orderId, {required DateTime deliveredAt}) async {
    updates.add({
      'status': OrderStatus.delivered.wire,
      'delivered_at': InventoryFormat.isoDay(deliveredAt),
    });
  }
}

final _today = DateTime(2026, 12, 1);

OrderRow _row(String id, Map<String, dynamic> x) => OrderRow.fromJson({
  'id': id,
  'code': 'DH-$id',
  'created_at': '2026-11-30T03:00:00Z',
  ...x,
});

OrderUnits _order({
  OrderStatus status = OrderStatus.processing,
  double paid = 0,
  String bucket = 'ready',
}) => OrderUnits(
  code: 'DH-2412',
  customerName: 'Nguyễn Hà',
  status: status,
  value: 38500000,
  paid: paid,
  payStatus: paid <= 0 ? OrderPayStatus.unpaid : OrderPayStatus.partial,
  deliverOn: DateTime(2026, 12, 5),
  ownerName: 'Trần Minh',
  units: [
    OrderUnit.fromJson({
      'id': 'U1',
      'label': 'YAMAHA U1H',
      'serial': '5193284',
      'bucket': bucket,
      'location': 'Kho chính',
    }),
  ],
);

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('danh sách (artifact › Danh sách đơn)', () {
    Future<void> pumpList(WidgetTester t, _Api api) async {
      t.view.physicalSize = const Size(390, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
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
      // Hàng viên thuốc cuộn ngang: viên cuối có thể nằm ngoài 390.
      await t.ensureVisible(find.text('Tất cả'));
      await t.pumpAndSettle();
      await t.tap(find.text('Tất cả'));
      await t.pumpAndSettle();
    }

    testWidgets('bước đơn một trục, cây x/y, hẹn / giao, huỷ gạch không cộng', (
      t,
    ) async {
      final api = _Api(
        rows: [
          _row('2412', {
            'customer_name': 'Nguyễn Hà',
            'value': 38500000,
            'paid': 10000000,
            'pay_status': 'partial',
            'status': 'processing',
            'deliver_on': '2026-12-05',
            'units_progress': {'total': 1, 'done': 1, 'ready': true},
          }),
          _row('2411', {
            'customer_name': 'Trường Hoa Sen',
            'value': 46000000,
            'status': 'processing',
            'units_progress': {'total': 3, 'done': 1, 'ready': false},
          }),
          _row('2410', {
            'customer_name': 'Phạm Minh Đức',
            'value': 64500000,
            'paid': 64500000,
            'pay_status': 'paid',
            'status': 'completed',
            'delivered_on': '2026-11-28',
            'units_progress': {'total': 2, 'done': 2, 'ready': false},
          }),
          _row('2407', {
            'customer_name': 'Đỗ Quang Huy',
            'value': 28900000,
            'paid': 5000000,
            'status': 'cancelled',
            'cancel_settlement': {'action': 'keep', 'kept': 5000000},
          }),
        ],
      );
      await pumpList(t, api);

      expect(find.bySemanticsLabel('Cần thu, 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Cần giao, 2'), findsOneWidget);
      expect(find.text('Sẵn sàng giao'), findsOneWidget);
      expect(find.text('Đã chốt'), findsOneWidget);
      expect(find.text('DH-2412 · 1 cây · hẹn 05/12'), findsOneWidget);
      expect(find.text('DH-2411 · 1/3 cây'), findsOneWidget);
      // Hoàn tất: tổng + "Đã thu đủ", không nhãn bước.
      expect(find.text('DH-2410 · 2 cây · giao 28/11'), findsOneWidget);
      expect(find.text('Đã thu đủ'), findsOneWidget);
      expect(find.text('Hoàn tất'), findsNothing);
      // Huỷ giữ cọc: dòng phụ ghi số giữ lại; tổng nhóm không cộng đơn huỷ.
      expect(find.text('DH-2407 · giữ cọc 5.000.000 ₫'), findsOneWidget);
      expect(find.text('Đã huỷ'), findsOneWidget);
      // 28.500.000 + 46.000.000 + 64.500.000 (đơn huỷ 28.900.000 không cộng).
      expect(find.text('139.000.000 ₫'), findsOneWidget);
    });
  });

  group('chi tiết (artifact › Chi tiết đơn)', () {
    Future<_Api> pumpDetail(
      WidgetTester t,
      OrderUnits d, {
      Set<String> perms = const {'orders.write', 'orders.read.all'},
    }) async {
      t.view.physicalSize = const Size(390, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final api = _Api();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            orderUnitsProvider('o1').overrideWith((ref) async => d),
            ordersApiProvider.overrideWithValue(api),
            inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
            inventoryPermsProvider.overrideWithValue(
              const InventoryPerms(read: true),
            ),
            inventoryTodayProvider.overrideWithValue(_today),
            accessProvider.overrideWithValue(AccessPolicy(perms)),
            orderMoneyAccountsProvider.overrideWith(
              (ref) async => const [
                MoneyAccount(id: 'vcb', name: 'Vietcombank'),
              ],
            ),
          ],
          child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
        ),
      );
      await t.pumpAndSettle();
      return api;
    }

    Finder inStage(String s) => find.descendant(
      of: find.byKey(const ValueKey('order-stage')),
      matching: find.text(s),
    );

    testWidgets('Sẵn sàng giao: dòng trạng thái, nhóm Đơn, nút Đã giao', (
      t,
    ) async {
      final api = await pumpDetail(t, _order(paid: 10000000));
      expect(inStage('Sẵn sàng giao'), findsOneWidget);
      expect(find.text('Thu một phần'), findsOneWidget);
      expect(find.text('hẹn 05/12/2026'), findsOneWidget);
      expect(find.text('1/1 cây sẵn sàng'), findsOneWidget);
      expect(find.text('28.500.000 ₫'), findsOneWidget);
      expect(find.text('Trần Minh'), findsOneWidget);
      expect(find.byKey(const ValueKey('order-cancel')), findsOneWidget);

      // Sheet Giao hàng (KH-17): ngày giao mặc định hôm nay.
      await t.tap(find.byKey(const ValueKey('order-deliver')));
      await t.pumpAndSettle();
      expect(find.text('Giao hàng · xuất kho'), findsOneWidget);
      expect(find.text('Hôm nay, 01/12'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('deliver-save')));
      await t.pumpAndSettle();
      expect(api.updates.single, {
        'status': 'delivered',
        'delivered_at': '2026-12-01',
      });
    });

    testWidgets('Mới: nút Chốt đơn → processing', (t) async {
      final api = await pumpDetail(
        t,
        _order(status: OrderStatus.newOrder, bucket: 'not_in_shop'),
      );
      expect(inStage('Mới'), findsOneWidget);
      expect(find.byKey(const ValueKey('order-deliver')), findsNothing);
      await t.tap(find.byKey(const ValueKey('order-confirm')));
      await t.pumpAndSettle();
      expect(api.updates.single, {'status': 'processing'});
    });

    testWidgets('Đã giao: không nút đáy, không huỷ; ⋯ Mở lại → Đã chốt', (
      t,
    ) async {
      final api = await pumpDetail(
        t,
        _order(status: OrderStatus.delivered, bucket: 'delivered'),
      );
      expect(find.byKey(const ValueKey('order-dock')), findsNothing);
      expect(find.byKey(const ValueKey('order-cancel')), findsNothing);
      await t.tap(find.byKey(const ValueKey('order-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('order-reopen')));
      await t.pumpAndSettle();
      await t.tap(find.text('Mở lại · trả hàng về kho'));
      await t.pumpAndSettle();
      expect(api.updates.single, {'status': 'processing'});
    });

    testWidgets('không quyền ghi đơn: không nút đáy, ⋯ chỉ In, không huỷ', (
      t,
    ) async {
      await pumpDetail(t, _order(), perms: const {'orders.read.all'});
      expect(find.byKey(const ValueKey('order-dock')), findsNothing);
      expect(find.byKey(const ValueKey('order-cancel')), findsNothing);
      // In / chia sẻ (treo D): ai đọc được đơn cũng in được.
      await t.tap(find.byKey(const ValueKey('order-more')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('order-print')), findsOneWidget);
      expect(find.byKey(const ValueKey('order-split')), findsNothing);
      expect(find.byKey(const ValueKey('order-more-cancel')), findsNothing);
    });

    testWidgets('huỷ đơn chưa thu: hỏi một bước, không gửi settlement', (
      t,
    ) async {
      final api = await pumpDetail(t, _order());
      await t.tap(find.byKey(const ValueKey('order-cancel')));
      await t.pumpAndSettle();
      expect(find.text('Huỷ đơn DH-2412?'), findsOneWidget);
      await t.tap(find.text('Huỷ đơn').last);
      await t.pumpAndSettle();
      expect(api.updates.single, {'status': 'cancelled'});
    });

    testWidgets('huỷ đơn đã thu: Hoàn cần tài khoản, gửi phiếu chi', (t) async {
      final api = await pumpDetail(t, _order(paid: 10000000));
      await t.tap(find.byKey(const ValueKey('order-cancel')));
      await t.pumpAndSettle();
      expect(find.text('Huỷ đơn DH-2412'), findsOneWidget);
      expect(find.text('Huỷ đơn · hoàn 10.000.000 ₫'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('cancel-review')),
          matching: find.text('về Còn bán'),
        ),
        findsOneWidget,
      );
      FilledButton save() =>
          t.widget<FilledButton>(find.byKey(const ValueKey('cancel-save')));
      expect(save().onPressed, isNull);

      await t.tap(find.byKey(const ValueKey('cancel-account')));
      await t.pumpAndSettle();
      await t.tap(find.text('Vietcombank'));
      await t.pumpAndSettle();
      expect(save().onPressed, isNotNull);
      await t.tap(find.byKey(const ValueKey('cancel-save')));
      await t.pumpAndSettle();
      expect(api.updates.single, {
        'status': 'cancelled',
        'settlement': {
          'action': 'refund',
          'amount': 10000000,
          'money_account_id': 'vcb',
          'date': '2026-12-01',
        },
      });
    });

    testWidgets('huỷ đơn đã thu: Giữ lại cọc, không tài khoản', (t) async {
      final api = await pumpDetail(t, _order(paid: 10000000));
      await t.tap(find.byKey(const ValueKey('order-cancel')));
      await t.pumpAndSettle();
      await t.tap(find.text('Giữ lại cọc'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('cancel-account')), findsNothing);
      expect(find.byKey(const ValueKey('cancel-rv-kept')), findsOneWidget);
      await t.tap(find.text('Huỷ đơn · giữ 10.000.000 ₫'));
      await t.pumpAndSettle();
      expect(api.updates.single, {
        'status': 'cancelled',
        'settlement': {'action': 'keep', 'date': '2026-12-01'},
      });
    });
  });

  test(
    'settlement hoàn một phần: chỉ khoá của Hoàn, ghi chú bỏ khoảng trắng',
    () {
      final s = OrderSettlement(
        action: SettlementAction.refund,
        date: DateTime(2026, 12, 1),
        amount: 6000000,
        accountId: 'vcb',
        note: '  khách đổi ý ',
      );
      expect(s.toJson(), {
        'action': 'refund',
        'amount': 6000000,
        'money_account_id': 'vcb',
        'date': '2026-12-01',
        'note': 'khách đổi ý',
      });
      // Giữ lại: không gửi số hoàn / tài khoản dù có.
      expect(
        OrderSettlement(
          action: SettlementAction.keep,
          date: DateTime(2026, 12, 1),
          amount: 1,
          accountId: 'vcb',
        ).toJson(),
        {'action': 'keep', 'date': '2026-12-01'},
      );
    },
  );

  test('Cần giao gửi status=processing; app không có awaiting/partial', () {
    expect(OrderListFilter.values.map((f) => f.label), [
      'Cần thu',
      'Cần giao',
      'Tất cả',
    ]);
    expect(
      OrderStage.of(OrderStatus.processing, ready: true),
      OrderStage.ready,
    );
    expect(OrderStatus.values.map((s) => s.wire), isNot(contains('awaiting')));
    expect(OrderStatus.values.map((s) => s.wire), isNot(contains('partial')));
  });

  group('tấm Bán Kho mới (artifact › Bán / Đặt trước)', () {
    testWidgets('cọc đủ: số, ngày nhận, tài khoản, hình thức + hẹn giao', (
      t,
    ) async {
      t.view.physicalSize = const Size(390, 1800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      const unit = InventoryUnit(
        id: 's1',
        lotId: 'l61',
        maker: 'YAMAHA',
        model: 'U1H',
        serial: '5193284',
        listPrice: 38500000,
        place: UnitPlace.inStock,
      );
      const ha = InventoryCustomer(id: 'c1', name: 'Nguyễn Hà');
      final api = FakeInventoryApi(customers: [ha]);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            inventoryApiProvider.overrideWithValue(api),
            inventoryPermsProvider.overrideWithValue(
              const InventoryPerms(read: true, reserve: true, sell: true),
            ),
            inventoryTodayProvider.overrideWithValue(_today),
            orderMoneyAccountsProvider.overrideWith(
              (ref) async => const [
                MoneyAccount(id: 'vcb', name: 'Vietcombank'),
              ],
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    onPressed: () => openSellSheet(context, units: [unit]),
                    child: const Text('mở'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('inv-cust-c1')));
      await t.pumpAndSettle();
      expect(find.text('38.500.000 ₫'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('inv-sell-deposit')));
      await t.pumpAndSettle();
      for (var i = 0; i < 12; i++) {
        await t.tap(find.byKey(const ValueKey('inv-key-del')));
      }
      for (final d in '10000000'.split('')) {
        await t.tap(find.byKey(ValueKey('inv-key-$d')));
      }
      await t.pump();
      await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('inv-sell-paid-at')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('inv-sell-account')));
      await t.pumpAndSettle();
      await t.tap(find.text('Vietcombank'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('inv-sell-method-cash')));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('inv-sell-save')));
      await t.pumpAndSettle();
      final sent = api.sells.single;
      expect(sent['deposit'], 10000000);
      expect(sent['deposit_paid_at'], '2026-12-01');
      expect(sent['deposit_method'], 'cash');
      expect(sent['deposit_account_id'], 'vcb');
      expect(sent['order_id'], isNull);
    });
  });
}
