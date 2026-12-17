import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/sell_sheet.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/presentation/preorders_page.dart';
import 'package:omni_app/security/session/sales_policy.dart';

import '../inventory/fake_inventory_api.dart';

/// Bán hàng Đợt 5 trên app (câu 36, 37, 39, 40 — artifact `a-pre`): màn Đơn
/// đặt trước đọc `/sales/preorders`; tấm Bán / Đặt trước Kho mới bắt "Giữ
/// đến" khi đơn mới chưa cọc và điền giá sỉ cho khách Đại lý.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  final today = DateTime(2026, 12, 2);

  group('Màn Đơn đặt trước', () {
    Future<void> pump(WidgetTester t, Map<String, dynamic> data) async {
      t.view.physicalSize = const Size(390, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
        ..httpClientAdapter = _Server(data);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            ordersApiProvider.overrideWithValue(OrdersApi(ApiClient(dio))),
            inventoryTodayProvider.overrideWithValue(today),
          ],
          child: const MaterialApp(home: PreordersPage()),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets(
      'khối tổng, gom theo lô (trễ lên đầu), dòng đơn, mở bán trước',
      (t) async {
        await pump(t, _preorders);
        expect(find.text('Còn phải thu'), findsOneWidget);
        expect(find.text('5 đơn'), findsOneWidget);
        expect(find.text('310.500.000 ₫'), findsOneWidget);
        expect(find.text('100.000.000 ₫'), findsOneWidget);
        expect(find.text('9 cây'), findsOneWidget);
        expect(find.text('EP 62 · TRỄ 7 NGÀY'), findsOneWidget);
        expect(find.text('EP 64 · ĐANG TRÊN TÀU'), findsOneWidget);
        expect(find.text('Trường nhạc Hoa Sen'), findsOneWidget);
        expect(find.text('0/4 cây · cọc 50.000.000 ₫'), findsOneWidget);
        expect(find.text('Đại lý'), findsWidgets);
        // Chưa cọc, hạn giữ mai: nhãn đỏ thay nhãn loại khách.
        expect(find.text('Hết hạn mai'), findsOneWidget);
        expect(
          find.textContaining('giữ đến 03/12', findRichText: true),
          findsOneWidget,
        );
        expect(find.text('Quá hạn giữ'), findsOneWidget);
        expect(find.text('EP 64 · 3 cây chưa có khách'), findsOneWidget);
        expect(find.text('U1H ×2 · YUS1 ×1'), findsOneWidget);
      },
    );

    testWidgets('đơn không có hạn giữ (Không giới hạn): không nhãn quá hạn', (
      t,
    ) async {
      await pump(t, {
        'totals': {'orders': 1, 'lots': 1, 'remaining': 39500000},
        'lots': [
          {
            'lot_id': 'l62',
            'lot_code': 'EP 62',
            'eta': '2026-12-25',
            'stage': 'at_port',
            'units_waiting': 1,
            'orders': [
              // `hold_state` sót lại mà không có `hold_until`: không nhắc.
              _order('7', 'Chị Lan', value: 39500000, holdState: 'overdue'),
            ],
          },
        ],
        'presale': [],
      });
      expect(find.text('Chị Lan'), findsOneWidget);
      expect(find.text('Quá hạn giữ'), findsNothing);
      expect(find.text('Sắp hết hạn'), findsNothing);
    });

    testWidgets('không đơn chờ hàng: trạng thái trống', (t) async {
      await pump(t, {
        'totals': {'orders': 0},
        'lots': [],
        'presale': [],
      });
      expect(find.byKey(const ValueKey('preorders-empty')), findsOneWidget);
      expect(find.text('Còn phải thu'), findsNothing);
    });
  });

  group('tấm Bán Kho mới: Giữ đến + giá theo loại khách', () {
    const unit = InventoryUnit(
      id: 's1',
      lotId: 'l61',
      maker: 'YAMAHA',
      model: 'U1H',
      serial: '5193284',
      listPrice: 38500000,
      wholesalePrice: 32000000,
      place: UnitPlace.inStock,
    );

    Future<FakeInventoryApi> pump(
      WidgetTester t, {
      SalesPolicy policy = const SalesPolicy(),
    }) async {
      t.view.physicalSize = const Size(390, 1800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final api = FakeInventoryApi(
        customers: [
          const InventoryCustomer(id: 'c1', name: 'Nguyễn Hà'),
          const InventoryCustomer(
            id: 'd1',
            name: 'Nhạc cụ Hoà Bình',
            priceTier: 'dealer',
          ),
        ],
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            inventoryApiProvider.overrideWithValue(api),
            inventoryPermsProvider.overrideWithValue(
              const InventoryPerms(read: true, reserve: true, sell: true),
            ),
            inventoryTodayProvider.overrideWithValue(today),
            salesPolicyProvider.overrideWithValue(policy),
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
      return api;
    }

    testWidgets('công ty chưa đặt: điền sẵn hôm nay + 7, không chặn, gửi '
        'hold_until', (t) async {
      final api = await pump(t);
      await t.tap(find.byKey(const ValueKey('inv-cust-c1')));
      await t.pumpAndSettle();
      final row = find.byKey(const ValueKey('inv-sell-hold-until'));
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('09/12/2026')),
        findsOneWidget,
      );
      expect(find.text('GIỮ VÀ GIAO'), findsOneWidget);
      // Không chặn → không có dòng "giữ tối đa".
      expect(find.textContaining('giữ tối đa'), findsNothing);
      expect(find.text('38.500.000đ'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('inv-sell-save')));
      await t.pumpAndSettle();
      expect(api.sells.single['hold_until'], '2026-12-09');
      expect(sentUnits(api.sells.single), {'s1': 38500000});
    });

    testWidgets('chế độ 14 ngày: điền hôm nay + 14, nhắc giữ tối đa', (
      t,
    ) async {
      final api = await pump(
        t,
        policy: const SalesPolicy(unpaidHoldDays: 14, unpaidHoldCapped: true),
      );
      await t.tap(find.byKey(const ValueKey('inv-cust-c1')));
      await t.pumpAndSettle();
      final row = find.byKey(const ValueKey('inv-sell-hold-until'));
      expect(
        find.descendant(of: row, matching: find.text('16/12/2026')),
        findsOneWidget,
      );
      expect(find.text('Chưa cọc: giữ tối đa 14 ngày.'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('inv-sell-save')));
      await t.pumpAndSettle();
      expect(api.sells.single['hold_until'], '2026-12-16');
    });

    testWidgets('Không giới hạn: ẩn "Giữ đến", nhóm "Giao", không gửi hạn', (
      t,
    ) async {
      final api = await pump(
        t,
        policy: const SalesPolicy(unpaidHoldDays: null),
      );
      await t.tap(find.byKey(const ValueKey('inv-cust-c1')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('inv-sell-hold-until')), findsNothing);
      expect(find.text('GIỮ VÀ GIAO'), findsNothing);
      expect(find.text('GIAO'), findsOneWidget);
      expect(find.byKey(const ValueKey('inv-sell-deliver-on')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('inv-sell-save')));
      await t.pumpAndSettle();
      expect(api.sells.single.containsKey('hold_until'), isFalse);
    });

    testWidgets('khách Đại lý: điền giá sỉ, có cọc thì không đòi Giữ đến', (
      t,
    ) async {
      final api = await pump(t);
      await t.tap(find.byKey(const ValueKey('inv-cust-d1')));
      await t.pumpAndSettle();
      expect(find.text('32.000.000đ'), findsOneWidget);
      expect(find.textContaining('Đại lý · giá sỉ'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('inv-sell-deposit')));
      await t.pumpAndSettle();
      for (var i = 0; i < 12; i++) {
        await t.tap(find.byKey(const ValueKey('inv-key-del')));
      }
      for (final d in '5000000'.split('')) {
        await t.tap(find.byKey(ValueKey('inv-key-$d')));
      }
      await t.pump();
      await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('inv-sell-hold-until')), findsNothing);

      await t.tap(find.byKey(const ValueKey('inv-sell-save')));
      await t.pumpAndSettle();
      final sent = api.sells.single;
      expect(sentUnits(sent), {'s1': 32000000});
      expect(sent['price_mode'], 'wholesale');
      expect(sent.containsKey('hold_until'), isFalse);
    });
  });
}

