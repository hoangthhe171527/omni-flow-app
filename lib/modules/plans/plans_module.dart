import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import '../tasks/tasks_domain.dart';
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

/// Ứng dụng Công việc: ba bảng hệ thống (Đàn cơ, Đàn điện, Việc lẻ), Dịch vụ,
/// Vật tư, Tài liệu, Báo cáo. Mục Dự án (dự án tự tạo, Dòng việc, Cơ cấu) đã
/// bỏ ngày 15/12/2026 — mọi việc thuộc một trong ba bảng.
///
/// Đứng riêng khỏi [TasksModule]: "Việc của tôi" là hàng đợi của một người,
/// bảng là toàn cảnh của xưởng. Dùng chung quyền của module Tasks: bảng LÀ
/// `project` bên API, nằm sau `tasks.read`/`tasks.write` ở đó.
class PlansModule extends OmniModule {
  const PlansModule();

  static const board = PlanRoutes.board;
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
  ];

  @override
  List<ModuleNavEntry> navEntries() => const [
    // Tab thứ tư mặc định (tab_order.dart) thay "Việc" (danh sách dự án) từ
    // 15/12/2026: việc tạo ngoài bảng nào cũng vào Việc lẻ.
    ModuleNavEntry(
      moduleId: 'plans',
      label: 'Việc lẻ',
      subtitle: 'Việc không thuộc Đàn cơ, Đàn điện',
      icon: LucideIcons.wrench,
      selectedIcon: LucideIcons.wrench,
      routeName: PlanRoutes.loose,
      area: NavArea.work,
      weight: NavWeight.primary,
      // Sau "Việc của tôi" (10).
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
