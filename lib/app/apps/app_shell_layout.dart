import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/config/env.dart';
import '../../core/domain/industry_vocabulary.dart';
import '../../core/module/module_registry.dart';
import '../../core/storage/preferences_store.dart';
import '../../core/storage/storage_keys.dart';
import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/nav/shell_tab_routes.dart' show appTabCloneName;
import '../../core/nav/tab_order.dart';
import '../../security/session/session_controller.dart';
import 'app_manifest.dart';

export '../../core/nav/shell_tab_routes.dart' show appTabCloneName;

/// Khung ứng dụng của app điện thoại (omni-flow `omni-flow-docs/web/KE_HOACH_TACH_UNG_DUNG.md`
/// §4, quyết định 2026-11-11): chia các mục người dùng thấy được vào ứng dụng
/// theo bản khai báo của API. Cùng luật với web `src/config/app-shell.ts`.

/// Màn của app cho một khoá mục trong bản khai báo.
///
/// Mục đã là [ModuleNavEntry] chỉ cần tên route — nhãn, icon, quyền, cờ, huy
/// hiệu lấy từ mục đó. Màn chưa có mục điều hướng (màn con của Kho) khai thêm
/// nhãn và icon; quyền lấy từ chính [ModuleRoute].
class AppItemSpec {
  const AppItemSpec(
    this.routeName, {
    String? label,
    String Function()? labelOf,
    this.icon,
    this.selectedIcon,
    this.capabilities = const [],
    this.shellOnly = false,
    this.webPath,
    this.webGate,
    this.tabOf,
    this.tabLabel,
    this.supersededBy,
  }) : _label = label,
       _labelOf = labelOf;

  final String routeName;
  final String? _label;

  /// Nhãn theo từ vựng ngành (Vocab): [appItemSpecs] là hằng nên giữ hàm dựng
  /// nhãn (tear-off hằng), gọi lại mỗi lần đọc.
  final String Function()? _labelOf;
  String? get label => _labelOf?.call() ?? _label;
  final IconData? icon;
  final IconData? selectedIcon;

  /// Khả năng API phải có (`Session.apiSupports`) — thiếu thì mục ẩn.
  final List<String> capabilities;

  /// Lối vào thứ hai của màn thuộc ứng dụng khác (`sales_stock`): không đủ để
  /// một ứng dụng hiện ra.
  final bool shellOnly;

  /// Màn chỉ có trên web (đường dẫn web, vd `/import/process`): mục không bao
  /// giờ lên thanh tab, chỉ là dòng "mở trên web" trong "Thêm" — chạm là mở
  /// trình duyệt, không nhảy màn trong app (chốt NK-2b 30/11/2026).
  final String? webPath;

  /// Route trong app mà quyền của nó quyết mục web có hiện không (mục web
  /// không có route để soát quyền).
  final String? webGate;

  /// Mục là THẺ của màn khác trong cùng ứng dụng (Bản Chính đợt 6D, web
  /// `tabOf` ở `app-nav.ts`): khoá mục chủ. Mục chủ có trong ứng dụng thì mục
  /// này rời menu, thành một thẻ ở đầu màn chủ; không thì đứng riêng như cũ.
  final String? tabOf;

  /// Nhãn trên thanh thẻ khi khác nhãn menu (Danh mục hàng → "Hàng").
  final String? tabLabel;

  /// Mục đã chuyển sang ứng dụng khác (K4: Lô hàng, Nhà cung cấp, Chi phí
  /// nhập hàng của Kho → Nhập khẩu): khoá mục thay thế. Người xem thấy mục
  /// thay thế thì mục này ẩn; không thấy thì giữ ở chỗ cũ.
  final String? supersededBy;
}

const _nhapKhau = 'nhap_khau';
const _kho = 'kho';

// Màn Kho (Kho mới `/kho/*`). Kho cũ (`/inventory/*`) gỡ ngày 03/12/2026: khoá
// `inventory_*` của bản khai báo trỏ thẳng vào màn Kho mới tương ứng, khoá
// `kho_*` cùng màn cũng vậy — mỗi màn chỉ hiện một lần ([buildAppShellLayout]
// bỏ trùng route trong một ứng dụng).
const _khoStock = AppItemSpec(
  'kho.stock',
  label: 'Tồn kho',
  icon: LucideIcons.package,
  selectedIcon: LucideIcons.package,
  capabilities: [_kho],
);
const _khoLots = AppItemSpec(
  'kho.lots',
  label: 'Lô hàng',
  supersededBy: 'nk_lots',
  icon: LucideIcons.truck,
  selectedIcon: LucideIcons.truck,
  capabilities: [_kho],
);
const _khoCounts = AppItemSpec(
  'kho.counts',
  label: 'Kiểm kê',
  icon: LucideIcons.clipboardCheck,
  selectedIcon: LucideIcons.clipboardCheck,
  capabilities: [_kho],
);
const _khoOut = AppItemSpec(
  'kho.out',
  label: 'Hàng đã giao',
  tabOf: 'kho_docs',
  tabLabel: 'Đã giao',
  icon: LucideIcons.clipboardCheck,
  selectedIcon: LucideIcons.clipboardCheck,
  capabilities: [_kho],
);
const _khoSuppliers = AppItemSpec(
  'kho.suppliers',
  label: 'Nhà cung cấp',
  supersededBy: 'nk_partners',
  icon: LucideIcons.store,
  selectedIcon: LucideIcons.store,
  capabilities: [_kho],
);

/// Tên hai mục quy trình theo gói: piano "Đàn cơ" / "Đàn điện" (như cũ).
String _boardLabel() => Vocab.boardName;
String _checklistLabel() => Vocab.checklistName;

