import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/kho_docs_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/presentation/kho_docs_page.dart';

/// Phiếu kho (Bản Chính 6E, artifact A4 `kho/phieu`, web `/kho/docs`): khối
/// Cần xử lý (`todo=1`), danh sách mọi phiếu trừ kiểm kê, lọc trạng thái gửi
/// nhiều giá trị, giá trị chỉ với người xem được giá vốn, chi tiết phiếu.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Map<String, dynamic> doc(Map<String, dynamic> over) => {
    'id': 'd',
    'type': 'NK',
    'code': 'NK-1',
    'date': '2026-12-18',
    'status': 'posted',
    'warehouse_id': 'w1',
    'by_name': 'Thủ kho Lan',
    'lines': [],
    'qty_lines': [],
    'meta': {},
    ...over,
  };

  final ck = doc({
    'id': 'ck-1',
    'type': 'CK',
    'code': 'CK-0007',
    'status': 'in_transit',
    'warehouse_id': null,
    'to_warehouse_id': 'w2',
    'lines': [
      {
        'unit_id': 'u1',
        'name': 'Yamaha U3H',
        'serial': '3456789',
        'from': 'w1',
      },
    ],
  });
  final nk = doc({
    'id': 'nk-1',
    'code': 'NK-0028',
    'status': 'awaiting_price',
    'qty_lines': [
      {'item_id': 'i1', 'name': 'Ghế đàn Đen', 'qty': 2},
    ],
  });
  final pm = doc({
    'id': 'pm-1',
    'type': 'PM',
    'code': 'PM-0102',
    'meta': {'supplier_name': 'Anh Tuấn'},
    'lines': [
      {'unit_id': 'u2', 'name': 'Kawai K300', 'serial': 'K1', 'cost': 52000000},
    ],
    'qty_lines': [
      {'item_id': 'i3', 'name': 'Ghế đàn', 'qty': 1, 'cost': 1500000},
    ],
  });
  final meta = {
    'warehouses': [
      {'id': 'w1', 'name': 'Kho chính', 'is_default': true},
      {'id': 'w2', 'name': 'Kho Hà Nội'},
    ],
    'multi_warehouse': true,
    'kinds': [],
    'can': {'write': true},
    'doc_types': [],
  };

  group('miền: dòng Phiếu kho', () {
    test('hàng "và N mặt hàng", số chiếc, giá trị theo giá vốn', () {
      final d = KhoDocRow.fromJson(pm);
      expect(d.goodsLabel, 'Kawai K300 và 1 mặt hàng');
      expect(d.qty, 2);
      expect(d.value, 53500000);
      expect(d.party, 'Anh Tuấn');
    });

    test('nhập hàng mới lấy đơn giá nhập; xuất không lấy giá bán', () {
      final nkPriced = KhoDocRow.fromJson(
        doc({
          'qty_lines': [
            {'name': 'Ghế', 'qty': 3, 'price': 520000},
          ],
        }),
      );
      expect(nkPriced.value, 1560000);
      final xk = KhoDocRow.fromJson(
        doc({
          'type': 'XK',
          'qty_lines': [
            {'name': 'Ghế', 'qty': 3, 'price': 900000},
          ],
        }),
      );
      expect(xk.value, isNull);
    });

    test('phiếu giá vốn: giá trị = chênh lệch, không coi from là kho', () {
      final gv = KhoDocRow.fromJson(
        doc({
          'type': 'GV',
          'lines': [
            {'name': 'U3H', 'from': 20000000, 'to': 24000000},
          ],
        }),
      );
      expect(gv.value, 4000000);
      expect(gv.fromWarehouseIds, isEmpty);
    });

    test('chuyển kho: kho đi lấy từ dòng', () {
      expect(KhoDocRow.fromJson(ck).fromWarehouseIds, ['w1']);
    });
  });

  Future<_Api> pump(
    WidgetTester t,
    _Api api, {
    KhoPerms perms = const KhoPerms(read: true, write: true, cost: true),
  }) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = api;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          khoApiProvider.overrideWithValue(KhoApi(ApiClient(dio))),
          khoPermsProvider.overrideWithValue(perms),
        ],
        child: const MaterialApp(home: KhoDocsPage()),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  _Api server() => _Api({
    'GET /kho/meta': (_) => meta,
    'GET /kho/docs': (o) {
      if (o.queryParameters['todo'] == 1) return [ck, nk];
      return o.queryParameters['status'] == 'cancelled,rejected'
          ? const <Object>[]
          : [ck, nk, pm];
    },
  });

  testWidgets('Cần xử lý + danh sách: gửi đủ loại phiếu, bỏ kiểm kê', (
    t,
  ) async {
    final api = await pump(t, server());
    expect(find.byKey(const ValueKey('kho-docs-todo')), findsOneWidget);
    expect(find.byKey(const ValueKey('kho-todo-CK-0007')), findsOneWidget);
    expect(find.text('2 phiếu'), findsOneWidget);
    final todo = api.gets.firstWhere((g) => g.$2['todo'] == 1);
    expect(todo.$2['type'], khoDocListTypes);
    final list = api.gets.firstWhere((g) => g.$2['todo'] == null);
    expect('${list.$2['type']}'.split(','), isNot(contains('KK')));
    // Chuyển kho ghi "đi → đến"; giá trị đủ số.
    expect(find.textContaining('Kho chính → Kho Hà Nội'), findsWidgets);
    expect(find.text('53.500.000đ'), findsOneWidget);
  });

  testWidgets('không có kho.cost: không hiện giá trị', (t) async {
    await pump(t, server(), perms: const KhoPerms(read: true, write: true));
    expect(find.text('53.500.000đ'), findsNothing);
  });

  testWidgets('lọc Đã huỷ, bị bác gửi status nhiều giá trị; trống thì báo', (
    t,
  ) async {
    final api = await pump(t, server());
    await t.tap(find.byKey(const ValueKey('kho-docs-filter')));
    await t.pumpAndSettle();
    await t.tap(find.text('Đã huỷ, bị bác').last);
    await t.pumpAndSettle();
    expect(api.gets.any((g) => g.$2['status'] == 'cancelled,rejected'), isTrue);
    expect(find.text('Không có phiếu nào khớp'), findsOneWidget);
  });

  testWidgets('chạm phiếu: chi tiết có các món, giá trị, lối về sổ', (t) async {
    await pump(t, server());
    await t.tap(find.byKey(const ValueKey('kho-doc-PM-0102')));
    await t.pumpAndSettle();
    expect(find.text('Mua trong nước PM-0102'), findsOneWidget);
    expect(find.text('K1'), findsOneWidget);
    expect(find.byKey(const ValueKey('kho-doc-value')), findsOneWidget);
    expect(find.byKey(const ValueKey('kho-doc-book')), findsOneWidget);
  });
}

class _Api implements HttpClientAdapter {
  _Api(this.routes);

  final Map<String, Object? Function(RequestOptions o)> routes;
  final gets = <(String, Map<String, dynamic>)>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final key = '${options.method} $path';
    if (options.method == 'GET') gets.add((path, options.queryParameters));
    final route = routes[key];
    if (route == null) throw StateError('Chưa giả lập: $key');
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': route(options)}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
