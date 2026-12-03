import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'presentation/order_units_page.dart';
import 'presentation/orders_page.dart';
import 'presentation/preorders_page.dart';
import 'routes.dart';

export 'routes.dart';

/// Phân hệ **Đơn hàng** (đơn theo cây): danh sách cần thu, tạo đơn, chi tiết
/// cây của đơn, ghi thu.
///
/// Tách khỏi `InventoryModule` ngày 29/11/2026 để module Kho làm lại được mà
/// Đơn hàng không gãy. Đơn hàng phụ thuộc Kho (đơn gồm các cây), Kho thì
/// không phụ thuộc Đơn hàng — trừ tên route (`routes.dart` là lá).
class OrdersModule extends OmniModule {
  const OrdersModule();

  static const moduleId = 'orders';

  @override
  String get id => moduleId;

  @override
  String get title => 'Đơn hàng';

  @override
  List<String> get permissions => const ['orders.read'];

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: OrdersRoutes.listPath,
      name: OrdersRoutes.list,
      access: const AccessRequirement.all(['orders.read']),
      builder: (_, _) => const OrdersPage(),
    ),
    ModuleRoute(
      path: OrdersRoutes.detailPath,
      name: OrdersRoutes.detail,
      rootNavigator: true,
      // Đơn hàng (API `GET /orders/{id}` đòi `orders.read*`), không còn đòi
      // quyền Kho cũ `inventory.read` (gỡ 03/12/2026).
      access: const AccessRequirement.all(['orders.read']),
      builder: (_, state) =>
          OrderUnitsPage(orderId: state.pathParameters['orderId']!),
    ),
    // Đơn đặt trước: chỉ vào khung qua bản khai báo (`sales_preorders`).
    ModuleRoute(
      path: OrdersRoutes.preordersPath,
      name: OrdersRoutes.preorders,
      rootNavigator: true,
      access: const AccessRequirement.all(['orders.read']),
      builder: (_, _) => const PreordersPage(),
    ),
  ];

  @override
  List<ModuleNavEntry> navEntries() => const [
    // Đơn hàng theo cây (TNP_DON_HANG_THEO_CAY §6): danh sách, tạo đơn, ghi thu.
    ModuleNavEntry(
      moduleId: moduleId,
      label: 'Đơn hàng',
      subtitle: 'Cần thu, tạo đơn, ghi thu',
      icon: LucideIcons.receiptText,
      selectedIcon: LucideIcons.receiptText,
      routeName: OrdersRoutes.list,
      area: NavArea.sales,
      weight: NavWeight.secondary,
      order: 39,
      access: AccessRequirement.all(['orders.read']),
    ),
  ];
}
