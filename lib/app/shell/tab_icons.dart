import 'package:flutter/widgets.dart';

import '../../core/module/nav_destination.dart';

/// Icon ĐẶC của thanh tab (phương án C "đặc + nhãn", duyệt 26/11/2026 — xem
/// `docs/superpowers/specs/phong-cach-ios/icon-thanh-tab.html`): mọi mục trên
/// thanh dưới dùng icon đặc Phosphor Fill, mục chưa chọn màu mực, mục đang
/// chọn màu chính. Ngoài thanh tab (danh sách, sheet "Thêm", màn Tất cả) vẫn
/// dùng icon nét Lucide của [ModuleNavEntry.icon].
///
/// Khoá là tên route gốc, chép chuỗi như `tabLabels` để tầng shell không phải
/// import route của từng module. Người dùng ghim được MỌI mục lên thanh, nên
/// test `tab_icons_test.dart` ghim: mọi mục điều hướng phải có icon ở đây.
const tabIcons = <String, IconData>{
  // Bàn làm việc
  'dashboard.home': OmniFillIcons.chartBar,
  'tasks.list': OmniFillIcons.checkSquare,
  'notifications.centre': OmniFillIcons.bell,
  // Bán hàng
  'inbox.list': OmniFillIcons.chatCircleDots,
  'chat.list': OmniFillIcons.chats,
  'customers.list': OmniFillIcons.userCircle,
  'opportunities.pipeline': OmniFillIcons.trendUp,
  'inventory.orders': OmniFillIcons.receipt,
  'quotes.list': OmniFillIcons.note,
  'orders.preorders': OmniFillIcons.calendarCheck,
  'sales.warranty': OmniFillIcons.shield,
  'sales.process': OmniFillIcons.listNumbers,
  'sales.overview': OmniFillIcons.chartLineUp,
  'sales.calendar': OmniFillIcons.calendarDots,
  'sales.activities': OmniFillIcons.clockCounterClockwise,
  'sales.stock': OmniFillIcons.shapes,
  // Kho (Kho mới `/kho/*`; Kho cũ gỡ 03/12/2026)
  'kho.stock': OmniFillIcons.package,
  'kho.lots': OmniFillIcons.truck,
  'import.track': OmniFillIcons.fileMagnifyingGlass,
  'import.process': OmniFillIcons.listChecks,
  'import.lots': OmniFillIcons.stack,
  'kho.suppliers': OmniFillIcons.storefront,
  // Cùng màn với Kho nhưng khác mục (thanh tab không lặp icon).
  'import.costs': OmniFillIcons.coins,
  // Menu Bản Chính (14/12/2026): Đối tác · Báo cáo.
  'import.partners': OmniFillIcons.handshake,
  'import.reports': OmniFillIcons.chartBarHorizontal,
  'import.forwarders': OmniFillIcons.anchor,
  'import.customs': OmniFillIcons.certificate,
  // Báo cáo Nhập khẩu (NK-9).
  'import.shipping': OmniFillIcons.boat,
  'import.fx': OmniFillIcons.currencyJpy,
  'import.supplierReport': OmniFillIcons.presentationChart,
  'kho.counts': OmniFillIcons.clipboardText,
  'kho.out': OmniFillIcons.checkCircle,
  // Xuất hàng (KHO-6).
  'kho.returns': OmniFillIcons.arrowUUpLeft,
  'kho.vat': OmniFillIcons.invoice,
  'kho.aged': OmniFillIcons.hourglass,
  'kho.newGoods': OmniFillIcons.cube,
  'kho.catalog': OmniFillIcons.treeStructure,
  'kho.adjust': OmniFillIcons.slidersHorizontal,
  'kho.moves': OmniFillIcons.arrowsLeftRight,
  'kho.docs': OmniFillIcons.bookmarkSimple,
  // Nhập hàng (KHO-4).
  'kho.in': OmniFillIcons.trayArrowDown,
  'kho.purchases': OmniFillIcons.shoppingBag,
  // Danh sách kho + Báo cáo kho (KHO-7).
  'kho.warehouses': OmniFillIcons.warehouse,
  'kho.settings': OmniFillIcons.squaresFour,
  'kho.nxt': OmniFillIcons.table,
  'kho.card': OmniFillIcons.notebook,
  'kho.flow': OmniFillIcons.flowArrow,
  // Công việc
  'plans.acoustic': OmniFillIcons.pianoKeys,
  'plans.archived': OmniFillIcons.archive,
  'plans.electric': OmniFillIcons.sparkle,
  'plans.loose': OmniFillIcons.wrench,
  'plans.services': OmniFillIcons.toolbox,
  'plans.deliveries': OmniFillIcons.van,
  'plans.materials': OmniFillIcons.boxArrowDown,
  'plans.documents': OmniFillIcons.folderOpen,
  'plans.productivity': OmniFillIcons.gauge,
  'plans.allocation': OmniFillIcons.scales,
  'plans.workSettings': OmniFillIcons.gearSix,
  // Cài đặt của Bán hàng / Nhân sự (tách hoa hồng/KPI/phụ cấp 10/12/2026).
  'kpi.salesTargets': OmniFillIcons.handCoins,
  'hr.payItems': OmniFillIcons.calculator,
  // Tài chính
  'finance.expenses': OmniFillIcons.wallet,
  'finance.summary': OmniFillIcons.chartPieSlice,
  'finance.catalog': OmniFillIcons.tag,
  // Hệ thống
  'channels.list': OmniFillIcons.plugsConnected,
  'feedback.list': OmniFillIcons.chatCircleText,
  'team.list': OmniFillIcons.users,
  'settings.permissions': OmniFillIcons.shieldCheck,
  'settings.background': OmniFillIcons.image,
  'settings.notifications': OmniFillIcons.bellRinging,
  // Nhân sự
  'hr.clock': OmniFillIcons.clock,
  'hr.timesheet': OmniFillIcons.calendar,
  'hr.requests': OmniFillIcons.fileText,
  'hr.payslip': OmniFillIcons.money,
  'hr.workshop': OmniFillIcons.factory,
  'hr.approvals': OmniFillIcons.stamp,
  // KPI dùng chung (omni-flow-docs/api/kpi-chung K6)
  'kpi.my': OmniFillIcons.target,
  'kpi.workshopSettlement': OmniFillIcons.trophy,
};

