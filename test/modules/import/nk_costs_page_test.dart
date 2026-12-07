import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_rail.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/module/module_route.dart';
import 'package:omni_app/modules/import/application/nk_cost_providers.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/data/nk_api.dart';
import 'package:omni_app/modules/import/domain/nk_costs.dart';
import 'package:omni_app/modules/import/import_module.dart';
import 'package:omni_app/modules/import/routes.dart';
import 'package:omni_app/modules/inventory/application/kho_moi_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/inventory_module.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

import 'nk_fakes.dart';

/// NK-5: Chi phí nhập hàng (nk-costs · nk-filter · nk-cost-pick), Chia khoản
/// chi cho nhiều lô (nk-split · nk-money-del), Khoản chia nhiều lô
/// (nk-splits), menu Nhập khẩu + Kho.
void main() {
  const full = NkCostPerms(
    view: true,
    split: true,
    pay: true,
    lot: true,
    close: true,
  );

  // Bốn lô: EP 63 về kho chốt được ngay, EP 64 đang về còn nợ (có khoản bảng
  // kê = phí dịch vụ hải quan), EP 66 đã chốt đơn, EP 50 đã chốt giá vốn.
  final lots = <String, KhoLot>{
    'l63': const KhoLot(
      id: 'l63',
      code: 'EP 63',
      supplierId: 's2',
      supplierName: 'Osaka Piano',
      status: 'received',
      appliedRate: 210,
      costs: [
        KhoLotCost(
          cid: 'a1',
          name: 'Tiền hàng theo invoice',
          jpy: 420000,
          vnd: 88200000,
          status: KhoCostStatus.paid,
        ),
        KhoLotCost(
          cid: 'a2',
          name: 'Thuế nhập khẩu',
          vnd: 9800000,
          status: KhoCostStatus.paid,
        ),
      ],
      totals: KhoLotTotals(
        units: 3,
        received: 3,
        goodsYen: 420000,
        dueYen: 0,
        paidVnd: 98000000,
        suggestedRate: 212.5,
        diffVnd: 1200000,
        readyToClose: true,
      ),
    ),
    'l64': const KhoLot(
      id: 'l64',
      code: 'EP 64',
      supplierId: 's1',
      supplierName: 'Tokyo Gakki',
      status: 'in_transit',
      rate: 186,
      orderedAt: '2026-10-20',
      costs: [
        KhoLotCost(
          cid: 'k1',
          name: 'Tiền hàng thanh toán ngoài · lần 1',
          jpy: 1440000,
          vnd: 233856000,
          status: KhoCostStatus.paid,
        ),
        KhoLotCost(cid: 'k2', name: 'lần 2', jpy: 1250000),
        KhoLotCost(
          cid: 'k3',
          name: 'Phí dịch vụ hải quan BK-1',
          vnd: 5000000,
          status: KhoCostStatus.paid,
          billId: 'bk-1',
        ),
        KhoLotCost(
          cid: 'k4',
          name: 'Phí thanh toán',
          vnd: 850000,
          status: KhoCostStatus.paid,
        ),
      ],
      totals: KhoLotTotals(
        units: 54,
        goodsYen: 4200000,
        dueYen: 1250000,
        paidVnd: 239706000,
        plannedCosts: 1,
      ),
    ),
    'l66': const KhoLot(
      id: 'l66',
      code: 'EP 66',
      supplierId: 's1',
      supplierName: 'Tokyo Gakki',
      orderedAt: '2026-11-20',
      rate: 186,
      costs: [],
      totals: KhoLotTotals(
        units: 3,
        newsQty: 10,
        goodsYen: 437000,
        dueYen: 437000,
      ),
    ),
    'l50': const KhoLot(
      id: 'l50',
      code: 'EP 50',
      supplierId: 's2',
      supplierName: 'Osaka Piano',
      status: 'received',
      closed: true,
      closedRate: 209.8,
      costs: [
        KhoLotCost(
          cid: 'c1',
          name: 'Tiền hàng',
          jpy: 300000,
          vnd: 63000000,
          status: KhoCostStatus.paid,
        ),
      ],
      totals: KhoLotTotals(
        units: 1,
        goodsYen: 300000,
        dueYen: 0,
        paidVnd: 63000000,
      ),
    ),
  };

  const groups = [
    NkCostSplit(
      id: 'g1',
      name: 'Bảo hiểm hàng hóa',
      amount: 7810000,
      paid: true,
      date: '2026-12-05',
      lots: [
        NkSplitLot(lotId: 'l63', code: 'EP 63', amount: 2860000),
        NkSplitLot(lotId: 'l64', code: 'EP 64', amount: 4950000),
      ],
    ),
    NkCostSplit(
      id: 'g2',
      name: 'Phí LCC',
      amount: 3150000,
      by: NkSplitBy.manual,
      paid: true,
      date: '2026-10-20',
      lots: [
        NkSplitLot(lotId: 'l63', code: 'EP 63', amount: 1150000),
        NkSplitLot(lotId: 'l66', code: 'EP 66', amount: 2000000),
      ],
    ),
  ];

  late GoRouter router;

  Future<FakeNkApi> pump(
    WidgetTester t, {
    NkCostPerms perms = full,
    String initial = ImportRoutes.costsPath,
    String? lockedThrough = '2026-10',
  }) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = FakeNkApi(fakeLots)..splits = groups;
    GoRoute go(ModuleRoute r) => GoRoute(
      path: r.path,
      name: r.name,
      builder: r.builder,
      routes: [for (final c in r.children) go(c)],
    );
    final costs = const ImportModule().routes().singleWhere(
      (r) => r.name == ImportRoutes.costs,
    );
    router = GoRouter(initialLocation: initial, routes: [go(costs)]);
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          nkApiProvider.overrideWithValue(api),
          nkPermsProvider.overrideWithValue(fullNkPerms),
          nkCostPermsProvider.overrideWithValue(perms),
          nkTodayProvider.overrideWithValue('2026-12-07'),
          nkLockedThroughProvider.overrideWithValue(lockedThrough),
          khoMoiApiProvider.overrideWithValue(FakeKhoMoiApi(lots: lots)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  String location() => router.state.matchedLocation;

  String statOf(WidgetTester t, String key) =>
      t.widget<Semantics>(find.byKey(ValueKey(key))).properties.label!;

  group('Chi phí nhập hàng', () {
    testWidgets('thẻ tổng như API, Chưa chốt mặc định, dòng lô như web', (
      t,
    ) async {
      await pump(t);
      expect(find.text('Còn phải trả nhà cung cấp'), findsOneWidget);
      expect(find.text('1.687.000 ¥'), findsOneWidget);
      expect(find.text('2 lô'), findsOneWidget, reason: 'lô chưa trả đủ');
      expect(statOf(t, 'nk-costs-paid'), 'Đã chi cho các lô này: 337.706.000đ');
      expect(statOf(t, 'nk-costs-lots'), 'Lô đang theo dõi: 3 lô');
      expect(statOf(t, 'nk-costs-ready'), 'Chốt giá vốn được ngay: 1 lô');
      // Dòng: tổng chi lô; cần trả + tỉ lệ; nhãn trạng thái.
      expect(find.text('EP 64 · Tokyo Gakki'), findsOneWidget);
      expect(find.text('239.706.000đ'), findsOneWidget);
      expect(find.text('Còn 1.250.000 ¥ · 186,00'), findsOneWidget);
      expect(find.text('Đang về'), findsOneWidget);
      expect(find.text('Đã trả đủ · gợi ý 212,50'), findsOneWidget);
      expect(find.text('Chốt được ngay'), findsOneWidget);
      expect(find.text('Còn 437.000 ¥ · 186,00'), findsOneWidget);
      expect(find.text('Đã chốt đơn'), findsOneWidget);
      expect(find.text('EP 50 · Osaka Piano'), findsNothing);
      await tapSegment(t, 'nk-costs-seg', 'Tất cả');
      expect(find.text('EP 50 · Osaka Piano'), findsOneWidget);
      expect(find.text('Đã trả đủ · đã chốt 209,80'), findsOneWidget);
      expect(find.text('Đã chốt giá vốn'), findsOneWidget);
    });

    testWidgets('chạm "Chốt giá vốn được ngay" lọc lô; chạm lại bỏ lọc', (
      t,
    ) async {
      await pump(t);
      await tapKey(t, 'nk-costs-ready');
      expect(find.text('EP 63 · Osaka Piano'), findsOneWidget);
      expect(find.text('EP 64 · Tokyo Gakki'), findsNothing);
      expect(statOf(t, 'nk-costs-lots'), 'Lô đang theo dõi: 1 lô');
      await tapKey(t, 'nk-costs-ready');
      expect(find.text('EP 64 · Tokyo Gakki'), findsOneWidget);
    });

    testWidgets('ô tìm theo NCC, không dấu', (t) async {
      await pump(t);
      await t.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('nk-costs-search')),
          matching: find.byType(EditableText),
        ),
        'osaka',
      );
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('EP 63 · Osaka Piano'), findsOneWidget);
      expect(find.text('EP 64 · Tokyo Gakki'), findsNothing);
    });

    testWidgets('chạm lô: tóm tắt chi phí → Thanh toán lô dưới nhánh này', (
      t,
    ) async {
      await pump(t);
      await t.tap(find.text('EP 63 · Osaka Piano'));
      await t.pumpAndSettle();
      expect(find.text('Lô EP 63'), findsOneWidget);
      expect(find.text('88.200.000đ'), findsOneWidget, reason: 'tiền hàng');
      expect(find.text('9.800.000đ'), findsOneWidget, reason: 'thuế và phí');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nk-costs-sheet-total')),
          matching: find.text('98.000.000đ'),
        ),
        findsOneWidget,
      );
      expect(find.text('1.200.000đ'), findsOneWidget, reason: 'chênh lệch');
      expect(find.text('210,00 · tạm'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-costs-close')), findsOneWidget);
      await tapKey(t, 'nk-costs-sheet-pay');
      expect(location(), '/import/costs/l63/pay');
    });

    testWidgets('lô đang về: không có Chốt giá vốn; chênh chỉ khi trả đủ', (
      t,
    ) async {
      await pump(t);
      await t.tap(find.text('EP 64 · Tokyo Gakki'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('nk-costs-close')), findsNothing);
      expect(
        find.text('Chỉ so sánh khi lô đã trả đủ tiền hàng'),
        findsOneWidget,
      );
      expect(find.text('4 khoản · 1 dự kiến'), findsOneWidget);
    });

    testWidgets('+ → Thêm khoản thanh toán → chọn lô → Thanh toán lô', (
      t,
    ) async {
      await pump(t);
      await tapKey(t, 'nk-costs-add');
      await tapKey(t, 'nk-costs-add-pay');
      // Lô chưa chốt lên trước, lô đã chốt cuối.
      final y66 = t
          .getTopLeft(find.byKey(const ValueKey('nk-cost-pick-l66')))
          .dy;
      final y50 = t
          .getTopLeft(find.byKey(const ValueKey('nk-cost-pick-l50')))
          .dy;
      expect(y66 < y50, isTrue);
      expect(
        t
            .widget<FilledButton>(
              find.byKey(const ValueKey('nk-cost-pick-next')),
            )
            .onPressed,
        isNull,
      );
      await tapKey(t, 'nk-cost-pick-l64');
      await tapKey(t, 'nk-cost-pick-next');
      expect(location(), '/import/costs/l64/pay');
    });

    testWidgets('không kho.cost: báo cần quyền, không nút +', (t) async {
      await pump(t, perms: const NkCostPerms());
      expect(find.text('Cần quyền xem giá vốn'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-costs-add')), findsNothing);
    });

    testWidgets('chỉ xem (thiếu kho.write | finance.expenses): không chia', (
      t,
    ) async {
      await pump(t, perms: const NkCostPerms(view: true, lot: true));
      expect(find.byKey(const ValueKey('nk-costs-add')), findsNothing);
      expect(find.byKey(const ValueKey('nk-costs-splits')), findsNothing);
      expect(find.byKey(const ValueKey('nk-costs-export')), findsOneWidget);
    });
  });

  group('Chia khoản chi cho nhiều lô', () {
    testWidgets('mới: "Dịch vụ hải quan" chặn lô có bảng kê; chia theo ¥', (
      t,
    ) async {
      final api = await pump(
        t,
        initial: '/import/costs/splits/${ImportRoutes.newSplit}',
      );
      expect(find.text('Chia khoản chi cho nhiều lô'), findsOneWidget);
      expect(find.text('Dịch vụ hải quan'), findsOneWidget);
      // EP 64 có bảng kê → bị chặn; EP 50 đã chốt → không chọn sẵn.
      expect(find.byKey(const ValueKey('nk-split-lot-l64')), findsNothing);
      expect(find.byKey(const ValueKey('nk-split-lot-l50')), findsNothing);
      expect(find.text('2 LÔ'), findsOneWidget);
      expect(filled(t, 'nk-split-save').onPressed, isNull);
      await tapKey(t, 'nk-split-amount');
      await typeMoney(t, '1000000');
      // 1.000.000 × 437.000 / 857.000 = 509.918; lô cuối nhận phần dư.
      expect(find.text('509.918đ'), findsOneWidget);
      expect(find.text('490.082đ'), findsOneWidget);
      expect(find.text('Đã chia 1.000.000đ trên 1.000.000đ'), findsOneWidget);
      expect(find.text('Ghi vào 2 lô · 1.000.000đ'), findsOneWidget);
      // Chọn lô: EP 64 không tích được.
      await tapKey(t, 'nk-split-pick');
      expect(
        find.text('Đã có phí dịch vụ hải quan, không chia thêm'),
        findsOneWidget,
      );
      await tapKey(t, 'nk-split-pick-done');
      await tapKey(t, 'nk-split-save');
      expect(api.splitSaves.single.$1, isNull);
      expect(api.splitSaves.single.$2, {
        'name': 'Dịch vụ hải quan',
        'amount': 1000000,
        'date': '2026-12-07',
        'status': 'paid',
        'account_id': null,
        'by': 'yen',
        'lots': [
          {'lot_id': 'l66'},
          {'lot_id': 'l63'},
        ],
      });
      expect(location(), '/import/costs/splits');
    });

    testWidgets('tự nhập lệch: báo lệch, khoá nút', (t) async {
      await pump(t, initial: '/import/costs/splits/new');
      await tapKey(t, 'nk-split-amount');
      await typeMoney(t, '500000');
      await tapSegment(t, 'nk-split-by', 'Tự nhập');
      await tapKey(t, 'nk-split-lot-l66');
      await typeMoney(t, '100000', clear: 6);
      expect(find.textContaining('lệch −'), findsOneWidget);
      expect(filled(t, 'nk-split-save').onPressed, isNull);
    });

    testWidgets('422 lots: lỗi dưới mục Các lô, nút mở lại', (t) async {
      final api = await pump(t, initial: '/import/costs/splits/new');
      await tapKey(t, 'nk-split-amount');
      await typeMoney(t, '1000000');
      api.failNext = const ValidationException(
        'x',
        errors: {
          'lots': [
            'Lô EP 63 đã có phí dịch vụ hải quan. Mỗi lô chỉ ghi một lần.',
          ],
        },
      );
      await tapKey(t, 'nk-split-save');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nk-split-lots-error')),
          matching: find.text(
            'Lô EP 63 đã có phí dịch vụ hải quan. Mỗi lô chỉ ghi một lần.',
          ),
        ),
        findsOneWidget,
      );
      expect(filled(t, 'nk-split-save').onPressed, isNotNull);
      expect(location(), '/import/costs/splits/new');
    });

    testWidgets('danh sách → sửa → Xoá hỏi lại nêu số + lô', (t) async {
      final api = await pump(t, initial: '/import/costs/splits');
      expect(find.text('Khoản chia nhiều lô'), findsOneWidget);
      expect(find.text('Bảo hiểm hàng hóa · 05/12'), findsOneWidget);
      expect(find.text('Theo tiền yên · EP 63 · EP 64'), findsOneWidget);
      expect(find.text('7.810.000đ'), findsOneWidget);
      await t.tap(find.text('Bảo hiểm hàng hóa · 05/12'));
      await t.pumpAndSettle();
      expect(find.text('Sửa khoản chia nhiều lô'), findsOneWidget);
      await tapKey(t, 'nk-split-delete');
      expect(
        find.text('Xoá khoản "Bảo hiểm hàng hóa" khỏi 2 lô?'),
        findsOneWidget,
      );
      expect(find.text('7.810.000đ · EP 63, EP 64'), findsOneWidget);
      await t.tap(find.text('Xoá'));
      await t.pumpAndSettle();
      expect(api.splitDeletes, ['g1']);
    });

    testWidgets('khoản đã trả trong tháng khoá sổ: chỉ xem', (t) async {
      await pump(t, initial: '/import/costs/splits/g2');
      expect(find.textContaining('Tháng 10/2026 đã khoá sổ.'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-split-dock')), findsNothing);
      expect(find.byKey(const ValueKey('nk-split-delete')), findsNothing);
    });

    testWidgets('không quyền chia: báo cần quyền', (t) async {
      await pump(
        t,
        initial: '/import/costs/splits/new',
        perms: const NkCostPerms(view: true),
      );
      expect(find.text('Bạn chưa có quyền chia khoản chi'), findsOneWidget);
    });
  });

  group('Menu (nk-menu, kho)', () {
    test('route: khoản chia khai trước cây lô', () {
      final r = const ImportModule().routes().singleWhere(
        (r) => r.name == ImportRoutes.costs,
      );
      expect(r.path, '/import/costs');
      expect(r.children.map((c) => c.path), ['splits', ':lotId']);
      expect(r.children.first.children.single.path, ':sid');
      expect(r.children.last.name, 'import.costs.lot');
    });

    AppShellLayout layout(Set<String> perms) {
      final policy = AccessPolicy(perms);
      const module = ImportModule();
      const inv = InventoryModule();
      final entries = [...module.navEntries(), ...inv.navEntries()];
      final routes = [...module.routes(), ...inv.routes()];
      return buildAppShellLayout(
        manifest: const AppManifest(
          shell: true,
          apps: [
            ManifestApp(
              key: 'stock',
              name: 'Kho',
              order: 1,
              enabled: true,
              items: [
                ManifestItem('kho_lots'),
                ManifestItem('kho_suppliers'),
                ManifestItem('kho_costs'),
              ],
            ),
            ManifestApp(
              key: 'import',
              name: 'Nhập khẩu',
              order: 4,
              enabled: true,
              items: [
                ManifestItem('nk_track'),
                ManifestItem('nk_lots'),
                ManifestItem('nk_suppliers'),
                ManifestItem('nk_costs'),
              ],
            ),
          ],
        ),
        declared: entries,
        visible: [
          for (final e in entries)
            if (e.access.isSatisfiedBy(policy)) e,
        ],
        routes: {for (final r in routes) r.name: r},
        allowed: (r) => r.access.isSatisfiedBy(policy),
        supports: (_) => true,
      );
    }

    test('kho.cost: Chi phí nhập hàng ở nhóm Đơn mua và ở Kho, cùng màn', () {
      final l = layout({'nk.read', 'kho.read', 'kho.cost'});
      final nk = l.byKey('import')!;
      expect(nk.items.map((i) => i.key), [
        'nk_track',
        'nk_lots',
        'nk_suppliers',
        'nk_costs',
      ]);
      final rail = railEntriesOf(nk);
      expect(rail[1].items.map((i) => i.key), [
        'nk_lots',
        'nk_suppliers',
        'nk_costs',
      ]);
      final kho = l.byKey('stock')!;
      final costs = kho.items.singleWhere((i) => i.key == 'kho_costs');
      expect(costs.entry.routeName, 'import.costs');
      expect(costs.entry.label, 'Chi phí nhập hàng');
      expect(tabLabels['import.costs'], 'Chi phí');
    });

    test('thiếu kho.cost: ẩn ở cả hai ứng dụng', () {
      final l = layout({'nk.read', 'kho.read'});
      expect(
        l.byKey('import')!.items.map((i) => i.key),
        isNot(contains('nk_costs')),
      );
      expect(
        l.byKey('stock')?.items.map((i) => i.key) ?? const <String>[],
        isNot(contains('kho_costs')),
      );
    });
  });
}
