import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'domain/nk_models.dart';
import 'presentation/lot_page.dart';
import 'presentation/pay_page.dart';
import 'presentation/track_page.dart';
import 'routes.dart';

/// Phân hệ **Nhập khẩu** trên app: Theo dõi lô + Chi tiết lô (màn đẩy, đợt
/// NK-A 05/12/2026). Mục chưa có màn app mở trên web (`appItemSpecs`).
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

  @override
  List<ModuleRoute> routes() => [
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
      label: 'Theo dõi lô',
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
