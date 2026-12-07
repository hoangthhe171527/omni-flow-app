import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/app/apps/app_rail.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/module/nav_destination.dart';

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
      // Hàng hoá chỉ còn một trang thấy được: ô thường.
      'inventory_stock',
      'group:outbound=inventory_reservations+kho_adjust+inventory_delivered',
      'kho_aged',
    ]);
    expect(rail.last.divider, isTrue, reason: 'một báo cáo: ô lẻ có vạch kẻ');
    expect(rail[0].label, 'Nhập hàng');
    expect(rail[2].label, 'Xuất & kiểm');
    expect(rail[2].contains('kho.counts'), isTrue);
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
}
