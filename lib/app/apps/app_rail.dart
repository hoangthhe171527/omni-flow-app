import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/domain/industry_vocabulary.dart';
import 'app_shell_layout.dart';

/// Cột nhóm của ngăn menu (duyệt 05/12/2026, artifact "Menu app theo web"):
/// cùng luật với cột tính năng của web (`omni-flow/src/config/app-rail.ts`).
///
/// - Kho năm nhóm như web `APP_MENU_GROUPS.stock` (artifact kho-menu
///   07/12/2026): Nhập hàng · Tồn kho · Xuất hàng · Danh mục · Báo cáo kho —
///   đủ 19 mục như web từ KHO-7 (Danh sách kho dù API để `group: settings`).
/// - Nhập khẩu bốn nhóm như web `APP_MENU_GROUPS.import`: Tổng quan · Đơn mua
///   · Thông quan và vận chuyển · Báo cáo (artifact nk-menu 07/12/2026).
/// - Công việc bốn nhóm như web `APP_MENU_GROUPS.work` (artifact viec-menu
///   07/12/2026): Tân trang · Dịch vụ · Vật tư · Lưu trữ và tài liệu (+ Báo cáo).
/// - Nhân sự gộp ba nhóm CHỈ trên app (web 6 mục nên giữ phẳng): Của tôi ·
///   Công · KPI và lương.
/// - Nhóm chỉ còn một trang thấy được (quyền hẹp) thành ô thường.
/// - Báo cáo: nhiều mục là nhóm "Báo cáo", một mục là ô lẻ; cả hai có vạch
///   kẻ phía trên.
/// - Mục cài đặt riêng của ứng dụng chỉ ở web (khung app đã bỏ từ trước),
///   trừ `settingsInAppMenu`: Danh sách kho (trong nhóm Danh mục) và Cài đặt
///   công việc (ô cuối, sau Báo cáo — VIEC-8).
class RailEntry {
  const RailEntry({
    required this.key,
    required this.label,
    required this.icon,
    required this.items,
    this.divider = false,
    String? heading,
  }) : _heading = heading;

  /// `group:<id>` cho nhóm, khoá mục cho ô lẻ.
  final String key;
  final String label;
  final IconData icon;

  /// Trang của ô: một trang = ô lẻ (chạm là mở), nhiều trang = nhóm (chạm
  /// là hiện cột trang).
  final List<ShellItem> items;

  /// Vạch kẻ phía trên ô (trước Báo cáo).
  final bool divider;

  final String? _heading;

  /// Tiêu đề nhóm trong ngăn một cột (duyệt 09/12/2026, artifact "Menu một
  /// cột"): nhóm = tên nhóm; ô lẻ rơi ra từ nhóm (quyền hẹp) hoặc Báo cáo một
  /// mục vẫn mang tên nhóm của nó; ô lẻ không thuộc nhóm nào = null (gộp vào
  /// thẻ không tiêu đề).
  String? get heading => isGroup ? label : _heading;

  bool get isGroup => items.length > 1;

  ShellItem get single => items.first;

  bool contains(String? routeName) =>
      routeName != null && items.any((i) => i.entry.routeName == routeName);
}

class _Group {
  const _Group(this.id, this._label, this.icon, this.keys) : _labelOf = null;

  /// Nhóm có nhãn theo từ vựng ngành (Vocab): [_groupsByApp] là hằng nên giữ
  /// hàm dựng nhãn, gọi lại mỗi lần đọc.
  const _Group.vocab(this.id, this._labelOf, this.icon, this.keys)
    : _label = '';

  final String id;
  final String _label;
  final String Function()? _labelOf;
  String get label => _labelOf?.call() ?? _label;
  final IconData icon;

  /// Khoá mục theo thứ tự trang trong nhóm (khoá web).
  final List<String> keys;
}

String _refurbLabel() => Vocab.refurbCap;

/// Nhóm theo ứng dụng (fallback khi API chưa gửi `sections`).
const _groupsByApp = <String, List<_Group>>{
  // Nhập khẩu (Bản Chính 14/12/2026): bốn mục phẳng, không nhóm.
  'import': [],
  'sales': [
    _Group('customers', 'Khách hàng', LucideIcons.users, [
      'customers',
      'leads',
      'opportunities',
      'inbox',
    ]),
    _Group('selling', 'Bán hàng', LucideIcons.shoppingBag, [
      'sales_stock',
      'sales_soon',
      'quotes',
      'orders',
      'sales_preorders',
      'sales_warranty',
      'sales_process',
    ]),
    _Group('docs', 'Tài liệu', LucideIcons.fileText, ['documents', 'drive']),
  ],
  'stock': [
    _Group('inbound', 'Nhập hàng', LucideIcons.arrowDownToLine, [
      'kho_in',
      'kho_purchases',
      'kho_lots',
      'kho_suppliers',
      'kho_costs',
    ]),
    _Group('stock', 'Tồn kho', LucideIcons.package, [
      'kho_stock',
      'kho_new_goods',
      // Bản Chính 6E: Phiếu kho sau Tồn kho; sổ phiếu là thẻ của nó (sổ vẫn
      // xếp nhóm khi mục chủ không thấy được).
      'kho_docs',
      'kho_moves',
      'kho_counts',
      'kho_adjust',
    ]),
    _Group('outbound', 'Xuất hàng', LucideIcons.arrowUpFromLine, [
      'kho_out',
      'kho_returns',
      'kho_vat',
    ]),
    _Group('services', 'Dịch vụ', LucideIcons.wrench, [
      'work_services',
      'work_deliveries',
    ]),
    _Group('materials', 'Vật tư', LucideIcons.box, ['work_materials']),
    // Danh mục (Bản Chính đợt 6D): một mục, thẻ Hàng · Kho ở đầu màn — ô
    // thường, không nhóm.
  ],
  // Dọn Công việc 15/12/2026: chỉ còn Tân trang và Lưu trữ (+ Báo cáo).
  'work': [
    _Group.vocab('refurb', _refurbLabel, LucideIcons.hammer, [
      'ap_refurb',
      'ep_refurb',
      'loose_tasks',
    ]),
    _Group('archive', 'Lưu trữ', LucideIcons.archive, ['archived_tasks']),
  ],
  'hr': [
    _Group('mine', 'Của tôi', LucideIcons.userRound, [
      'hr_clock',
      'hr_payslip',
      'hr_requests',
    ]),
    _Group('work', 'Công', LucideIcons.calendarCheck, [
      'hr_timesheet',
      'hr_workshop_today',
      'hr_approvals',
    ]),
    _Group('pay', 'KPI và lương', LucideIcons.award, [
      'kpi',
      'hr_payroll',
      'hr_staff',
    ]),
  ],
};