/// Bản nét của [tabIcons], cùng khoá.
const tabIconsLine = <String, IconData>{
  // Bàn làm việc
  'dashboard.home': OmniLineIcons.chartBar,
  'tasks.list': OmniLineIcons.checkSquare,
  'notifications.centre': OmniLineIcons.bell,
  // Bán hàng
  'inbox.list': OmniLineIcons.chatCircleDots,
  'chat.list': OmniLineIcons.chats,
  'customers.list': OmniLineIcons.userCircle,
  'opportunities.pipeline': OmniLineIcons.trendUp,
  'inventory.orders': OmniLineIcons.receipt,
  'quotes.list': OmniLineIcons.note,
  'orders.preorders': OmniLineIcons.calendarCheck,
  'sales.warranty': OmniLineIcons.shield,
  'sales.process': OmniLineIcons.listNumbers,
  'sales.overview': OmniLineIcons.chartLineUp,
  'sales.calendar': OmniLineIcons.calendarDots,
  'sales.activities': OmniLineIcons.clockCounterClockwise,
  'sales.stock': OmniLineIcons.shapes,
  // Kho
  'kho.stock': OmniLineIcons.package,
  'kho.lots': OmniLineIcons.truck,
  'import.track': OmniLineIcons.fileMagnifyingGlass,
  'import.process': OmniLineIcons.listChecks,
  'import.lots': OmniLineIcons.stack,
  'kho.suppliers': OmniLineIcons.storefront,
  'import.costs': OmniLineIcons.coins,
  'import.partners': OmniLineIcons.handshake,
  'import.reports': OmniLineIcons.chartBarHorizontal,
  'import.forwarders': OmniLineIcons.anchor,
  'import.customs': OmniLineIcons.certificate,
  'import.shipping': OmniLineIcons.boat,
  'import.fx': OmniLineIcons.currencyJpy,
  'import.supplierReport': OmniLineIcons.presentationChart,
  'kho.counts': OmniLineIcons.clipboardText,
  'kho.out': OmniLineIcons.checkCircle,
  'kho.returns': OmniLineIcons.arrowUUpLeft,
  'kho.vat': OmniLineIcons.invoice,
  'kho.aged': OmniLineIcons.hourglass,
  'kho.newGoods': OmniLineIcons.cube,
  'kho.catalog': OmniLineIcons.treeStructure,
  'kho.adjust': OmniLineIcons.slidersHorizontal,
  'kho.moves': OmniLineIcons.arrowsLeftRight,
  'kho.docs': OmniLineIcons.bookmarkSimple,
  'kho.in': OmniLineIcons.trayArrowDown,
  'kho.purchases': OmniLineIcons.shoppingBag,
  'kho.warehouses': OmniLineIcons.warehouse,
  'kho.settings': OmniLineIcons.squaresFour,
  'kho.nxt': OmniLineIcons.table,
  'kho.card': OmniLineIcons.notebook,
  'kho.flow': OmniLineIcons.flowArrow,
  // Công việc
  'plans.acoustic': OmniLineIcons.pianoKeys,
  'plans.archived': OmniLineIcons.archive,
  'plans.electric': OmniLineIcons.sparkle,
  'plans.loose': OmniLineIcons.wrench,
  'plans.services': OmniLineIcons.toolbox,
  'plans.deliveries': OmniLineIcons.van,
  'plans.materials': OmniLineIcons.boxArrowDown,
  'plans.documents': OmniLineIcons.folderOpen,
  'plans.productivity': OmniLineIcons.gauge,
  'plans.allocation': OmniLineIcons.scales,
  'plans.workSettings': OmniLineIcons.gearSix,
  'kpi.salesTargets': OmniLineIcons.handCoins,
  'hr.payItems': OmniLineIcons.calculator,
  // Tài chính
  'finance.expenses': OmniLineIcons.wallet,
  'finance.summary': OmniLineIcons.chartPieSlice,
  'finance.catalog': OmniLineIcons.tag,
  // Hệ thống
  'channels.list': OmniLineIcons.plugsConnected,
  'feedback.list': OmniLineIcons.chatCircleText,
  'team.list': OmniLineIcons.users,
  'settings.permissions': OmniLineIcons.shieldCheck,
  'settings.background': OmniLineIcons.image,
  'settings.notifications': OmniLineIcons.bellRinging,
  // Nhân sự
  'hr.clock': OmniLineIcons.clock,
  'hr.timesheet': OmniLineIcons.calendar,
  'hr.requests': OmniLineIcons.fileText,
  'hr.payslip': OmniLineIcons.money,
  'hr.workshop': OmniLineIcons.factory,
  'hr.approvals': OmniLineIcons.stamp,
  // KPI dùng chung (omni-flow-docs/api/kpi-chung K6)
  'kpi.my': OmniLineIcons.target,
  'kpi.workshopSettlement': OmniLineIcons.trophy,
};