/// Khoá bản khai báo → màn của app. Khoá không có ở đây (Tài liệu,
/// …) là màn app chưa có: bỏ qua, không vẽ. Tên route chép chuỗi để
/// tầng app không phải import route của từng module.
const appItemSpecs = <String, AppItemSpec>{
  // Bàn làm việc
  'dashboard': AppItemSpec('dashboard.home'),
  'sales_actions': AppItemSpec('tasks.list'),
  // Lịch nhắc (Bản Chính 6C, web `/crm/reminders`): cờ `crm_reminders` do
  // API khai mục; route tự gác quyền xem Tổng quan bán hàng.
  'reminders': AppItemSpec(
    'sales.calendar',
    label: 'Lịch nhắc',
    icon: LucideIcons.calendarClock,
    selectedIcon: LucideIcons.calendarClock,
  ),
  'notifications': AppItemSpec('notifications.centre'),
  // Nhắn tin nội bộ (omni-flow-docs/api/chat-noi-bo CN-3): API khai `chat` trong `home`.
  'chat': AppItemSpec('chat.list', capabilities: ['chat']),
  // Bán hàng
  'inbox': AppItemSpec('inbox.list'),
  'customers': AppItemSpec('customers.list'),
  'opportunities': AppItemSpec('opportunities.pipeline'),
  // Đơn hàng theo cây (TNP_DON_HANG_THEO_CAY §6): danh sách, tạo đơn, ghi thu.
  'orders': AppItemSpec('inventory.orders'),
  // Báo giá (Bản Chính đợt 2, web `/crm/quotes`).
  'quotes': AppItemSpec('quotes.list'),
  // Đơn đặt trước (rà soát Kho/NK/Bán hàng Đợt 5, câu 36 + 40): đơn còn hàng
  // chưa về, gom theo lô — Bán hàng › Thêm.
  'sales_preorders': AppItemSpec(
    'orders.preorders',
    label: 'Đơn đặt trước',
    tabOf: 'orders',
    icon: LucideIcons.calendarClock,
    selectedIcon: LucideIcons.calendarClock,
  ),
  // Bảo hành (Bản Chính đợt 4, web `/sales/warranty`).
  'sales_warranty': AppItemSpec('sales.warranty'),
  // Cài đặt bán hàng (tách hoa hồng/KPI/phụ cấp 10/12/2026): app có phần
  // Chỉ tiêu & hoa hồng (KPI dùng chung, cần `kpi.core`) — các mục cài đặt
  // khác của web (kênh, mẫu tin…) chưa có trên app.
  'sales_settings': AppItemSpec(
    'kpi.salesTargets',
    label: 'Chỉ tiêu & hoa hồng',
    icon: LucideIcons.target,
    selectedIcon: LucideIcons.target,
    capabilities: ['kpi.core'],
  ),
  // Quy trình bán hàng (Bán hàng mới Đợt 3c, web `/crm/sales-process`): các
  // bước + quy định lương, chỉ để xem trên app.
  'sales_process': AppItemSpec(
    'sales.process',
    label: 'Quy trình bán hàng',
    icon: LucideIcons.listOrdered,
    selectedIcon: LucideIcons.listOrdered,
  ),
  // Tổng quan bán hàng (artifact KAsVDob54ibCKkgLi4yErT, duyệt 13/12/2026;
  // web `/crm/overview`): doanh số theo mốc đơn + chỉ tiêu KPI. Route tự gác
  // quyền; cờ `crm_overview` do API khai mục.
  'sales_overview': AppItemSpec(
    'sales.overview',
    label: 'Tổng quan bán hàng',
    icon: LucideIcons.chartColumn,
    selectedIcon: LucideIcons.chartColumn,
  ),
  // Hoạt động (Bản Chính 6C, web `/crm/activity-log`): cờ `crm_activity_log`.
  'activity_log': AppItemSpec(
    'sales.activities',
    label: 'Hoạt động',
    tabOf: 'customers',
    icon: LucideIcons.history,
    selectedIcon: LucideIcons.history,
  ),
  // Tra cứu kho của Bán hàng mở Tồn kho chế độ chỉ xem để bán (không hiện giá vốn / thao tác sửa Kho).
  'sales_stock': AppItemSpec(
    'sales.stock',
    label: 'Tồn kho',
    icon: LucideIcons.package,
    selectedIcon: LucideIcons.package,
    capabilities: [_kho],
    shellOnly: true,
  ),
  // Kho (artifact kho-menu 07/12/2026): đủ 19 mục / 5 nhóm như web
  // (`app_rail.dart`, web `app-menu-sections.ts`) từ KHO-7.
  'inventory_lots': _khoLots,
  'inventory_stock': _khoStock,
  'inventory_reservations': _khoCounts,
  'inventory_delivered': _khoOut,
  'inventory_suppliers': _khoSuppliers,
  'kho_stock': _khoStock,
  'kho_lots': _khoLots,
  'kho_counts': _khoCounts,
  // Chuyển kho (KHO-5, web `/kho/moves`): nhóm Tồn kho. Đọc `kho.read`; lập
  // phiếu cần `kho.write` + hai kho đang dùng (màn tự gác).
  'kho_moves': AppItemSpec(
    'kho.moves',
    label: 'Chuyển kho',
    tabOf: 'kho_docs',
    tabLabel: 'Chuyển',
    icon: LucideIcons.arrowLeftRight,
    selectedIcon: LucideIcons.arrowLeftRight,
    capabilities: [_kho],
  ),
  // Phiếu kho (Bản Chính 6E, web `/kho/docs`): thẻ đầu "Tất cả"; Nhập, Mua,
  // Chuyển, Điều chỉnh, Đã giao, Khách trả là thẻ của nó.
  'kho_docs': AppItemSpec(
    'kho.docs',
    label: 'Phiếu kho',
    tabLabel: 'Tất cả',
    icon: LucideIcons.files,
    selectedIcon: LucideIcons.files,
    capabilities: [_kho],
  ),
  'kho_out': _khoOut,
  // Khách trả hàng + Xuất hóa đơn VAT (KHO-6): nhóm Xuất hàng. Khách trả đọc
  // `kho.read` (nhận hàng `kho.write`, màn tự gác); VAT cần `kho.cost` (route)
  // + capability `kho.invoices` như web.
  'kho_returns': AppItemSpec(
    'kho.returns',
    label: 'Khách trả hàng',
    tabOf: 'kho_docs',
    tabLabel: 'Khách trả',
    icon: LucideIcons.undo2,
    selectedIcon: LucideIcons.undo2,
    capabilities: [_kho],
  ),
  'kho_vat': AppItemSpec(
    'kho.vat',
    label: 'Xuất hóa đơn VAT',
    icon: LucideIcons.receipt,
    selectedIcon: LucideIcons.receipt,
    capabilities: [_kho, 'kho.invoices'],
  ),
  'kho_suppliers': _khoSuppliers,
  // Hàng mới (KHO-1): tách khỏi phân đoạn của Tồn kho như web `/kho/new-goods`.
  'kho_new_goods': AppItemSpec(
    'kho.newGoods',
    label: 'Hàng mới',
    icon: LucideIcons.packagePlus,
    selectedIcon: LucideIcons.packagePlus,
    capabilities: [_kho],
  ),
  // Nhập kho + Mua trong nước (KHO-4, web `/kho/in`, `/kho/purchases`): nhóm
  // Nhập hàng. Đọc `kho.read`; ghi do màn tự gác theo quyền API.
  'kho_in': AppItemSpec(
    'kho.in',
    label: 'Nhập kho',
    tabOf: 'kho_docs',
    tabLabel: 'Nhập',
    icon: LucideIcons.arrowDownToLine,
    selectedIcon: LucideIcons.arrowDownToLine,
    capabilities: [_kho],
  ),
  'kho_purchases': AppItemSpec(
    'kho.purchases',
    label: 'Mua trong nước',
    tabOf: 'kho_docs',
    tabLabel: 'Mua',
    icon: LucideIcons.shoppingBag,
    selectedIcon: LucideIcons.shoppingBag,
    capabilities: [_kho],
  ),
  // Danh mục hàng (KHO-3, web `/kho/catalog`): mã hàng, loại hàng, lấy mã từ
  // tồn, nhập / xuất Excel. Đọc `kho.read`; ghi `kho.settings` (màn tự gác).
  'kho_catalog': AppItemSpec(
    'kho.catalog',
    label: 'Danh mục',
    tabLabel: 'Hàng',
    icon: LucideIcons.listTree,
    selectedIcon: LucideIcons.listTree,
    capabilities: [_kho],
  ),
  // Phiếu điều chỉnh (Đợt 3a, artifact `artifact-app-3ab`): mục điều hướng
  // của Kho (`InventoryModule`) — nhãn, quyền, chấm chờ duyệt lấy từ mục đó.
  'kho_adjust': AppItemSpec(
    'kho.adjust',
    capabilities: [_kho, 'kho.dot3a'],
    tabOf: 'kho_docs',
    tabLabel: 'Điều chỉnh',
  ),
  // Danh sách kho (KHO-7, web `/kho/warehouses`): bản khai báo API để
  // `group: settings` nhưng web xếp vào nhóm Danh mục — app cũng vậy
  // ([settingsInAppMenu]). Đọc `kho.read`; ghi `kho.settings` (màn tự gác).
  'kho_warehouses': AppItemSpec(
    'kho.warehouses',
    label: 'Danh sách kho',
    tabOf: 'kho_catalog',
    tabLabel: 'Kho',
    icon: LucideIcons.building2,
    selectedIcon: LucideIcons.building2,
    capabilities: [_kho],
  ),
  'kho_settings': AppItemSpec(
    'kho.settings',
    label: 'Cài đặt kho',
    icon: LucideIcons.settings2,
    selectedIcon: LucideIcons.settings2,
    capabilities: [_kho],
  ),
  // Báo cáo kho (KHO-7, nhóm "Báo cáo kho" như web): Nhập–xuất–tồn, Thẻ kho,
  // Tồn lâu, Luồng hàng — đọc `kho.read`, tiền theo `kho.cost`.
  'kho_nxt': AppItemSpec(
    'kho.nxt',
    label: 'Nhập–xuất–tồn',
    icon: LucideIcons.chartColumnStacked,
    selectedIcon: LucideIcons.chartColumnStacked,
    capabilities: [_kho],
  ),
  'kho_card': AppItemSpec(
    'kho.card',
    label: 'Thẻ kho',
    tabOf: 'kho_nxt',
    icon: LucideIcons.notebookTabs,
    selectedIcon: LucideIcons.notebookTabs,
    capabilities: [_kho],
  ),
  'kho_flow': AppItemSpec(
    'kho.flow',
    label: 'Luồng hàng',
    tabOf: 'kho_nxt',
    icon: LucideIcons.workflow,
    selectedIcon: LucideIcons.workflow,
    capabilities: [_kho],
  ),
  'kho_aged': AppItemSpec(
    'kho.aged',
    label: 'Tồn lâu',
    tabOf: 'kho_stock',
    icon: LucideIcons.hourglass,
    selectedIcon: LucideIcons.hourglass,
    capabilities: [_kho],
  ),
  // Chi phí nhập hàng của Kho (NK-5): cùng màn với Nhập khẩu (`nk_costs`) như
  // web `/kho/costs`; route cần `kho.read` + `kho.cost`.
  'kho_costs': AppItemSpec(
    'import.costs',
    label: 'Chi phí nhập hàng',
    supersededBy: 'nk_costs',
    icon: LucideIcons.coins,
    selectedIcon: LucideIcons.coins,
    capabilities: [_kho],
  ),
  // Nhập khẩu (Bản Chính 14/12/2026, artifact app 1UfobA3Q…): bốn mục có
  // thẻ — Lô hàng (Danh sách · Theo chặng), Chi phí lô (Khoản chi · Cược đang
  // giữ), Đối tác (NCC · Đại lý hải quan), Báo cáo (Phân tích NCC · Tỉ giá
  // yên). Mục cũ (Theo dõi, Quy trình, NCC, Đại lý, Hải quan, Vận chuyển, Tỉ
  // giá, Phân tích) bỏ khỏi menu; route cũ vẫn mở được qua link.
  'nk_lots': AppItemSpec(
    'import.lots',
    label: 'Lô hàng',
    icon: LucideIcons.package,
    selectedIcon: LucideIcons.package,
    capabilities: [_nhapKhau],
  ),
  'nk_costs': AppItemSpec(
    'import.costs',
    label: 'Chi phí lô',
    icon: LucideIcons.wallet,
    selectedIcon: LucideIcons.wallet,
    capabilities: [_nhapKhau],
  ),
  'nk_partners': AppItemSpec(
    'import.partners',
    label: 'Đối tác',
    icon: LucideIcons.users,
    selectedIcon: LucideIcons.users,
    capabilities: [_nhapKhau],
  ),
  // `/nk/reports/*` cần `nk.read` + `kho.cost` — thiếu thì mục ẩn.
  'nk_reports': AppItemSpec(
    'import.reports',
    label: 'Báo cáo',
    icon: LucideIcons.chartColumn,
    selectedIcon: LucideIcons.chartColumn,
    capabilities: [_nhapKhau],
  ),
  // Công việc (artifact viec-menu, VIEC-1): nhóm Tân trang · Dịch vụ · Vật tư ·
  // Lưu trữ và tài liệu · Báo cáo như web (`app_rail.dart`). Mục chưa có màn app
  // (Năng suất, Phân bổ, Cài đặt công việc) chưa khai ở đây nên tự ẩn — VIEC-8
  // bật dần.
  // Đàn cơ: bảng việc của kế hoạch hệ thống (`GET /tasks/ap/project`).
  'ap_refurb': AppItemSpec(
    'plans.acoustic',
    labelOf: _boardLabel,
    icon: LucideIcons.piano,
    selectedIcon: LucideIcons.piano,
  ),
  // Tân trang đàn điện (TNP_TAN_TRANG_DAN_DIEN): server chỉ khai mục khi có API.
  'ep_refurb': AppItemSpec(
    'plans.electric',
    labelOf: _checklistLabel,
    icon: LucideIcons.keyboard,
    selectedIcon: LucideIcons.keyboard,
  ),
  // Chốt thưởng tháng của xưởng (tổng quan điểm ghi nhận, cây lỗi/trả về, chốt thưởng).
  'work_settlement': AppItemSpec(
    'kpi.workshopSettlement',
    label: 'Chốt thưởng tháng',
    icon: LucideIcons.award,
    selectedIcon: LucideIcons.award,
    capabilities: ['kpi.core'],
  ),
  // Việc lẻ · Phiếu dịch vụ · Giao hàng và lắp đặt (VIEC-4). Hai mục Dịch vụ
  // cần capability của API như bản khai báo (`kho.services`,
  // `kho.deliveries`); quyền lấy từ route (`work.services`,
  // `work.deliveries`).
  'loose_tasks': AppItemSpec(
    'plans.loose',
    label: 'Việc lẻ',
    icon: LucideIcons.wrench,
    selectedIcon: LucideIcons.wrench,
  ),
  'work_services': AppItemSpec(
    'plans.services',
    label: 'Phiếu dịch vụ',
    icon: LucideIcons.clipboardList,
    selectedIcon: LucideIcons.clipboardList,
    capabilities: ['kho.services'],
  ),
  'work_deliveries': AppItemSpec(
    'plans.deliveries',
    label: 'Giao hàng và lắp đặt',
    icon: LucideIcons.truck,
    selectedIcon: LucideIcons.truck,
    capabilities: ['kho.deliveries'],
  ),
  // Vật tư xưởng (VIEC-5): capability `kho.materials` như web
  // (`app-nav.ts` `API_CAPABILITY.khoMaterials`); quyền lấy từ route API
  // (`kho.read`).
  'work_materials': AppItemSpec(
    'plans.materials',
    label: 'Vật tư xưởng',
    icon: LucideIcons.boxes,
    selectedIcon: LucideIcons.boxes,
    capabilities: ['kho.materials'],
  ),
  // Tài liệu (VIEC-7): Tệp (`drive`) là phân đoạn thứ hai của cùng màn như
  // web (`app-nav.ts` `tabOf: "documents"`) — không khai `drive` để không
  // thành dòng menu riêng. Quyền lấy từ route (đọc tài liệu hoặc `drive.read`).
  'documents': AppItemSpec(
    'plans.documents',
    label: 'Tài liệu',
    icon: LucideIcons.folderOpen,
    selectedIcon: LucideIcons.folderOpen,
  ),
  // Nhóm Báo cáo + Cài đặt công việc (VIEC-8). Tiến độ đã bỏ như web #323
  // (15/12/2026): mục `work_reports` của bản khai báo không có spec nên không
  // vẽ. Năng suất / Phân bổ cần capability như web (`kho.productivity`,
  // `kho.allocation`); quyền lấy từ route.
  'work_productivity': AppItemSpec(
    'plans.productivity',
    label: 'Năng suất xưởng',
    icon: LucideIcons.gauge,
    selectedIcon: LucideIcons.gauge,
    capabilities: ['kho.productivity'],
  ),
  'work_settings': AppItemSpec(
    'plans.workSettings',
    label: 'Cài đặt xưởng',
    icon: LucideIcons.cog,
    selectedIcon: LucideIcons.cog,
  ),
  'archived_tasks': AppItemSpec(
    'plans.archived',
    label: 'Việc đã lưu trữ',
    icon: LucideIcons.archive,
    selectedIcon: LucideIcons.archive,
  ),
  // Tài chính
  'finance_expenses': AppItemSpec('finance.expenses'),
  'finance_summary': AppItemSpec('finance.summary'),
  'finance_catalog': AppItemSpec('finance.catalog'),
  // Hệ thống
  'channels': AppItemSpec('channels.list'),
  'staff': AppItemSpec('team.list'),
  // Góp ý và báo lỗi (08-GOP-Y §2.1): mục riêng cờ `app_feedback` — cờ tắt
  // thì bản khai báo bỏ mục. Quyền lấy từ route (`feedback.report` /
  // `feedback.manage`).
  'feedback': AppItemSpec(
    'feedback.list',
    label: 'Góp ý và báo lỗi',
    icon: LucideIcons.messageSquareWarning,
    selectedIcon: LucideIcons.messageSquareWarning,
    capabilities: ['feedback.core'],
  ),
  // Nhân sự (nhan-su-kpi/00 §8). `hr_payroll`, `hr_staff` là màn web — app
  // bỏ qua. `hr_settings` (tách hoa hồng/KPI/phụ cấp 10/12/2026): app có phần
  // Phụ cấp & khoản lương — màn tự gác quyền `hr.settings.manage`.
  'hr_settings': AppItemSpec(
    'hr.payItems',
    label: 'Phụ cấp & khoản lương',
    icon: LucideIcons.wallet,
    selectedIcon: LucideIcons.wallet,
    capabilities: ['hr.payroll'],
  ),
  'hr_clock': AppItemSpec('hr.clock'),
  'hr_timesheet': AppItemSpec('hr.timesheet'),
  'hr_requests': AppItemSpec('hr.requests'),
  'hr_payslip': AppItemSpec('hr.payslip'),
  'hr_workshop_today': AppItemSpec('hr.workshop'),
  'hr_approvals': AppItemSpec('hr.approvals'),
};

