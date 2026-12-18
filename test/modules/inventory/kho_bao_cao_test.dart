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
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_reports.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_report_models.dart';
import 'package:omni_app/modules/inventory/inventory_module.dart';
import 'package:omni_app/modules/inventory/presentation/kho_aged_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_unit_page.dart';
import 'package:omni_app/modules/orders/orders_module.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// Báo cáo Kho trên app (rà soát Kho/NK/Bán hàng Đợt 5, câu 33–34, 40–41 —
/// artifact `a-aged`, `a-card`): Tồn lâu đọc `/kho/reports/aged`, Thẻ kho của
/// cây đọc `/kho/reports/card`; thiếu `kho.cost` không hiện tiền.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  late _Server server;
  late KhoApi api;

  setUp(() {
    server = _Server();
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = server;
    api = KhoApi(ApiClient(dio));
  });

  group('API báo cáo trên dây', () {
    test('Tồn lâu: 5 mốc, quá ngưỡng, hàng mới, lọc kho / loại', () async {
      final a = await api.aged();
      expect(server.paths.last, 'GET /kho/reports/aged');
      expect(a.bars, [21, 32, 4, 1]);
      expect(a.buckets, [21, 32, 4, 1, 0]);
      expect(a.avgDays, 61);
      expect(a.items.single.overDays, 20);
      await api.aged(warehouseId: 'w1', kindId: 'k-up');
      expect(server.lastQuery, {'warehouse_id': 'w1', 'kind_id': 'k-up'});
      server.lastQuery = const {};
      await api.aged();
      expect(server.lastQuery, isEmpty);
      expect(a.over, (qty: 4, value: 265500000.0));
      expect(a.kinds.singleWhere((k) => k.kindId == 'k-up').threshold, 90);
      expect(a.units.first.unit.name, 'YAMAHA G3');
      expect(a.units.first.overDays, 32);
    });

    test('Thẻ kho: cây + từ ngày, dòng chuyển kho một dòng', () async {
      final c = await api.unitCard('u1', from: '2000-01-01');
      expect(server.lastQuery, {'unit_id': 'u1', 'from': '2000-01-01'});
      expect(c.rows.map((r) => r.kind), [
        KhoCardKind.inbound,
        KhoCardKind.revalue,
        KhoCardKind.transfer,
      ]);
      expect(c.rows.last.toWarehouseIds, ['w2']);
      expect(c.closingQty, 1);
    });
  });

  group('Khung ứng dụng', () {
    const inv = InventoryModule();
    const orders = OrdersModule();
    final manifest = AppManifest(
      shell: true,
      apps: const [
        ManifestApp(
          key: 'sales',
          name: 'Bán hàng',
          order: 1,
          enabled: true,
          items: [
            ManifestItem('orders'),
            ManifestItem('sales_preorders'),
            ManifestItem('sales_stock'),
          ],
        ),
        ManifestApp(
          key: 'stock',
          name: 'Kho',
          order: 3,
          enabled: true,
          items: [
            ManifestItem('inventory_lots'),
            ManifestItem('inventory_stock'),
            ManifestItem('kho_nxt', group: 'reports'),
            ManifestItem('kho_card', group: 'reports'),
            ManifestItem('kho_aged', group: 'reports'),
            ManifestItem('kho_flow', group: 'reports'),
          ],
        ),
      ],
    );

    AppShellLayout layout({bool kho = true}) {
      final policy = AccessPolicy({
        'inventory.read',
        'kho.read',
        'orders.read',
      });
      final entries = [...inv.navEntries(), ...orders.navEntries()];
      return buildAppShellLayout(
        manifest: manifest,
        declared: entries,
        visible: [
          for (final e in entries)
            if (e.access.isSatisfiedBy(policy)) e,
        ],
        routes: {
          for (final r in [...inv.routes(), ...orders.routes()]) r.name: r,
        },
        allowed: (r) => r.access.isSatisfiedBy(policy),
        supports: (c) => kho || c != 'kho',
      );
    }

    test(
      'Đơn đặt trước là thẻ của Đơn hàng; Báo cáo kho: Nhập–xuất–tồn có '
      'thẻ Thẻ kho · Luồng hàng, Tồn lâu là thẻ của Tồn kho (Bản Chính 6D)',
      () {
        final on = layout();
        final sales = on.byKey('sales')!;
        expect(
          sales.all.map((i) => i.entry.routeName),
          isNot(contains('orders.preorders')),
        );
        expect(sales.hostRouteOf('orders.preorders'), 'inventory.orders');
        expect(sales.contains('orders.preorders'), isTrue);
        final stock = on.byKey('stock')!;
        expect(stock.reports.map((i) => i.entry.routeName), ['kho.nxt']);
        expect(stock.reports.map((i) => tabLabelOf(i.entry)), ['Nhập xuất']);
        expect(stock.tabsOf('kho.nxt').map((i) => i.entry.label), [
          'Thẻ kho',
          'Luồng hàng',
        ]);
        expect(stock.hostRouteOf('kho.aged'), 'kho.stock');
      },
    );

    test('API không có capability kho: không có ứng dụng Kho', () {
      expect(layout(kho: false).byKey('stock'), isNull);
    });
  });

  Widget app(Widget home, {bool cost = true}) {
    // Thiếu `kho.cost`: API bỏ mọi trường giá trị.
    server.noCost = !cost;
    return ProviderScope(
      overrides: [
        khoApiProvider.overrideWithValue(api),
        khoPermsProvider.overrideWithValue(KhoPerms(read: true, cost: cost)),
        inventoryPermsProvider.overrideWithValue(
          const InventoryPerms(read: true),
        ),
        khoTodayProvider.overrideWithValue('2026-12-07'),
      ],
      child: MaterialApp(home: home),
    );
  }

  Future<void> size(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  group('Màn Tồn lâu', () {
    testWidgets('vốn quá ngưỡng, thanh tuổi, nhóm theo loại + ngưỡng', (
      t,
    ) async {
      await size(t);
      await t.pumpWidget(app(const KhoAgedPage()));
      await t.pumpAndSettle();
      expect(find.text('Vốn quá ngưỡng'), findsOneWidget);
      expect(find.text('265.500.000đ'), findsOneWidget);
      expect(find.text('tuổi tồn TB 61 ngày'), findsOneWidget);
      // 5 mốc tuổi như API (artifact kho-aged `stat5`).
      for (final l in ['0–30', '31–90', '91–180', '181–365', 'trên 365']) {
        expect(find.text(l), findsOneWidget, reason: l);
      }
      // Dòng cây hiện giá vốn (khớp tổng vốn), không hiện giá lẻ.
      expect(find.text('20.000.000đ'), findsOneWidget);
      expect(find.text('52.000.000đ'), findsNothing);
      expect(find.text('+32 ngày'), findsOneWidget);
      expect(find.text('2840117 · 212 ngày · ngưỡng 180'), findsOneWidget);
      expect(
        find.text('Chưa có serial · khách trả 20/08 · 104 ngày · ngưỡng 90'),
        findsOneWidget,
      );
      // Hàng mới quá ngưỡng ở viên thứ hai; chạm mở thẻ kho của mã.
      await t.ensureVisible(find.byKey(const ValueKey('kho-aged-tab-items')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-aged-tab-items')));
      await t.pumpAndSettle();
      expect(find.text('YAMAHA P-145 Đen'), findsOneWidget);
      expect(find.text('+20 ngày'), findsOneWidget);
      expect(find.text('54.000.000đ'), findsOneWidget);
    });

    testWidgets('thiếu kho.cost: chỉ số cây, không tiền vốn', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoAgedPage(), cost: false));
      await t.pumpAndSettle();
      expect(find.text('Cây quá ngưỡng'), findsWidgets);
      expect(find.text('Vốn quá ngưỡng'), findsNothing);
      expect(find.text('265.500.000đ'), findsNothing);
      // Thiếu quyền giá vốn: dòng cây hiện giá lẻ.
      expect(find.text('52.000.000đ'), findsOneWidget);
    });

    testWidgets('không cây quá ngưỡng: trạng thái trống', (t) async {
      await size(t);
      server.agedEmpty = true;
      await t.pumpWidget(app(const KhoAgedPage()));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-aged-empty')), findsOneWidget);
    });
  });

  test('Tồn lâu Excel: cột như web, cây rồi hàng mới', () {
    final a = KhoAged.fromJson(_aged());
    const meta = KhoMeta(
      kinds: [KhoKind(id: 'k-up', name: 'Piano Upright cũ')],
    );
    final rows = khoAgedExcelRows(a, meta, money: true);
    expect(rows.length, 5);
    expect(rows.first.keys.take(4), [
      'Hàng',
      'Loại hàng',
      'Serial',
      'Lô / nguồn',
    ]);
    expect(rows[1]['Loại hàng'], 'Piano Upright cũ');
    expect(rows[1]['Quá'], 43);
    expect(rows.last['Số lượng'], 6);
    expect(
      khoAgedExcelRows(a, meta, money: false).first.containsKey('Giá vốn (₫)'),
      isFalse,
    );
    expect(
      khoPeriodShort(const KhoPeriod('2026-12-01', '2026-12-07'), '2026-12-07'),
      'Tháng 12',
    );
  });

  group('Thẻ kho của cây (Lịch sử ›)', () {
    testWidgets('chi tiết cây: Giữ cho đơn + dòng Lịch sử đếm dòng thẻ', (
      t,
    ) async {
      await size(t);
      await t.pumpWidget(app(const KhoUnitPage(unitId: 'u1')));
      await t.pumpAndSettle();
      expect(find.text('DH-0253'), findsOneWidget);
      expect(find.text('Chị Lan Anh'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('kho-unit-history')),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('kho-unit-history')));
      await t.pumpAndSettle();
      expect(find.byType(KhoUnitCardPage), findsOneWidget);
    });

    testWidgets('tên dòng nói việc, mới nhất trước', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoUnitCardPage(unitId: 'u1')));
      await t.pumpAndSettle();
      expect(find.text('Chuyển sang Showroom Cầu Giấy'), findsOneWidget);
      expect(find.text('tồn 1'), findsOneWidget);
      expect(find.text('Chốt giá vốn lô EP 63'), findsOneWidget);
      expect(find.text('24.180.000đ'), findsWidgets);
      expect(
        find.text('29/11/2026 · trước 24.300.000đ · Kho chính'),
        findsOneWidget,
      );
      expect(find.text('Nhận lô EP 63'), findsOneWidget);
      // Mới nhất trước: chuyển kho (30/11) trên nhận lô (28/11).
      expect(
        t.getTopLeft(find.text('Chuyển sang Showroom Cầu Giấy')).dy,
        lessThan(t.getTopLeft(find.text('Nhận lô EP 63')).dy),
      );
    });

    testWidgets('thiếu kho.cost: chốt giá vốn không ghi tiền', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoUnitCardPage(unitId: 'u1'), cost: false));
      await t.pumpAndSettle();
      expect(find.text('Chốt giá vốn lô EP 63'), findsOneWidget);
      expect(find.textContaining('trước'), findsNothing);
      expect(find.text('29/11/2026 · GV-0012 · Kho chính'), findsOneWidget);
    });
  });
}