/// Ô cuối "Tất cả" và "Thêm" của thanh dưới.
const tabIconAll = OmniFillIcons.squaresFour;
const tabIconMore = OmniFillIcons.dotsThreeCircle;
const tabIconAllLine = OmniLineIcons.squaresFour;
const tabIconMoreLine = OmniLineIcons.dotsThreeCircle;

/// Icon đặc của một mục trên thanh tab; mục chưa khai (module mới) dùng icon
/// nét của chính nó để không bao giờ trống.
IconData tabIconOf(ModuleNavEntry entry) =>
    tabIcons[entry.routeName] ?? entry.icon;

/// Icon nét của một mục CHƯA chọn trên thanh tab.
IconData tabIconLineOf(ModuleNavEntry entry) =>
    tabIconsLine[entry.routeName] ?? entry.icon;

/// Icon đặc dùng chung cho thanh tab và màn Tất cả.
///
/// Mã ký tự trong `assets/fonts/PhosphorFill.ttf` (Phosphor Icons 2.1, bản
/// Fill), chép từ `phosphor_flutter` 2.1.0. Thêm icon: tra tên ở
/// phosphoricons.com, lấy mã từ `phosphor_icons_fill.dart` của gói đó.
abstract final class OmniFillIcons {
  static const _font = 'PhosphorFill';
  // Chỉ tiêu & hoa hồng, Phụ cấp & khoản lương (10/12/2026).
  static const handCoins = IconData(0xea8c, fontFamily: _font);
  static const calculator = IconData(0xe538, fontFamily: _font);
  // Công việc › Báo cáo + Cài đặt (VIEC-8): Tiến độ, Năng suất xưởng, Phân
  // bổ chi phí tân trang (Cài đặt công việc dùng [gearSix]).
  static const chartLine = IconData(0xe154, fontFamily: _font);
  static const chartLineUp = IconData(0xe156, fontFamily: _font);
  static const gauge = IconData(0xe628, fontFamily: _font);
  static const scales = IconData(0xe750, fontFamily: _font);