/// Nhãn ngắn trên thanh tab (rà soát 12/11/2026): ô tab rộng ~70px chỉ vừa
/// ~9 ký tự ở cỡ chữ của thanh. Nhãn dài từng bị FittedBox thu nhỏ → một thanh
/// ba cỡ chữ. Tên đầy đủ vẫn dùng cho tiêu đề màn, sheet "Thêm" và nhãn đọc
/// màn hình. Test `tab_labels_test.dart` ghim mọi nhãn tab ≤ [maxTabLabelLength].
const tabLabels = <String, String>{
  'kho.lots': 'Lô hàng',
  'kho.out': 'Đã giao',
  'kho.returns': 'Khách trả',
  'kho.vat': 'Hóa đơn',
  'kho.suppliers': 'NCC',
  'import.suppliers': 'NCC',
  'kho.adjust': 'Chỉnh kho',
  'kho.moves': 'Chuyển',
  'kho.settings': 'Cài đặt',
  'kho.catalog': 'Danh mục',
  'kho.purchases': 'Mua hàng',
  'kho.warehouses': 'Các kho',
  'kho.nxt': 'Nhập xuất',
  'kho.flow': 'Luồng',
  'orders.preorders': 'Đặt trước',
  'sales.process': 'Quy trình',
  'sales.overview': 'Tổng quan',
  'import.track': 'Theo dõi',
  'import.costs': 'Chi phí',
  'import.partners': 'Đối tác',
  'import.reports': 'Báo cáo',
  'finance.expenses': 'Sổ chi',
  'finance.summary': 'Tổng hợp',
  'finance.catalog': 'Danh mục',
  'channels.list': 'Kênh',
  'feedback.list': 'Góp ý',
  'tasks.list': 'Việc',
  'plans.acoustic': 'Đàn cơ',
  'plans.archived': 'Lưu trữ',
  'plans.electric': 'Đàn điện',
  'kpi.workshopSettlement': 'Thưởng',
  'plans.loose': 'Việc lẻ',
  'plans.services': 'Dịch vụ',
  'plans.deliveries': 'Giao lắp',
  'plans.materials': 'Vật tư',
  'plans.documents': 'Tài liệu',
  'plans.productivity': 'Năng suất',
  'plans.allocation': 'Phân bổ',
  'plans.workSettings': 'Cài đặt',
  'kpi.salesTargets': 'Hoa hồng',
  'hr.payItems': 'Phụ cấp',
  'settings.notifications': 'Thông báo',
  'settings.permissions': 'Quyền',
  // Nhân sự (spec 03 §5.1): "Chấm công", "Công", "Đơn từ", "Lương".
  'hr.clock': 'Chấm công',
  'hr.timesheet': 'Công',
  'hr.requests': 'Đơn từ',
  'hr.payslip': 'Lương',
  'hr.workshop': 'Xưởng',
  'hr.approvals': 'Duyệt',
};

