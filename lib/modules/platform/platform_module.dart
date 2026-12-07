import '../../core/module/module_route.dart';
import '../../core/module/omni_module.dart';
import 'presentation/account_detail_page.dart';
import 'presentation/company_detail_page.dart';
import 'presentation/platform_page.dart';

/// Quản trị tổng (07/12/2026). Không có mục điều hướng: lối vào duy nhất là
/// dòng "Quản trị tổng" ở Tài khoản, chỉ hiện với quản trị tổng
/// (`Session.isPlatformAdmin`). Máy chủ vẫn chặn người khác (403).
class PlatformModule extends OmniModule {
  const PlatformModule();

  static const home = 'platform.home';
  static const company = 'platform.company';
  static const account = 'platform.account';

  @override
  String get id => 'platform';

  @override
  String get title => 'Quản trị tổng';

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: '/platform',
      name: home,
      rootNavigator: true,
      // `?tab=accounts&tenant=<id>&tenant_name=<tên>`: "Xem thành viên".
      builder: (_, state) {
        final q = state.uri.queryParameters;
        return PlatformPage(
          initialTab: switch (q['tab']) {
            'accounts' => PlatformTab.accounts,
            'backups' => PlatformTab.backups,
            _ => PlatformTab.companies,
          },
          tenantId: q['tenant'],
          tenantName: q['tenant_name'],
        );
      },
    ),
    ModuleRoute(
      path: '/platform/companies/:id',
      name: company,
      rootNavigator: true,
      builder: (_, state) =>
          CompanyDetailPage(tenantId: state.pathParameters['id'] ?? ''),
    ),
    ModuleRoute(
      path: '/platform/accounts/:id',
      name: account,
      rootNavigator: true,
      builder: (_, state) =>
          AccountDetailPage(userId: state.pathParameters['id'] ?? ''),
    ),
  ];
}