IconData _iconForSection(String id) => switch (id) {
  'customers' => LucideIcons.users,
  'selling' => LucideIcons.shoppingBag,
  'docs' => LucideIcons.fileText,
  'inbound' => LucideIcons.arrowDownToLine,
  'stock' => LucideIcons.package,
  'outbound' => LucideIcons.arrowUpFromLine,
  'services' => LucideIcons.wrench,
  'materials' => LucideIcons.box,
  'catalog' => LucideIcons.layers,
  'refurb' => LucideIcons.hammer,
  'archive' => LucideIcons.archive,
  'cash' => LucideIcons.wallet,
  'debts' => LucideIcons.receiptText,
  'expenses' => LucideIcons.creditCard,
  'assets' => LucideIcons.fileSpreadsheet,
  'users' => LucideIcons.users,
  'config' => LucideIcons.settings,
  'data' => LucideIcons.database,
  'support' => LucideIcons.lifeBuoy,
  'reports' => LucideIcons.chartColumn,
  _ => LucideIcons.folder,
};

/// Tên nhóm Báo cáo theo ứng dụng (web `nav.grp.stockReports`); mặc định
/// "Báo cáo".
const _reportsLabel = <String, String>{'stock': 'Báo cáo kho'};

/// Mục có thuộc khoá [key] của nhóm không: đúng khoá, hoặc cùng màn với khoá
/// đó (Kho cũ `inventory_stock` và Kho mới `kho_stock` mở cùng một màn —
/// khung giữ khoá đứng trước).
bool _matches(ShellItem item, String key) {
  if (item.key == key) return true;
  final route = appItemSpecs[key]?.routeName;
  return route != null && route == item.entry.routeName;
}

/// Các ô của cột nhóm cho [app], theo thứ tự bản khai báo.
List<RailEntry> railEntriesOf(ShellApp app) {
  final apiSections = app.sections;
  final List<_Group> groups;
  if (apiSections != null && app.key != 'hr') {
    groups = [
      for (final sec in apiSections)
        if (!sec.catchReports)
          sec.id == 'refurb'
              ? _Group.vocab(
                  sec.id,
                  _refurbLabel,
                  _iconForSection(sec.id),
                  sec.keys,
                )
              : _Group(sec.id, sec.label, _iconForSection(sec.id), sec.keys),
    ];
  } else {
    groups = _groupsByApp[app.key] ?? const <_Group>[];
  }
  final out = <RailEntry>[];
  final placed = <String>{};
  // Cài đặt riêng của ứng dụng (Cài đặt công việc): ô cuối, sau Báo cáo.
  final trailing = [
    for (final item in app.items)
      if (_trailingSettings.contains(item.key)) item,
  ];
  for (final item in app.items) {
    if (placed.contains(item.key) || trailing.contains(item)) continue;
    final group = groups
        .where((g) => g.keys.any((k) => _matches(item, k)))
        .firstOrNull;
    if (group == null) {
      placed.add(item.key);
      out.add(_single(item));
      continue;
    }
    final pages = <ShellItem>[
      for (final k in group.keys)
        for (final i in app.items)
          if (_matches(i, k) && !placed.contains(i.key)) i,
    ];
    final unique = <String, ShellItem>{for (final p in pages) p.key: p};
    placed.addAll(unique.keys);
    out.add(
      unique.length == 1
          ? _single(unique.values.first, heading: group.label)
          : RailEntry(
              key: 'group:${group.id}',
              label: group.label,
              icon: group.icon,
              items: unique.values.toList(),
            ),
    );
  }
  if (app.reports.length > 1) {
    out.add(
      RailEntry(
        key: 'group:reports',
        label: _reportsLabel[app.key] ?? 'Báo cáo',
        icon: LucideIcons.chartColumn,
        items: app.reports,
        divider: true,
      ),
    );
  } else if (app.reports.length == 1) {
    out.add(
      _single(
        app.reports.single,
        divider: true,
        heading: _reportsLabel[app.key] ?? 'Báo cáo',
      ),
    );
  }
  for (final item in trailing) {
    out.add(_single(item, divider: true));
  }
  return out;
}

/// Mục cài đặt của ứng dụng vẽ ở cuối cột nhóm, có vạch kẻ (artifact
/// viec-menu: "Báo cáo" rồi "Cài đặt công việc").
const _trailingSettings = {
  'kho_settings',
  'work_settings',
  'sales_settings',
  'hr_settings',
};

RailEntry _single(ShellItem item, {bool divider = false, String? heading}) =>
    RailEntry(
      key: item.key,
      label: item.entry.label,
      icon: item.entry.icon,
      items: [item],
      divider: divider,
      heading: heading,
    );
