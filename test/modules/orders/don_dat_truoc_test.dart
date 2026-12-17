import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/presentation/preorders_page.dart';

/// Bán hàng Đợt 5 trên app (câu 36, 37, 39, 40 — artifact `a-pre`): màn Đơn
/// đặt trước đọc `/sales/preorders`.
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
