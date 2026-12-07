import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'domain/nk_models.dart';
import 'presentation/history_page.dart';
import 'presentation/lot_form_page.dart';
import 'presentation/lot_items_page.dart';
import 'presentation/lots_page.dart';
import 'presentation/lot_page.dart';
import 'presentation/pay_line_page.dart';
import 'presentation/pay_page.dart';
import 'presentation/track_page.dart';
import 'routes.dart';

/// Phân hệ **Nhập khẩu** trên app: Theo dõi lô + Chi tiết lô + Lịch sử +
/// Thanh toán lô + Sửa khoản (NK-1, artifact 07/12/2026); Lô hàng + Lô hàng
/// mới / Sửa lô + Hàng của lô (NK-2). Mục web chưa có màn
/// app thì ẩn (`appItemSpecs`), các PR sau bật.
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

  @override
  List<ModuleRoute> routes() => [
    // NK-2 (artifact nk-lots · nk-lot-new · nk-lot-items): route riêng ở gốc,
    // `new` khai trước `:lotId` để không bị hiểu là mã lô.
    ModuleRoute(
      path: ImportRoutes.lotsPath,
      name: ImportRoutes.lots,
      access: _lotsRead,
      builder: (_, _) => const NkLotsPage(),
    ),
    ModuleRoute(
      path: ImportRoutes.lotNewPath,
      name: ImportRoutes.lotNew,
      access: _lotWrite,
      builder: (_, _) => const NkLotFormPage(),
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
    ModuleRoute(
      path: ImportRoutes.trackPath,
      name: ImportRoutes.track,
      access: _read,
      builder: (_, state) =>
          TrackPage(openLotId: state.uri.queryParameters['lot']),
      children: [
        ModuleRoute(
          path: ImportRoutes.lotPath,
          name: ImportRoutes.lot,
          access: _read,
          builder: (_, state) =>
              NkLotPage(lotId: state.pathParameters['lotId'] ?? ''),
          children: [
            ModuleRoute(
              path: ImportRoutes.payPath,
              name: ImportRoutes.pay,
              access: _read,
              builder: (_, state) =>
                  NkPayPage(lotId: state.pathParameters['lotId'] ?? ''),
              children: [
                ModuleRoute(
                  path: ImportRoutes.payLinePath,
                  name: ImportRoutes.payLine,
                  access: _read,
                  builder: (_, state) => NkPayLinePage(
                    lotId: state.pathParameters['lotId'] ?? '',
                    cid: state.pathParameters['cid'] ?? ImportRoutes.newCost,
                    preset: NkCostPreset.fromQuery(state.uri.queryParameters),
                  ),
                ),
              ],
            ),
            ModuleRoute(
              path: ImportRoutes.historyPath,
              name: ImportRoutes.history,
              access: _read,
              builder: (_, state) =>
                  NkHistoryPage(lotId: state.pathParameters['lotId'] ?? ''),
            ),
          ],
        ),
      ],
    ),
  ];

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
