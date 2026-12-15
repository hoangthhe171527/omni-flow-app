import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'domain/nk_lot_ops.dart';
import 'domain/nk_models.dart';
import 'presentation/cost_split_page.dart';
import 'presentation/customs_form_page.dart';
import 'presentation/customs_page.dart';
import 'presentation/forwarder_page.dart';
import 'presentation/forwarders_page.dart';
import 'presentation/fx_page.dart';
import 'presentation/history_page.dart';
import 'presentation/lot_files_page.dart';
import 'presentation/lot_print_page.dart';
import 'presentation/receive_page.dart';
import 'presentation/shipping_page.dart';
import 'presentation/supplier_report_page.dart';
import 'presentation/suppliers_page.dart';
import 'presentation/lot_form_page.dart';
import 'presentation/lot_items_page.dart';
import 'presentation/lot_page.dart';
import 'presentation/nk_hub_pages.dart';
import 'presentation/pay_line_page.dart';
import 'presentation/pay_page.dart';
import 'presentation/process_edit_page.dart';
import 'presentation/process_page.dart';
import 'presentation/track_page.dart';
import 'routes.dart';

/// Phân hệ **Nhập khẩu** trên app: Theo dõi lô + Chi tiết lô + Lịch sử +
/// Thanh toán lô + Sửa khoản (NK-1, artifact 07/12/2026); Lô hàng + Lô hàng
/// mới / Sửa lô + Hàng của lô (NK-2); Nhập kho, Tệp đính kèm, Bản in, ⋯ của
/// lô, đặt trước, mở bán trước, chốt giá vốn (NK-3); Nhà cung cấp (NK-4,
/// dùng chung màn Kho); Chi phí nhập hàng + chia khoản nhiều lô (NK-5, cũng
/// là mục `kho_costs` của Kho); Đại lý hải quan + báo giá + bảng kê (NK-6);
/// Hải quan + tờ khai (NK-7); Quy trình nhập khẩu + Sửa quy trình (NK-8);
/// báo cáo Vận chuyển, Tỉ giá yên, Phân tích nhà cung cấp (NK-9) — đủ 10 mục
/// / 4 nhóm như web.
class ImportModule extends OmniModule {
  const ImportModule();

  static const moduleId = 'import';

  @override
  String get id => moduleId;

  @override
  String get title => 'Nhập khẩu';

  @override
  List<String> get permissions => NkPermissions.all;

  // Lô nằm ở `/kho/lots` (cần `kho.read`), phần Nhập khẩu cần `nk.read`.
  static const _read = AccessRequirement.all([NkPermissions.read, 'kho.read']);

  // Lô hàng của Nhập khẩu = lô của Kho (web dùng trang lô của Kho): đọc cần
  // `kho.read`, tạo / sửa cần `kho.write` (`SaveLotRequest`).
  static const _lotsRead = AccessRequirement.all(['kho.read']);
  static const _lotWrite = AccessRequirement.all(['kho.read', 'kho.write']);

  // Chi phí nhập hàng: đọc lô + xem giá vốn (kiểm định NK: thiếu `kho.cost`
  // thì ẩn mục).
  static const _costRead = AccessRequirement.all(['kho.read', 'kho.cost']);

  // Sửa quy trình nhập khẩu (NK-8): `PUT /nk/settings` cần `nk.settings`.
  static const _processEdit = AccessRequirement.all([
    NkPermissions.read,
    'kho.read',
    NkPermissions.settings,
  ]);

  // Báo cáo Nhập khẩu (NK-9): `/nk/reports/*` cần `nk.read` + `kho.cost`
  // (`routes.php`); lô đọc qua `/kho/lots` nên thêm `kho.read` như các mục
  // khác — thiếu `kho.cost` thì mục ẩn.
  static const _reports = AccessRequirement.all([
    NkPermissions.read,
    'kho.read',
    'kho.cost',
  ]);