final _agedUnits = [
  {
    'id': 'g3',
    'cost': 150000000,
    'serial': '2840117',
    'kind_id': 'k-gr',
    'brand': 'YAMAHA',
    'model': 'G3',
    'lot_text': 'EP 55',
    'sale': 'available',
    'rt': 175000000,
    'days': 212,
    'aged_days': 180,
    'over_days': 32,
    'work': {'state': 'done'},
  },
  {
    'id': 'u2h',
    'cost': 20000000,
    'serial': '4410238',
    'kind_id': 'k-up',
    'brand': 'YAMAHA',
    'model': 'U2H',
    'lot_text': 'EP 58',
    'sale': 'available',
    'rt': 52000000,
    'days': 133,
    'aged_days': 90,
    'over_days': 43,
    'work': {'state': 'done'},
  },
  {
    'id': 'ux3',
    'serial': '',
    'kind_id': 'k-up',
    'brand': 'YAMAHA',
    'model': 'UX3',
    'returned_at': '2026-08-20',
    'sale': 'available',
    'rt': 58000000,
    'days': 104,
    'aged_days': 90,
    'over_days': 14,
    'work': {'state': 'doing'},
  },
  {
    'id': 'fp',
    'serial': 'Z1234567',
    'kind_id': 'k-ep',
    'brand': 'ROLAND',
    'model': 'FP-30X',
    'lot_text': 'EP 62',
    'sale': 'available',
    'rt': 12500000,
    'days': 75,
    'aged_days': 60,
    'over_days': 15,
    'work': null,
  },
];