  // Ô ứng dụng màn Ứng dụng (lưới iOS).
  static const desktop = IconData(0xe560, fontFamily: _font);
  static const gearSix = IconData(0xe272, fontFamily: _font);
  static const shoppingBag = IconData(0xe416, fontFamily: _font);
  // Nhập kho (KHO-4).
  static const trayArrowDown = IconData(0xe010, fontFamily: _font);
  // Phosphor "ArrowsLeftRight" — Chuyển kho (KHO-5).
  static const arrowsLeftRight = IconData(0xe0a0, fontFamily: _font);
  static const usersThree = IconData(0xe68e, fontFamily: _font);

  // Dòng cài đặt / trợ giúp màn Tất cả.
  static const circleHalf = IconData(0xe18c, fontFamily: _font);
  static const fileMagnifyingGlass = IconData(0xe238, fontFamily: _font);
  static const info = IconData(0xe2ce, fontFamily: _font);
  static const question = IconData(0xe3e8, fontFamily: _font);
  static const sparkle = IconData(0xe6a2, fontFamily: _font);

  // Phosphor "Anchor" — Đại lý hải quan (NK-6).
  static const anchor = IconData(0xe514, fontFamily: _font);
  static const archive = IconData(0xe00c, fontFamily: _font);
  // Phosphor "PianoKeys" — Đàn cơ (VIEC-1).
  static const pianoKeys = IconData(0xe9c8, fontFamily: _font);
  // Phosphor "Wrench" · "Toolbox" · "Van" — Việc lẻ, Phiếu dịch vụ, Giao
  // hàng và lắp đặt (VIEC-4).
  static const wrench = IconData(0xe5d4, fontFamily: _font);
  static const toolbox = IconData(0xeca0, fontFamily: _font);
  static const van = IconData(0xe826, fontFamily: _font);
  // Phosphor "BoxArrowDown" — Vật tư xưởng (VIEC-5).
  static const boxArrowDown = IconData(0xe00e, fontFamily: _font);
  // Phosphor "FolderOpen" — Tài liệu (VIEC-7).
  static const folderOpen = IconData(0xe256, fontFamily: _font);
  // Phosphor "Boat", "CurrencyJpy", "PresentationChart" — báo cáo Nhập
  // khẩu (NK-9).
  static const boat = IconData(0xe786, fontFamily: _font);
  static const currencyJpy = IconData(0xe55a, fontFamily: _font);
  static const presentationChart = IconData(0xe656, fontFamily: _font);
  static const bell = IconData(0xe0ce, fontFamily: _font);
  static const bellRinging = IconData(0xe5e8, fontFamily: _font);
  static const bookmarkSimple = IconData(0xe0ea, fontFamily: _font);
  static const calendar = IconData(0xe108, fontFamily: _font);
  static const calendarCheck = IconData(0xe712, fontFamily: _font);
  static const calendarDots = IconData(0xe7b4, fontFamily: _font);
  static const clockCounterClockwise = IconData(0xe1a0, fontFamily: _font);
  // Phosphor "Cube" — Hàng mới của Kho (KHO-1).
  static const cube = IconData(0xe1da, fontFamily: _font);
  // Phosphor "TreeStructure" — Danh mục hàng của Kho (KHO-3).
  static const treeStructure = IconData(0xe67c, fontFamily: _font);
  // Phosphor "Certificate" — Hải quan (tờ khai, NK-7).
  static const certificate = IconData(0xe766, fontFamily: _font);
  static const chartBar = IconData(0xe150, fontFamily: _font);
  static const chartBarHorizontal = IconData(0xe152, fontFamily: _font);
  static const chartPieSlice = IconData(0xe15a, fontFamily: _font);
  static const chatCircleDots = IconData(0xe16c, fontFamily: _font);
  // Góp ý và báo lỗi (08-GOP-Y).
  static const chatCircleText = IconData(0xe16e, fontFamily: _font);
  // Phosphor "Chats" (hai bong bóng vuông) — tab Nhắn tin.
  static const chats = IconData(0xe17c, fontFamily: _font);
  static const checkCircle = IconData(0xe184, fontFamily: _font);
  static const checkSquare = IconData(0xe186, fontFamily: _font);
  static const clipboardText = IconData(0xe198, fontFamily: _font);
  static const clock = IconData(0xe19a, fontFamily: _font);
  // Phosphor "Coins" — Chi phí nhập hàng (NK-5).
  static const coins = IconData(0xe78e, fontFamily: _font);
  static const dotsThreeCircle = IconData(0xe200, fontFamily: _font);
  static const factory = IconData(0xe760, fontFamily: _font);
  static const fileText = IconData(0xe23a, fontFamily: _font);
  static const note = IconData(0xe348, fontFamily: _font);
  static const hourglass = IconData(0xe2b2, fontFamily: _font);
  // Phosphor Warehouse · Table · Notebook · FlowArrow (KHO-7).
  static const warehouse = IconData(0xecd4, fontFamily: _font);
  static const table = IconData(0xe476, fontFamily: _font);
  static const notebook = IconData(0xe34e, fontFamily: _font);
  static const flowArrow = IconData(0xe6ec, fontFamily: _font);
  // Quy trình bán hàng (Bán hàng mới Đợt 3c).
  static const listNumbers = IconData(0xe2f6, fontFamily: _font);
  static const image = IconData(0xe2ca, fontFamily: _font);
  static const kanban = IconData(0xeb54, fontFamily: _font);
  // Phosphor "ListChecks" — Quy trình nhập khẩu (NK-8).
  static const listChecks = IconData(0xeadc, fontFamily: _font);
  static const money = IconData(0xe588, fontFamily: _font);
  static const package = IconData(0xe390, fontFamily: _font);
  static const plugsConnected = IconData(0xeb5a, fontFamily: _font);
  static const receipt = IconData(0xe3ec, fontFamily: _font);
  static const invoice = IconData(0xee42, fontFamily: _font);
  static const arrowUUpLeft = IconData(0xe08a, fontFamily: _font);
  static const shapes = IconData(0xec5e, fontFamily: _font);
  static const shield = IconData(0xe40a, fontFamily: _font);
  static const shieldCheck = IconData(0xe40c, fontFamily: _font);
  static const slidersHorizontal = IconData(0xe434, fontFamily: _font);
  static const squaresFour = IconData(0xe464, fontFamily: _font);
  // Phosphor "Stack" — Lô hàng của Nhập khẩu.
  static const stack = IconData(0xe466, fontFamily: _font);
  static const stamp = IconData(0xea48, fontFamily: _font);
  static const storefront = IconData(0xe470, fontFamily: _font);
  static const handshake = IconData(0xe582, fontFamily: _font);
  static const tag = IconData(0xe478, fontFamily: _font);
  // Phosphor "Target" — mục KPI.
  static const target = IconData(0xe47c, fontFamily: _font);
  static const trendUp = IconData(0xe4ae, fontFamily: _font);
  static const trophy = IconData(0xe67e, fontFamily: _font);
  static const truck = IconData(0xe4b4, fontFamily: _font);
  static const user = IconData(0xe4c2, fontFamily: _font);
  static const userCircle = IconData(0xe4c4, fontFamily: _font);
  static const users = IconData(0xe4d6, fontFamily: _font);
  static const wallet = IconData(0xe68a, fontFamily: _font);
}

