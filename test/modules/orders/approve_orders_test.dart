import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/inventory.dart' show InventoryFormat;
import 'package:omni_app/modules/inventory/domain/sell_lines.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/domain/cancel_settlement.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/orders_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../inventory/fake_inventory_api.dart';

/// Duyệt một / nhiều đơn và từ chối từ danh sách (Bản Chính đợt 2, câu 1).
class _Api extends OrdersApi {
  _Api(this.rows) : super(ApiClient(Dio()));

  List<OrderRow> rows;
  final approved = <List<String>>[];
  final rejected = <(String, String, Map<String, Object?>?)>[];

  @override
  Future<Paged<OrderRow>> listOrders({
    String? search,
    String? group,
    String? payStatus,
    DateTime? closedFrom,
    DateTime? closedTo,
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
  Future<OrderTabCounts> tabCounts({
    String? payStatus,
    DateTime? closedFrom,
    DateTime? closedTo,
  }) async => {OrderListFilter.wait: rows.length};

  @override
  Future<List<OrderFlag>> approvalFlags(String orderId) async =>
      throw StateError('mất mạng');

  @override
  Future<List<OrderApproveResult>> approve(List<String> ids) async {
    approved.add(ids);
    rows = [
      for (final r in rows)
        if (!ids.contains(r.id)) r,
    ];
    return [for (final id in ids) (id: id, code: id, ok: true, message: null)];
  }

  @override
  Future<void> reject(
    String orderId, {
    required String reason,
    CancelSplit? split,
    DateTime? on,
  }) async => rejected.add((
    orderId,
    reason,
    split?.settlementBody(InventoryFormat.isoDay(on!)),
  ));

  @override
  Future<OrderUnits> orderUnits(String orderId) async {
    final o = rows.firstWhere((o) => o.id == orderId);
    return OrderUnits(
      code: o.code,
      customerName: o.customerName,
      status: o.status,
      value: o.total,
      paid: o.paid,
      units: const [],
    );
  }
}

OrderRow _row(String id, {int paid = 0}) => OrderRow.fromJson({
  'id': id,
  'code': id,
  'customer_name': 'Khách $id',
  'status': 'new',
  'value': 30000000,
  'paid': paid,
  'created_at': '2026-12-16T03:00:00Z',
  'flags': [
    {
      'code': 'below_floor',
      'line_name': 'KAWAI BL-71',
      'limit': 32000000,
      'actual': 30000000,
    },
    {'code': 'co_moi_chua_biet'},
  ],
});

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Api> pump(
    WidgetTester t,
    List<OrderRow> rows, {
    Set<String> perms = const {'orders.read', 'orders.approve'},
  }) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = _Api(rows);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          ordersApiProvider.overrideWithValue(api),
          inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
          inventoryPermsProvider.overrideWithValue(
            const InventoryPerms(read: true),
          ),
          accessProvider.overrideWithValue(AccessPolicy(perms)),
          inventoryTodayProvider.overrideWithValue(DateTime(2026, 12, 17)),
        ],
        child: const MaterialApp(home: OrdersPage()),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  Future<void> tap(WidgetTester t, String key) async {
    await t.tap(find.byKey(ValueKey(key)));
    await t.pumpAndSettle();
  }

  testWidgets('tab Chờ duyệt: duyệt cả loạt, bỏ bớt đơn trước khi gửi', (
    t,
  ) async {
    final api = await pump(t, [_row('DH-1'), _row('DH-2')]);
    expect(find.byKey(const ValueKey('orders-dock')), findsNothing);
    await t.tap(find.text('Chờ duyệt').first);
    await t.pumpAndSettle();
    expect(find.text('Duyệt 2 đơn'), findsOneWidget);
    await tap(t, 'orders-approve');

    expect(find.text('Duyệt 2 đơn · 60.000.000 ₫'), findsOneWidget);
    // Đọc lại cảnh báo hỏng: dùng cờ đang lưu; cờ lạ bị bỏ qua.
    expect(
      find.text(
        'DH-1 · chưa cọc\n'
        'Dưới giá sàn · KAWAI BL-71: bán 30.000.000, sàn 32.000.000',
      ),
      findsOneWidget,
    );
    await tap(t, 'approve-row-DH-2');
    await tap(t, 'approve-save');
    expect(api.approved, [
      ['DH-1'],
    ]);
    expect(find.text('Đã duyệt DH-1'), findsOneWidget);
  });

