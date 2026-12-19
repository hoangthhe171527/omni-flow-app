import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/domain/presale.dart';
import 'package:omni_app/modules/inventory/domain/price_warning.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/domain/preorders.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/modules/orders/presentation/preorders_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/sales_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../inventory/fake_inventory_api.dart';
import '../inventory/order_draft_server.dart';

/// Treo C (app, sau rà soát Kho/NK/Bán hàng): Giữ đến sửa được, Khách · SĐT,
/// gỡ dòng chờ, Đặt trước từ "Còn mở bán trước" vào đơn đang soạn, câu cảnh
/// báo giá dưới sàn.
class _Api extends OrdersApi {
  _Api() : super(ApiClient(Dio()));
  final updates = <Map<String, Object?>>[];
  final removed = <String>[];

  @override
  Future<void> update(
    String orderId, {
    OrderStatus? status,
    DateTime? deliverOn,
    bool clearDeliverOn = false,
    DateTime? holdUntil,
    String? vatMode,
    int? vatAmount,
    int? value,
    String? ownerId,
    bool confirmOwnerChange = false,
    OrderShipTo? shipTo,
    bool clearShipTo = false,
  }) async {
    updates.add({
      'status': ?status?.wire,
      'hold_until': ?holdUntil,
      'vat_mode': ?vatMode,
      'vat_amount': ?vatAmount,
      'value': ?value,
      'owner_id': ?ownerId,
      if (confirmOwnerChange) 'confirm_owner_change': true,
      if (clearShipTo)
        'ship_to': null
      else if (shipTo != null)
        'ship_to': shipTo.toJson(),
    });
  }

  @override
  Future<double?> removePendingLine(String orderId, String lineId) async {
    removed.add(lineId);
    return 38500000;
  }
}

final _today = DateTime(2026, 12, 2);

OrderUnits _order({
  DateTime? holdUntil,
  double paid = 0,
  List<OrderPendingLine> pending = const [],
  String? phone = '0903 412 778',
}) => OrderUnits(
  code: 'DH-2412',
  customerName: 'Nguyễn Hà',
  status: OrderStatus.processing,
  value: 77000000,
  paid: paid,
  hasDeposit: paid > 0,
  holdsStock: true,
  holdUntil: holdUntil,
  customerPhone: phone,
  ownerName: 'Trần Minh',
  pending: pending,
  units: [
    OrderUnit.fromJson({
      'id': 'U1',
      'label': 'YAMAHA U1H',
      'bucket': 'ready',
      'location': 'Kho chính',
    }),
  ],
);

