import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'domain/quote_permissions.dart';
import 'presentation/quote_detail_page.dart';
import 'presentation/quotes_page.dart';
import 'routes.dart';

export 'routes.dart';

/// Phân hệ **Báo giá** (Bản Chính đợt 2): danh sách theo trạng thái, chi tiết
/// giữ đúng món đã chọn, bản in gửi khách, lên đơn.
class QuotesModule extends OmniModule {
  const QuotesModule();

  static const moduleId = 'quotes';

  @override
  String get id => moduleId;

  @override
  String get title => 'Báo giá';

  @override
  List<String> get permissions => const [
    ...QuotePermissions.anyRead,
    QuotePermissions.create,
    QuotePermissions.update,
    QuotePermissions.delete,
    QuotePermissions.approve,
  ];

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: QuotesRoutes.listPath,
      name: QuotesRoutes.list,
      access: const AccessRequirement.any(QuotePermissions.anyRead),
      builder: (_, _) => const QuotesPage(),
    ),
    ModuleRoute(
      path: QuotesRoutes.detailPath,
      name: QuotesRoutes.detail,
      rootNavigator: true,
      access: const AccessRequirement.any(QuotePermissions.anyRead),
      builder: (_, state) =>
          QuoteDetailPage(quoteId: state.pathParameters['quoteId']!),
    ),
  ];

  @override
  List<ModuleNavEntry> navEntries() => const [
    ModuleNavEntry(
      moduleId: moduleId,
      label: 'Báo giá',
      subtitle: 'Soạn, gửi khách, lên đơn',
      icon: LucideIcons.fileText,
      selectedIcon: LucideIcons.fileText,
      routeName: QuotesRoutes.list,
      area: NavArea.sales,
      weight: NavWeight.secondary,
      order: 38,
      access: AccessRequirement.any(QuotePermissions.anyRead),
      feature: 'quotes',
    ),
  ];
}
