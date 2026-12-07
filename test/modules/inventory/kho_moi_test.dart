import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_moi_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/domain/kho_moi_adapters.dart';
import 'package:omni_app/modules/inventory/inventory_module.dart';
import 'package:omni_app/modules/inventory/presentation/kho_counts_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_new_goods_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_stock_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// Kho mới trên app (rà soát Kho/NK/Bán hàng 01/12/2026, câu 1 + artifact
/// `kho.html` › App): app đọc `/kho/*` đúng tên khoá như web, khoá Kho cũ
/// của bản khai báo mở màn mới, Tồn kho / Kiểm kê vẽ theo artifact.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  late _Server server;
  late KhoMoiApi api;

  setUp(() {
    server = _Server();
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = server;
    api = KhoMoiApi(ApiClient(dio));
  });

  group('API /kho/* trên dây', () {
    test('Tồn kho: tab, tìm, lọc loại + tân trang, per_page ≤ 100', () async {
      final page = await api.units(
        tab: 'available',
        q: ' U1H ',
        kindId: 'k-up',
        work: KhoWork.doing,
      );
      expect(server.lastQuery, {
        'tab': 'available',
        'q': 'U1H',
        'kind_id': 'k-up',
        'work': 'doing',
        'page': 1,
        'per_page': 100,
      });
      expect(page.total, 3);
      final u1 = page.items.first;
      expect(u1.name, 'YAMAHA U1H');
      expect(u1.work, KhoWork.todo);
      expect(u1.aged, isFalse);
      // Cây khách trả: ngày tồn tính từ ngày trả; quá ngưỡng của loại.
      final ca49 = page.items[1];
      expect(ca49.returned, isTrue);
      expect(ca49.work, KhoWork.issue);
      final fp = page.items[2];
      expect(fp.aged, isTrue, reason: '75 ngày > ngưỡng 60 của Piano điện');
      expect(fp.work, KhoWork.none);
    });

    test('ô tổng + Hàng mới + chi tiết cây', () async {
      final s = await api.unitSummary(q: '');
      expect(server.lastQuery, isEmpty);
      expect(s.available, 62);
      expect(s.aged, 6);
      expect(s.costAvailable, 1912400000);
      expect(s.itemModels, 5);
      final items = await api.items(kindId: 'k-pk');
      expect(server.lastQuery, {'kind_id': 'k-pk'});
      expect(items.first.available, 8);
      expect(items.last.soldOut, isTrue);
      final d = await api.unit('u1');
      expect(d.tasks.single.state, KhoWork.todo);
      expect(d.tasks.single.projectName, 'Đội đàn cơ');
      expect(d.ledger.single.delta, 1);
      expect(d.unit.costFinal, isFalse);
    });

    test('kiểm kê: quét, đánh dấu, đếm số, hoàn tất — đúng khoá API', () async {
      final scan = await api.scan('kk4', ' 3156821 ');
      expect(server.last('POST', '/kho/counts/kk4/scan'), {
        'serial': '3156821',
      });
      expect(scan.result, KhoScanResult.found);
      expect(scan.name, 'YAMAHA U1H');
      await api.updateCount('kk4', marks: {'u3': KhoCountMark.seen});
      expect(server.last('PUT', '/kho/counts/kk4'), {
        'lines': [
          {'unit_id': 'u3', 'r': 'ok'},
        ],
      });
      await api.updateCount('kk4', counted: {'i-ghe': 9});
      expect(server.last('PUT', '/kho/counts/kk4'), {
        'qty_lines': [
          {'item_id': 'i-ghe', 'cnt': 9},
        ],
      });
      final done = await api.completeCount('kk4');
      expect(done.status, 'posted');
      final list = await api.counts();
      expect(server.lastQuery['type'], 'KK');
      expect(list.map((c) => c.code), ['KK-0004'], reason: 'bỏ phiếu huỷ');
    });

    test('bán từ Kho mới: cây và mã hàng mới sang mẫu của tấm bán', () {
      final u = KhoUnit.fromJson(_units.first);
      final inv = khoUnitAsInventory(u, kindName: 'Piano Upright cũ');
      expect(inv.id, 'u1');
      expect(inv.name, 'YAMAHA U1H');
      expect(inv.listPrice, 38500000);
      expect(inv.wholesalePrice, 32000000);
      final p = khoItemAsProduct(KhoItem.fromJson(_items.first));
      expect(p.id, 'i-ghe');
      expect(p.available, 8);
    });
  });

  group('Khung ứng dụng Kho (Kho cũ gỡ 03/12/2026)', () {
    const module = InventoryModule();
    // Bản khai báo của API sau khi gỡ Kho cũ: bốn khoá `inventory_*` giữ cho
    // app cũ, kèm các khoá `kho_*` (`kho_catalog` có màn từ KHO-3).
    const legacy = [
      ManifestItem('inventory_lots'),
      ManifestItem('inventory_stock'),
      ManifestItem('inventory_reservations'),
      ManifestItem('inventory_delivered'),
    ];
    const khoKeys = [
      ManifestItem('kho_stock'),
      ManifestItem('kho_catalog'),
      ManifestItem('kho_lots'),
      ManifestItem('kho_suppliers'),
      ManifestItem('kho_counts'),
      ManifestItem('kho_out'),
      ManifestItem('kho_aged', group: 'reports'),
    ];

    AppShellLayout layout(
      Set<String> perms, {
      List<ManifestItem> items = const [...legacy, ...khoKeys],
      bool kho = true,
    }) {
      final policy = AccessPolicy(perms);
      final entries = module.navEntries();
      return buildAppShellLayout(
        manifest: AppManifest(
          shell: true,
          apps: [
            ManifestApp(
              key: 'stock',
              name: 'Kho',
              order: 3,
              enabled: true,
              items: items,
            ),
          ],
        ),
        declared: entries,
        visible: [
          for (final e in entries)
            if (e.access.isSatisfiedBy(policy)) e,
        ],
        routes: {for (final r in module.routes()) r.name: r},
        allowed: (r) => r.access.isSatisfiedBy(policy),
        supports: (c) => kho || c != 'kho',
      );
    }

    test('thanh tab như artifact: Lô hàng · Tồn kho · Kiểm kê · Đã giao', () {
      final app = layout({'kho.read'}).apps.single;
      expect(app.tabs.map((i) => i.entry.routeName), [
        'kho.lots',
        'kho.stock',
        'kho.counts',
        'kho.out',
      ]);
      // Câu 25: tab "Sắp về" đổi tên "Lô hàng".
      expect(app.tabs.map((i) => tabLabelOf(i.entry)), [
        'Lô hàng',
        'Tồn kho',
        'Kiểm kê',
        'Đã giao',
      ]);
      // Nhà cung cấp đọc `/kho/suppliers`, Danh mục hàng (KHO-3) vào
      // "Thêm"; Tồn lâu ở Báo cáo.
      expect(app.more.map((i) => i.entry.routeName), [
        'kho.catalog',
        'kho.suppliers',
      ]);
      expect(app.reports.map((i) => i.entry.routeName), ['kho.aged']);
      // Khoá cũ và khoá `kho_*` của cùng màn: mỗi màn đúng một lần.
      final routes = app.all.map((i) => i.entry.routeName).toList();
      expect(routes.toSet().length, routes.length);
      expect(routes.where((r) => r.startsWith('inventory.')), isEmpty);
    });

    test('API bỏ khoá inventory_*: vẫn đủ màn Kho mới', () {
      final app = layout({'kho.read'}, items: khoKeys).apps.single;
      expect(app.all.map((i) => i.entry.routeName).toSet(), {
        'kho.stock',
        'kho.catalog',
        'kho.lots',
        'kho.suppliers',
        'kho.counts',
        'kho.out',
        'kho.aged',
      });
    });

    test('thiếu kho.read hoặc API không có capability kho: không có Kho', () {
      expect(layout({'inventory.read'}).apps, isEmpty);
      expect(layout({'kho.read'}, kho: false).apps, isEmpty);
    });

    test('khoReadable: cần capability và quyền kho.read', () {
      bool on({bool cap = true, bool read = true}) =>
          khoReadable((_) => cap, (_) => read);
      expect(on(), isTrue);
      expect(on(cap: false), isFalse);
      expect(on(read: false), isFalse);
    });
  });

  test(
    'đường Kho cũ /inventory/* chỉ chuyển hướng tới màn Kho mới có thật',
    () {
      final routes = const InventoryModule().routes();
      final real = {
        for (final r in routes)
          if (r.redirectTo == null) r.path,
      };
      final legacy = {for (final r in routes) r.path: ?r.redirectTo};
      expect(legacy.keys, containsAll(['/inventory/stock', '/inventory/lots']));
      expect(legacy['/inventory/lots/:lotId'], '/kho/lots');
      expect(legacy['/inventory/suppliers'], '/kho/suppliers');
      for (final MapEntry(:key, :value) in legacy.entries) {
        expect(real, contains(value), reason: '$key → $value');
      }
      // Không route nào của module còn dưới /inventory ngoài các đường cũ.
      expect(real.where((p) => p.startsWith('/inventory')), isEmpty);
    },
  );

  group('Màn Tồn kho (Kho mới)', () {
    Future<void> pump(
      WidgetTester t, {
      bool sell = true,
      Widget home = const KhoStockPage(),
    }) async {
      t.view.physicalSize = const Size(390, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            khoMoiApiProvider.overrideWithValue(api),
            khoMoiPermsProvider.overrideWithValue(
              const KhoMoiPerms(read: true, adjust: true, cost: true),
            ),
            inventoryPermsProvider.overrideWithValue(
              InventoryPerms(read: true, reserve: sell, sell: sell),
            ),
          ],
          child: MaterialApp(home: home),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('khối tổng, phân đoạn, nhóm theo loại, dòng cây', (t) async {
      await pump(t);
      expect(find.text('Giá lẻ'), findsOneWidget);
      // Đã tải hết (3/3 cây): cộng giá lẻ trên danh sách; tiền đủ số "đ".
      expect(find.text('122.000.000đ'), findsOneWidget);
      expect(find.text('1.912.400.000đ'), findsOneWidget);
      expect(find.text('6 cây'), findsOneWidget);
      // KHO-1: Hàng mới tách khỏi phân đoạn (web câu 22).
      expect(find.text('Hàng mới'), findsNothing);
      expect(find.text('PIANO UPRIGHT CŨ · 1'), findsOneWidget);
      expect(find.text('YAMAHA U1H'), findsOneWidget);
      expect(find.text('Chờ làm'), findsOneWidget);
      expect(find.text('Lỗi'), findsOneWidget);
      expect(find.text('Chưa tạo'), findsOneWidget);
      expect(
        find.textContaining('khách trả 25/11', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('Chọn → khay "N cây · Thao tác" có Bán / Đặt trước', (t) async {
      await pump(t);
      await t.tap(find.byKey(const ValueKey('kho-stock-multi')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-unit-u1')));
      await t.pumpAndSettle();
      expect(find.text('1 đã chọn'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-stock-actions')));
      await t.pumpAndSettle();
      expect(find.text('Bán / Đặt trước'), findsOneWidget);
    });

    testWidgets('không quyền bán: Thao tác không có Bán / Đặt trước', (
      t,
    ) async {
      await pump(t, sell: false);
      await t.tap(find.byKey(const ValueKey('kho-stock-multi')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-unit-u1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-stock-actions')));
      await t.pumpAndSettle();
      expect(find.text('Bán / Đặt trước'), findsNothing);
    });

    testWidgets('Hàng mới: tồn · giữ · về, "Còn bán n" hoặc "Hết"', (t) async {
      await pump(t, home: const KhoNewGoodsPage());
      expect(find.text('Giá trị tồn'), findsOneWidget);
      // KHO-3: tên đủ như web (hãng model · màu), dòng phụ mã · tồn · giữ.
      expect(find.text('YAMAHA Ghế piano BC-1 · Đen'), findsOneWidget);
      expect(find.text('N-0001 · tồn 10 · giữ 2'), findsOneWidget);
      expect(find.text('Còn bán 8'), findsOneWidget);
      // "Hết" của dòng (viên phân đoạn "Hết" cũng có chữ này).
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('kho-item-i-casio')),
          matching: find.text('Hết'),
        ),
        findsOneWidget,
      );
    });
  });

  group('Màn kiểm kê (Kho mới)', () {
    Future<void> pump(WidgetTester t) async {
      t.view.physicalSize = const Size(390, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            khoMoiApiProvider.overrideWithValue(api),
            khoMoiPermsProvider.overrideWithValue(
              const KhoMoiPerms(read: true, adjust: true),
            ),
          ],
          child: const MaterialApp(home: KhoCountPage(countId: 'kk4')),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('khối Đã thấy, phân đoạn, nút Thấy, đếm số, hoàn tất', (
      t,
    ) async {
      await pump(t);
      expect(find.text('KK-0004 · Kho chính'), findsOneWidget);
      expect(find.text('theo sổ 3 cây'), findsOneWidget);
      expect(find.text('Chưa kiểm'), findsWidgets);
      expect(
        find.textContaining('thiếu 1', findRichText: true),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('kho-count-mark-u3')));
      await t.pumpAndSettle();
      expect(server.last('PUT', '/kho/counts/kk4'), {
        'lines': [
          {'unit_id': 'u3', 'r': 'ok'},
        ],
      });
      await t.enterText(find.byKey(const ValueKey('kho-count-scan')), 'X9');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(server.last('POST', '/kho/counts/kk4/scan'), {'serial': 'X9'});
      expect(find.text('Không có cây mang serial X9'), findsOneWidget);
      // Chờ thông báo tự ẩn (nó nằm đè khay đáy).
      await t.pump(const Duration(seconds: 8));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-count-complete')));
      await t.pumpAndSettle();
      await t.tap(find.text('Hoàn tất'));
      await t.pumpAndSettle();
      expect(server.last('POST', '/kho/counts/kk4/complete'), isNotNull);
    });
  });
}

final _units = <Map<String, dynamic>>[
  {
    'id': 'u1',
    'serial': '3156821',
    'kind_id': 'k-up',
    'brand': 'YAMAHA',
    'model': 'U1H',
    'lot_text': 'EP 63',
    'received_at': '2026-11-28',
    'warehouse_id': 'w1',
    'sale': 'available',
    'ws': 32000000,
    'rt': 38500000,
    'cost': 24180000,
    'cost_final': false,
    'days': 3,
    'aged_days': 90,
    'work': {
      'task_id': 't1',
      'title': 'Lấy đàn ra khỏi thùng',
      'state': 'todo',
      'done': 0,
      'total': 3,
      'issue': false,
    },
  },
  {
    'id': 'u2',
    'serial': '',
    'kind_id': 'k-ep',
    'brand': 'KAWAI',
    'model': 'CA49',
    'received_at': '2026-11-01',
    'returned_at': '2026-11-25',
    'sale': 'available',
    'rt': 21500000,
    'days': 6,
    'aged_days': 60,
    'work': {
      'task_id': 't2',
      'title': 'Sửa phím',
      'state': 'doing',
      'done': 1,
      'total': 3,
      'issue': true,
    },
  },
  {
    'id': 'u3',
    'serial': 'Z1234567',
    'kind_id': 'k-ep',
    'brand': 'ROLAND',
    'model': 'FP-30X',
    'lot_text': 'EP 62',
    'sale': 'available',
    'rt': 62000000,
    'days': 75,
    'aged_days': 60,
    'work': null,
  },
];

final _items = <Map<String, dynamic>>[
  {
    'id': 'i-ghe',
    'code': 'N-0001',
    'kind_id': 'k-pk',
    'brand': 'YAMAHA',
    'model': 'Ghế piano BC-1',
    'color': 'Đen',
    'rt': 1500000,
    'qty': 10,
    'held': 2,
    'available': 8,
    'incoming': 0,
    'value': 9000000,
  },
  {
    'id': 'i-casio',
    'code': 'N-0002',
    'kind_id': 'k-epm',
    'brand': 'CASIO',
    'model': 'CDP-S110',
    'color': 'Trắng',
    'rt': 9900000,
    'qty': 2,
    'held': 2,
    'available': 0,
    'incoming': 6,
    'value': 15000000,
  },
];

Map<String, dynamic> _count(String status) => {
  'id': 'kk4',
  'type': 'KK',
  'code': 'KK-0004',
  'date': '2026-12-01',
  'status': status,
  'warehouse_id': 'w1',
  'lines': [
    {'unit_id': 'u1', 'name': 'YAMAHA U1H', 'serial': '3156821', 'r': 'ok'},
    {'unit_id': 'u2', 'name': 'KAWAI CA49', 'serial': '', 'r': null},
    {'unit_id': 'u3', 'name': 'ROLAND FP-30X', 'serial': 'Z1', 'r': null},
  ],
  'qty_lines': [
    {'item_id': 'i-ghe', 'name': 'Ghế piano BC-1', 'sys': 10, 'cnt': 9},
    {'item_id': 'i-p145', 'name': 'YAMAHA P-145', 'sys': 6, 'cnt': null},
  ],
};

class _Server implements HttpClientAdapter {
  final _bodies = <String, Object?>{};
  Map<String, dynamic> lastQuery = const {};

  Map<String, dynamic>? last(String method, String path) =>
      _bodies['$method $path'] as Map<String, dynamic>?;

  Object? _handle(String method, String path, Map<String, dynamic> body) {
    switch ((method, path)) {
      case ('GET', '/kho/meta'):
        return {
          'warehouses': [
            {'id': 'w1', 'name': 'Kho chính', 'is_default': true, 'off': false},
          ],
          'multi_warehouse': false,
          'kinds': [
            {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
            {'id': 'k-ep', 'name': 'Piano điện cũ', 'tracking': 'unit'},
            {'id': 'k-pk', 'name': 'Phụ kiện', 'tracking': 'qty'},
            {'id': 'k-epm', 'name': 'Piano điện mới', 'tracking': 'qty'},
          ],
          'can': {'read': true, 'cost': true, 'adjust': true},
          'doc_types': [
            {'type': 'NL', 'label': 'Nhập lẻ'},
          ],
        };
      case ('GET', '/kho/units'):
        return _Meta(lastQuery['tab'] == 'reserved' ? [] : _units, {
          'total': lastQuery['tab'] == 'reserved' ? 0 : 3,
          'page': 1,
          'per_page': 100,
        });
      case ('GET', '/kho/units/summary'):
        return {
          'tabs': {
            'all': 70,
            'available': 62,
            'reserved': 8,
            'retail': 0,
            'aged': 6,
          },
          'cost': {'available': 1912400000, 'reserved': 300000000},
          'reserved_orders': 3,
          'items': {
            'models': 5,
            'qty': 40,
            'held': 5,
            'available': 35,
            'value': 96400000,
          },
        };
      case ('GET', '/kho/items'):
        return _items;
      case ('GET', '/kho/units/u1'):
        return {
          ..._units.first,
          'work': [
            {
              'task_id': 't1',
              'title': 'Lấy đàn ra khỏi thùng',
              'role': 'refurb',
              'state': 'todo',
              'done': 0,
              'total': 3,
              'step': null,
              'project_name': 'Đội đàn cơ',
            },
          ],
          'ledger': [
            {
              'id': 'm1',
              'date': '2026-11-28',
              'doc_id': 'd1',
              'doc_type': 'NL',
              'doc_code': 'NL-0004',
              'warehouse_id': 'w1',
              'qty_in': 1,
              'qty_out': 0,
            },
          ],
        };
      case ('POST', '/kho/counts/kk4/scan'):
        return {
          'result': body['serial'] == '3156821' ? 'found' : 'unknown',
          'line': {'unit_id': 'u1', 'name': 'YAMAHA U1H'},
          'unit': null,
        };
      case ('PUT', '/kho/counts/kk4'):
        return _count('counting');
      case ('POST', '/kho/counts/kk4/complete'):
        return _count('posted');
      case ('GET', '/kho/docs/kk4'):
        return _count('counting');
      case ('GET', '/kho/docs'):
        return _Meta(
          [_count('counting'), _count('cancelled')],
          {'total': 2, 'page': 1, 'per_page': 20},
        );
    }
    throw StateError('Chưa giả lập: $method $path');
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    if (options.method == 'GET') lastQuery = {...options.queryParameters};
    final data = options.data is Map
        ? jsonDecode(jsonEncode(options.data)) as Map<String, dynamic>
        : <String, dynamic>{};
    if (options.method != 'GET') _bodies['${options.method} $path'] = data;
    final out = _handle(options.method, path, data);
    final body = out is _Meta
        ? {'success': true, 'data': out.data, 'meta': out.meta}
        : {'success': true, 'data': out};
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Meta {
  const _Meta(this.data, this.meta);

  final Object? data;
  final Map<String, Object?> meta;
}
