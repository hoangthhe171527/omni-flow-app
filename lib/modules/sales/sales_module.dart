import '../../core/module/module_route.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'domain/sales_todo.dart';
import 'presentation/sales_activity_page.dart';
import 'presentation/sales_calendar_page.dart';
import 'presentation/sales_overview_page.dart';
import 'presentation/sales_process_page.dart';
import 'presentation/sales_todo_page.dart';
import 'routes.dart';

/// Bán hàng mới (artifact ADiCY6yX95TPBTUxK9yfJa, Đợt 3c): Đơn cần xử lý,
/// Quy trình bán hàng và Tổng quan bán hàng (mục `sales_overview`). Không có mục điều hướng riêng: "Đơn cần xử lý" mở từ
/// thẻ ở đầu tab Việc, "Quy trình bán hàng" là mục `sales_process` của ứng
/// dụng Bán hàng (`app_shell_layout.dart`).
class SalesModule extends OmniModule {
  const SalesModule();

  @override
  String get id => 'sales';

  @override
  String get title => 'Bán hàng';

  @override
  List<String> get permissions => SalesPermissions.processRead;

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: SalesRoutes.todoPath,
      name: SalesRoutes.todo,
      rootNavigator: true,
      access: const AccessRequirement.all([SalesPermissions.todoRead]),
      builder: (_, _) => const SalesTodoPage(),
    ),
    ModuleRoute(
      path: SalesRoutes.processPath,
      name: SalesRoutes.process,
      // Như Đơn đặt trước: mục của Bán hàng › Thêm, mở đè lên khung.
      rootNavigator: true,
      access: const AccessRequirement.any(SalesPermissions.processRead),
      builder: (_, _) => const SalesProcessPage(),
    ),
    ModuleRoute(
      path: SalesRoutes.overviewPath,
      name: SalesRoutes.overview,
      rootNavigator: true,
      access: const AccessRequirement.any(SalesPermissions.overviewRead),
      builder: (_, _) => const SalesOverviewPage(),
    ),
    ModuleRoute(
      path: SalesRoutes.calendarPath,
      name: SalesRoutes.calendar,
      rootNavigator: true,
      access: const AccessRequirement.any(['crm.reminders.read']),
      builder: (_, _) => const SalesCalendarScreen(),
    ),
    ModuleRoute(
      path: SalesRoutes.activitiesPath,
      name: SalesRoutes.activities,
      rootNavigator: true,
      access: const AccessRequirement.any([
        'crm.interaction_logs.read',
        'crm.interaction_logs.read.own',
        'crm.interaction_logs.read.team',
        'crm.interaction_logs.read.all',
      ]),
      builder: (_, _) => const SalesActivityScreen(),
    ),
  ];
}
