import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_rail.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/modules/import/import_module.dart';
import 'package:omni_app/modules/inventory/inventory_module.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// Cột nhóm của ngăn menu (duyệt 05/12/2026) — cùng luật với
/// `omni-flow/src/config/app-rail.ts`, thêm nhóm Nhân sự chỉ trên app.
ShellItem _item(String key, {String? route, String? web}) => ShellItem(
  key: key,
  webUrl: web,
  entry: ModuleNavEntry(
    moduleId: 't',
    label: key,
    icon: LucideIcons.circle,
    selectedIcon: LucideIcons.circle,
    routeName: route ?? appItemSpecs[key]?.routeName ?? key,
    area: NavArea.sales,
  ),
);

ShellApp _app(String key, List<ShellItem> items, [List<ShellItem>? reports]) =>
    ShellApp(
      key: key,
      name: key,
      icon: LucideIcons.circle,
      items: items,
      reports: reports ?? const [],
    );

List<String> _keys(List<RailEntry> rail) => [
  for (final e in rail)
    e.isGroup ? '${e.key}=${e.items.map((i) => i.key).join('+')}' : e.key,
];

void main() {
  test('Kho: khoá cũ inventory_* vào nhóm theo màn; trang theo thứ tự web', () {
    // Khung giữ khoá đứng trước khi hai khoá cùng màn (inventory_stock thay
    // kho_stock…), như bản khai báo thật.
    final rail = railEntriesOf(
      _app(
        'stock',
        [
          _item('inventory_lots'),
          _item('inventory_stock'),
          _item('inventory_reservations'),
          _item('inventory_delivered'),
          _item('kho_suppliers'),
          _item('kho_adjust'),
        ],
        [_item('kho_aged')],
      ),
    );
    expect(_keys(rail), [
      'group:inbound=inventory_lots+kho_suppliers',
      // Tồn kho như web (KHO-1): Tồn kho · Kiểm kê · Điều chỉnh kho.
      'group:stock=inventory_stock+inventory_reservations+kho_adjust',
      // Xuất hàng chỉ còn Hàng đã giao thấy được: ô thường.
      'inventory_delivered',
      'kho_aged',
    ]);
    expect(rail.last.divider, isTrue, reason: 'một báo cáo: ô lẻ có vạch kẻ');
    expect(rail[0].label, 'Nhập hàng');
    expect(rail[1].label, 'Tồn kho');
    expect(rail[1].contains('kho.counts'), isTrue);
  });

  test('Kho: 4 nhóm web khi mọi mục có màn; Danh mục là ô thường', () {
    final rail = railEntriesOf(
      _app(
        'stock',
        [
          for (final k in [
            'kho_stock',
            'kho_new_goods',
            'kho_catalog',
            'kho_in',
            'kho_lots',
            'kho_counts',
            'kho_out',
            'kho_returns',
          ])
            _item(k),
        ],
        [_item('kho_aged'), _item('kho_nxt', route: 'nxt')],
      ),
    );
    expect(_keys(rail), [
      'group:stock=kho_stock+kho_new_goods+kho_counts',
      // Danh sách kho là thẻ của Danh mục (Bản Chính đợt 6D).
      'kho_catalog',
      'group:inbound=kho_in+kho_lots',
      'group:outbound=kho_out+kho_returns',
      'group:reports=kho_aged+kho_nxt',
    ]);
    expect(rail.map((e) => e.label), [
      'Tồn kho',
      'kho_catalog',
      'Nhập hàng',
      'Xuất hàng',
      'Báo cáo kho',
    ]);
  });

  test('Kho: menu 15 mục như web; 4 mục thành thẻ (Bản Chính đợt 6D)', () {
    // Đúng bản khai báo `modules/FeatureFlag/config/apps.php` của API: bốn
    // khoá `inventory_*` cũ, `kho_*`, báo cáo `group: reports`, Danh sách kho
    // `group: settings` — web vẫn xếp Danh sách kho vào nhóm Danh mục.
    final layout = _khoLayout(const []);
    final stock = layout.byKey('stock')!;
    final rail = railEntriesOf(stock);
    final byGroup = {
      for (final e in rail)
        e.label: [for (final i in e.items) i.entry.routeName],
    };
    // Thứ tự nhóm theo bản khai báo (Lô hàng đứng đầu), trang trong nhóm
    // theo web `app-menu-sections.ts`. Tồn lâu, Danh sách kho, Thẻ kho, Luồng
    // hàng là thẻ của Tồn kho / Danh mục / Nhập–xuất–tồn (web `tabOf`).
    expect(byGroup, {
      'Nhập hàng': [
        'kho.in',
        'kho.purchases',
        'kho.lots',
        'kho.suppliers',
        'import.costs',
      ],
      'Tồn kho': [
        'kho.stock',
        'kho.newGoods',
        'kho.moves',
        'kho.counts',
        'kho.adjust',
      ],
      'Xuất hàng': ['kho.out', 'kho.returns', 'kho.vat'],
      'Danh mục': ['kho.catalog'],
      'Nhập–xuất–tồn': ['kho.nxt'],
    });
    expect(byGroup.values.expand((x) => x).length, 15);
    expect(rail.last.divider, isTrue);
    expect(rail.last.heading, 'Báo cáo kho');
    expect(
      [
        for (final g in stock.tabGroups) [for (final i in g) i.entry.routeName],
      ],
      [
        ['kho.stock', 'kho.aged'],
        ['kho.catalog', 'kho.warehouses'],
        ['kho.nxt', 'kho.card', 'kho.flow'],
      ],
    );
    expect(stock.hostRouteOf('kho.flow'), 'kho.nxt');
    expect(stock.contains('kho.warehouses'), isTrue);
    expect(stock.tabsOf('kho.nxt').map((i) => i.key), ['kho_card', 'kho_flow']);
    // Mục cài đặt khác của bản khai báo vẫn không vào menu app.
    expect(settingsInAppMenu, {
      'kho_warehouses',
      'kho_settings',
      'work_settings',
      'sales_settings',
      'hr_settings',
    });
  });

  test('6E: có Phiếu kho thì sáu sổ phiếu là thẻ của nó, rời menu', () {
    final stock = _khoLayout(const [], docs: true).byKey('stock')!;
    final rail = railEntriesOf(stock);
    final byGroup = {
      for (final e in rail)
        e.label: [for (final i in e.items) i.entry.routeName],
    };
    expect(byGroup['Tồn kho'], [
      'kho.stock',
      'kho.newGoods',
      'kho.docs',
      'kho.counts',
    ]);
    // Xuất hàng chỉ còn Hóa đơn VAT (nhóm một mục vẽ phẳng); sổ đã thành thẻ.
    final menu = byGroup.values.expand((x) => x).toList();
    expect(menu, contains('kho.vat'));
    expect(menu, isNot(contains('kho.out')));
    expect(menu, isNot(contains('kho.in')));
    // Theo thứ tự thiết kế dù khoá cũ `inventory_delivered` (Hàng đã giao)
    // đứng đầu bản khai báo.
    expect(stock.tabsOf('kho.docs').map((i) => i.entry.routeName), [
      'kho.in',
      'kho.purchases',
      'kho.moves',
      'kho.adjust',
      'kho.out',
      'kho.returns',
    ]);
    expect(stock.hostRouteOf('kho.moves'), 'kho.docs');
  });

  test(
    'K4: người thấy Nhập khẩu thì Lô hàng, Nhà cung cấp, Chi phí rời Kho',
    () {
      final layout = _khoLayout(const [
        ManifestApp(
          key: 'import',
          name: 'Nhập khẩu',
          order: 2,
          enabled: true,
          items: [
            ManifestItem('nk_lots'),
            ManifestItem('nk_costs'),
            ManifestItem('nk_partners'),
          ],
        ),
      ]);
      final inbound = railEntriesOf(
        layout.byKey('stock')!,
      ).firstWhere((e) => e.label == 'Nhập hàng');
      expect(inbound.items.map((i) => i.entry.routeName), [
        'kho.in',
        'kho.purchases',
      ]);
      expect(layout.byKey('import')!.items.map((i) => i.key), [
        'nk_lots',
        'nk_costs',
        'nk_partners',
      ]);
    },
  );

  test('K4: Nhập khẩu tắt thì ba mục giữ ở Kho', () {
    final layout = _khoLayout(const [
      ManifestApp(
        key: 'import',
        name: 'Nhập khẩu',
        order: 2,
        enabled: false,
        items: [
          ManifestItem('nk_lots'),
          ManifestItem('nk_costs'),
          ManifestItem('nk_partners'),
        ],
      ),
    ]);
    final keys = layout.byKey('stock')!.all.map((i) => i.key);
    expect(keys, containsAll(['kho_suppliers', 'kho_costs']));
    expect(
      keys.where((k) => k == 'inventory_lots' || k == 'kho_lots'),
      isNotEmpty,
    );
  });

  test('Nhân sự: ba nhóm Của tôi · Công · KPI và lương', () {
    final rail = railEntriesOf(
      _app('hr', [
        for (final k in [
          'hr_timesheet',
          'hr_requests',
          'kpi',
          'hr_clock',
          'hr_workshop_today',
          'hr_approvals',
          'hr_payslip',
        ])
          _item(k),
      ]),
    );
    expect(_keys(rail), [
      'group:work=hr_timesheet+hr_workshop_today+hr_approvals',
      'group:mine=hr_clock+hr_payslip+hr_requests',
      // KPI và lương chỉ có KPI thấy được: ô thường.
      'kpi',
    ]);
    expect(rail.map((e) => e.label).take(2), ['Công', 'Của tôi']);
  });

  test('ứng dụng khác: ô phẳng; nhiều báo cáo thành nhóm Báo cáo có vạch', () {
    // Ứng dụng không có nhóm riêng (Nhập khẩu có nhóm — test bên dưới).
    final rail = railEntriesOf(
      _app(
        'work',
        [
          _item('nk_track'),
          _item('nk_process', web: 'https://w/import/process'),
        ],
        [_item('nk_fx', route: 'a'), _item('nk_supplier_report', route: 'b')],
      ),
    );
    expect(_keys(rail), [
      'nk_track',
      'nk_process',
      'group:reports=nk_fx+nk_supplier_report',
    ]);
    expect(rail.last.divider, isTrue);
    expect(rail.last.label, 'Báo cáo');
    expect(rail[1].single.isWeb, isTrue);
  });

  test('Nhập khẩu (Bản Chính 14/12/2026): bốn mục phẳng, không nhóm', () {
    final rail = railEntriesOf(
      _app('import', [
        _item('nk_lots'),
        _item('nk_costs', route: 'c'),
        _item('nk_partners', route: 'p'),
        _item('nk_reports', route: 'r'),
      ]),
    );
    expect(_keys(rail), ['nk_lots', 'nk_costs', 'nk_partners', 'nk_reports']);
    expect(rail.map((e) => e.heading), [null, null, null, null]);
  });

  // Ngăn một cột (duyệt 09/12/2026): mỗi ô biết tiêu đề thẻ của nó.
  test(
    'tiêu đề thẻ: nhóm, ô lẻ rơi từ nhóm, Báo cáo một mục, ô không nhóm',
    () {
      final rail = railEntriesOf(
        _app(
          'stock',
          [
            // Nhập hàng chỉ còn một trang thấy được → ô lẻ mang tên nhóm.
            _item('kho_in'),
            _item('kho_stock', route: 's'),
            _item('kho_moves', route: 'm'),
            _item('kho_out', route: 'o'),
          ],
          [_item('kho_aged', route: 'x')],
        ),
      );
      expect(rail.map((e) => e.heading), [
        'Nhập hàng',
        'Tồn kho',
        'Xuất hàng',
        'Báo cáo kho',
      ]);
      expect(rail[0].isGroup, isFalse);
      expect(rail[1].isGroup, isTrue);
      expect(rail.last.divider, isTrue);

      final flat = railEntriesOf(_app('sales', [_item('a'), _item('b')]));
      expect(flat.map((e) => e.heading), [null, null]);
    },
  );

  test('sections từ API điều khiển nhóm và thứ tự (ưu tiên hơn fallback)', () {
    final sales = ShellApp(
      key: 'sales',
      name: 'Bán hàng',
      icon: LucideIcons.shoppingBag,
      sections: const [
        ManifestSection(
          id: 'selling',
          label: 'Bán hàng',
          keys: ['quotes', 'orders'],
        ),
        ManifestSection(
          id: 'customers',
          label: 'Khách hàng',
          keys: ['customers', 'inbox'],
        ),
      ],
      items: [
        _item('customers'),
        _item('inbox'),
        _item('quotes'),
        _item('orders'),
      ],
    );
    final rail = railEntriesOf(sales);
    expect(_keys(rail), [
      'group:customers=customers+inbox',
      'group:selling=quotes+orders',
    ]);
    expect(rail.map((e) => e.label), ['Khách hàng', 'Bán hàng']);
  });

  test('fallback sales có 3 nhóm (Khách hàng, Bán hàng, Tài liệu)', () {
    final rail = railEntriesOf(
      _app('sales', [
        _item('customers'),
        _item('inbox'),
        _item('quotes'),
        _item('orders'),
        _item('documents'),
        _item('drive'),
      ]),
    );
    expect(_keys(rail), [
      'group:customers=customers+inbox',
      'group:selling=quotes+orders',
      'group:docs=documents+drive',
    ]);
  });

  test('fallback stock có nhóm Dịch vụ và Vật tư', () {
    final rail = railEntriesOf(
      _app('stock', [
        _item('work_services'),
        _item('work_deliveries'),
        _item('work_materials'),
      ]),
    );
    expect(_keys(rail), [
      'group:services=work_services+work_deliveries',
      'work_materials',
    ]);
    expect(rail.last.heading, 'Vật tư');
  });
}