  @override
  List<ModuleRoute> routes() => [
    // NK-2 (artifact nk-lot-new · nk-lot-items): route riêng ở gốc, khai
    // TRƯỚC Lô hàng — `/import/lots/new`, `/import/lots/:lotId/edit|items`
    // không bị cây Chi tiết lô dưới Lô hàng (`/import/lots/:lotId`) bắt mất.
    ModuleRoute(
      path: ImportRoutes.lotNewPath,
      name: ImportRoutes.lotNew,
      access: _lotWrite,
      builder: (_, state) => NkLotFormPage(
        supplierId: state.uri.queryParameters[ImportRoutes.lotNewSupplier],
      ),
    ),
    ModuleRoute(
      path: ImportRoutes.lotEditPath,
      name: ImportRoutes.lotEdit,
      access: _lotWrite,
      builder: (_, state) =>
          NkLotFormPage(lotId: state.pathParameters['lotId'] ?? ''),
    ),
    ModuleRoute(
      path: ImportRoutes.lotItemsPath,
      name: ImportRoutes.lotItems,
      access: _lotsRead,
      builder: (_, state) =>
          NkLotItemsPage(lotId: state.pathParameters['lotId'] ?? ''),
    ),
    // Lô hàng (artifact nk-lots): chạm lô mở Chi tiết lô NGAY dưới nhánh này
    // (NK-3) — thanh tab giữ "Lô hàng", không nhảy sang "Theo dõi".
    ModuleRoute(
      path: ImportRoutes.lotsPath,
      name: ImportRoutes.lots,
      access: _lotsRead,
      builder: (_, state) =>
          NkLotsHubPage(seg: state.uri.queryParameters['seg']),
      children: [lotTree(ImportRoutes.lotsBranch)],
    ),
    // Nhà cung cấp (artifact nk-suppliers · nk-supplier, NK-4): cùng màn với
    // Kho; hồ sơ NCC và Chi tiết lô của NCC mở dưới nhánh này (giữ tab).
    // Đọc `kho.read`; ghi / xoá do màn tự gác theo `kho.write` / `kho.settings`.
    ModuleRoute(
      path: ImportRoutes.suppliersPath,
      name: ImportRoutes.suppliers,
      access: _lotsRead,
      builder: (_, _) => const NkSuppliersPage(),
      children: [
        ModuleRoute(
          path: ImportRoutes.supplierPath,
          name: ImportRoutes.supplier,
          access: _lotsRead,
          builder: (_, state) => NkSupplierPage(
            supplierId: state.pathParameters['supplierId'] ?? '',
            startNewLot: state.uri.queryParameters['newLot'] == '1',
          ),
          children: [lotTree(ImportRoutes.suppliersBranch)],
        ),
      ],
    ),
    // Chi phí nhập hàng (artifact nk-costs · nk-split · nk-splits, NK-5): cùng
    // màn cho Nhập khẩu và Kho (`kho_costs`); cần `kho.read` + `kho.cost`.
    // Khoản chia nhiều lô khai TRƯỚC cây lô (`splits` không thành `:lotId`).
    ModuleRoute(
      path: ImportRoutes.costsPath,
      name: ImportRoutes.costs,
      access: _costRead,
      builder: (_, state) =>
          NkCostsHubPage(seg: state.uri.queryParameters['seg']),
      children: [
        ModuleRoute(
          path: ImportRoutes.splitsPath,
          name: ImportRoutes.splits,
          access: _costRead,
          builder: (_, _) => const NkCostSplitsPage(),
          children: [
            ModuleRoute(
              path: ImportRoutes.splitPath,
              name: ImportRoutes.split,
              access: _costRead,
              builder: (_, state) => NkCostSplitPage(
                sid: state.pathParameters['sid'] ?? ImportRoutes.newSplit,
              ),
            ),
          ],
        ),
        lotTree(ImportRoutes.costsBranch),
      ],
    ),
    // Đại lý hải quan (artifact nk-fwd · nk-fwd-info · nk-fwd-detail, NK-6):
    // hồ sơ và Chi tiết lô của đại lý mở dưới nhánh này (giữ tab). Đọc
    // `nk.read` + `kho.read`; ghi / xoá / bảng kê do màn tự gác theo
    // `nk.write` / `nk.settings` / `kho.cost`.
    ModuleRoute(
      path: ImportRoutes.forwardersPath,
      name: ImportRoutes.forwarders,
      access: _read,
      builder: (_, _) => const NkForwardersPage(),
      children: [
        ModuleRoute(
          path: ImportRoutes.forwarderPath,
          name: ImportRoutes.forwarder,
          access: _read,
          builder: (_, state) => NkForwarderPage(
            forwarderId: state.pathParameters['fwdId'] ?? '',
            tab: state.uri.queryParameters[ImportRoutes.forwarderTab] == 'bills'
                ? NkFwdTab.bills
                : NkFwdTab.info,
          ),
          children: [lotTree(ImportRoutes.forwardersBranch)],
        ),
      ],
    ),
    // Hải quan (artifact nk-customs · nk-customs-form, NK-7): Tờ khai của lô
    // mở dưới nhánh này (giữ tab). Đọc `nk.read` + `kho.read` (tiền cần
    // `kho.cost`); lưu do màn tự gác theo `nk.write` + `kho.cost`.
    ModuleRoute(
      path: ImportRoutes.customsPath,
      name: ImportRoutes.customs,
      access: _read,
      builder: (_, _) => const NkCustomsPage(),
      children: [
        ModuleRoute(
          path: ImportRoutes.customsFormPath,
          name: ImportRoutes.customsForm,
          access: _read,
          builder: (_, state) =>
              NkCustomsFormPage(lotId: state.pathParameters['lotId'] ?? ''),
        ),
      ],
    ),
    // Quy trình nhập khẩu (artifact nk-process-edit, NK-8): Sửa quy trình là
    // route riêng ở gốc, khai TRƯỚC Quy trình (`edit` không thành `:lotId`);
    // cần `nk.settings` (`PUT /nk/settings`).
    ModuleRoute(
      path: ImportRoutes.processEditPath,
      name: ImportRoutes.processEdit,
      access: _processEdit,
      builder: (_, _) => const NkProcessEditPage(),
    ),
    // Quy trình nhập khẩu (artifact nk-process · nk-process-steps, NK-8):
    // Chi tiết lô mở dưới nhánh này (giữ tab). Đọc `nk.read` + `kho.read`.
    ModuleRoute(
      path: ImportRoutes.processPath,
      name: ImportRoutes.process,
      access: _read,
      builder: (_, _) => const NkProcessPage(),
      children: [lotTree(ImportRoutes.processBranch)],
    ),
    // Báo cáo (NK-9): Vận chuyển · Tỉ giá yên · Phân tích nhà cung cấp —
    // `/nk/reports/*` cần `nk.read` + `kho.cost`.
    ModuleRoute(
      path: ImportRoutes.shippingPath,
      name: ImportRoutes.shipping,
      access: _reports,
      builder: (_, _) => const NkShippingPage(),
      children: [lotTree(ImportRoutes.shippingBranch)],
    ),
    // Chạm một lần trả mở Chi tiết lô dưới nhánh này (giữ tab).
    ModuleRoute(
      path: ImportRoutes.fxPath,
      name: ImportRoutes.fx,
      access: _reports,
      builder: (_, _) => const NkFxPage(),
      children: [lotTree(ImportRoutes.fxBranch)],
    ),
    // Chạm NCC mở hồ sơ NCC (NK-4) dưới nhánh này; lô của NCC dưới hồ sơ.
    ModuleRoute(
      path: ImportRoutes.supplierReportPath,
      name: ImportRoutes.supplierReport,
      access: _reports,
      builder: (_, _) => const NkSupplierReportPage(),
      children: [
        ModuleRoute(
          path: ImportRoutes.supplierPath,
          name: ImportRoutes.supplierReportSupplier,
          access: _reports,
          builder: (_, state) => NkSupplierPage(
            supplierId: state.pathParameters['supplierId'] ?? '',
          ),
          children: [lotTree(ImportRoutes.supplierReportBranch)],
        ),
      ],
    ),
    // Đối tác (Bản Chính): hồ sơ đại lý khai TRƯỚC hồ sơ NCC (`fwd` không
    // thành `:supplierId`); lô của mỗi hồ sơ mở ngay dưới hồ sơ (giữ tab).
    ModuleRoute(
      path: ImportRoutes.partnersPath,
      name: ImportRoutes.partners,
      access: _lotsRead,
      builder: (_, state) =>
          NkPartnersPage(seg: state.uri.queryParameters['seg']),
      children: [
        ModuleRoute(
          path: ImportRoutes.partnerFwdPath,
          name: ImportRoutes.partnerFwd,
          access: _read,
          builder: (_, state) => NkForwarderPage(
            forwarderId: state.pathParameters['fwdId'] ?? '',
            tab: state.uri.queryParameters[ImportRoutes.forwarderTab] == 'bills'
                ? NkFwdTab.bills
                : NkFwdTab.info,
          ),
          children: [lotTree(ImportRoutes.partnerFwdBranch)],
        ),
        ModuleRoute(
          path: ImportRoutes.supplierPath,
          name: ImportRoutes.partnerSupplier,
          access: _lotsRead,
          builder: (_, state) => NkSupplierPage(
            supplierId: state.pathParameters['supplierId'] ?? '',
            startNewLot: state.uri.queryParameters['newLot'] == '1',
          ),
          children: [lotTree(ImportRoutes.partnersBranch)],
        ),
      ],
    ),
    // Báo cáo (Bản Chính): `/nk/reports/*` cần `nk.read` + `kho.cost`.
    // `lots/:lotId` (Tỉ giá) khai TRƯỚC `:supplierId` (Phân tích NCC).
    ModuleRoute(
      path: ImportRoutes.reportsPath,
      name: ImportRoutes.reports,
      access: _reports,
      builder: (_, state) =>
          NkReportsPage(seg: state.uri.queryParameters['seg']),
      children: [
        ModuleRoute(
          path: ImportRoutes.reportsLotsPath,
          name: ImportRoutes.reportsLots,
          access: _reports,
          builder: (_, _) => const NkReportsPage(seg: 'fx'),
          children: [lotTree(ImportRoutes.reportsFxBranch)],
        ),
        ModuleRoute(
          path: ImportRoutes.supplierPath,
          name: ImportRoutes.reportSupplier,
          access: _reports,
          builder: (_, state) => NkSupplierPage(
            supplierId: state.pathParameters['supplierId'] ?? '',
          ),
          children: [lotTree(ImportRoutes.reportsBranch)],
        ),
      ],
    ),
    ModuleRoute(
      path: ImportRoutes.trackPath,
      name: ImportRoutes.track,
      access: _read,
      builder: (_, state) =>
          TrackPage(openLotId: state.uri.queryParameters['lot']),
      children: [lotTree()],
    ),
  ];

