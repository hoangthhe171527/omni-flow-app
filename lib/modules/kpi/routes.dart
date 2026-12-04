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
}