const maxTabLabelLength = 9;

/// Nhãn của một mục trên thanh tab / thanh bên. Hai mục quy trình ("Đàn cơ",
/// "Đàn điện") của gói khác `piano` mang nhãn ngắn của mẫu xử lý trỏ tới quy
/// trình đó (`templates[].short`, chung: "Xử lý"), không có thì nhãn mục.
String tabLabelOf(ModuleNavEntry entry) => switch (entry.routeName) {
  'plans.acoustic' when !Vocab.pianoBoard => _flowTabLabel(
    IndustryFlow.board,
    entry.label,
  ),
  'plans.electric' when !Vocab.pianoChecklist => _flowTabLabel(
    IndustryFlow.checklist,
    entry.label,
  ),
  final route => tabLabels[route] ?? entry.label,
};

String _flowTabLabel(String flow, String label) {
  final key = Vocab.catalogs.workflowOf(flow)?.key;
  final short = Vocab.catalogs.templates
      .where((t) => key != null && t.workflow == key)
      .firstOrNull
      ?.short;
  return short != null && short.length <= maxTabLabelLength ? short : label;
}

/// Mục `group: settings` của bản khai báo mà app vẫn vẽ trong menu ứng dụng
/// (web xếp vào nhóm, không phải dòng cài đặt cuối menu): Danh sách kho nằm ở
/// nhóm Danh mục của Kho (`app-menu-sections.ts`). Cài đặt công việc
/// (VIEC-8, artifact viec-menu) là ô cuối cột nhóm, sau Báo cáo
/// (`app_rail.dart`). Cài đặt bán hàng / nhân sự (tách hoa hồng/KPI/phụ cấp
/// 10/12/2026) cũng là ô cuối cột: app có phần Chỉ tiêu & hoa hồng, Phụ cấp &
/// khoản lương. Mục cài đặt khác chỉ ở web.
const settingsInAppMenu = {
  'kho_warehouses',
  'kho_settings',
  'work_settings',
  'sales_settings',
  'hr_settings',
};