  /// Cây Chi tiết lô (`:lotId` › Thanh toán › Sửa khoản, Tờ khai, Lịch sử,
  /// Nhập kho, Tệp đính kèm, Bản in). [prefix] khác rỗng: bản dưới Lô hàng, tên route
  /// `import.lots.<…>` (đường dẫn con giống hệt).
  @visibleForTesting
  static ModuleRoute lotTree([String prefix = '']) {
    String n(String name) =>
        prefix.isEmpty ? name : '$prefix${name.substring('import.'.length)}';
    String id(GoRouterState s) => s.pathParameters['lotId'] ?? '';
    return ModuleRoute(
      path: ImportRoutes.lotPath,
      name: n(ImportRoutes.lot),
      access: _read,
      builder: (_, state) => NkLotPage(lotId: id(state)),
      children: [
        ModuleRoute(
          path: ImportRoutes.payPath,
          name: n(ImportRoutes.pay),
          access: _read,
          builder: (_, state) => NkPayPage(lotId: id(state)),
          children: [
            ModuleRoute(
              path: ImportRoutes.payLinePath,
              name: n(ImportRoutes.payLine),
              access: _read,
              builder: (_, state) => NkPayLinePage(
                lotId: id(state),
                cid: state.pathParameters['cid'] ?? ImportRoutes.newCost,
                preset: NkCostPreset.fromQuery(state.uri.queryParameters),
              ),
            ),
          ],
        ),
        // Tờ khai hải quan của lô (NK-7): lưu cần `nk.write` + `kho.cost`.
        ModuleRoute(
          path: ImportRoutes.lotCustomsPath,
          name: n(ImportRoutes.lotCustoms),
          access: _read,
          builder: (_, state) => NkCustomsFormPage(lotId: id(state)),
        ),
        ModuleRoute(
          path: ImportRoutes.historyPath,
          name: n(ImportRoutes.history),
          access: _read,
          builder: (_, state) => NkHistoryPage(lotId: id(state)),
        ),
        // Nhập kho cần `kho.write` (`POST /kho/lots/{id}/receive`).
        ModuleRoute(
          path: ImportRoutes.receivePath,
          name: n(ImportRoutes.receive),
          access: _lotWrite,
          builder: (_, state) => NkReceivePage(lotId: id(state)),
        ),
        ModuleRoute(
          path: ImportRoutes.lotFilesPath,
          name: n(ImportRoutes.lotFiles),
          access: _read,
          builder: (_, state) => NkLotFilesPage(lotId: id(state)),
        ),
        ModuleRoute(
          path: ImportRoutes.lotPrintPath,
          name: n(ImportRoutes.lotPrint),
          access: _read,
          builder: (_, state) => NkLotPrintPage(
            lotId: id(state),
            mode: state.uri.queryParameters['mode'] == 'list'
                ? NkPrintMode.list
                : NkPrintMode.count,
          ),
        ),
      ],
    );
  }

  @override
  List<ModuleNavEntry> navEntries() => const [
    ModuleNavEntry(
      moduleId: moduleId,
      label: 'Theo dõi lô hàng',
      icon: LucideIcons.ship,
      selectedIcon: LucideIcons.ship,
      routeName: ImportRoutes.track,
      area: NavArea.sales,
      order: 60,
      access: _read,
      feature: NkPermissions.feature,
      capabilities: [NkPermissions.capability],
    ),
  ];
}