Map<String, dynamic> _aged({bool empty = false}) => {
  'as_of': '2026-12-02',
  'buckets': [],
  'kinds': [
    {'kind_id': 'k-up', 'kind_name': 'Piano Upright cũ', 'threshold': 90},
    {'kind_id': 'k-gr', 'kind_name': 'Piano Grand cũ', 'threshold': 180},
    {'kind_id': 'k-ep', 'kind_name': 'Piano điện cũ', 'threshold': 60},
  ],
  'totals': {
    'qty': 58,
    'counts': [21, 32, 4, 1, 0],
    'over': {'qty': empty ? 0 : 4, 'value': empty ? 0 : 265500000},
    'avg_days': 61,
  },
  'units': empty ? [] : _agedUnits,
  'units_total': empty ? 0 : 4,
  'items': empty
      ? []
      : [
          {
            'id': 'it-p145',
            'code': 'N-0002',
            'name': 'YAMAHA P-145 Đen',
            'kind_id': 'k-new',
            'qty': 6,
            'value': 54000000,
            'since': '2026-08-20',
            'days': 110,
            'threshold': 90,
            'over_days': 20,
          },
        ],
  'items_total': empty ? 0 : 1,
};

final _card = {
  'subject': {'type': 'unit', 'id': 'u1'},
  'opening': {'qty': 0, 'value': 0},
  'rows': [
    {
      'date': '2026-11-28',
      'doc_type': 'LO',
      'doc_label': 'Nhận lô',
      'doc_code': 'LO-0063',
      'kind': 'in',
      'warehouse_id': 'w1',
      'qty_in': 1,
      'qty_out': 0,
      'value': 24300000,
      'balance': {'qty': 1, 'value': 24300000},
      'note': {'lot_id': 'l63', 'lot_code': 'EP 63'},
    },
    {
      'date': '2026-11-29',
      'doc_type': 'GV',
      'doc_label': 'Chốt giá vốn',
      'doc_code': 'GV-0012',
      'kind': 'revalue',
      'warehouse_id': 'w1',
      'qty_in': 0,
      'qty_out': 0,
      'value': -120000,
      'balance': {'qty': 1, 'value': 24180000},
      'note': {'lot_id': 'l63', 'lot_code': 'EP 63'},
    },
    {
      'date': '2026-11-30',
      'doc_type': 'CK',
      'doc_label': 'Chuyển kho',
      'doc_code': 'CK-0011',
      'kind': 'transfer',
      'muted': true,
      'warehouse_id': 'w1',
      'qty_in': 0,
      'qty_out': 0,
      'value': 0,
      'from_warehouse_ids': ['w1'],
      'to_warehouse_ids': ['w2'],
      'balance': {'qty': 1, 'value': 24180000},
      'note': {},
    },
  ],
  'closing': {'qty': 1, 'value': 24180000},
  'truncated': false,
};

