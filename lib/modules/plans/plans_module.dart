import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import '../tasks/domain/task_permissions.dart';
import 'domain/board_views.dart';
import 'domain/work_documents.dart';
import 'presentation/acoustic_page.dart';
import 'presentation/archived_tasks_page.dart';
import 'presentation/bonus_tiers_page.dart';
import 'presentation/deliveries_page.dart';
import 'presentation/delivery_carriers_page.dart';
import 'presentation/delivery_trip_page.dart';
import 'presentation/document_history_page.dart';
import 'presentation/document_tabs_page.dart';
import 'presentation/document_viewer_page.dart';
import 'presentation/drive_trash_page.dart';
import 'presentation/ep_refurb_create_page.dart';
import 'presentation/ep_refurb_detail_page.dart';
import 'presentation/ep_refurb_page.dart';
import 'presentation/loose_task_create_page.dart';
import 'presentation/loose_tasks_page.dart';
import 'presentation/plan_board_page.dart';
import 'presentation/plan_fields_page.dart';
import 'presentation/teams_page.dart';
import 'presentation/timeline_page.dart';
import 'presentation/work_allocation_page.dart';
import 'presentation/work_documents_page.dart';
import 'presentation/work_material_move_page.dart';
import 'presentation/work_materials_page.dart';
import 'presentation/work_productivity_page.dart';
import 'presentation/work_reports_page.dart';
import 'presentation/work_service_page.dart';
import 'presentation/work_services_page.dart';
import 'presentation/work_settings_page.dart';
import 'presentation/work_team_page.dart';
import 'routes.dart';

/// Tầng trên của cây công việc: Team → Dự án → Nhóm việc → Công việc.
///
/// Đứng riêng khỏi [TasksModule] vì hai màn trả lời hai câu hỏi khác nhau.
/// "Việc của tôi" là hàng đợi của một người; "Dự án" là toàn cảnh của xưởng.
/// Gộp chúng lại là bắt người thợ đi qua một cái cây để tới danh sách của mình.
///
/// Dùng chung quyền của module Tasks: dự án LÀ `project` bên API, và nó nằm
/// sau `tasks.read`/`tasks.write` ở đó. Đặt ra một bộ quyền thứ hai cho cùng
/// một tài nguyên là cách hai bộ trôi khỏi nhau.
class PlansModule extends OmniModule {
  const PlansModule();

  static const teams = PlanRoutes.teams;
  static const board = PlanRoutes.board;
  static const timeline = PlanRoutes.timeline;
  static const archived = PlanRoutes.archived;

  @override
  String get id => 'plans';

  @override
  String get title => 'Kế hoạch';