/// Khoá của Bàn làm việc — trang mở đầu, không phải ứng dụng trong bản khai báo.
const homeAppKey = 'home';

/// Số mục trên thanh dưới của một ứng dụng; còn lại vào "Thêm".
const appTabCount = 4;

/// Người thấy tối đa ngần này mục thì dùng menu gọn (4 tab + "Tất cả"), không
/// chia ứng dụng (duyệt 23/12/2026). Đếm mục thật của người đó, không theo vai.
const compactMenuMaxItems = 12;

/// Ngưỡng menu gọn; provider để bài kiểm của khung chia ứng dụng tắt được.
final compactMenuMaxProvider = Provider<int>((_) => compactMenuMaxItems);

class ShellItem {
  const ShellItem({
    required this.key,
    required this.entry,
    this.shellOnly = false,
    this.webUrl,
  });

  final String key;

  /// Nhãn, icon, quyền, huy hiệu và route ([ModuleNavEntry.routeName] là tên
  /// route GỐC của màn).
  final ModuleNavEntry entry;
  final bool shellOnly;

  /// Mục chỉ có trên web ([AppItemSpec.webPath]): URL đầy đủ để mở trình duyệt.
  final String? webUrl;

  bool get isWeb => webUrl != null;
}

class ShellApp {
  const ShellApp({
    required this.key,
    required this.name,
    required this.icon,
    required this.items,
    this.reports = const [],
    this.tabGroups = const [],
    this.sections,
  });

  final String key;
  final String name;
  final IconData icon;

  /// Nhóm menu từ API (`GET /api/v1/apps`); `null` = dùng fallback cục bộ.
  final List<ManifestSection>? sections;

  /// Màn có thẻ (Bản Chính đợt 6D): mỗi nhóm là mục chủ (nằm trong [items] /
  /// [reports]) rồi các mục thẻ của nó ([AppItemSpec.tabOf]); mục thẻ không
  /// nằm trong menu. Chỉ nhóm có ≥ 2 mục.
  final List<List<ShellItem>> tabGroups;

  /// Nhóm thẻ chứa màn [routeName] (mục chủ đứng đầu), null = màn không thẻ.
  List<ShellItem>? tabGroupOf(String? routeName) {
    for (final g in tabGroups) {
      if (g.any((i) => i.entry.routeName == routeName)) return g;
    }
    return null;
  }

  /// Mục thẻ của mục chủ [routeName] (không gồm chính nó); rỗng = không thẻ.
  List<ShellItem> tabsOf(String routeName) {
    final g = tabGroupOf(routeName);
    return g == null || g.first.entry.routeName != routeName
        ? const []
        : g.sublist(1);
  }

  /// Màn đang xem quy về mục menu của nó: màn thẻ → mục chủ.
  String? hostRouteOf(String? routeName) =>
      tabGroupOf(routeName)?.first.entry.routeName ?? routeName;

  /// Mục chính theo thứ tự bản khai báo.
  final List<ShellItem> items;

  /// Mục `group: reports` — chỉ trong "Thêm", dưới nhãn "Báo cáo".
  final List<ShellItem> reports;

  /// Thanh dưới có tối đa [appTabCount] + 1 chỗ (4 mục + nút "Thêm"). Nếu
  /// tổng số mục ≤ [appTabCount] + 1 (tức phần tràn chỉ có 0 hoặc 1 mục) thì
  /// hiện thẳng tất cả lên thanh, không sinh nút "Thêm" chỉ để chứa 1 mục.
  /// Mục web không bao giờ lên thanh: có mục web là luôn có "Thêm".
  bool get _fitsInBar =>
      !all.any((i) => i.isWeb) && all.length <= appTabCount + 1;

  List<ShellItem> get _inApp => [
    for (final i in items)
      if (!i.isWeb) i,
  ];

  List<ShellItem> get tabs =>
      _fitsInBar ? all : _inApp.take(appTabCount).toList();

  /// "Thêm": mục chính còn lại (chỉ có khi menu dài hơn [appTabCount]) rồi
  /// các mục chỉ có trên web.
  List<ShellItem> get more => _fitsInBar
      ? const []
      : [
          ..._inApp.skip(appTabCount),
          for (final i in items)
            if (i.isWeb) i,
        ];

  bool get hasMore => !_fitsInBar && (more.isNotEmpty || reports.isNotEmpty);

  List<ShellItem> get all => [...items, ...reports];

  /// Trang mở ra khi bấm ô của ứng dụng.
  ShellItem? get first {
    for (final i in all) {
      if (!i.isWeb) return i;
    }
    return null;
  }

  bool contains(String routeName) =>
      all.any((i) => i.entry.routeName == routeName) ||
      tabGroupOf(routeName) != null;

