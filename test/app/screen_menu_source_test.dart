import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/app/apps/screen_menu_source.dart';
import 'package:omni_app/core/module/module_route.dart';
import 'package:omni_app/core/module/nav_destination.dart';

/// Cây màn của Góp ý dựng từ khung ứng dụng (chọn màn theo menu, duyệt
/// 09/12/2026): chỉ mục bản khai báo xếp vào ứng dụng, nhóm theo
/// `railEntriesOf`, đường dẫn theo route gốc của mục.
ShellItem _item(String key, {String? route, String? web, String? label}) =>
    ShellItem(
      key: key,
      webUrl: web,
      entry: ModuleNavEntry(
        moduleId: 't',
        label: label ?? key,
        icon: LucideIcons.circle,
        selectedIcon: LucideIcons.circle,
        routeName: route ?? key,
        area: NavArea.sales,
      ),
    );

ShellApp _app(String key, String name, List<ShellItem> items) =>
    ShellApp(key: key, name: name, icon: LucideIcons.circle, items: items);

ModuleRoute _route(String name, String path) => ModuleRoute(
  path: path,
  name: name,
  builder: (_, _) => const SizedBox.shrink(),
);

void main() {
  test('chỉ giữ mục bản khai báo xếp vào ứng dụng; nhóm theo menu; bỏ ứng '
      'dụng rỗng; route có tham số / mục web không có đường dẫn', () {
    const manifest = AppManifest(
      shell: true,
      apps: [
        ManifestApp(
          key: 'stock',
          name: 'Kho',
          order: 1,
          enabled: true,
          items: [
            ManifestItem('kho_in'),
            ManifestItem('kho_lots'),
            ManifestItem('kho_vat'),
          ],
        ),
        ManifestApp(
          key: 'sales',
          name: 'Bán hàng',
          order: 2,
          enabled: true,
          items: [ManifestItem('sales_quotes')],
        ),
      ],
    );
    final layout = AppShellLayout(
      home: _app(homeAppKey, 'Bàn làm việc', const []),
      apps: [
        _app('stock', 'Kho', [
          _item('kho_in', route: 'kho.in', label: 'Nhập kho'),
          _item('kho_lots', route: 'kho.lots', label: 'Lô hàng'),
          // Mục app đi trước API: không có trong bản khai báo → bỏ.
          _item('kho_draft', route: 'kho.draft'),
          _item('kho_vat', web: 'https://web/kho/vat', label: 'Hóa đơn'),
        ]),
        // Chỉ còn mục ngoài bản khai báo → ứng dụng rỗng, bỏ.
        _app('sales', 'Bán hàng', [_item('x_only', route: 'sales.x')]),
      ],
    );
    final apps = buildScreenMenuApps(
      manifest: manifest,
      layout: layout,
      routes: {
        'kho.in': _route('kho.in', '/kho/in'),
        'kho.lots': _route('kho.lots', '/kho/lots/:id'),
        'kho.draft': _route('kho.draft', '/kho/draft'),
      },
    );
    expect(apps.map((a) => a.key), ['stock']);
    final nk = apps.single;
    expect(nk.items.map((i) => i.key), ['kho_in', 'kho_lots', 'kho_vat']);
    // Nhóm theo ngăn chức năng (Nhập hàng · Xuất hàng).
    expect(nk.sections.map((s) => s.label), ['Nhập hàng', 'Xuất hàng']);
    expect(nk.items.first.to, '/kho/in');
    expect(nk.items[1].to, isNull, reason: 'route có tham số');
    expect(nk.items[2].to, isNull, reason: 'mục chỉ có trên web');
    expect(nk.items[1].section, 'Nhập hàng');
    expect(nk.items[1].label, 'Lô hàng');
  });

  test('đường dẫn bản sao tab /a/… → đường dẫn gốc', () {
    expect(canonicalScreenPath('/a/import/lots'), '/import/lots');
    expect(canonicalScreenPath('/a'), '/');
    expect(canonicalScreenPath('/apps'), '/apps');
    expect(canonicalScreenPath('/import/lots'), '/import/lots');
  });

  test('Gần đây → khoá mục còn trong cây, tối đa 3', () {
    const manifest = AppManifest(
      shell: true,
      apps: [
        ManifestApp(
          key: 'import',
          name: 'Nhập khẩu',
          order: 1,
          enabled: true,
          items: [ManifestItem('nk_track'), ManifestItem('nk_lots')],
        ),
      ],
    );
    final layout = AppShellLayout(
      home: _app(homeAppKey, 'Bàn làm việc', const []),
      apps: [
        _app('import', 'Nhập khẩu', [
          _item('nk_track', route: 'import.track'),
          _item('nk_lots', route: 'import.lots'),
        ]),
      ],
    );
    final apps = buildScreenMenuApps(
      manifest: manifest,
      layout: layout,
      routes: const {},
    );
    expect(
      screenMenuRecents(
        apps: apps,
        layout: layout,
        recents: const [
          (app: 'import', route: 'import.lots'),
          (app: 'sales', route: 'sales.orders'),
          (app: 'import', route: 'import.gone'),
          (app: 'import', route: 'import.track'),
        ],
      ),
      [(app: 'import', item: 'nk_lots'), (app: 'import', item: 'nk_track')],
    );
  });
}