/// Kho đúng bản khai báo `modules/FeatureFlag/config/apps.php` của API: bốn
/// khoá `inventory_*` cũ, `kho_*`, báo cáo `group: reports`, Danh sách kho
/// `group: settings` — web vẫn xếp Danh sách kho vào Danh mục. [others]: ứng
/// dụng khác (Nhập khẩu cho K4).
AppShellLayout _khoLayout(List<ManifestApp> others, {bool docs = false}) {
  final manifest = AppManifest(
    shell: true,
    apps: [
      ManifestApp(
        key: 'stock',
        name: 'Kho',
        order: 1,
        enabled: true,
        items: [
          const ManifestItem('inventory_lots'),
          const ManifestItem('inventory_stock'),
          const ManifestItem('inventory_reservations'),
          const ManifestItem('inventory_delivered'),
          const ManifestItem('kho_stock'),
          const ManifestItem('kho_new_goods'),
          const ManifestItem('kho_catalog'),
          // Bản Chính 6E (API #353): Phiếu kho trước sáu sổ.
          if (docs) const ManifestItem('kho_docs'),
          const ManifestItem('kho_in'),
          const ManifestItem('kho_purchases'),
          const ManifestItem('kho_lots'),
          const ManifestItem('kho_suppliers'),
          const ManifestItem('kho_costs'),
          const ManifestItem('kho_moves'),
          const ManifestItem('kho_counts'),
          const ManifestItem('kho_adjust'),
          const ManifestItem('kho_out'),
          const ManifestItem('kho_returns'),
          const ManifestItem('kho_vat'),
          const ManifestItem('kho_nxt', group: 'reports'),
          const ManifestItem('kho_card', group: 'reports'),
          const ManifestItem('kho_aged', group: 'reports'),
          const ManifestItem('kho_flow', group: 'reports'),
          const ManifestItem('kho_warehouses', group: 'settings'),
        ],
      ),
      ...others,
    ],
  );
  final modules = [const InventoryModule(), const ImportModule()];
  final entries = [for (final m in modules) ...m.navEntries()];
  final policy = AccessPolicy({
    'kho.read',
    'kho.cost',
    'inventory.read',
    'nk.read',
  });
  return buildAppShellLayout(
    manifest: manifest,
    declared: entries,
    visible: [
      for (final e in entries)
        if (e.access.isSatisfiedBy(policy)) e,
    ],
    routes: {
      for (final m in modules)
        for (final r in m.routes()) r.name: r,
    },
    allowed: (r) => r.access.isSatisfiedBy(policy),
    supports: (_) => true,
  );
}
