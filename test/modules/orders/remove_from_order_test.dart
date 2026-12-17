import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/remove_from_order.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';
import 'empty_notes.dart';

/// Gỡ một cây khỏi đơn (omni-flow-docs/api/kho-moi/03, artifact NXD3L7): vuốt dòng cây →
/// "Gỡ" → hộp xác nhận nêu giá trừ, giá trị mới, cảnh báo cọc → DELETE đúng
/// cây. Bị chặn → câu của server, không hỏi, không gọi lệnh gỡ.
class _RemovalApi extends InventoryApi {
  _RemovalApi({this.blocked}) : super(ApiClient(Dio()));

  final String? blocked;
  final removed = <(String, String)>[];

  OrderUnitRemoval get _numbers => (
    price: 45000000,
    valueBefore: 138500000,
    valueAfter: 93500000,
    paid: 0,
    deposit: 120000000,
    depositOverValue: true,
    blocked: blocked,
  );

  @override
  Future<OrderUnitRemoval> orderUnitRemoval(
    String orderId,
    String unitId,
  ) async => _numbers;

  @override
  Future<OrderUnitRemoval> removeFromOrder(
    String orderId,
    String unitId,
  ) async {
    removed.add((orderId, unitId));
    return _numbers;
  }
}

OrderUnits _order({OrderStatus status = OrderStatus.processing}) => OrderUnits(
  code: 'DH-2611-014',
  status: status,
  customerName: 'Phạm Minh Đức',
  value: 138500000,
  paid: 0,
  units: [
    OrderUnit.fromJson(const {
      'id': 'U3H',
      'label': 'YAMAHA U3H',
      'serial': '2810452',
      'bucket': 'not_in_shop',
    }),
    OrderUnit.fromJson(const {
      'id': 'KS2F',
      'label': 'KAWAI KS-2F',
      'bucket': 'delivered',
      'delivered_at': '2026-11-05T09:00:00+07:00',
    }),
  ],
);

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<void> pump(
    WidgetTester t,
    _RemovalApi api, {
    bool reserve = true,
    OrderStatus status = OrderStatus.processing,
    bool approve = true,
  }) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          ...emptyOrderNotes,
          orderUnitsProvider(
            'o1',
          ).overrideWith((ref) async => _order(status: status)),
          inventoryApiProvider.overrideWithValue(api),
          inventoryPermsProvider.overrideWithValue(
            InventoryPerms(read: true, reserve: reserve, sell: reserve),
          ),
          accessProvider.overrideWithValue(
            AccessPolicy({
              'orders.write',
              'orders.read.all',
              if (approve) 'orders.approve',
            }),
          ),
        ],
        child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
      ),
    );
    await t.pumpAndSettle();
  }

  /// Vuốt từ GIỮA dòng (chỗ trống giữa tên và nhãn — chỗ người ta hay đặt
  /// ngón tay), rồi chạm ô "Gỡ".
  Future<void> swipeRemove(WidgetTester t) async {
    await t.timedDrag(
      find.byKey(const ValueKey('order-unit-U3H')),
      const Offset(-150, 0),
      const Duration(milliseconds: 300),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Gỡ'));
    await t.pumpAndSettle();
  }

  testWidgets('vuốt → Gỡ → hộp nêu giá trừ, giá trị mới, cọc → gỡ đúng cây', (
    t,
  ) async {
    final api = _RemovalApi();
    await pump(t, api);
    // Cây đã giao không vuốt được.
    expect(find.byKey(const ValueKey('order-unit-swipe-U3H')), findsOneWidget);
    expect(find.byKey(const ValueKey('order-unit-swipe-KS2F')), findsNothing);

    await swipeRemove(t);
    expect(find.text('Gỡ YAMAHA U3H 2810452 khỏi đơn?'), findsOneWidget);
    expect(find.textContaining('Trừ 45.000.000'), findsOneWidget);
    expect(find.textContaining('Giá trị đơn còn 93.500.000'), findsOneWidget);
    expect(find.textContaining('Cọc 120.000.000'), findsOneWidget);

    await t.tap(find.text('Gỡ khỏi đơn'));
    await t.pumpAndSettle();
    expect(api.removed, [('o1', 'U3H')]);
    expect(find.textContaining('Đã gỡ YAMAHA U3H 2810452'), findsOneWidget);
  });

  testWidgets('bị chặn (thu vượt): báo câu của server, không hỏi, không gỡ', (
    t,
  ) async {
    const msg =
        'Đơn đã thu 100.000.000, lớn hơn giá trị sau khi gỡ 93.500.000 — ghi hoàn trước.';
    final api = _RemovalApi(blocked: msg);
    await pump(t, api);
    await swipeRemove(t);
    expect(find.text(msg), findsOneWidget);
    expect(find.text('Gỡ khỏi đơn'), findsNothing);
    expect(api.removed, isEmpty);
  });

  testWidgets('cùng việc có trong thao tác trợ năng của dòng', (t) async {
    final handle = t.ensureSemantics();
    await pump(t, _RemovalApi());
    final node = t.getSemantics(find.byKey(const ValueKey('order-unit-U3H')));
    final labels = <String>[];
    void walk(SemanticsNode? n) {
      if (n == null) return;
      for (final a
          in n.getSemanticsData().customSemanticsActionIds ?? <int>[]) {
        labels.add(CustomSemanticsAction.getAction(a)?.label ?? '');
      }
      walk(n.parent);
    }

    walk(node);
    expect(labels, contains('Gỡ khỏi đơn'));
    handle.dispose();
  });

  testWidgets('thiếu quyền giữ hàng: không vuốt được', (t) async {
    await pump(t, _RemovalApi(), reserve: false);
    expect(find.byKey(const ValueKey('order-unit-swipe-U3H')), findsNothing);
  });

  testWidgets('đơn đã giao (API #184): không gỡ cây, đầu màn ghi Đã giao', (
    t,
  ) async {
    await pump(t, _RemovalApi(), status: OrderStatus.delivered);
    expect(find.byKey(const ValueKey('order-unit-swipe-U3H')), findsNothing);
    // Bước đơn ở dòng trạng thái đầu thân (artifact Bán hàng Đợt 2).
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('order-stage')),
        matching: find.text('Đã giao'),
      ),
      findsOneWidget,
    );
  });

  test(
    'lời hộp xác nhận: tiền đủ số, cảnh báo cọc chỉ khi cọc > giá trị mới',
    () {
      const OrderUnitRemoval base = (
        price: 45000000.0,
        valueBefore: 138500000.0,
        valueAfter: 93500000.0,
        paid: 0.0,
        deposit: 10000000.0,
        depositOverValue: false,
        blocked: null,
      );
      final msg = const OrderUnitRemovalView(base).message;
      expect(msg, contains('Trừ 45.000.000'));
      expect(msg, contains('Giá trị đơn còn 93.500.000'));
      expect(msg, isNot(contains('Cọc')));
    },
  );

  testWidgets('đơn đã duyệt: người không duyệt được thì không gỡ hàng', (
    t,
  ) async {
    await pump(t, _RemovalApi(), approve: false);
    expect(find.byKey(const ValueKey('order-unit-swipe-U3H')), findsNothing);
  });

  testWidgets('đơn chờ duyệt: người bán vẫn gỡ được hàng', (t) async {
    await pump(t, _RemovalApi(), approve: false, status: OrderStatus.newOrder);
    expect(find.byKey(const ValueKey('order-unit-swipe-U3H')), findsOneWidget);
  });
}