  @override
  List<String> get permissions => const [
    ...TaskPermissions.all,
    // Phiếu dịch vụ, Giao hàng và lắp đặt (VIEC-4, route API Kho).
    'work.services',
    'work.services.manage',
    'work.deliveries',
    'work.deliveries.manage',
    // Báo cáo + Cài đặt công việc (VIEC-8).
    'hr.payroll.read',
    'hr.payroll.manage',
    'hr.payroll.lock',
    'organization.org_units.read',
    'organization.org_units.create',
    'organization.org_units.update',
    'tenant.tenants.update',
  ];

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: '/timeline',
      name: timeline,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, _) => const TimelinePage(),
    ),
    ModuleRoute(
      path: '/teams',
      name: teams,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, _) => const TeamsPage(),
    ),
    ModuleRoute(
      path: '/plans/archived',
      name: archived,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, state) =>
          ArchivedTasksPage(planId: state.uri.queryParameters['plan_id']),
    ),
    ModuleRoute(
      path: '/work/acoustic',
      name: PlanRoutes.acoustic,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, _) => const AcousticBoardPage(),
    ),
    // Đàn điện (VIEC-3): Tạo việc + chi tiết cây là màn CON — mở theo đường
    // dẫn tương đối (`epPushSub`) thì ở lại nhánh tab, thanh tab giữ mục
    // "Đàn điện" (cả bản sao `/a/work/electric`). `tao-viec` đứng trước `:id`.
    ModuleRoute(
      path: '/work/electric',
      name: PlanRoutes.electric,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, _) => const EpRefurbPage(),
      children: [
        ModuleRoute(
          path: PlanRoutes.electricCreatePath,
          name: PlanRoutes.electricCreate,
          access: const AccessRequirement.any(TaskPermissions.anyRead),
          builder: (_, _) => const EpRefurbCreatePage(),
        ),
        ModuleRoute(
          path: PlanRoutes.electricDetailPath,
          name: PlanRoutes.electricDetail,
          access: const AccessRequirement.any(TaskPermissions.anyRead),
          builder: (_, state) => EpRefurbDetailPage(
            taskId: state.pathParameters['id']!,
            done: state.uri.queryParameters['done'] == '1',
          ),
        ),
      ],
    ),
    // Việc lẻ · Phiếu dịch vụ · Giao hàng và lắp đặt (VIEC-4): màn con mở
    // theo đường tương đối (`epPushSub`) nên ở lại nhánh tab — thanh tab giữ
    // mục (cả bản sao `/a/work/...`). Quyền theo route API: Việc lẻ
    // `tasks.read`; Phiếu dịch vụ `work.services`; Giao hàng
    // `work.deliveries`, Nhà xe `work.deliveries.manage`.
    ModuleRoute(
      path: '/work/loose',
      name: PlanRoutes.loose,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, _) => const LooseTasksPage(),
      children: [
        ModuleRoute(
          path: PlanRoutes.looseCreatePath,
          name: PlanRoutes.looseCreate,
          access: const AccessRequirement.all([TaskPermissions.write]),
          builder: (_, _) => const LooseTaskCreatePage(),
        ),
      ],
    ),
    ModuleRoute(
      path: '/work/services',
      name: PlanRoutes.services,
      access: const AccessRequirement.all(['work.services']),
      builder: (_, _) => const WorkServicesPage(),
      children: [
        ModuleRoute(
          path: PlanRoutes.serviceCreatePath,
          name: PlanRoutes.serviceCreate,
          access: const AccessRequirement.all(['work.services']),
          builder: (_, _) => const WorkServicePage(),
        ),
        ModuleRoute(
          path: PlanRoutes.serviceDetailPath,
          name: PlanRoutes.serviceDetail,
          access: const AccessRequirement.all(['work.services']),
          builder: (_, state) =>
              WorkServicePage(id: state.pathParameters['id']),
        ),
      ],
    ),
    ModuleRoute(
      path: '/work/deliveries',
      name: PlanRoutes.deliveries,
      access: const AccessRequirement.all(['work.deliveries']),
      builder: (_, _) => const DeliveriesPage(),
      children: [
        ModuleRoute(
          path: PlanRoutes.deliveryCarriersPath,
          name: PlanRoutes.deliveryCarriers,
          access: const AccessRequirement.all(['work.deliveries.manage']),
          builder: (_, _) => const DeliveryCarriersPage(),
        ),
        ModuleRoute(
          path: PlanRoutes.deliveryTripPath,
          name: PlanRoutes.deliveryTrip,
          access: const AccessRequirement.all(['work.deliveries']),
          builder: (_, state) =>
              DeliveryTripPage(orderId: state.pathParameters['orderId']!),
        ),
      ],
    ),
    // Vật tư xưởng (VIEC-5): xem `kho.read`; Ghi vật tư (nhập / xuất) là màn
    // CON (`epPushSub`) nên tab giữ mục, cần `kho.write` như route API.
    ModuleRoute(
      path: '/work/materials',
      name: PlanRoutes.materials,
      access: const AccessRequirement.all(['kho.read']),
      builder: (_, _) => const WorkMaterialsPage(),
      children: [
        ModuleRoute(
          path: PlanRoutes.materialInPath,
          name: PlanRoutes.materialIn,
          access: const AccessRequirement.all(['kho.write']),
          builder: (_, state) => WorkMaterialMovePage(
            isIn: true,
            materialId: state.uri.queryParameters['id'],
          ),
        ),
        ModuleRoute(
          path: PlanRoutes.materialOutPath,
          name: PlanRoutes.materialOut,
          access: const AccessRequirement.all(['kho.write']),
          builder: (_, state) => WorkMaterialMovePage(
            isIn: false,
            materialId: state.uri.queryParameters['id'],
          ),
        ),
      ],
    ),
    // Tài liệu + Tệp (VIEC-7): vào khi đọc được tài liệu (bất kỳ
    // `crm.customers.read*`) HOẶC Tệp (`drive.read`); màn tự ẩn phần thiếu
    // quyền. Màn con đẩy trong nhánh tab nên tab giữ mục "Tài liệu".
    ModuleRoute(
      path: '/work/documents',
      name: PlanRoutes.documents,
      access: const AccessRequirement.any([
        ...docReadPermissions,
        'drive.read',
      ]),
      builder: (_, state) => WorkDocumentsPage(
        initialDrive: state.uri.queryParameters['tab'] == 'tep',
      ),
      children: [
        ModuleRoute(
          path: PlanRoutes.docViewPath,
          name: PlanRoutes.docView,
          access: const AccessRequirement.any(docReadPermissions),
          builder: (_, state) => DocumentViewerPage(
            docId: state.uri.queryParameters['id'] ?? '',
            category: state.uri.queryParameters['tab'] ?? '',
          ),
        ),
        ModuleRoute(
          path: PlanRoutes.docHistoryPath,
          name: PlanRoutes.docHistory,
          access: const AccessRequirement.any(auditReadPermissions),
          builder: (_, state) => DocumentHistoryPage(
            docId: state.uri.queryParameters['id'],
            docName: state.uri.queryParameters['name'],
          ),
        ),
        ModuleRoute(
          path: PlanRoutes.docTabsPath,
          name: PlanRoutes.docTabs,
          access: const AccessRequirement.all(['system_options.read']),
          builder: (_, _) => const DocumentTabsPage(),
        ),
        ModuleRoute(
          path: PlanRoutes.driveTrashPath,
          name: PlanRoutes.driveTrash,
          access: const AccessRequirement.all(['drive.read']),
          builder: (_, _) => const DriveTrashPage(),
        ),
      ],
    ),
    // Nhóm Báo cáo + Cài đặt công việc (VIEC-8). Quyền theo route API:
    // Tiến độ `tasks.read`; Năng suất `kho.read`; Phân bổ `kho.cost` (+ xem
    // kỳ lương — màn tự nói "cần quyền" như web); Cài đặt công việc như web
    // `/work/settings` (đọc nhóm HOẶC sửa mốc).
    ModuleRoute(
      path: '/work/reports',
      name: PlanRoutes.workReports,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, _) => const WorkReportsPage(),
    ),
    ModuleRoute(
      path: '/work/productivity',
      name: PlanRoutes.productivity,
      access: const AccessRequirement.all(['kho.read']),
      builder: (_, _) => const WorkProductivityPage(),
    ),
    ModuleRoute(
      path: '/work/allocation',
      name: PlanRoutes.allocation,
      access: const AccessRequirement.all(['kho.cost']),
      builder: (_, _) => const WorkAllocationPage(),
    ),
    ModuleRoute(
      path: '/work/settings',
      name: PlanRoutes.workSettings,
      access: const AccessRequirement.any([
        'organization.org_units.read',
        'tenant.tenants.update',
      ]),
      builder: (_, _) => const WorkSettingsPage(),
      children: [
        ModuleRoute(
          path: PlanRoutes.workTeamPath,
          name: PlanRoutes.workTeam,
          access: const AccessRequirement.all(['organization.org_units.read']),
          builder: (_, state) =>
              WorkTeamPage(teamId: state.uri.queryParameters['id'] ?? ''),
        ),
        ModuleRoute(
          path: PlanRoutes.bonusTiersPath,
          name: PlanRoutes.bonusTiers,
          access: const AccessRequirement.all(['system_options.read']),
          builder: (_, _) => const BonusTiersPage(),
        ),
      ],
    ),
    ModuleRoute(
      path: '/plans/:id',
      name: board,
      rootNavigator: true,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, state) => PlanBoardPage(
        planId: state.pathParameters['id']!,
        initialView: state.uri.queryParameters['view'] == 'overview'
            ? BoardView.overview
            : BoardView.board,
      ),
    ),
    ModuleRoute(
      path: '/plans/:id/fields',
      name: PlanRoutes.fields,
      rootNavigator: true,
      access: const AccessRequirement.any(TaskPermissions.anyRead),
      builder: (_, state) =>
          PlanFieldsPage(planId: state.pathParameters['id']!),
    ),
  ];

  @override
  List<ModuleNavEntry> navEntries() => const [
    ModuleNavEntry(
      moduleId: 'plans',
      label: 'Dòng việc',
      subtitle: 'Hoạt động gần đây của cả nhóm, và KPI tháng',
      icon: LucideIcons.activity,
      selectedIcon: LucideIcons.activity,
      routeName: timeline,
      area: NavArea.work,
      weight: NavWeight.primary,
      // Sau "Việc của tôi" (10) và "Dự án" (20). Thợ mở hàng đợi trước,
      // toàn cảnh sau, rồi mới tới dòng thời gian.
      order: 30,
      access: AccessRequirement.any(TaskPermissions.anyRead),
      feature: 'tasks',
    ),
    ModuleNavEntry(
      moduleId: 'plans',
      label: 'Việc',
      subtitle: 'Mọi kế hoạch của xưởng, xếp theo tổ',
      icon: LucideIcons.boxes,
      selectedIcon: LucideIcons.boxes,
      routeName: teams,
      area: NavArea.work,
      weight: NavWeight.primary,
      // Thanh tab (tab_order.dart) chọn mục này theo tên route, không theo
      // `order`; `order` chỉ còn quyết định thứ tự trong "Tất cả". Sau "Việc của
      // tôi" (10): thợ mở hàng đợi của mình trước, toàn cảnh sau.
      order: 20,
      access: AccessRequirement.any(TaskPermissions.anyRead),
      feature: 'tasks',
    ),
    ModuleNavEntry(
      moduleId: 'plans',
      label: 'Việc đã lưu trữ',
      subtitle: 'Xem lại và khôi phục công việc đã lưu trữ',
      icon: LucideIcons.package,
      selectedIcon: LucideIcons.package,
      routeName: archived,
      area: NavArea.work,
      weight: NavWeight.secondary,
      order: 40,
      access: AccessRequirement.any(TaskPermissions.anyRead),
      feature: 'tasks',
    ),
  ];
}