/// Bản NÉT của [OmniFillIcons] (Phosphor Regular, cùng mã ký tự): icon mục
/// CHƯA chọn trên thanh tab — iOS vẽ mục chưa chọn bằng nét mảnh, mục đang
/// chọn bằng bản đặc.
abstract final class OmniLineIcons {
  static const _font = 'PhosphorRegular';
  static const handCoins = IconData(0xea8c, fontFamily: _font);
  static const calculator = IconData(0xe538, fontFamily: _font);
  // Công việc › Báo cáo + Cài đặt (VIEC-8).
  static const chartLine = IconData(0xe154, fontFamily: _font);
  static const chartLineUp = IconData(0xe156, fontFamily: _font);
  static const gauge = IconData(0xe628, fontFamily: _font);
  static const scales = IconData(0xe750, fontFamily: _font);
  static const gearSix = IconData(0xe272, fontFamily: _font);
  static const fileMagnifyingGlass = IconData(0xe238, fontFamily: _font);

  // Nhập kho · Mua trong nước (KHO-4).
  static const trayArrowDown = IconData(0xe010, fontFamily: _font);
  static const shoppingBag = IconData(0xe416, fontFamily: _font);
  // Chuyển kho (KHO-5).
  static const arrowsLeftRight = IconData(0xe0a0, fontFamily: _font);

