import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_format.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/orders/domain/order_batches.dart';
import 'package:omni_app/modules/orders/domain/order_lines.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../inventory/fake_inventory_api.dart';

/// Rà soát Kho 03/12/2026 KH-17 (thiết kế D:671-673): sheet Giao hàng có ô
/// Ngày giao (mặc định hôm nay, lịch không cho ngày sau hôm nay) gửi
/// `delivered_at`; còn cây ở xưởng (`summary.in_shop`) thì cảnh báo + nút
/// "Vẫn giao hàng"; 422 `delivered_at` hiện câu của máy chủ dưới ô ngày, đơn
/// giữ trạng thái.
///
/// Bản Chính đợt 3: giao một đợt, và "Thu … khi giao" ghi một đợt thu riêng
/// ngay sau khi giao xong.
class _Api extends OrdersApi {
  _Api({this.fail, this.payFail}) : super(ApiClient(Dio()));

  /// Lỗi ném ra khi giao; null = giao được.
  final Object? fail;
  final Object? payFail;
  final delivers = <(String, String)>[];
  final batches = <(int, String)>[];
  final payments = <Map<String, Object?>>[];

  @override
  Future<void> deliver(String orderId, {required DateTime deliveredAt}) async {
    delivers.add((orderId, InventoryFormat.isoDay(deliveredAt)));
    if (fail case final e?) throw e;
  }

  @override
  Future<void> deliverBatch(
    String orderId,
    int no, {
    required DateTime deliveredAt,
  }) async {
    batches.add((no, InventoryFormat.isoDay(deliveredAt)));
    if (fail case final e?) throw e;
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
      'amount': amount,
      'paid_at': InventoryFormat.isoDay(paidAt),
      'method': method.wire,
      'account': accountId,
      'note': note,
    });
    if (payFail case final e?) throw e;
  }
}