Map<String, dynamic> _order(
  String id,
  String name, {
  required double value,
  double deposited = 0,
  int total = 1,
  String? tier,
  String? holdUntil,
  String? holdState,
}) => {
  'id': id,
  'code': 'DH-$id',
  'status': 'processing',
  'customer_name': name,
  'price_tier': tier,
  'value': value,
  'deposited': deposited,
  'remaining': value - deposited,
  'arrived': 0,
  'total': total,
  'hold_until': holdUntil,
  'hold_state': holdState,
  'waiting_here': total,
};

final _preorders = <String, dynamic>{
  'totals': {
    'orders': 5,
    'lots': 2,
    'late_lots': 1,
    'units_waiting': 9,
    'items_waiting': 0,
    'value': 410500000,
    'deposited': 100000000,
    'remaining': 310500000,
    'no_deposit': 2,
    'hold_overdue': 1,
  },
  'lots': [
    {
      'lot_id': 'l62',
      'lot_code': 'EP 62',
      'eta': '2026-11-25',
      'stage': 'at_port',
      'late': true,
      'units_waiting': 5,
      'orders': [
        _order(
          '1',
          'Trường nhạc Hoa Sen',
          value: 172000000,
          deposited: 50000000,
          total: 4,
          tier: 'dealer',
        ),
        _order(
          '2',
          'Anh Minh — Đống Đa',
          value: 39500000,
          holdUntil: '2026-12-03',
          holdState: 'soon',
        ),
      ],
    },
    {
      'lot_id': 'l64',
      'lot_code': 'EP 64',
      'eta': '2026-12-12',
      'stage': 'on_board',
      'late': false,
      'units_waiting': 4,
      'orders': [
        _order(
          '3',
          'Cửa hàng Đàn Việt',
          value: 35600000,
          deposited: 10000000,
          total: 2,
          tier: 'dealer',
        ),
        _order(
          '4',
          'Chị Lan Anh',
          value: 45000000,
          deposited: 40000000,
          tier: 'retail',
        ),
        _order(
          '5',
          'Anh Tuấn',
          value: 30000000,
          holdUntil: '2026-11-30',
          holdState: 'overdue',
        ),
      ],
    },
  ],
  'presale': [
    {'lot_id': 'l64', 'lot_code': 'EP 64', 'iid': 'a', 'model': 'U1H'},
    {'lot_id': 'l64', 'lot_code': 'EP 64', 'iid': 'b', 'model': 'U1H'},
    {'lot_id': 'l64', 'lot_code': 'EP 64', 'iid': 'c', 'model': 'YUS1'},
  ],
};

class _Server implements HttpClientAdapter {
  _Server(this.data);
  final Map<String, dynamic> data;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    if (path != '/sales/preorders') {
      throw StateError('Chưa giả lập: ${options.method} $path');
    }
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
