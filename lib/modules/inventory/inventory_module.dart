import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/domain/industry_vocabulary.dart';
import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'domain/inventory_permissions.dart';
import 'application/kho_providers.dart';
import 'presentation/create_order/create_order_page.dart';
import 'presentation/kho_adjust_page.dart';
import 'presentation/kho_aged_page.dart';
import 'presentation/kho_card_report_page.dart';
import 'presentation/kho_catalog_forms.dart';
import 'presentation/kho_docs_page.dart';
import 'presentation/kho_catalog_page.dart';
import 'presentation/kho_counts_page.dart';
import 'presentation/kho_in_page.dart';
import 'presentation/kho_purchases_page.dart';
import 'presentation/kho_stock_import_page.dart';
import 'presentation/print/kho_purchase_paper_page.dart';
import 'presentation/kho_lot_page.dart';
import 'presentation/kho_lots_page.dart';
import 'presentation/kho_flow_page.dart';
import 'presentation/kho_moves_page.dart';
import 'presentation/kho_new_goods_item_page.dart';
import 'presentation/kho_new_goods_page.dart';
import 'presentation/kho_nxt_page.dart';
import 'presentation/kho_out_page.dart';
import 'presentation/kho_returns_page.dart';
import 'presentation/kho_settings_page.dart';
import 'presentation/kho_stock_page.dart';
import 'presentation/kho_vat_page.dart';
import 'presentation/kho_stock_scan_page.dart';
import 'presentation/kho_unit_page.dart';
import 'presentation/kho_warehouses_page.dart';
import 'presentation/suppliers_page.dart';
import 'routes.dart';

export 'routes.dart';

/// Phân hệ **Kho hàng** (Kho mới, `/kho/*`): Tồn kho, Lô hàng, Chuyển kho,
/// Kiểm kê, Điều chỉnh, Hàng đã giao, Nhà cung cấp, Danh sách kho, Báo cáo
/// kho (Nhập–xuất–tồn, Thẻ kho, Tồn lâu, Luồng hàng).
///
/// Kho cũ (`/inventory/*`) gỡ ngày 03/12/2026 — mọi công ty đã dùng Kho mới.
/// Route và mục menu cùng đòi `kho.read`; capability `kho` của API lọc thêm ở
/// danh bạ (`directory_page.dart`) và trong từng màn. Đường dẫn màn Kho cũ chỉ
/// còn chuyển hướng ([InventoryRoutes.legacyRedirects]).
class InventoryModule extends OmniModule {
  const InventoryModule();

  static const moduleId = 'inventory';

  @override
  String get id => moduleId;

  @override
  String get title => 'Kho hàng';