  // Phosphor "Anchor" — Đại lý hải quan (NK-6).
  static const anchor = IconData(0xe514, fontFamily: _font);
  static const archive = IconData(0xe00c, fontFamily: _font);
  // Phosphor "PianoKeys" — Đàn cơ (VIEC-1).
  static const pianoKeys = IconData(0xe9c8, fontFamily: _font);
  // Phosphor "Wrench" · "Toolbox" · "Van" — Việc lẻ, Phiếu dịch vụ, Giao
  // hàng và lắp đặt (VIEC-4).
  static const wrench = IconData(0xe5d4, fontFamily: _font);
  static const toolbox = IconData(0xeca0, fontFamily: _font);
  static const van = IconData(0xe826, fontFamily: _font);
  // Phosphor "BoxArrowDown" — Vật tư xưởng (VIEC-5).
  static const boxArrowDown = IconData(0xe00e, fontFamily: _font);
  // Phosphor "FolderOpen" — Tài liệu (VIEC-7).
  static const folderOpen = IconData(0xe256, fontFamily: _font);
  static const boat = IconData(0xe786, fontFamily: _font);
  static const currencyJpy = IconData(0xe55a, fontFamily: _font);
  static const presentationChart = IconData(0xe656, fontFamily: _font);
  static const bell = IconData(0xe0ce, fontFamily: _font);
  static const bellRinging = IconData(0xe5e8, fontFamily: _font);
  static const bookmarkSimple = IconData(0xe0ea, fontFamily: _font);
  static const calendar = IconData(0xe108, fontFamily: _font);
  static const calendarCheck = IconData(0xe712, fontFamily: _font);
  static const calendarDots = IconData(0xe7b4, fontFamily: _font);
  static const clockCounterClockwise = IconData(0xe1a0, fontFamily: _font);
  // Phosphor "Cube" — Hàng mới của Kho (KHO-1).
  static const cube = IconData(0xe1da, fontFamily: _font);
  // Phosphor "TreeStructure" — Danh mục hàng của Kho (KHO-3).
  static const treeStructure = IconData(0xe67c, fontFamily: _font);
  // Phosphor "Certificate" — Hải quan (tờ khai, NK-7).
  static const certificate = IconData(0xe766, fontFamily: _font);
  static const chartBar = IconData(0xe150, fontFamily: _font);
  static const chartBarHorizontal = IconData(0xe152, fontFamily: _font);
  static const chartPieSlice = IconData(0xe15a, fontFamily: _font);
  static const chatCircleDots = IconData(0xe16c, fontFamily: _font);
  // Góp ý và báo lỗi (08-GOP-Y).
  static const chatCircleText = IconData(0xe16e, fontFamily: _font);
  static const chats = IconData(0xe17c, fontFamily: _font);
  static const checkCircle = IconData(0xe184, fontFamily: _font);
  static const checkSquare = IconData(0xe186, fontFamily: _font);
  static const clipboardText = IconData(0xe198, fontFamily: _font);
  static const clock = IconData(0xe19a, fontFamily: _font);
  static const coins = IconData(0xe78e, fontFamily: _font);
  static const dotsThreeCircle = IconData(0xe200, fontFamily: _font);
  static const factory = IconData(0xe760, fontFamily: _font);
  static const fileText = IconData(0xe23a, fontFamily: _font);
  static const note = IconData(0xe348, fontFamily: _font);
  static const hourglass = IconData(0xe2b2, fontFamily: _font);
  // Phosphor Warehouse · Table · Notebook · FlowArrow (KHO-7).
  static const warehouse = IconData(0xecd4, fontFamily: _font);
  static const table = IconData(0xe476, fontFamily: _font);
  static const notebook = IconData(0xe34e, fontFamily: _font);
  static const flowArrow = IconData(0xe6ec, fontFamily: _font);
  // Quy trình bán hàng (Bán hàng mới Đợt 3c).
  static const listNumbers = IconData(0xe2f6, fontFamily: _font);
  static const image = IconData(0xe2ca, fontFamily: _font);
  static const kanban = IconData(0xeb54, fontFamily: _font);
  static const listChecks = IconData(0xeadc, fontFamily: _font);
  static const money = IconData(0xe588, fontFamily: _font);
  static const package = IconData(0xe390, fontFamily: _font);
  static const plugsConnected = IconData(0xeb5a, fontFamily: _font);
  static const receipt = IconData(0xe3ec, fontFamily: _font);
  static const invoice = IconData(0xee42, fontFamily: _font);
  static const arrowUUpLeft = IconData(0xe08a, fontFamily: _font);
  static const shapes = IconData(0xec5e, fontFamily: _font);
  static const shield = IconData(0xe40a, fontFamily: _font);
  static const shieldCheck = IconData(0xe40c, fontFamily: _font);
  static const slidersHorizontal = IconData(0xe434, fontFamily: _font);
  static const sparkle = IconData(0xe6a2, fontFamily: _font);
  static const squaresFour = IconData(0xe464, fontFamily: _font);
  // Phosphor "Stack" — Lô hàng của Nhập khẩu.
  static const stack = IconData(0xe466, fontFamily: _font);
  static const stamp = IconData(0xea48, fontFamily: _font);
  static const storefront = IconData(0xe470, fontFamily: _font);
  static const handshake = IconData(0xe582, fontFamily: _font);
  static const tag = IconData(0xe478, fontFamily: _font);
  // Phosphor "Target" — mục KPI.
  static const target = IconData(0xe47c, fontFamily: _font);
  static const trendUp = IconData(0xe4ae, fontFamily: _font);
  static const trophy = IconData(0xe67e, fontFamily: _font);
  static const truck = IconData(0xe4b4, fontFamily: _font);
  static const user = IconData(0xe4c2, fontFamily: _font);
  static const userCircle = IconData(0xe4c4, fontFamily: _font);
  static const users = IconData(0xe4d6, fontFamily: _font);
  static const wallet = IconData(0xe68a, fontFamily: _font);
}