  testWidgets('chọn nhiều: giữ lâu một đơn rồi Cả trang', (t) async {
    final api = await pump(t, [_row('DH-1'), _row('DH-2')]);
    await t.longPress(find.byKey(const ValueKey('order-row-DH-1')));
    await t.pumpAndSettle();
    expect(find.text('1 đơn'), findsOneWidget);
    await tap(t, 'orders-pick-all');
    expect(find.text('2 đơn'), findsOneWidget);
    await tap(t, 'orders-approve');
    await tap(t, 'approve-save');
    expect(api.approved.single, ['DH-1', 'DH-2']);
    expect(find.byKey(const ValueKey('orders-selectbar')), findsNothing);
  });

  testWidgets('người bán: chọn nhiều để gộp, không có nút Duyệt', (t) async {
    await pump(t, [_row('DH-1')], perms: const {'orders.read', 'orders.write'});
    await t.tap(find.text('Chờ duyệt').first);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('orders-dock')), findsNothing);
    await t.longPress(find.byKey(const ValueKey('order-row-DH-1')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('orders-selectbar')), findsOneWidget);
    expect(find.byKey(const ValueKey('orders-approve')), findsNothing);
    expect(find.byKey(const ValueKey('orders-merge')), findsOneWidget);
  });

  testWidgets('chỉ xem đơn: không nút Duyệt, không chọn nhiều', (t) async {
    await pump(t, [_row('DH-1')], perms: const {'orders.read'});
    expect(find.byKey(const ValueKey('orders-more')), findsNothing);
    await t.tap(find.text('Chờ duyệt').first);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('orders-dock')), findsNothing);
    await t.longPress(find.byKey(const ValueKey('order-row-DH-1')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('orders-selectbar')), findsNothing);
  });

  testWidgets('từ chối: bắt buộc lý do, đơn chưa cọc gửi luôn', (t) async {
    final api = await pump(t, [_row('DH-1')]);
    await t.tap(find.text('Chờ duyệt').first);
    await t.pumpAndSettle();
    await tap(t, 'orders-approve');
    await tap(t, 'approve-reject');
    await tap(t, 'reject-save');
    expect(find.text('Nhập lý do từ chối.'), findsOneWidget);
    expect(api.rejected, isEmpty);

    await t.enterText(
      find.byKey(const ValueKey('reject-reason')),
      ' Giá thấp quá ',
    );
    await tap(t, 'reject-save');
    final (id, reason, settlement) = api.rejected.single;
    expect((id, reason, settlement), ('DH-1', 'Giá thấp quá', null));
    expect(find.text('Đã từ chối đơn DH-1.'), findsOneWidget);
  });

  testWidgets('từ chối đơn đã cọc: phải chia tiền cọc', (t) async {
    final api = await pump(t, [_row('DH-1', paid: 5000000)]);
    await t.tap(find.text('Chờ duyệt').first);
    await t.pumpAndSettle();
    await tap(t, 'orders-approve');
    await tap(t, 'approve-reject');
    await t.enterText(find.byKey(const ValueKey('reject-reason')), 'Sai khách');
    await tap(t, 'reject-save');
    expect(api.rejected, isEmpty);
    // Lý do đã hỏi ở bước trước; mặc định hoàn hết, hoàn 0 = nợ lại khách.
    expect(find.byKey(const ValueKey('cancel-reason')), findsNothing);
    expect(find.text('Từ chối đơn, hoàn 5.000.000 ₫'), findsOneWidget);
    await tap(t, 'cancel-save');
    final (id, reason, settlement) = api.rejected.single;
    expect((id, reason), ('DH-1', 'Sai khách'));
    expect(settlement, {'refund': 5000000, 'keep': 0, 'date': '2026-12-17'});
    expect(find.text('Đã từ chối đơn DH-1.'), findsOneWidget);
  });

  group('dòng hàng gửi máy chủ', () {
    const lines = <SellLine>[
      SellFreeLine(
        key: 'f',
        name: 'Phí',
        unitPrice: 500000,
        qty: 1,
        unitCost: 200000,
      ),
      SellUnitLine(key: 'u', name: 'U3H', unitPrice: null, unitId: 'u1'),
      SellItemLine(
        key: 'i',
        name: 'Ghế',
        unitPrice: 1200000,
        qty: 2,
        itemId: 'p1',
      ),
      SellLotUnitLine(
        key: 'l1',
        name: 'U1H',
        unitPrice: 28000000,
        lotId: 'L1',
        iid: 'i7',
      ),
      SellLotItemLine(
        key: 'l2',
        name: 'Ghế lô',
        unitPrice: 900000,
        qty: 3,
        lotId: 'L2',
        nid: 'n2',
      ),
    ];

    test('POST /orders: một mảng lines cho mọi loại hàng', () {
      final body = const PlaceOrderDraft(
        customerId: 'c1',
        lines: lines,
        terms: SellTerms(wholesale: true, vatMode: 'custom', vatAmount: 100),
        holdUntil: '2026-12-24',
        paidAt: '2026-12-17',
      ).toJson();
      expect(body, {
        'customer_id': 'c1',
        'lines': [
          {'name': 'Phí', 'qty': 1, 'unit_cost': 200000, 'unit_price': 500000},
          {'unit_id': 'u1'},
          {'item_id': 'p1', 'qty': 2, 'unit_price': 1200000},
          {'lot_id': 'L1', 'iid': 'i7', 'unit_price': 28000000},
          {'lot_id': 'L2', 'nid': 'n2', 'qty': 3, 'unit_price': 900000},
        ],
        'price_mode': 'wholesale',
        'vat_mode': 'custom',
        'vat_amount': 100,
        // Chưa cọc: không gửi ngày thu.
        'hold_until': '2026-12-24',
      });
      // Hàng có sẵn một đơn, mỗi lô một đơn; phí đi theo đơn đầu.
      expect(sellOrderCount(lines), 3);
      expect(
        sellOrderCount(const [
          SellFreeLine(key: 'f', name: 'Phí', unitPrice: 1, qty: 1),
        ]),
        1,
      );
    });

    test('thêm vào đơn có sẵn: chia theo loại, giữ khoá lỗi đúng thứ tự', () {
      const draft = AppendOrderDraft(
        customerId: 'c1',
        orderId: 'o9',
        lines: lines,
      );
      expect(draft.toJson(), {
        'customer_id': 'c1',
        'order_id': 'o9',
        'unit_ids': ['u1'],
        'prices': <String, int>{},
        'items': [
          {'product_id': 'p1', 'qty': 2, 'price': 1200000},
        ],
        'lot_lines': [
          {'lot_id': 'L1', 'iid': 'i7', 'unit_price': 28000000},
          {'lot_id': 'L2', 'nid': 'n2', 'qty': 3, 'unit_price': 900000},
        ],
        'free_lines': [
          {'name': 'Phí', 'qty': 1, 'unit_cost': 200000, 'unit_price': 500000},
        ],
      });
      expect(draft.groups['lot_lines']!.map((l) => l.key), ['l1', 'l2']);
    });

    test('báo giá: item_ref giữ đúng món', () {
      final body = const QuoteDraft(
        customerId: 'c1',
        title: 'Báo giá',
        lines: lines,
        terms: SellTerms(wholesale: false),
      ).toJson();
      expect(
        [for (final l in body['line_items']! as List) (l as Map)['item_ref']],
        [
          {'kind': 'free', 'id': null},
          {'kind': 'unit', 'id': 'u1'},
          {'kind': 'sku', 'id': 'p1'},
          {'kind': 'lot', 'id': 'L1:i7'},
          {'kind': 'lot_item', 'id': 'L2:n2'},
        ],
      );
    });
  });
}
