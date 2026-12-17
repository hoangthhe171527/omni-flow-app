import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'domain/warranty_permissions.dart';
import 'presentation/claim_page.dart';
import 'presentation/warranty_page.dart';
import 'routes.dart';

/// Phân hệ **Bảo hành** (Bản Chính đợt 4): cây đã giao kèm hạn, yêu cầu bảo
/// hành từ lúc mở tới lúc xong tiền.
class WarrantyModule extends OmniModule {
  const WarrantyModule();

  static const moduleId = 'warranty';

  @override
  String get id => moduleId;

  @override
  String get title => 'Bảo hành';

  @override
  List<String> get permissions => const [
    WarrantyPermissions.read,
    WarrantyPermissions.write,
    WarrantyPermissions.manage,
  ];

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: WarrantyRoutes.listPath,
      name: WarrantyRoutes.list,
      access: const AccessRequirement.any(WarrantyPermissions.readOnly),
      builder: (_, state) =>
          WarrantyPage(claims: state.uri.queryParameters['view'] == 'claims'),
    ),
    ModuleRoute(
      path: WarrantyRoutes.claimPath,
      name: WarrantyRoutes.claim,
      rootNavigator: true,
      access: const AccessRequirement.any(WarrantyPermissions.readOnly),
      builder: (_, state) =>
          ClaimPage(claimId: state.pathParameters['claimId']!),
    ),
  ];

  @override
  List<ModuleNavEntry> navEntries() => const [
    ModuleNavEntry(
      moduleId: moduleId,
      label: 'Bảo hành',
      subtitle: 'Hạn bảo hành, yêu cầu sửa',
      icon: LucideIcons.shieldCheck,
      selectedIcon: LucideIcons.shieldCheck,
      routeName: WarrantyRoutes.list,
      area: NavArea.sales,
      weight: NavWeight.secondary,
      order: 39,
      access: AccessRequirement.any(WarrantyPermissions.readOnly),
    ),
  ];
}