  /// Ứng dụng chỉ mở được khi có ít nhất một mục thấy được MÀ mục đó đòi quyền
  /// và không phải lối vào thứ hai (luật `opensApp` của web): người chỉ có
  /// quyền Kho không thấy Bán hàng chỉ vì "Tồn kho", không thấy Bàn làm việc
  /// chỉ vì "Thông báo".
  bool get opens => all.any((i) => !i.shellOnly && !i.entry.access.isOpen);
}

class AppShellLayout {
  const AppShellLayout({
    required this.home,
    required this.apps,
    this.compactMax = 0,
  });

  final ShellApp home;

  /// Ngưỡng menu gọn ([compactMenuMaxItems]); 0 = luôn chia ứng dụng.
  final int compactMax;

  /// Ứng dụng bật và mở được, theo `order`.
  final List<ShellApp> apps;

  /// Các ô của màn Chọn ứng dụng, Bàn làm việc đứng đầu.
  List<ShellApp> get entries => home.opens ? [home, ...apps] : apps;

  /// Mọi mục người này thấy, mỗi màn một lần (một màn có thể nằm ở hai ứng
  /// dụng), theo thứ tự ứng dụng.
  List<ShellItem> get allItems {
    final seen = <String>{};
    return [
      for (final app in entries)
        for (final i in app.all)
          if (seen.add(i.isWeb ? i.key : i.entry.routeName)) i,
    ];
  }

  /// Menu gọn: ít mục thì 4 tab + "Tất cả", không chia ứng dụng.
  bool get compact {
    final items = allItems;
    return items.length <= compactMax && items.any((i) => !i.isWeb);
  }

  /// Bốn tab mặc định của menu gọn. Hai chỗ đầu là việc chính: Hộp thư · Khách
  /// (Bán hàng), bảng của đội (Xưởng), hai mục đầu của ứng dụng khác; không có
  /// thì Tổng quan. Rồi Việc, Nhắn tin, Chấm công; thiếu chỗ thì thợ hai đội
  /// bỏ Nhắn tin, vai khác bỏ Chấm công. Còn trống thì lấy tiếp theo menu.
  List<ModuleNavEntry> get compactTabs {
    final byKey = {
      for (final i in allItems)
        if (!i.isWeb) i.key: i,
    };
    List<String> have(List<String> keys) => [
      for (final k in keys)
        if (byKey.containsKey(k)) k,
    ];
    var lead = <String>[];
    var workshop = false;
    for (final app in apps) {
      if (app.key == 'hr' || app.key == 'system') continue;
      workshop = app.key == 'work';
      lead = switch (app.key) {
        'work' => have(const ['ap_refurb', 'ep_refurb']),
        'sales' => have(const ['inbox', 'customers']),
        _ => const [],
      };
      if (lead.isEmpty) {
        lead = [
          for (final i in app.items)
            if (!i.isWeb && !i.shellOnly) i.key,
        ].take(2).toList();
      }
      if (lead.isNotEmpty) break;
    }
    if (lead.isEmpty) lead = have(const ['dashboard']);

    const daily = ['sales_actions', 'chat', 'hr_clock'];
    final kept = have(
      workshop ? const ['sales_actions', 'hr_clock', 'chat'] : daily,
    ).take(appTabCount - lead.length).toSet();
    final keys = <String>{
      ...lead,
      for (final k in daily)
        if (kept.contains(k)) k,
      ...byKey.keys,
    };
    return [for (final k in keys.take(appTabCount)) byKey[k]!.entry];
  }

  ShellApp? byKey(String? key) {
    for (final app in entries) {
      if (app.key == key) return app;
    }
    return null;
  }

  /// Ứng dụng đang mở: ứng dụng vừa chọn nếu nó chứa màn đang xem; không thì
  /// ứng dụng đầu tiên chứa màn đó (ưu tiên nơi màn là mục chính, không phải
  /// lối vào thứ hai); không màn nào khớp thì ứng dụng vừa chọn / ô đầu.
  ShellApp? resolve({required String? currentKey, String? routeName}) {
    final current = byKey(currentKey);
    if (routeName == null) return current ?? _firstOrNull(entries);
    if (current != null && current.contains(routeName)) return current;
    for (final app in entries) {
      if (app.all.any((i) => i.entry.routeName == routeName && !i.shellOnly)) {
        return app;
      }
    }
    for (final app in entries) {
      if (app.contains(routeName)) return app;
    }
    return current ?? _firstOrNull(entries);
  }
}

ShellApp? _firstOrNull(List<ShellApp> list) => list.isEmpty ? null : list.first;

IconData appIconOf(String key) => switch (key) {
  homeAppKey => LucideIcons.monitor,
  'sales' => LucideIcons.shoppingBag,
  'stock' => LucideIcons.package,
  'import' => LucideIcons.ship,
  'work' => LucideIcons.squareKanban,
  'finance' => LucideIcons.wallet,
  'hr' => LucideIcons.idCard,
  'system' => LucideIcons.settings,
  _ => LucideIcons.layoutGrid,
};

/// Mục menu mở một bộ máy quy trình (Đợt 3b `04-QUY-TRINH.md` §2.4): gói
/// không khai bộ máy đó thì mục không vẽ, kể cả khi bản khai báo còn mục (API
/// đã bỏ mục; đây là chốt chặn phía app).
const workflowItemFlows = <String, String>{
  'ap_refurb': IndustryFlow.board,
  'ep_refurb': IndustryFlow.checklist,
  'loose_tasks': IndustryFlow.loose,
};

/// Cờ tính năng cấp mục cho những màn chưa khai báo `ModuleNavEntry` (khớp web `app-nav.ts`).
const _itemFeatures = <String, String>{
  'ap_refurb': 'tasks',
  'ep_refurb': 'tasks',
  'work_settlement': 'kpi',
};

const _looseTasks = 'loose_tasks';
const _boardItems = {'ap_refurb', 'ep_refurb'};

/// Mục của Xưởng, thêm Việc lẻ khi gói ngành không khai: API vẫn để người quản
/// lý, quản đốc, kế toán thấy (không có trong `hidden_items`), chỗ của nó là
/// nhóm Tân trang sau Đàn cơ, Đàn điện (duyệt 23/12/2026), không phải Bàn làm
/// việc.
List<ManifestItem> _workItems(AppManifest manifest, ManifestApp app) {
  final declared = {
    ...manifest.home,
    for (final a in manifest.apps)
      for (final i in a.items) i.key,
  };
  if (app.key != 'work' || declared.contains(_looseTasks)) return app.items;
  final at = app.items.lastIndexWhere((i) => _boardItems.contains(i.key)) + 1;
  return [
    ...app.items.take(at),
    const ManifestItem(_looseTasks),
    ...app.items.skip(at),
  ];
}