/// Bỏ khoá giá trị như API khi thiếu `kho.cost` (`KhoPresenter::report`).
Object? _noCost(Object? v) {
  if (v is Map) {
    return {
      for (final e in v.entries)
        if (!const {'value', 'values', 'cost'}.contains(e.key))
          e.key: _noCost(e.value),
    };
  }
  if (v is List) return [for (final x in v) _noCost(x)];
  return v;
}

class _Server implements HttpClientAdapter {
  final paths = <String>[];
  Map<String, dynamic> lastQuery = const {};
  bool agedEmpty = false;

  /// Người xem thiếu `kho.cost`: trả như API thật (bỏ trường giá trị).
  bool noCost = false;

  Object? _handle(String method, String path) {
    switch ((method, path)) {
      case ('GET', '/kho/meta'):
        return {
          'warehouses': [
            {'id': 'w1', 'name': 'Kho chính'},
            {'id': 'w2', 'name': 'Showroom Cầu Giấy'},
          ],
          'kinds': [
            {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
            {'id': 'k-gr', 'name': 'Piano Grand cũ', 'tracking': 'unit'},
            {'id': 'k-ep', 'name': 'Piano điện cũ', 'tracking': 'unit'},
          ],
          'doc_types': [],
        };
      case ('GET', '/kho/reports/aged'):
        return _aged(empty: agedEmpty);
      case ('GET', '/kho/reports/card'):
        return _card;
      case ('GET', '/kho/units/u1'):
        return {
          'id': 'u1',
          'serial': '3156821',
          'kind_id': 'k-up',
          'brand': 'YAMAHA',
          'model': 'U1H',
          'lot_id': 'l63',
          'lot_text': 'EP 63',
          'received_at': '2026-11-28',
          'warehouse_id': 'w2',
          'sale': 'reserved',
          'order_id': 'o253',
          'rt': 38500000,
          'ws': 32000000,
          'cost': 24180000,
          'work': [],
          'ledger': [],
        };
      case ('GET', '/orders/o253'):
        return {
          'id': 'o253',
          'code': 'DH-0253',
          'customer_name': 'Chị Lan Anh',
        };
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
    paths.add('${options.method} $path');
    if (options.method == 'GET' && path.startsWith('/kho/reports')) {
      lastQuery = {...options.queryParameters};
    }
    final out = _handle(options.method, path);
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': noCost ? _noCost(out) : out}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