const _lotLine = OrderPendingLine(
  lineId: 'l64:a',
  name: 'YAMAHA U3H',
  kind: OrderPendingKind.lot,
  amount: 38500000,
);

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('chi tiết đơn', () {
    Future<_Api> pump(
      WidgetTester t,
      OrderUnits d, {
      SalesPolicy policy = const SalesPolicy(),
    }) async {
      t.view.physicalSize = const Size(390, 1600);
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
              const InventoryPerms(read: true, reserve: true),
            ),
            inventoryTodayProvider.overrideWithValue(_today),
            salesPolicyProvider.overrideWithValue(policy),
            accessProvider.overrideWithValue(
              AccessPolicy(const {
                'orders.write',
                'orders.read.all',
                'orders.approve',
              }),
            ),
          ],
          child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
        ),
      );
      await t.pumpAndSettle();
      return api;
    }

    testWidgets('Giữ đến: chạm đổi ngày → PUT hold_until; Khách · SĐT', (
      t,
    ) async {
      final api = await pump(t, _order(holdUntil: DateTime(2026, 12, 9)));
      expect(find.byKey(const ValueKey('order-hold-until')), findsOneWidget);
      expect(find.text('09/12/2026'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('order-customer-phone')),
        findsOneWidget,
      );
      expect(find.text('0903 412 778'), findsOneWidget);
      // Không dòng chờ: có nút Đã giao, không dòng phụ chờ hàng.
      expect(find.byKey(const ValueKey('order-deliver')), findsOneWidget);
      expect(find.byKey(const ValueKey('order-pending-note')), findsNothing);

      await t.tap(find.byKey(const ValueKey('order-hold-until')));
      await t.pumpAndSettle();
      await t.tap(find.text('Xong').last);
      await t.pumpAndSettle();
      expect(api.updates.single, {'hold_until': DateTime(2026, 12, 9)});
    });

    testWidgets('quá hạn giữ: nhãn đỏ; không SĐT thì không dòng Khách', (
      t,
    ) async {
      await pump(t, _order(holdUntil: DateTime(2026, 11, 30), phone: null));
      expect(find.text('Quá hạn giữ'), findsOneWidget);
      expect(find.text('30/11/2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('order-customer-phone')), findsNothing);
    });

    testWidgets('chế độ 3 ngày: lịch đổi hạn dừng ở hôm nay + 3', (t) async {
      final api = await pump(
        t,
        _order(holdUntil: DateTime(2026, 12, 9)),
        policy: const SalesPolicy(unpaidHoldDays: 3, unpaidHoldCapped: true),
      );
      await t.tap(find.byKey(const ValueKey('order-hold-until')));
      await t.pumpAndSettle();
      await t.tap(find.text('Xong').last);
      await t.pumpAndSettle();
      // 09/12 vượt trần (02/12 + 3) → lịch mở ở 05/12.
      expect(api.updates.single, {'hold_until': DateTime(2026, 12, 5)});
    });

    testWidgets('Không giới hạn: đơn chưa cọc chưa có hạn → không dòng', (
      t,
    ) async {
      await pump(t, _order(), policy: const SalesPolicy(unpaidHoldDays: null));
      expect(find.byKey(const ValueKey('order-hold-until')), findsNothing);
      expect(find.text('Quá hạn giữ'), findsNothing);
    });

    testWidgets('đơn có cọc, không hạn giữ: không dòng Giữ đến', (t) async {
      await pump(t, _order(paid: 10000000));
      expect(find.byKey(const ValueKey('order-hold-until')), findsNothing);
    });

    testWidgets('dòng chờ: nhóm Chờ hàng, chặn Sẵn sàng giao, vuốt Gỡ', (
      t,
    ) async {
      final api = await pump(t, _order(pending: const [_lotLine]));
      expect(find.text('CHỜ HÀNG'), findsOneWidget);
      expect(find.text('YAMAHA U3H'), findsOneWidget);
      expect(find.text('Đặt trước theo lô'), findsOneWidget);
      // Còn dòng chờ: bước đơn vẫn Đã xác nhận, không "Sẵn sàng giao".
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('order-stage')),
          matching: find.text('Đã xác nhận'),
        ),
        findsOneWidget,
      );

      await t.drag(
        find.byKey(const ValueKey('order-pending-l64:a')),
        const Offset(-200, 0),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Gỡ'));
      await t.pumpAndSettle();
      expect(find.text('Gỡ YAMAHA U3H khỏi đơn?'), findsOneWidget);
      expect(find.textContaining('Tổng đơn còn 38.500.000 ₫'), findsOne);
      await t.tap(find.text('Gỡ khỏi đơn'));
      await t.pumpAndSettle();
      expect(api.removed, ['l64:a']);
    });

    testWidgets('còn dòng chờ: không nút Đã giao, ghi "còn N dòng chờ hàng"', (
      t,
    ) async {
      await pump(t, _order(pending: const [_lotLine]));
      expect(find.byKey(const ValueKey('order-deliver')), findsNothing);
      expect(find.byKey(const ValueKey('order-dock')), findsNothing);
      expect(find.text('còn 1 dòng chờ hàng'), findsOneWidget);
    });

    testWidgets('đã thu lớn hơn giá trị sau khi gỡ: báo, không hỏi', (t) async {
      final api = await pump(
        t,
        _order(paid: 50000000, pending: const [_lotLine]),
      );
      await t.drag(
        find.byKey(const ValueKey('order-pending-l64:a')),
        const Offset(-200, 0),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Gỡ'));
      await t.pumpAndSettle();
      expect(find.text('Gỡ YAMAHA U3H khỏi đơn?'), findsNothing);
      expect(find.textContaining('không gỡ được'), findsOneWidget);
      expect(api.removed, isEmpty);
    });
  });

  group('Đặt trước từ "Còn mở bán trước"', () {
    test('gom cây theo model + hàng mới còn mở (bỏ open_qty 0)', () {
      final p = Preorders.fromJson({
        'presale': [
          {'lot_id': 'l64', 'lot_code': 'EP 64', 'iid': 'a', 'model': 'U1H'},
          {'lot_id': 'l64', 'lot_code': 'EP 64', 'iid': 'b', 'model': 'U1H'},
        ],
        'presale_items': [
          {
            'lot_id': 'l64',
            'lot_code': 'EP 64',
            'nid': 'n1',
            'brand': 'Ghế',
            'model': 'BX-2',
            'qty': 6,
            'open_qty': 4,
            'rt': 1250000,
          },
          {'lot_id': 'l64', 'nid': 'n2', 'model': 'Hết', 'open_qty': 0},
        ],
      });
      final lot = p.presale.single;
      expect(lot.units, 2);
      expect(lot.items, 4);
      expect(lot.entries.map((e) => e.label), ['U1H', 'Ghế BX-2']);
      expect(lot.entries.first.iids, ['a', 'b']);
    });

    const data = {
      'totals': {'orders': 0},
      'lots': <Object>[],
      'presale': [
        {
          'lot_id': 'l64',
          'lot_code': 'EP 64',
          'eta': '2026-12-12',
          'iid': 'a',
          'model': 'U1H',
          'rt': 38500000,
          'ws': 35000000,
        },
        {
          'lot_id': 'l64',
          'lot_code': 'EP 64',
          'iid': 'b',
          'model': 'U1H',
          'rt': 38500000,
        },
      ],
      'presale_items': [
        {
          'lot_id': 'l64',
          'lot_code': 'EP 64',
          'nid': 'n1',
          'model': 'Ghế BX-2',
          'qty': 6,
          'open_qty': 4,
          'rt': 1250000,
        },
      ],
    };

    Future<DraftServer> pumpPre(WidgetTester t) async {
      t.view.physicalSize = const Size(390, 1800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final server = DraftServer();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            preordersProvider.overrideWith(
              (ref) async => Preorders.fromJson(data),
            ),
            apiClientProvider.overrideWith((_) => server.client()),
            sessionProvider.overrideWithValue(const Session.restoring()),
            inventoryApiProvider.overrideWithValue(
              FakeInventoryApi(lots: PresaleLot.parse(data)),
            ),
            inventoryPermsProvider.overrideWithValue(
              const InventoryPerms(read: true, reserve: true, sell: true),
            ),
            inventoryTodayProvider.overrideWithValue(_today),
          ],
          child: const MaterialApp(home: PreordersPage()),
        ),
      );
      await t.pumpAndSettle();
      return server;
    }

    testWidgets('nút Đặt trước: chọn hàng của lô, thêm vào đơn đang soạn', (
      t,
    ) async {
      final server = await pumpPre(t);
      expect(
        find.text('EP 64 · 2 cây chưa có khách · 4 chiếc chờ lô'),
        findsOneWidget,
      );
      expect(find.text('Đặt trước'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('preorders-presale-l64')));
      await t.pumpAndSettle();

      final stepper = find.descendant(
        of: find.byKey(const ValueKey('pick-presale-l64-0')),
        matching: find.byTooltip('Thêm'),
      );
      await t.tap(stepper);
      await t.pump();
      await t.tap(stepper);
      await t.pump();
      await t.tap(
        find.descendant(
          of: find.byKey(const ValueKey('pick-presale-l64-1')),
          matching: find.byTooltip('Thêm'),
        ),
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('pick-presale-done')));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));

      expect(
        [
          for (final l in server.draft.fields['lines'] as List)
            ((l as Map)['lot_id'], l['iid'] ?? l['nid'], l['qty']),
        ],
        [('l64', 'a', null), ('l64', 'b', null), ('l64', 'n1', 1)],
      );
      expect(server.draft.placedAt, isEmpty);
    });
  });

  test('câu cảnh báo giá: dưới sàn ghi giá sàn, tiền đủ số', () {
    final text = priceWarningText(const [
      PriceWarning(
        name: 'YAMAHA U1H',
        unitPrice: 30000000,
        floorPrice: 36000000,
        belowFloor: true,
      ),
    ], (n) => '${n?.toInt()} ₫');
    expect(text, 'Dưới giá sàn: YAMAHA U1H 30000000 ₫ (sàn 36000000 ₫).');
    expect(priceWarningText(const [], (n) => ''), isNull);
  });
}