OrderUnits _order({
  int? inShop,
  List<String> buckets = const ['ready'],
  double paid = 38500000,
  double vat = 0,
}) => OrderUnits(
  code: 'DH-2412',
  customerName: 'Nguyễn Hà',
  status: OrderStatus.processing,
  value: 38500000,
  vat: vat,
  paid: paid,
  payStatus: OrderPayStatus.partial,
  inShopSummary: inShop,
  units: [
    for (final (i, b) in buckets.indexed)
      OrderUnit.fromJson({
        'id': 'U$i',
        'label': i == 0 ? 'YAMAHA U1H' : 'KAWAI KU-5',
        'serial': i == 0 ? '5193284' : '1022378',
        'bucket': b,
      }),
  ],
);

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Api> pump(
    WidgetTester t,
    OrderUnits d, {
    _Api? api,
    DateTime? today,
    List<MoneyAccount> accounts = const [],
  }) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final a = api ?? _Api();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          orderUnitsProvider('o1').overrideWith((ref) async => d),
          ordersApiProvider.overrideWithValue(a),
          inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
          orderMoneyAccountsProvider.overrideWith((ref) async => accounts),
          inventoryPermsProvider.overrideWithValue(
            const InventoryPerms(read: true),
          ),
          inventoryTodayProvider.overrideWithValue(
            today ?? DateTime(2026, 12, 15, 9, 30),
          ),
          accessProvider.overrideWithValue(
            AccessPolicy(const {'orders.write', 'orders.read.all'}),
          ),
        ],
        child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('order-deliver')));
    await t.pumpAndSettle();
    return a;
  }

  String saveLabel(WidgetTester t) {
    final b = t.widget<FilledButton>(
      find.byKey(const ValueKey('deliver-save')),
    );
    return (b.child! as Text).data!;
  }

  testWidgets('đủ cây: không cảnh báo, nút "Giao hàng", gửi ngày hôm nay', (
    t,
  ) async {
    final api = await pump(t, _order(inShop: 0));
    expect(find.text('Giao hàng · xuất kho'), findsOneWidget);
    expect(find.text('DH-2412 · Nguyễn Hà'), findsOneWidget);
    expect(find.byKey(const ValueKey('deliver-in-shop')), findsNothing);
    expect(find.text('Hôm nay, 15/12'), findsOneWidget);
    expect(saveLabel(t), 'Giao hàng');

    await t.tap(find.byKey(const ValueKey('deliver-save')));
    await t.pumpAndSettle();
    expect(api.delivers.single, ('o1', '2026-12-15'));
    expect(find.byKey(const ValueKey('deliver-save')), findsNothing);
    expect(find.text('Đã giao, đã xuất kho.'), findsOneWidget);
    // Đơn đã thu đủ: không có công tắc thu, không ghi đợt thu nào.
    expect(api.payments, isEmpty);
  });

  testWidgets('còn cây ở xưởng: cảnh báo N cây + nút "Vẫn giao hàng"', (
    t,
  ) async {
    await pump(t, _order(inShop: 1, buckets: const ['in_shop', 'ready']));
    expect(find.byKey(const ValueKey('deliver-in-shop')), findsOneWidget);
    expect(
      find.textContaining('1 cây chưa tân trang xong', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('YAMAHA U1H · 5193284.', findRichText: true),
      findsOneWidget,
    );
    // Cây đã sẵn sàng không nằm trong cảnh báo.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('deliver-in-shop')),
        matching: find.textContaining('KAWAI', findRichText: true),
      ),
      findsNothing,
    );
    expect(saveLabel(t), 'Vẫn giao hàng');
  });

  testWidgets('API cũ không gửi summary: đếm cây Ở xưởng', (t) async {
    await pump(t, _order(buckets: const ['in_shop', 'in_shop']));
    expect(
      find.textContaining('2 cây chưa tân trang xong', findRichText: true),
      findsOneWidget,
    );
    expect(saveLabel(t), 'Vẫn giao hàng');
  });

  testWidgets('chọn ngày khác: lịch dừng ở hôm nay, gửi ngày đã chọn', (
    t,
  ) async {
    final api = await pump(t, _order(inShop: 0));
    await t.tap(find.byKey(const ValueKey('deliver-date')));
    await t.pumpAndSettle();
    final cal = t.widget<CalendarDatePicker>(find.byType(CalendarDatePicker));
    expect(cal.lastDate, DateTime(2026, 12, 15));
    await t.tap(
      find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('10'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('omni-date-done')));
    await t.pumpAndSettle();
    expect(find.text('10/12/2026'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('deliver-save')));
    await t.pumpAndSettle();
    expect(api.delivers.single, ('o1', '2026-12-10'));
  });

  testWidgets('422 delivered_at: câu máy chủ dưới ô ngày, sheet ở lại', (
    t,
  ) async {
    const msg = 'Tháng 11/2026 đã khoá sổ — không ghi phiếu vào kỳ này.';
    final api = await pump(
      t,
      _order(inShop: 0),
      api: _Api(
        fail: const ValidationException(
          msg,
          errors: {
            'delivered_at': [msg],
          },
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('deliver-save')));
    await t.pumpAndSettle();
    expect(api.delivers, hasLength(1));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('deliver-date-error')),
        matching: find.text(msg),
      ),
      findsOneWidget,
    );
    // Sheet vẫn mở, nút bấm lại được; không báo "Đã giao".
    expect(saveLabel(t), 'Giao hàng');
    expect(find.text('Đã giao, đã xuất kho.'), findsNothing);
  });

  testWidgets('422 trường khác: toast câu máy chủ, sheet ở lại', (t) async {
    const msg = 'Cây KAWAI KU-5 chưa về kho.';
    await pump(
      t,
      _order(inShop: 0),
      api: _Api(
        fail: const ValidationException(
          msg,
          errors: {
            'status': [msg],
          },
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('deliver-save')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('deliver-date-error')), findsNothing);
    expect(find.text(msg), findsOneWidget);
    expect(find.byKey(const ValueKey('deliver-save')), findsOneWidget);
  });

  group('Thu khi giao', () {
    const bank = MoneyAccount(id: 'tk1', name: 'VCB công ty');
    const cash = MoneyAccount(id: 'tk2', name: 'Tiền mặt', cash: true);

    testWidgets('mặc định thu phần còn lại gồm VAT, vào tài khoản duy nhất', (
      t,
    ) async {
      final api = await pump(
        t,
        _order(inShop: 0, paid: 10000000, vat: 3080000),
        accounts: const [cash],
      );
      expect(find.text('Thu 31.580.000 ₫ khi giao'), findsOneWidget);
      expect(saveLabel(t), 'Giao hàng và thu 31.580.000 ₫');
      await t.tap(find.byKey(const ValueKey('deliver-save')));
      await t.pumpAndSettle();
      expect(api.delivers, hasLength(1));
      expect(api.payments.single, {
        'amount': 31580000,
        'paid_at': '2026-12-15',
        'method': 'cash',
        'account': 'tk2',
        'note': 'Thu khi giao',
      });
      expect(
        find.text('Đã giao, thu 31.580.000 ₫, đã xuất kho.'),
        findsOneWidget,
      );
    });

    testWidgets('tắt thu: chỉ giao, công nợ giữ nguyên', (t) async {
      final api = await pump(
        t,
        _order(inShop: 0, paid: 10000000),
        accounts: const [bank],
      );
      await t.tap(find.byKey(const ValueKey('deliver-collect')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('deliver-account')), findsNothing);
      expect(saveLabel(t), 'Giao hàng');
      await t.tap(find.byKey(const ValueKey('deliver-save')));
      await t.pumpAndSettle();
      expect(api.delivers, hasLength(1));
      expect(api.payments, isEmpty);
    });

    testWidgets('nhiều tài khoản mà chưa chọn: báo ở dòng, chưa giao', (
      t,
    ) async {
      final api = await pump(
        t,
        _order(inShop: 0, paid: 10000000),
        accounts: const [bank, cash],
      );
      await t.tap(find.byKey(const ValueKey('deliver-save')));
      await t.pumpAndSettle();
      expect(find.text('Chọn tài khoản nhận tiền'), findsOneWidget);
      expect(api.delivers, isEmpty);

      await t.tap(find.byKey(const ValueKey('deliver-account')));
      await t.pumpAndSettle();
      await t.tap(find.text('VCB công ty'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('deliver-save')));
      await t.pumpAndSettle();
      expect(api.payments.single['account'], 'tk1');
      expect(api.payments.single['method'], 'transfer');
    });

    testWidgets('giao hỏng: không ghi thu', (t) async {
      final api = await pump(
        t,
        _order(inShop: 0, paid: 10000000),
        api: _Api(fail: const ServerException('Máy chủ bận')),
        accounts: const [bank],
      );
      await t.tap(find.byKey(const ValueKey('deliver-save')));
      await t.pumpAndSettle();
      expect(api.payments, isEmpty);
      expect(find.byKey(const ValueKey('deliver-save')), findsOneWidget);
    });

    testWidgets('thu hỏng: báo hàng đã giao, tiền chưa ghi, có nút Ghi thu', (
      t,
    ) async {
      final api = await pump(
        t,
        _order(inShop: 0, paid: 10000000),
        api: _Api(
          payFail: const ValidationException('Tháng 12/2026 đã khoá sổ.'),
        ),
        accounts: const [bank],
      );
      await t.tap(find.byKey(const ValueKey('deliver-save')));
      await t.pumpAndSettle();
      // Chỉ giao một lần: sheet đóng, không bắt bấm giao lại.
      expect(api.delivers, hasLength(1));
      expect(find.byKey(const ValueKey('deliver-save')), findsNothing);
      expect(
        find.textContaining(
          'Đã giao hàng nhưng chưa ghi được tiền thu: Tháng 12/2026 đã khoá sổ.',
        ),
        findsOneWidget,
      );
      // Một ở nhóm Thu tiền của đơn, một trên lời báo.
      expect(find.text('Ghi thu'), findsNWidgets(2));
    });

    testWidgets('giao một đợt: chỉ hàng và tiền của đợt đó', (t) async {
      final api = await pump(
        t,
        OrderUnits(
          code: 'DH-2412',
          customerName: 'Nguyễn Hà',
          status: OrderStatus.processing,
          value: 40000000,
          paid: 5000000,
          lines: const [
            OrderLine(
              id: 'l1',
              name: 'YAMAHA U1H',
              kind: OrderLineKind.unit,
              unitId: 'U0',
              batchNo: 1,
            ),
            OrderLine(
              id: 'l2',
              name: 'KAWAI KU-5',
              kind: OrderLineKind.unit,
              unitId: 'U1',
              batchNo: 2,
            ),
          ],
          batches: const [
            OrderBatch(no: 1, total: 20000000, due: 15000000, canDeliver: true),
            OrderBatch(no: 2, total: 20000000, due: 20000000, canDeliver: true),
          ],
          units: [
            for (final (i, b) in const ['ready', 'in_shop'].indexed)
              OrderUnit.fromJson({'id': 'U$i', 'label': 'C$i', 'bucket': b}),
          ],
        ),
        accounts: const [bank],
      );
      expect(find.text('Giao đợt 1'), findsWidgets);
      final lines = find.byKey(const ValueKey('deliver-lines'));
      Finder inLines(String s) =>
          find.descendant(of: lines, matching: find.text(s));
      expect(inLines('YAMAHA U1H'), findsOneWidget);
      expect(inLines('KAWAI KU-5'), findsNothing);
      // Cây ở xưởng thuộc đợt 2: giao đợt 1 không cảnh báo.
      expect(find.byKey(const ValueKey('deliver-in-shop')), findsNothing);
      expect(saveLabel(t), 'Giao đợt 1 và thu 15.000.000 ₫');
      await t.tap(find.byKey(const ValueKey('deliver-save')));
      await t.pumpAndSettle();
      expect(api.delivers, isEmpty);
      expect(api.batches.single, (1, '2026-12-15'));
      expect(api.payments.single['amount'], 15000000);
      expect(api.payments.single['note'], 'Thu khi giao đợt 1');
      expect(
        find.text('Đã giao đợt 1, thu 15.000.000 ₫, đã xuất kho.'),
        findsOneWidget,
      );
    });
  });

  group('OrdersApi (hợp đồng API #199)', () {
    test(
      'deliver: PATCH /orders/{id}/status gửi status + delivered_at',
      () async {
        final s = _Server();
        final api = OrdersApi(ApiClient(s.dio));
        await api.deliver('o1', deliveredAt: DateTime(2026, 12, 2, 18, 45));
        final (method, path, body) = s.calls.single;
        expect(method, 'PATCH');
        expect(path, '/orders/o1/status');
        expect(body, {'status': 'delivered', 'delivered_at': '2026-12-02'});
      },
    );

    test('orderUnits đọc summary.in_shop', () async {
      final s = _Server(
        units: {
          'summary': {'total': 2, 'in_shop': 1},
          'units': [
            {'id': 'U1', 'label': 'YAMAHA U1H', 'bucket': 'ready'},
            {'id': 'U2', 'label': 'KAWAI KU-5', 'bucket': 'in_shop'},
          ],
        },
      );
      final d = await OrdersApi(ApiClient(s.dio)).orderUnits('o1');
      expect(d.inShopSummary, 1);
      expect(d.inShop, 1);
    });
  });
}

class _Server implements HttpClientAdapter {
  _Server({this.units = const {'units': <Object>[]}});

  final Map<String, Object?> units;
  final calls = <(String, String, Object?)>[];

  Dio get dio =>
      Dio(BaseOptions(baseUrl: 'http://api.test'))..httpClientAdapter = this;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    calls.add((options.method, path, options.data));
    final Object data = path.endsWith('/units')
        ? units
        : {'id': 'o1', 'code': 'DH-2412', 'status': 'processing'};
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
