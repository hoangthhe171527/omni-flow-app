import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'routes.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'application/tasks_providers.dart';
import 'domain/task_permissions.dart';
import 'presentation/create_task_page.dart';
import 'presentation/my_tasks_page.dart';
import 'presentation/task_detail_page.dart';
import 'presentation/task_search_page.dart';
import 'presentation/workload_page.dart';

/// Work assigned to the signed-in person.
///
/// "Việc của tôi" KHÔNG còn là tab dưới: tab Việc là danh sách dự án theo team
/// (xem `PlansModule`, `core/nav/tab_order.dart`). Nó sống trong "Tất cả",
/// nhóm Công việc, và mọi route `/tasks*` vẫn nguyên — với thợ xưởng đây vẫn
/// là lý do app được mở, nên `test/tasks/my_tasks_reachable_test.dart` canh
/// đường vào này.
class TasksModule extends OmniModule {
  const TasksModule();

  static const list = TaskRoutes.list;
  static const detail = TaskRoutes.detail;
  static const create = TaskRoutes.create;

  @override
  String get id => 'tasks';

  @override
  String get title => 'Công việc';

  @override
  List<String> get permissions => TaskPermissions.all;

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: '/tasks',
      name: list,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, _) => const MyTasksPage(),
    ),
    // ĐỨNG TRƯỚC '/tasks/:id': ngược lại thì "new" bị bắt làm một id công việc
    // và màn tạo không bao giờ mở được.
    ModuleRoute(
      path: '/tasks/new',
      name: create,
      rootNavigator: true,
      // Tạo việc là quyền GHI, không phải quyền riêng của người giao việc: §3
      // nói xưởng chạy pull-based, ai cũng ghi được việc mình nhìn thấy.
      access: const AccessRequirement.all([TaskPermissions.write]),
      builder: (_, state) {
        final args = state.extra is CreateTaskArgs
            ? state.extra! as CreateTaskArgs
            : const CreateTaskArgs();

        return CreateTaskPage(
          planId: args.planId,
          sectionId: args.sectionId,
          order: args.order,
          sections: args.sections,
          initialTitle: args.initialTitle,
          personal: args.personal,
        );
      },
    ),
    // Cũng đứng TRƯỚC '/tasks/:id', cùng lý do với '/tasks/new'.
    ModuleRoute(
      path: '/tasks/search',
      name: TaskRoutes.search,
      rootNavigator: true,
      // Quyền ĐỌC, không phải quyền quản đốc: người đi tìm một cây đàn
      // thường không phải người đang giữ nó — đó chính là lý do họ phải tìm.
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, _) => const TaskSearchPage(),
    ),
    ModuleRoute(
      path: '/tasks/by/:userId',
      name: TaskRoutes.workload,
      rootNavigator: true,
      // Tải việc của NGƯỜI KHÁC nằm sau quyền giao việc. §7 nói xưởng không
      // công khai số liệu cá nhân; đây là công cụ điều phối của quản đốc,
      // không phải một bảng ai cũng mở được về bất kỳ ai.
      access: const AccessRequirement.all([TaskPermissions.manageAllProjects]),
      builder: (_, state) =>
          WorkloadPage(userId: state.pathParameters['userId']!),
    ),
    ModuleRoute(
      path: '/tasks/:id',
      name: detail,
      rootNavigator: true,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, state) =>
          TaskDetailPage(taskId: state.pathParameters['id']!),
    ),
  ];

  @override
  List<ModuleNavEntry> navEntries() => [
    ModuleNavEntry(
      moduleId: 'tasks',
      label: 'Việc của tôi',
      subtitle: 'Việc được giao cho bạn',
      icon: LucideIcons.listChecks,
      selectedIcon: LucideIcons.listChecks,
      routeName: list,
      area: NavArea.work,
      // Với thợ xưởng, đây LÀ trang chủ của họ.
      weight: NavWeight.primary,
      order: 10,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      feature: 'tasks',
      // Chỉ việc trễ, server đếm. Badge hiện 40 là giấy dán tường; hiện 3
      // là một lời nhắc.
      badge: taskBadgeProvider,
      // Việc trễ là thứ phải xử lý, không phải tin mới: huy hiệu đỏ.
      badgeTone: NavBadgeTone.alert,
    ),
  ];
}
