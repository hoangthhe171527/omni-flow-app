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

  test('Kho: đủ 5 nhóm web khi mọi mục có màn; Báo cáo kho', () {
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
            'kho_warehouses',
          ])
            _item(k),
        ],
        [_item('kho_aged'), _item('kho_nxt', route: 'nxt')],
      ),
    );
    expect(_keys(rail), [
      'group:stock=kho_stock+kho_new_goods+kho_counts',
      'group:catalog=kho_catalog+kho_warehouses',
      'group:inbound=kho_in+kho_lots',
      'group:outbound=kho_out+kho_returns',
      'group:reports=kho_aged+kho_nxt',
    ]);
    expect(rail.map((e) => e.label), [
      'Tồn kho',
      'Danh mục',
      'Nhập hàng',
      'Xuất hàng',
      'Báo cáo kho',
    ]);
  });

  test('Kho: menu đủ 19 mục / 5 nhóm như web (KHO-7, bản khai báo API)', () {
    // Đúng bản khai báo `modules/FeatureFlag/config/apps.php` của API: bốn
    // khoá `inventory_*` cũ, `kho_*`, báo cáo `group: reports`, Danh sách kho
    // `group: settings` — web vẫn xếp Danh sách kho vào nhóm Danh mục.
    const manifest = AppManifest(
      shell: true,
      apps: [
        ManifestApp(
          key: 'stock',
          name: 'Kho',
          order: 1,
          enabled: true,
          items: [
            ManifestItem('inventory_lots'),
            ManifestItem('inventory_stock'),
            ManifestItem('inventory_reservations'),
            ManifestItem('inventory_delivered'),
            ManifestItem('kho_stock'),
            ManifestItem('kho_new_goods'),
            ManifestItem('kho_catalog'),
            ManifestItem('kho_in'),
            ManifestItem('kho_purchases'),
            ManifestItem('kho_lots'),
            ManifestItem('kho_suppliers'),
            ManifestItem('kho_costs'),
            ManifestItem('kho_moves'),
            ManifestItem('kho_counts'),
            ManifestItem('kho_adjust'),
            ManifestItem('kho_out'),
            ManifestItem('kho_returns'),
            ManifestItem('kho_vat'),
            ManifestItem('kho_nxt', group: 'reports'),
            ManifestItem('kho_card', group: 'reports'),
            ManifestItem('kho_aged', group: 'reports'),
            ManifestItem('kho_flow', group: 'reports'),
            ManifestItem('kho_warehouses', group: 'settings'),
          ],
        ),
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
    final layout = buildAppShellLayout(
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
    final rail = railEntriesOf(layout.byKey('stock')!);
    final byGroup = {
      for (final e in rail)
        e.label: [for (final i in e.items) i.entry.routeName],
    };
    // Thứ tự nhóm theo bản khai báo (Lô hàng đứng đầu), trang trong nhóm
    // theo web `app-menu-sections.ts`.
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
      'Danh mục': ['kho.catalog', 'kho.warehouses'],
      'Báo cáo kho': ['kho.nxt', 'kho.card', 'kho.aged', 'kho.flow'],
    });
    expect(byGroup.values.expand((x) => x).length, 19);
    expect(rail.last.divider, isTrue);
    // Mục cài đặt khác của bản khai báo vẫn không vào menu app.
    expect(settingsInAppMenu, {
      'kho_warehouses',
      'work_settings',
      'sales_settings',
      'hr_settings',
    });
  });

  test('Nhân sự: ba nhóm Của tôi · Công · KPI và lương', () {
    final rail = railEntriesOf(
      _app('hr', [
        for (final k in [
          'hr_timesheet',
          'hr_requests',
          'hr_kpi',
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
      // KPI và lương chỉ có KPI đội thấy được: ô thường.
      'hr_kpi',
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

  test('Nhập khẩu: bốn nhóm như web; nhóm chỉ một trang thành ô lẻ', () {
    final rail = railEntriesOf(
      _app(
        'import',
        [
          _item('nk_track'),
          _item('nk_process', route: 'p'),
          _item('nk_lots'),
          _item('nk_suppliers'),
          _item('nk_costs', route: 'c'),
          _item('nk_forwarders', route: 'f'),
          _item('nk_customs', route: 'h'),
          _item('nk_shipping', route: 's'),
        ],
        [_item('nk_fx', route: 'x'), _item('nk_supplier_report', route: 'r')],
      ),
    );
    expect(_keys(rail), [
      'group:overview=nk_track+nk_process',
      'group:purchase=nk_lots+nk_suppliers+nk_costs',
      'group:clearance=nk_forwarders+nk_customs+nk_shipping',
      'group:reports=nk_fx+nk_supplier_report',
    ]);
    expect(rail.map((e) => e.label), [
      'Tổng quan',
      'Đơn mua',
      'Thông quan và vận chuyển',
      'Báo cáo',
    ]);
  });

  // Ngăn một cột (duyệt 09/12/2026): mỗi ô biết tiêu đề thẻ của nó.
  test(
    'tiêu đề thẻ: nhóm, ô lẻ rơi từ nhóm, Báo cáo một mục, ô không nhóm',
    () {
      final rail = railEntriesOf(
        _app(
          'import',
          [
            _item('nk_track'),
            // Đơn mua chỉ còn một trang thấy được → ô lẻ mang tên nhóm.
            _item('nk_lots'),
            _item('nk_forwarders', route: 'f'),
            _item('nk_customs', route: 'h'),
          ],
          [_item('nk_fx', route: 'x')],
        ),
      );
      expect(rail.map((e) => e.heading), [
        'Tổng quan',
        'Đơn mua',
        'Thông quan và vận chuyển',
        'Báo cáo',
      ]);
      expect(rail[1].isGroup, isFalse);
      expect(rail.last.divider, isTrue);

      final flat = railEntriesOf(_app('sales', [_item('a'), _item('b')]));
      expect(flat.map((e) => e.heading), [null, null]);
    },
  );
}
