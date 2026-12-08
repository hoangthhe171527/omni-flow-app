import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Yêu cầu đàn điện cho cả đơn (DD-22, như web #202): ô chọn ở chi tiết đơn
/// gửi `PATCH /orders/{id}/ep-request`; không quyền chỉ đọc; 422 hiện câu
/// của server; bấm hai lần chỉ gửi một lượt.
class _Api extends OrdersApi {
  _Api({this.error, this.gate}) : super(ApiClient(Dio()));
  final Object? error;
  final Completer<void>? gate;
  final sent = <(String, String?)>[];

  @override
  Future<void> setEpRequestDefault(String orderId, String? request) async {
    sent.add((orderId, request));
    if (gate != null) await gate!.future;
    if (error != null) throw error!;
  }
}

OrderUnits _order({String? def, OrderStatus status = OrderStatus.processing}) =>
    OrderUnits(
      code: 'DH-7',
      customerName: 'Phạm Minh Đức',
      status: status,
      epSummary: const OrderEpSummary(counts: {'dung': 1}, none: 1),
      epRequestDefault: def,
      units: const [],
      pending: const [
        OrderPendingLine(
          lineId: 'l1',
          name: 'ROLAND HP704',
          kind: OrderPendingKind.lot,
        ),
      ],
    );

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  test(
    'work_request_default: chỉ nhận ba khoá; nhãn "Chưa chọn" khi trống',
    () {
      expect(parseOrderEpRequest('kall'), 'kall');
      expect(parseOrderEpRequest('lạ'), isNull);
      expect(parseOrderEpRequest(null), isNull);
      expect(orderEpRequestLabel('k2'), 'Đóng kiện 2 đầu');
      expect(orderEpRequestLabel(null), 'Chưa chọn');
    },
  );

  Future<_Api> pump(
    WidgetTester t,
    OrderUnits d, {
    Set<String> perms = const {'orders.write'},
    _Api? api,
  }) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final a = api ?? _Api();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          orderUnitsProvider('o1').overrideWith((ref) async => d),
          ordersApiProvider.overrideWithValue(a),
          accessProvider.overrideWithValue(AccessPolicy(perms)),
        ],
        child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
      ),
    );
    await t.pumpAndSettle();
    return a;
  }

  Future<void> choose(WidgetTester t, String label) async {
    final row = find.byKey(const ValueKey('order-ep-request'));
    await t.scrollUntilVisible(row, 200);
    await t.tap(row);
    await t.pumpAndSettle();
    await t.tap(find.text(label).last);
    await t.pumpAndSettle();
  }

  testWidgets('ghi đơn: chạm dòng → chọn → PATCH với khoá đã chọn', (t) async {
    final api = await pump(t, _order());
    expect(find.text('Yêu cầu đàn điện'), findsOneWidget);
    expect(find.text('1 dựng đàn · 1 chưa chọn'), findsOneWidget);
    expect(find.text('Chưa chọn'), findsOneWidget);
    await choose(t, 'Đóng kiện toàn bộ');
    expect(api.sent, [('o1', 'kall')]);
    expect(find.text('Đã đặt cả đơn: Đóng kiện toàn bộ.'), findsOneWidget);
  });

  testWidgets('bỏ mặc định: chọn "Chưa chọn" gửi null', (t) async {
    final api = await pump(t, _order(def: 'k2'));
    expect(find.text('Đóng kiện 2 đầu'), findsOneWidget);
    await choose(t, 'Chưa chọn');
    expect(api.sent, [('o1', null)]);
  });

  testWidgets('chọn lại đúng giá trị đang có: không gửi', (t) async {
    final api = await pump(t, _order(def: 'dung'));
    await choose(t, 'Dựng đàn');
    expect(api.sent, isEmpty);
  });

  testWidgets('không quyền ghi đơn: chỉ đọc, không chạm được', (t) async {
    final api = await pump(t, _order(def: 'k2'), perms: const {});
    expect(find.text('Yêu cầu với đàn điện'), findsOneWidget);
    expect(find.text('Yêu cầu đàn điện'), findsNothing);
    await t.tap(find.byKey(const ValueKey('order-ep-request')));
    await t.pumpAndSettle();
    expect(find.text('Chưa chọn'), findsNothing);
    expect(api.sent, isEmpty);
  });

  testWidgets('đơn đã huỷ: chỉ đọc', (t) async {
    await pump(t, _order(status: OrderStatus.cancelled));
    expect(find.text('Yêu cầu với đàn điện'), findsOneWidget);
    expect(find.text('Yêu cầu đàn điện'), findsNothing);
  });

  testWidgets('422: hiện câu của server', (t) async {
    const msg = 'Đơn đã huỷ, không sửa yêu cầu được.';
    final api = await pump(
      t,
      _order(),
      api: _Api(
        error: const ValidationException(
          msg,
          errors: {
            'work_request': [msg],
          },
        ),
      ),
    );
    await choose(t, 'Dựng đàn');
    expect(api.sent, [('o1', 'dung')]);
    expect(find.text(msg), findsOneWidget);
  });

  testWidgets('403: hiện câu của server', (t) async {
    await pump(
      t,
      _order(),
      api: _Api(error: const ForbiddenException('Bạn không sửa được đơn này.')),
    );
    await choose(t, 'Dựng đàn');
    expect(find.text('Bạn không sửa được đơn này.'), findsOneWidget);
  });

  testWidgets('bấm hai lần khi lượt đầu chưa xong: chỉ gửi một lượt', (
    t,
  ) async {
    final gate = Completer<void>();
    final api = await pump(t, _order(), api: _Api(gate: gate));
    await choose(t, 'Dựng đàn');
    // Lượt đầu còn treo: chạm lại dòng không mở bảng chọn, không gửi thêm.
    await t.tap(find.byKey(const ValueKey('order-ep-request')));
    await t.pumpAndSettle();
    expect(find.text('Đóng kiện toàn bộ'), findsNothing);
    gate.complete();
    await t.pumpAndSettle();
    expect(api.sent, [('o1', 'dung')]);
  });
}