/// Dựng khung từ bản khai báo + mục điều hướng — hàm thuần để kiểm.
///
/// - [declared]: mọi mục module khai báo (không lọc); [visible]: mục phiên
///   được thấy (quyền + cờ tính năng). [routes]: route theo tên, cho màn chưa
///   có mục điều hướng. [allowed] kiểm quyền của route đó; [supports] kiểm
///   khả năng API.
/// - Mục module khai báo mà bản khai báo không xếp vào đâu (app đi trước API)
///   không biến mất: vào Bàn làm việc, sau các mục `home` (như web).
/// - Mục có `label` trong bản khai báo (Gói ngành Đợt 2) mang nhãn đó ở mọi
///   chỗ đọc [ModuleNavEntry.label] (cột nhóm, danh sách "Thêm"…); không có
///   thì nhãn của app như cũ. Nhãn ngắn trên thanh tab (`tabLabels`) giữ nguyên.
AppShellLayout buildAppShellLayout({
  required AppManifest manifest,
  required List<ModuleNavEntry> declared,
  required List<ModuleNavEntry> visible,
  required Map<String, ModuleRoute> routes,
  required bool Function(ModuleRoute route) allowed,
  required bool Function(String capability) supports,
  bool Function(String feature)? featureEnabled,
  int compactMax = 0,
}) {
  final declaredByRoute = {for (final e in declared) e.routeName: e};
  final visibleRoutes = {for (final e in visible) e.routeName};
  final manifestLabels = <String, String>{
    for (final a in manifest.apps)
      for (final i in a.items) i.key: ?i.label,
  };

  ShellItem? baseItemFor(String key) {
    if (manifest.hiddenItems.contains(key)) return null;
    final spec = appItemSpecs[key];
    if (spec == null) return null;
    final flow = workflowItemFlows[key];
    if (flow != null && !manifest.vocabulary.catalogs.hasFlow(flow)) {
      return null;
    }
    final feature = _itemFeatures[key];
    if (feature != null && featureEnabled != null && !featureEnabled(feature)) {
      return null;
    }
    if (!spec.capabilities.every(supports)) return null;
    if (spec.webPath case final path?) {
      final gate = spec.webGate == null ? null : routes[spec.webGate];
      if (spec.webGate != null && (gate == null || !allowed(gate))) {
        return null;
      }
      return ShellItem(
        key: key,
        webUrl: '${Env.webBaseUrl}$path',
        entry: ModuleNavEntry(
          moduleId: 'apps',
          label: spec.label ?? key,
          icon: spec.icon ?? LucideIcons.externalLink,
          selectedIcon: spec.icon ?? LucideIcons.externalLink,
          routeName: spec.routeName,
          area: NavArea.work,
        ),
      );
    }
    final declaredEntry = declaredByRoute[spec.routeName];
    if (declaredEntry != null) {
      if (!visibleRoutes.contains(spec.routeName)) return null;
      return ShellItem(
        key: key,
        entry: declaredEntry,
        shellOnly: spec.shellOnly,
      );
    }
    final route = routes[spec.routeName];
    if (route == null || !allowed(route)) return null;
    return ShellItem(
      key: key,
      shellOnly: spec.shellOnly,
      entry: ModuleNavEntry(
        moduleId: 'apps',
        label: spec.label ?? key,
        icon: spec.icon ?? LucideIcons.circle,
        selectedIcon: spec.selectedIcon ?? spec.icon ?? LucideIcons.circle,
        routeName: spec.routeName,
        area: NavArea.work,
        access: route.access,
      ),
    );
  }

  ShellItem? itemFor(String key) {
    final item = baseItemFor(key);
    final label = manifestLabels[key];
    if (item == null || label == null) return item;
    return ShellItem(
      key: item.key,
      entry: _withLabel(item.entry, label),
      shellOnly: item.shellOnly,
      webUrl: item.webUrl,
    );
  }

  // Một màn chỉ một lần trong một nhóm: khoá cũ và khoá mới của cùng màn Kho
  // (`inventory_stock` + `kho_stock`) cùng có trong bản khai báo.
  List<ShellItem> pick(Iterable<String> keys) {
    final seen = <String>{};
    return [
      for (final k in keys)
        if (itemFor(k) case final item?)
          if (seen.add(item.entry.routeName)) item,
    ];
  }

  // K4 (Bản Chính đợt 6D): mục đã chuyển sang ứng dụng khác ẩn khi người xem
  // thấy mục thay thế trong một ứng dụng đang bật.
  final enabledKeys = <String>{
    for (final a in manifest.apps)
      if (a.enabled)
        for (final i in a.items) i.key,
  };
  bool superseded(String key) {
    final by = appItemSpecs[key]?.supersededBy;
    return by != null && enabledKeys.contains(by) && itemFor(by) != null;
  }

  // Một ứng dụng: mục menu (chủ + mục thường) và nhóm thẻ. Mục thẻ rời menu
  // khi mục chủ (theo route) có trong cùng ứng dụng.
  ShellApp shellApp(ManifestApp app) {
    final appItems = _workItems(manifest, app);
    var items = pick([
      for (final i in appItems)
        if (!i.isReport &&
            (!i.isSettings || settingsInAppMenu.contains(i.key)) &&
            !superseded(i.key))
          i.key,
    ]);
    // Chưa vào đội nào: không bảng, không Việc lẻ thì "Việc đã lưu trữ" đứng
    // một mình cũng không có gì để xem → cả nhóm Xưởng không hiện.
    if (app.key == 'work' &&
        manifest.hiddenItems.containsAll(_boardItems) &&
        items.every((i) => i.key == 'archived_tasks')) {
      items = const [];
    }
    final reports = pick([
      for (final i in app.items)
        if (i.isReport && !superseded(i.key)) i.key,
    ]);
    final hosts = {
      for (final i in [...items, ...reports]) i.entry.routeName: i,
    };
    final groups = <String, List<ShellItem>>{};
    bool isTab(ShellItem i) {
      final host = appItemSpecs[appItemSpecs[i.key]?.tabOf]?.routeName;
      if (host == null || host == i.entry.routeName) return false;
      final h = hosts[host];
      if (h == null || appItemSpecs[h.key]?.tabOf != null) return false;
      (groups[host] ??= [h]).add(i);
      return true;
    }

    final menuItems = [
      for (final i in items)
        if (!isTab(i)) i,
    ];
    final menuReports = [
      for (final i in reports)
        if (!isTab(i)) i,
    ];
    // Thẻ theo chỗ của khoá MỚI NHẤT của màn trong bản khai báo: khoá cũ
    // `inventory_delivered` đứng đầu danh sách mà màn Hàng đã giao là thẻ
    // "Đã giao" sau "Điều chỉnh" (Bản Chính 6E).
    final lastAt = <String, int>{};
    for (var n = 0; n < app.items.length; n++) {
      if (appItemSpecs[app.items[n].key]?.routeName case final r?) {
        lastAt[r] = n;
      }
    }
    for (final g in groups.values) {
      final tabs = g.sublist(1)
        ..sort(
          (a, b) => (lastAt[a.entry.routeName] ?? 0).compareTo(
            lastAt[b.entry.routeName] ?? 0,
          ),
        );
      g.replaceRange(1, g.length, tabs);
    }
    return ShellApp(
      key: app.key,
      name: app.name,
      icon: appIconOf(app.key),
      items: menuItems,
      reports: menuReports,
      sections: app.sections,
      // Theo thứ tự mục chủ trong menu.
      tabGroups: [
        for (final h in [...menuItems, ...menuReports])
          ?groups[h.entry.routeName],
      ],
    );
  }

  // Màn mà bản khai báo đã xếp chỗ — kể cả trong ứng dụng công ty tắt (tắt
  // thì ẩn theo ứng dụng, không trôi về Bàn làm việc).
  final placed = <String>{
    for (final k in [
      ...manifest.home,
      for (final a in manifest.apps)
        for (final i in _workItems(manifest, a)) i.key,
      // Mục người này không được thấy: cũng không trôi về Bàn làm việc.
      ...manifest.hiddenItems,
    ])
      ?appItemSpecs[k]?.routeName,
  };

  final apps = [
    for (final app in [...manifest.apps]..sort((a, b) => a.order - b.order))
      if (app.enabled) shellApp(app),
  ].where((a) => a.opens).toList();

  final home = ShellApp(
    key: homeAppKey,
    name: 'Bàn làm việc',
    icon: appIconOf(homeAppKey),
    items: manifest.homeEnabled
        ? [
            ...pick(manifest.home),
            for (final e in visible)
              if (isTabEligible(e) && !placed.contains(e.routeName))
                ShellItem(key: e.routeName, entry: e),
          ]
        : const [],
  );

  return AppShellLayout(home: home, apps: apps, compactMax: compactMax);
}

