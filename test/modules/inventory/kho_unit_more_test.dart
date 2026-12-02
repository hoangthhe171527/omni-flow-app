import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_moi_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/presentation/kho_unit_page.dart';

/// Chi tiết cây Kho mới (treo C, artifact Kho › App › Chi tiết cây): giá sàn
/// ở khối đầu, hạn tân trang ở dòng việc, "…" Chuyển kho / Điều chỉnh.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Server> pump(WidgetTester t, {bool write = true}) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = _Server(write: write);
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = server;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          khoMoiApiProvider.overrideWithValue(KhoMoiApi(ApiClient(dio))),
          khoMoiPermsProvider.overrideWithValue(
            const KhoMoiPerms(read: true, adjust: true),
          ),
          inventoryPermsProvider.overrideWithValue(
            const InventoryPerms(read: true),
          ),
        ],
        child: const MaterialApp(home: KhoUnitPage(unitId: 'u2')),
      ),
    );
    await t.pumpAndSettle();
    return server;
  }

  testWidgets('giá sàn + hạn tân trang', (t) async {
    await pump(t);
    expect(find.text('sàn 30.000.000 ₫'), findsOneWidget);
    expect(find.text('Đội đàn cơ · hạn 05/12'), findsOneWidget);
  });

  testWidgets('… Chuyển kho: chọn kho → xác nhận → POST /kho/transfers', (
    t,
  ) async {
    final server = await pump(t);
    await t.tap(find.byKey(const ValueKey('kho-unit-more')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('kho-unit-transfer')));
    await t.pumpAndSettle();
    await t.tap(find.text('Showroom Cầu Giấy'));
    await t.pumpAndSettle();
    expect(find.text('Chuyển YAMAHA U1H sang Showroom Cầu Giấy?'), findsOne);
    await t.tap(find.text('Chuyển kho').last);
    await t.pumpAndSettle();
    expect(server.posts.single.$1, '/kho/transfers');
    expect(server.posts.single.$2, {
      'to_warehouse_id': 'w2',
      'unit_ids': ['u2'],
    });
  });

  testWidgets('… Điều chỉnh: lý do → xác nhận → POST /kho/adjustments', (
    t,
  ) async {
    final server = await pump(t);
    await t.tap(find.byKey(const ValueKey('kho-unit-more')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('kho-unit-adjust')));
    await t.pumpAndSettle();
    await t.tap(find.text('Hỏng'));
    await t.pumpAndSettle();
    expect(find.text('Xuất YAMAHA U1H khỏi kho?'), findsOneWidget);
    await t.tap(find.text('Điều chỉnh').last);
    await t.pumpAndSettle();
    expect(server.posts.single.$1, '/kho/adjustments');
    expect(server.posts.single.$2, {
      'reason': 'damaged',
      'unit_ids': ['u2'],
    });
  });

  testWidgets('… Sửa thông tin (treo D) mở màn sửa', (t) async {
    await pump(t);
    await t.tap(find.byKey(const ValueKey('kho-unit-more')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('kho-unit-edit')));
    await t.pumpAndSettle();
    expect(find.text('Sửa thông tin'), findsOneWidget);
    expect(find.byKey(const ValueKey('kho-edit-save')), findsOneWidget);
  });

  testWidgets('thiếu kho.write: … chỉ còn Điều chỉnh', (t) async {
    await pump(t, write: false);
    await t.tap(find.byKey(const ValueKey('kho-unit-more')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('kho-unit-transfer')), findsNothing);
    expect(find.byKey(const ValueKey('kho-unit-adjust')), findsOneWidget);
  });
}

class _Server implements HttpClientAdapter {
  _Server({required this.write});
  final bool write;
  final posts = <(String, Object?)>[];

  Object? _get(String path) => switch (path) {
    '/kho/meta' => {
      'warehouses': [
        {'id': 'w1', 'name': 'Kho chính'},
        {'id': 'w2', 'name': 'Showroom Cầu Giấy'},
      ],
      'kinds': [
        {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
      ],
      'can': {'write': write, 'adjust': true},
      'doc_types': [],
    },
    '/kho/units/u2' => {
      'id': 'u2',
      'serial': '3156821',
      'kind_id': 'k-up',
      'brand': 'YAMAHA',
      'model': 'U1H',
      'warehouse_id': 'w1',
      'received_at': '2026-11-28',
      'sale': 'available',
      'rt': 38500000,
      'ws': 32000000,
      'floor': 30000000,
      'work': [
        {
          'task_id': 't1',
          'title': 'Lấy đàn ra khỏi thùng',
          'state': 'todo',
          'project_name': 'Đội đàn cơ',
          'due_date': '2026-12-05T00:00:00+00:00',
        },
      ],
      'ledger': [],
    },
    '/kho/reports/card' => {'rows': [], 'closing_qty': 1},
    _ => throw StateError('Chưa giả lập: GET $path'),
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final Object? out;
    if (options.method == 'POST') {
      posts.add((path, options.data));
      out = {'ok': true};
    } else {
      out = _get(path);
    }
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': out}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
