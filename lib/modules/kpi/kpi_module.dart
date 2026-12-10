import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'domain/kpi_permissions.dart';
import 'presentation/kpi_evidence_page.dart';
import 'presentation/kpi_my_page.dart';
import 'presentation/kpi_team_page.dart';
import 'presentation/sales_assign_page.dart';
import 'presentation/sales_targets_page.dart';
import 'presentation/workshop_assign_page.dart';
import 'presentation/workshop_plan_page.dart';
import 'routes.dart';

/// **KPI dùng chung** trên app (omni-flow-docs/api/kpi-chung/00 §4, K6): KPI của tôi, bằng
/// chứng từng mục tiêu, trưởng đội xem đội + ghi thưởng / phạt.
///
/// Một mục "KPI" — bản khai báo ứng dụng của API chưa xếp chỗ nên nó vào Bàn
/// làm việc (luật "mục chưa xếp chỗ" của `buildAppShellLayout`). Hiện khi cờ
/// `kpi` bật, API có `kpi.core` và có quyền; lúc đó "Thưởng đội" cũ nhường chỗ
/// (`replacedBy` ở `HrModule`).
class KpiModule extends OmniModule {
  const KpiModule();

  static const moduleId = 'kpi';

  @override
  String get id => moduleId;

  @override
  String get title => 'KPI';

  @override
  List<String> get permissions => KpiPermissions.all;

  static const _view = AccessRequirement.any(KpiPermissions.anyView);
  static const _team = AccessRequirement.any(KpiPermissions.team);
  static const _manage = AccessRequirement.all([KpiPermissions.manage]);

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: KpiRoutes.myPath,
      name: KpiRoutes.my,
      access: _view,
      builder: (_, state) =>
          KpiMyPage(initialPeriod: state.uri.queryParameters['period']),
    ),
    ModuleRoute(
      path: KpiRoutes.evidencePath,
      name: KpiRoutes.evidence,
      access: _view,
      rootNavigator: true,
      builder: (_, state) => KpiEvidencePage(
        planId: state.pathParameters['planId'] ?? '',
        metric: state.uri.queryParameters['metric'],
      ),
    ),
    ModuleRoute(
      path: KpiRoutes.teamPath,
      name: KpiRoutes.team,
      access: _team,
      rootNavigator: true,
      builder: (_, state) => KpiTeamPage(
        teamId: state.pathParameters['teamId'] ?? '',
        initialPeriod: state.uri.queryParameters['period'],
      ),
    ),
    ModuleRoute(
      path: KpiRoutes.salesTargetsPath,
      name: KpiRoutes.salesTargets,
      access: _team,
      builder: (_, _) => const SalesTargetsPage(),
    ),
    ModuleRoute(
      path: KpiRoutes.salesAssignPath,
      name: KpiRoutes.salesAssign,
      access: _manage,
      rootNavigator: true,
      builder: (_, state) {
        final q = state.uri.queryParameters;
        return SalesAssignPage(
          period: q['period'] ?? '',
          templateId: q['template'],
          planId: q['plan'],
        );
      },
    ),
    ModuleRoute(
      path: KpiRoutes.workshopPlanPath,
      name: KpiRoutes.workshopPlan,
      access: _manage,
      rootNavigator: true,
      builder: (_, state) =>
          WorkshopPlanPage(planId: state.pathParameters['planId'] ?? ''),
    ),
    ModuleRoute(
      path: KpiRoutes.workshopAssignPath,
      name: KpiRoutes.workshopAssign,
      access: _manage,
      rootNavigator: true,
      builder: (_, state) =>
          WorkshopAssignPage(period: state.uri.queryParameters['period'] ?? ''),
    ),
  ];

  @override
  List<ModuleNavEntry> navEntries() => const [
    ModuleNavEntry(
      moduleId: moduleId,
      label: 'KPI',
      subtitle: 'Mục tiêu, thưởng tạm tính của tháng',
      icon: LucideIcons.target,
      selectedIcon: LucideIcons.target,
      routeName: KpiRoutes.my,
      area: NavArea.hr,
      order: 8,
      access: _view,
      feature: KpiFlags.kpi,
      capabilities: [KpiCapabilities.core],
    ),
  ];
}
