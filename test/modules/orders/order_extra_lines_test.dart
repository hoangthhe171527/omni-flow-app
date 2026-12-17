import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/domain/sell_money.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/domain/order_lines.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../inventory/fake_inventory_api.dart';

/// Tạo đơn 9 trên trang đơn (artifact app › don): nhãn Nguyên kiện trên dòng
/// cây, nhóm "Dòng khác" có tổng đầu nhóm, thêm được, vuốt "Gỡ".
class _Api extends OrdersApi {
  _Api() : super(ApiClient(Dio()));
  final added = <Map<String, Object?>>[];
  final removed = <String>[];

  @override
  Future<void> addExtraLine(String orderId, SellExtra line) async =>
      added.add({'order': orderId, ...line.toJson()});

  @override
  Future<void> removeExtraLine(String orderId, String lineId) async =>
      removed.add(lineId);
}

OrderUnits _order({OrderStatus status = OrderStatus.processing}) => OrderUnits(
  code: 'DH-2612-009',
  customerName: 'Anh Dũng Hoàng',
  value: 37200000,
  status: status,
  units: [
    OrderUnit.fromJson(const {
      'id': 'u-1',
      'label': 'KAWAI KS-2F',
      'serial': 'KS2F-7231',
      'bucket': 'ready',
      'intact': true,
    }),
  ],
  lines: [
    OrderLine.fromJson(const {
      'id': 'ln-1',
      'name': 'KAWAI KS-2F',
      'kind': 'unit',
      'unit_id': 'u-1',
      'intact': true,
      'unit_price': 35500000,
    }),
    OrderLine.fromJson(const {
      'id': 'ln-2',
      'name': 'Phí vận chuyển nội thành',
      'kind': 'free',
      'quantity': 1,
      'unit_price': 500000,
    }),
    OrderLine.fromJson(const {
      'id': 'ln-3',
      'name': 'Ghế đàn',
      'kind': 'free',
      'quantity': 2,
      'unit_price': 600000,
    }),
  ],
);

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Api> pump(
    WidgetTester t,
    OrderUnits d, {
    Set<String> perms = const {
      'orders.write',
      'orders.read.all',
      'orders.approve',
    },
  }) async {
    t.view.physicalSize = const Size(390, 1800);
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
          accessProvider.overrideWithValue(AccessPolicy(perms)),
        ],
        child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  testWidgets('nhãn Nguyên kiện + nhóm Dòng khác có tổng đầu nhóm', (t) async {
    await pump(t, _order());
    expect(find.byKey(const ValueKey('order-unit-intact')), findsOneWidget);
    expect(find.text('DÒNG KHÁC · 2'), findsOneWidget);
    expect(find.text('1.700.000 ₫'), findsOneWidget);
    expect(find.text('Phí vận chuyển nội thành'), findsOneWidget);
    expect(find.text('2 × 600.000 ₫'), findsOneWidget);
    expect(find.text('1.200.000 ₫'), findsOneWidget);
  });

  testWidgets('thêm dòng khác: gửi tên, số lượng, đơn giá', (t) async {
    final api = await pump(t, _order());
    final add = find.byKey(const ValueKey('order-extra-add'));
    await t.ensureVisible(add);
    await t.pumpAndSettle();
    await t.tap(add);
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const ValueKey('extra-line-name-input')),
      'Lên dây tại nhà',
    );
    await t.tap(find.byKey(const ValueKey('extra-line-price')));
    await t.pumpAndSettle();
    for (final d in '300000'.split('')) {
      await t.tap(find.byKey(ValueKey('inv-key-$d')));
    }
    await t.pump();
    await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
    await t.pumpAndSettle();
    // Không có `orders.cost`: không hỏi giá vốn.
    expect(find.byKey(const ValueKey('extra-line-cost')), findsNothing);
    await t.tap(find.byKey(const ValueKey('extra-line-save')));
    await t.pumpAndSettle();
    expect(api.added.single, {
      'order': 'o1',
      'name': 'Lên dây tại nhà',
      'qty': 1,
      'unit_price': 300000,
    });
  });

  testWidgets('vuốt Gỡ: hỏi lại có số tiền, xác nhận thì gỡ', (t) async {
    final api = await pump(t, _order());
    final row = find.byKey(const ValueKey('order-extra-swipe-ln-3'));
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.drag(row, const Offset(-300, 0));
    await t.pumpAndSettle();
    await t.tap(find.text('Gỡ'));
    await t.pumpAndSettle();
    expect(find.text('Gỡ Ghế đàn khỏi đơn?'), findsOneWidget);
    expect(find.text('Giá trị đơn còn 36.000.000 ₫.'), findsOneWidget);
    await t.tap(find.text('Gỡ khỏi đơn'));
    await t.pumpAndSettle();
    expect(api.removed, ['ln-3']);
  });

  testWidgets('không quyền ghi đơn: chỉ đọc, không thêm / gỡ', (t) async {
    await pump(t, _order(), perms: const {'orders.read.all'});
    expect(find.text('DÒNG KHÁC · 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('order-extra-add')), findsNothing);
    expect(find.byKey(const ValueKey('order-extra-swipe-ln-2')), findsNothing);
  });

  testWidgets('đơn đã giao: Dòng khác chỉ đọc', (t) async {
    await pump(t, _order(status: OrderStatus.delivered));
    expect(find.byKey(const ValueKey('order-extra-add')), findsNothing);
  });
}
