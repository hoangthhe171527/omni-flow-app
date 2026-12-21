/// Tên và đường dẫn màn KPI dùng chung (omni-flow-docs/api/kpi-chung K6). File hằng số,
/// không import gì (`module_cycle_test`). Tên route được chép chuỗi ở
/// `tab_icons.dart`.
abstract final class KpiRoutes {
  /// KPI của tôi. `?period=YYYY-MM`.
  static const my = 'kpi.my';
  static const myPath = '/kpi';

  /// Bằng chứng của một mục tiêu: `planId` + `?metric=`.
  static const evidence = 'kpi.evidence';
  static const evidencePath = '/kpi/plans/:planId/evidence';

  /// Trưởng đội: một đội theo tháng. `?period=YYYY-MM`.
  static const team = 'kpi.team';
  static const teamPath = '/kpi/teams/:teamId';

  /// Bán hàng › Cài đặt › Chỉ tiêu & hoa hồng (mục `sales_settings`).
  static const salesTargets = 'kpi.salesTargets';
  static const salesTargetsPath = '/kpi/sales-targets';

  /// Giao / sửa chỉ tiêu bán hàng (form toàn màn). `?period=YYYY-MM`,
  /// `&template=` (nhóm) hoặc `&plan=` (một người).
  static const salesAssign = 'kpi.salesAssign';
  static const salesAssignPath = '/kpi/sales-assign';

  /// Công việc › Cài đặt › KPI đội thợ: sửa luật một chỉ tiêu (`/:planId`)
  /// hoặc một mẫu (`/workshop-templates/:templateId`) và giao mới
  /// (`?period=`).
  static const workshopPlan = 'kpi.workshopPlan';
  static const workshopPlanPath = '/kpi/workshop/:planId';
  static const workshopTemplate = 'kpi.workshopTemplate';
  static const workshopTemplatePath = '/kpi/workshop-templates/:templateId';
  static const workshopAssign = 'kpi.workshopAssign';

  /// Công việc › Cài đặt › KPI đội thợ theo tháng (Đợt C, 15/12/2026).
  static const workshopMonths = 'kpi.workshopMonths';
  static const workshopMonthsPath = '/kpi/workshop-months';
  static const workshopSettlement = 'kpi.workshopSettlement';
  static const workshopSettlementPath = '/kpi/workshop-settlement';
  static const workshopAssignPath = '/kpi/workshop-assign';
}
