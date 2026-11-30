import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'domain/nk_models.dart';
import 'presentation/track_page.dart';
import 'routes.dart';

/// Phân hệ **Nhập khẩu** trên app (docs/nhap-khau NK-2b): Theo dõi lô + khay
/// lô. Quy trình, Hải quan mở trên web (dòng "mở trên web" trong "Thêm" của
/// khung ứng dụng — `appItemSpecs`).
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
