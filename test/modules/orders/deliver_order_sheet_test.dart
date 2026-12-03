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
class _Api extends OrdersApi {
  _Api({this.fail}) : super(ApiClient(Dio()));

  /// Lỗi ném ra khi giao; null = giao được.
  final Object? fail;
  final delivers = <(String, String)>[];

  @override
  Future<void> deliver(String orderId, {required DateTime deliveredAt}) async {
    delivers.add((orderId, InventoryFormat.isoDay(deliveredAt)));
    if (fail case final e?) throw e;
  }
}

OrderUnits _order({int? inShop, List<String> buckets = const ['ready']}) =>
    OrderUnits(
      code: 'DH-2412',
      customerName: 'Nguyễn Hà',
      status: OrderStatus.processing,
      value: 38500000,
      paid: 10000000,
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
    expect(find.text('Đã giao — đã xuất kho.'), findsOneWidget);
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
    expect(find.text('Đã giao — đã xuất kho.'), findsNothing);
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