/// [entry] với nhãn [label] (nhãn mục của Gói ngành), các trường khác giữ.
ModuleNavEntry _withLabel(ModuleNavEntry entry, String label) => ModuleNavEntry(
  moduleId: entry.moduleId,
  label: label,
  icon: entry.icon,
  selectedIcon: entry.selectedIcon,
  routeName: entry.routeName,
  area: entry.area,
  weight: entry.weight,
  order: entry.order,
  subtitle: entry.subtitle,
  access: entry.access,
  badge: entry.badge,
  badgeTone: entry.badgeTone,
  badgeDisplay: entry.badgeDisplay,
  feature: entry.feature,
  capabilities: entry.capabilities,
  replacedBy: entry.replacedBy,
);

/// Khung của phiên hiện tại; `null` = như cũ (cờ tắt, API cũ, đang tải, lỗi).
final appShellLayoutProvider = Provider<AppShellLayout?>((ref) {
  final manifest = ref.watch(appManifestProvider).valueOrNull;
  if (manifest == null || !manifest.shell) return null;
  final session = ref.watch(sessionProvider);
  return buildAppShellLayout(
    manifest: manifest,
    declared: ref.watch(declaredNavEntriesProvider),
    visible: ref.watch(visibleNavEntriesProvider),
    routes: {for (final r in ref.watch(moduleRoutesProvider)) r.name: r},
    allowed: (route) => route.access.isSatisfiedBy(session.policy),
    supports: session.apiSupports,
    featureEnabled: session.featureEnabled,
    compactMax: ref.watch(compactMenuMaxProvider),
  );
});

/// Tab của thanh dưới: menu gọn lấy từ khung (lựa chọn "Sửa menu" trước, mặc
/// định theo vai sau), không có khung thì như cũ.
final shellTabEntriesProvider = Provider<List<ModuleNavEntry>>((ref) {
  final layout = ref.watch(appShellLayoutProvider);
  if (layout == null || !layout.compact) return ref.watch(tabEntriesProvider);
  final saved = ref.watch(tabPinsProvider).valueOrNull;
  final byRoute = {
    for (final i in layout.allItems)
      if (!i.isWeb) i.entry.routeName: i.entry,
  };
  final picked = {
    for (final r in saved ?? const <String>[])
      ?byRoute[renamedTabRoutes[r] ?? r],
  };
  return picked.isEmpty ? layout.compactTabs : picked.take(maxTabs).toList();
});

/// Ứng dụng người dùng vừa chọn trong phiên này; đổi công ty là về trống.
/// Lần mở app sau dùng [LastAppStore] (vào thẳng lại ứng dụng dùng lần trước).
final currentAppKeyProvider = StateProvider<String?>((ref) {
  ref.watch(sessionProvider.select((s) => s.tenant?.id));
  return null;
});

/// Nhớ ứng dụng mở lần cuối theo người dùng + công ty (duyệt 27/11/2026: sau
/// đăng nhập vào lại ứng dụng dùng lần trước; chưa từng mở thì màn Ứng dụng).
class LastAppStore {
  LastAppStore(this._prefs, this._userId, this._tenantId);

  /// Lấy khi cần (chưa có người dùng + công ty thì không đụng tới bộ nhớ).
  final PreferencesStore Function() _prefs;
  final String? _userId;
  final String? _tenantId;

  String? get _key => (_userId == null || _tenantId == null)
      ? null
      : '${StorageKeys.lastApp}.$_userId.$_tenantId';

  String? read() {
    final key = _key;
    return key == null ? null : _prefs().getString(key);
  }

  Future<void> write(String appKey) async {
    final key = _key;
    if (key == null) return;
    await _prefs().setString(key, appKey);
  }
}

final lastAppStoreProvider = Provider<LastAppStore>((ref) {
  final session = ref.watch(sessionProvider);
  return LastAppStore(
    () => ref.read(preferencesStoreProvider),
    session.user?.id,
    session.tenant?.id,
  );
});

/// Tiền tố đường dẫn của bản sao route làm gốc thanh dưới (xem
/// [appTabCloneRoutesProvider]).
const appTabPathPrefix = '/a';

/// Màn của bản khai báo chưa là branch (màn con của Kho mở toàn màn): router
/// dựng thêm một branch cho mỗi màn, gốc là BẢN SAO route với tên/đường dẫn
/// riêng ([appTabCloneName], [appTabPathPrefix]). Route gốc giữ nguyên nên khi
/// cờ tắt mọi lối vào cũ (nút trên Tồn kho, Hàng sắp về) y như trước.
///
/// Tính từ bảng tĩnh và danh sách route — không theo phiên — để cấu trúc
/// router không đổi khi quyền hay cờ đổi.
final appTabCloneRoutesProvider = Provider<List<String>>((ref) {
  final branchNames = {
    for (final e in ref.watch(branchNavEntriesProvider)) e.routeName,
  };
  final routeNames = {for (final r in ref.watch(moduleRoutesProvider)) r.name};
  return [
    for (final name in {for (final s in appItemSpecs.values) s.routeName})
      if (!branchNames.contains(name) && routeNames.contains(name)) name,
  ];
});

/// Tên route để `goNamed` tới màn [routeName] trong khung ứng dụng: bản sao
/// nếu màn cần branch riêng, không thì chính nó.
String appTabRouteName(String routeName, List<String> clones) =>
    clones.contains(routeName) ? appTabCloneName(routeName) : routeName;