  @override
  List<String> get permissions => InventoryPermissions.all;

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: InventoryRoutes.createOrderPath,
      name: InventoryRoutes.createOrder,
      rootNavigator: true,
      access: const AccessRequirement.all(InventoryRoutes.createOrderNeeds),
      builder: (_, state) => CreateOrderPage(
        customerId: state.uri.queryParameters['customer'],
        opportunityId: state.uri.queryParameters['opportunity'],
      ),
    ),
    // Màn Kho mới tự ẩn nội dung khi capability `kho` thiếu.
    // `?lot=<id>`: Tồn kho lọc sẵn theo lô (KHO-1).
    ModuleRoute(
      path: InventoryRoutes.khoStockPath,
      name: InventoryRoutes.khoStock,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, state) =>
          KhoStockPage(lotId: state.uri.queryParameters['lot']),
    ),
    ModuleRoute(
      path: InventoryRoutes.salesStockPath,
      name: InventoryRoutes.salesStock,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, state) => KhoStockPage(
        lotId: state.uri.queryParameters['lot'],
        readOnlySales: true,
      ),
    ),
    // Cây của một lô trong Tồn kho (lối từ lô Nhập khẩu) — màn đẩy lên.
    ModuleRoute(
      path: InventoryRoutes.khoStockLotPath,
      name: InventoryRoutes.khoStockLot,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, state) => KhoStockPage(lotId: state.pathParameters['lotId']),
    ),
    ModuleRoute(
      path: InventoryRoutes.khoStockScanPath,
      name: InventoryRoutes.khoStockScan,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoStockScanPage(),
    ),
    // Nhập tồn từ Excel (KHO-4): ⋯ của Tồn kho › Nhập từ Excel. Màn tự gác
    // capability `kho.nhap-ton` + `kho.adjust` như web.
    ModuleRoute(
      path: InventoryRoutes.khoStockImportPath,
      name: InventoryRoutes.khoStockImport,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoStockImportPage(),
    ),
    // Nhập kho + Mua trong nước (KHO-4): Kho › Nhập hàng. Chi tiết phiếu mua
    // (+ Giấy mua bán) là màn con của cả hai — mở tương đối, giữ tab.
    ModuleRoute(
      path: InventoryRoutes.khoInPath,
      name: InventoryRoutes.khoIn,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoInPage(),
      children: [_purchaseRoute(InventoryRoutes.khoInPurchase, inPath: true)],
    ),
    ModuleRoute(
      path: InventoryRoutes.khoPurchasesPath,
      name: InventoryRoutes.khoPurchases,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoPurchasesPage(),
      children: [_purchaseRoute(InventoryRoutes.khoPurchase)],
    ),
    // Hàng mới (web `/kho/new-goods`): Kho › Tồn kho › Hàng mới, hoặc ⋯ của
    // Tồn kho. Một model + thẻ kho của model là màn con (KHO-3): mở theo
    // đường dẫn tương đối nên bản sao tab `/a/kho/new-goods/…` giữ mục.
    ModuleRoute(
      path: InventoryRoutes.khoNewGoodsPath,
      name: InventoryRoutes.khoNewGoods,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoNewGoodsPage(),
      children: [
        ModuleRoute(
          path: InventoryRoutes.khoNewGoodsItemPath,
          name: InventoryRoutes.khoNewGoodsItem,
          access: const AccessRequirement.all([KhoReadAccess.read]),
          builder: (_, state) =>
              KhoNewGoodsItemPage(itemId: state.pathParameters['itemId'] ?? ''),
          children: [
            ModuleRoute(
              path: InventoryRoutes.khoNewGoodsCardPath,
              name: InventoryRoutes.khoNewGoodsCard,
              access: const AccessRequirement.all([KhoReadAccess.read]),
              builder: (_, state) =>
                  KhoItemCardPage(itemId: state.pathParameters['itemId'] ?? ''),
            ),
          ],
        ),
      ],
    ),
    // Danh mục hàng (KHO-3, web `/kho/catalog`): Kho › Danh mục › Danh mục
    // hàng, hoặc ⋯ của Tồn kho. Loại hàng là màn con (giữ tab); ghi do màn
    // tự gác theo `kho.settings`.
    ModuleRoute(
      path: InventoryRoutes.khoCatalogPath,
      name: InventoryRoutes.khoCatalog,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoCatalogPage(),
      children: [
        ModuleRoute(
          path: InventoryRoutes.khoCatalogKindsPath,
          name: InventoryRoutes.khoCatalogKinds,
          access: const AccessRequirement.all([KhoReadAccess.read]),
          builder: (_, _) => const KhoCatalogKindsPage(),
        ),
      ],
    ),
    ModuleRoute(
      path: InventoryRoutes.khoUnitPath,
      name: InventoryRoutes.khoUnit,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, state) => KhoUnitPage(
        unitId: state.pathParameters['unitId']!,
        readOnlySales: state.uri.queryParameters['ro'] == '1',
      ),
    ),
    ModuleRoute(
      path: InventoryRoutes.khoUnitCardPath,
      name: InventoryRoutes.khoUnitCard,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, state) =>
          KhoUnitCardPage(unitId: state.pathParameters['unitId']!),
    ),
    // Tồn lâu (Đợt 5, câu 33 + 40; KHO-7 lọc kho / loại, hàng mới): mở từ ô
    // Tồn lâu của Tồn kho, hoặc Kho › Báo cáo kho (`kho_aged`).
    ModuleRoute(
      path: InventoryRoutes.khoAgedPath,
      name: InventoryRoutes.khoAged,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoAgedPage(),
    ),
    // Báo cáo kho (KHO-7, web `/kho/reports/*`): Nhập–xuất–tồn (phiếu của một
    // ô là màn con — mở tương đối, giữ tab), Thẻ kho (`?unit=` / `?item=`),
    // Luồng hàng. Đọc `kho.read`; tiền theo `kho.cost` (API bỏ trường).
    ModuleRoute(
      path: InventoryRoutes.khoNxtPath,
      name: InventoryRoutes.khoNxt,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoNxtPage(),
      children: [
        ModuleRoute(
          path: InventoryRoutes.khoNxtDocsPath,
          name: InventoryRoutes.khoNxtDocs,
          access: const AccessRequirement.all([KhoReadAccess.read]),
          builder: (_, state) =>
              KhoNxtDocsPage(params: state.uri.queryParameters),
        ),
      ],
    ),
    ModuleRoute(
      path: InventoryRoutes.khoCardPath,
      name: InventoryRoutes.khoCard,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, state) => KhoCardReportPage(
        unitId: state.uri.queryParameters['unit'],
        itemId: state.uri.queryParameters['item'],
      ),
    ),
    ModuleRoute(
      path: InventoryRoutes.khoFlowPath,
      name: InventoryRoutes.khoFlow,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoFlowPage(),
    ),
    // Danh sách kho (KHO-7, web `/kho/warehouses`): Kho › Danh mục. Thêm /
    // sửa / ngừng / xoá + người bán × kho cần `kho.settings` (màn tự gác).
    ModuleRoute(
      path: InventoryRoutes.khoWarehousesPath,
      name: InventoryRoutes.khoWarehouses,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoWarehousesPage(),
    ),
    ModuleRoute(
      path: InventoryRoutes.khoSettingsPath,
      name: InventoryRoutes.khoSettings,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read, 'kho.settings']),
      builder: (_, _) => const KhoSettingsPage(),
    ),
    // Kiểm kê (KHO-5): một phiếu là màn con — mở tương đối, giữ tab.
    ModuleRoute(
      path: InventoryRoutes.khoCountsPath,
      name: InventoryRoutes.khoCounts,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoCountsPage(),
      children: [
        ModuleRoute(
          path: InventoryRoutes.khoCountPath,
          name: InventoryRoutes.khoCount,
          access: const AccessRequirement.all([KhoReadAccess.read]),
          builder: (_, state) =>
              KhoCountPage(countId: state.pathParameters['countId']!),
        ),
      ],
    ),
    // Phiếu kho (Bản Chính 6E, web `/kho/docs`): đọc `kho.read`; việc ghi ở
    // chi tiết phiếu và sổ của từng loại tự gác theo quyền API.
    ModuleRoute(
      path: InventoryRoutes.khoDocsPath,
      name: InventoryRoutes.khoDocs,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoDocsPage(),
    ),
    // Chuyển kho (KHO-5, web `/kho/moves`): Kho › Tồn kho › Chuyển kho. Lập
    // phiếu là màn đẩy toàn màn (form); ghi cần `kho.write` + hai kho.
    ModuleRoute(
      path: InventoryRoutes.khoMovesPath,
      name: InventoryRoutes.khoMoves,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoMovesPage(),
    ),
    ModuleRoute(
      path: InventoryRoutes.khoLotsPath,
      name: InventoryRoutes.khoLots,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoLotsPage(),
    ),
    ModuleRoute(
      path: InventoryRoutes.khoLotPath,
      name: InventoryRoutes.khoLot,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, state) => KhoLotPage(lotId: state.pathParameters['lotId']!),
    ),
    ModuleRoute(
      path: InventoryRoutes.khoLotPartPath,
      name: InventoryRoutes.khoLotPart,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, state) => KhoLotPartPage(
        lotId: state.pathParameters['lotId']!,
        part: KhoLotPart.parse(state.pathParameters['part']),
      ),
    ),
    // Xuất hàng (KHO-6): Hàng đã giao · Khách trả hàng · Xuất hóa đơn VAT.
    // Chi tiết cây / đơn mở bằng route gốc; form nhận hàng trả là màn đẩy
    // toàn màn; hóa đơn một cây là sheet — thanh tab giữ mục.
    ModuleRoute(
      path: InventoryRoutes.khoOutPath,
      name: InventoryRoutes.khoOut,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoOutPage(),
    ),
    ModuleRoute(
      path: InventoryRoutes.khoReturnsPath,
      name: InventoryRoutes.khoReturns,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoReturnsPage(),
    ),
    // Màn VAT có giá Invoice: route đòi thêm `kho.cost` (mục menu ẩn theo
    // capability `kho.invoices`).
    ModuleRoute(
      path: InventoryRoutes.khoVatPath,
      name: InventoryRoutes.khoVat,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read, 'kho.cost']),
      builder: (_, _) => const KhoVatPage(),
    ),
    // Phiếu điều chỉnh (Đợt 3a KH-16, artifact `artifact-app-3ab`): Kho ›
    // Thêm › Điều chỉnh; chi tiết có Duyệt / Từ chối cho người duyệt được.
    // KHO-5: phiếu là màn con (mở tương đối, giữ tab); lập phiếu là form đẩy
    // toàn màn.
    ModuleRoute(
      path: InventoryRoutes.khoAdjustPath,
      name: InventoryRoutes.khoAdjust,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const KhoAdjustPage(),
      children: [
        ModuleRoute(
          path: InventoryRoutes.khoAdjustDocPath,
          name: InventoryRoutes.khoAdjustDoc,
          access: const AccessRequirement.all([KhoReadAccess.read]),
          builder: (_, state) =>
              KhoAdjustDocPage(docId: state.pathParameters['docId']!),
        ),
      ],
    ),
    // Nhà cung cấp (artifact nk-suppliers, dùng chung với Nhập khẩu): hồ sơ
    // là màn con — mở tương đối, giữ tab.
    ModuleRoute(
      path: InventoryRoutes.khoSuppliersPath,
      name: InventoryRoutes.khoSuppliers,
      rootNavigator: true,
      access: const AccessRequirement.all([KhoReadAccess.read]),
      builder: (_, _) => const SuppliersPage(),
      children: [
        ModuleRoute(
          path: InventoryRoutes.khoSupplierPath,
          name: InventoryRoutes.khoSupplier,
          access: const AccessRequirement.all([KhoReadAccess.read]),
          builder: (_, state) => SupplierDetailPage(
            supplierId: state.pathParameters['supplierId']!,
            startNewLot: state.uri.queryParameters['newLot'] == '1',
          ),
        ),
      ],
    ),
    // Liên kết màn Kho cũ (gỡ 03/12/2026) → màn Kho mới tương ứng.
    for (final e in InventoryRoutes.legacyRedirects.entries)
      ModuleRoute.redirect(
        path: e.key,
        name: 'inventory.legacy${e.key}',
        to: e.value,
      ),
  ];

  /// Chi tiết phiếu mua + Giấy mua bán (con), tên route theo nơi mở.
  static ModuleRoute _purchaseRoute(String name, {bool inPath = false}) =>
      ModuleRoute(
        path: inPath
            ? InventoryRoutes.khoInPurchasePath
            : InventoryRoutes.khoPurchasePath,
        name: name,
        access: const AccessRequirement.all([KhoReadAccess.read]),
        builder: (_, state) =>
            KhoPurchasePage(purchaseId: state.pathParameters['purchaseId']!),
        children: [
          ModuleRoute(
            path: InventoryRoutes.khoPurchasePaperPath,
            name: '$name.paper',
            access: const AccessRequirement.all([KhoReadAccess.read]),
            builder: (_, state) => KhoPurchasePaperPage(
              purchaseId: state.pathParameters['purchaseId']!,
            ),
          ),
        ],
      );

  @override
  List<ModuleNavEntry> navEntries() => [
    ModuleNavEntry(
      moduleId: moduleId,
      label: 'Tồn kho',
      subtitle: 'Tìm serial, ${Vocab.unit} đang giữ, bán từ kho',
      icon: LucideIcons.package,
      selectedIcon: LucideIcons.package,
      routeName: InventoryRoutes.khoStock,
      area: NavArea.sales,
      weight: NavWeight.secondary,
      order: 40,
      access: const AccessRequirement.all(InventoryPermissions.readOnly),
    ),
    ModuleNavEntry(
      moduleId: moduleId,
      label: 'Lô hàng',
      subtitle: 'Lô đang về, đặt trước, chi phí lô',
      icon: LucideIcons.truck,
      selectedIcon: LucideIcons.truck,
      routeName: InventoryRoutes.khoLots,
      area: NavArea.sales,
      weight: NavWeight.secondary,
      order: 41,
      access: AccessRequirement.all(InventoryPermissions.readOnly),
    ),
    // Chấm đỏ = còn phiếu chờ duyệt, chỉ với người duyệt được; khung ứng
    // dụng gom chấm này lên ô "Thêm" của Kho. Mở từ ngăn ☰ là màn gốc trong
    // khung ứng dụng như Chuyển kho / Kiểm kê (KHO-7: màn tự bỏ ←).
    ModuleNavEntry(
      moduleId: moduleId,
      label: 'Điều chỉnh kho',
      subtitle: 'Phiếu điều chỉnh, duyệt đề xuất',
      icon: LucideIcons.slidersHorizontal,
      selectedIcon: LucideIcons.slidersHorizontal,
      routeName: InventoryRoutes.khoAdjust,
      area: NavArea.sales,
      weight: NavWeight.secondary,
      order: 42,
      access: const AccessRequirement.all(InventoryPermissions.readOnly),
      capabilities: const [khoDot3aCapability],
      badge: khoAdjustPendingCountProvider,
      badgeTone: NavBadgeTone.alert,
      badgeDisplay: NavBadgeDisplay.dot,
    ),
  ];
}
