import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../../tasks/application/tasks_providers.dart';
import '../../tasks/domain/task.dart';
import '../data/work_reports_api.dart';
import '../domain/work_reports.dart';
import '../domain/workshop_reports.dart';
import 'plans_providers.dart';
import 'work_services_providers.dart' show workTodayProvider;

/// Quyền + cờ của nhóm Báo cáo / Cài đặt Công việc, theo route API (xem
/// `WorkReportsApi`) và luật hiện của web.
class WorkReportPerms {
  const WorkReportPerms({
    this.tasksRead = false,
    this.manageAll = false,
    this.pointsOn = false,
    this.khoRead = false,
    this.khoCost = false,
    this.payrollRead = false,
    this.payrollLock = false,
    this.orgRead = false,
    this.orgCreate = false,
    this.orgUpdate = false,
    this.membersRead = false,
    this.settingsRead = false,
    this.bonusWrite = false,
    this.teamKpi = false,
  });

  final bool tasksRead;

  /// `tasks.projects.manage.all`: giao chỉ tiêu điểm.
  final bool manageAll;

  /// Tab "KPI điểm": API có `tasks.points` VÀ công ty CHƯA bật KPI đội (web
  /// `useTaskPointsEnabled`).
  final bool pointsOn;
  final bool khoRead;
  final bool khoCost;

  /// Xem kỳ lương (`hr.payroll.read|manage|lock`) — cùng `kho.cost` mới vào
  /// được Phân bổ (web `NAV_PERMISSIONS_ALL`).
  final bool payrollRead;

  /// `hr.payroll.lock`: đổi cách chia, chốt / mở chốt.
  final bool payrollLock;
  final bool orgRead;
  final bool orgCreate;
  final bool orgUpdate;

  /// Danh bạ (`membership.members.read`): tên người, thêm người, chọn trưởng.
  final bool membersRead;

  /// Đọc `tenant/settings` (`system_options.read`).
  final bool settingsRead;

  /// Sửa mốc thưởng: `tenant.tenants.update` + `system_options.write` (API
  /// đòi cả hai, web `BonusTiersSection.canWrite`).
  final bool bonusWrite;

  /// Công ty bật KPI đội (`kpi_team_v2 === true`): ẩn KPI điểm + Mốc thưởng.
  final bool teamKpi;

  bool get allocation => khoCost && payrollRead;
}

final workReportPermsProvider = Provider<WorkReportPerms>((ref) {
  final s = ref.watch(sessionProvider);
  final p = s.policy;
  final teamKpi = s.features['kpi_team_v2'] == true;
  return WorkReportPerms(
    tasksRead: p.can('tasks.read'),
    manageAll: p.can('tasks.projects.manage.all'),
    pointsOn: s.apiSupports('tasks.points') && !teamKpi,
    khoRead: p.can('kho.read'),
    khoCost: p.can('kho.cost'),
    payrollRead: p.canAny(const [
      'hr.payroll.read',
      'hr.payroll.manage',
      'hr.payroll.lock',
    ]),
    payrollLock: p.can('hr.payroll.lock'),
    orgRead: p.can('organization.org_units.read'),
    orgCreate: p.can('organization.org_units.create'),
    orgUpdate: p.can('organization.org_units.update'),
    membersRead: p.can('membership.members.read'),
    settingsRead: p.can('system_options.read'),
    bonusWrite: p.can('tenant.tenants.update') && p.can('system_options.write'),
    teamKpi: teamKpi,
  );
});

/// Tháng hiện tại theo giờ VN (`YYYY-MM`).
final workMonthProvider = Provider<String>(
  (ref) => ref.watch(workTodayProvider).substring(0, 7),
);

/// Cả tập việc cho "Tổng hợp việc" — một dự án thì lọc ở máy chủ (web
/// `serverProjectId`); "Ngoài dự án" và trạng thái lọc tại máy.
final workReportTasksProvider = FutureProvider.autoDispose
    .family<({List<Task> tasks, bool truncated, int total}), String?>((
      ref,
      projectId,
    ) {
      ref.watch(taskRealtimeSignalProvider);
      return ref.watch(workReportsApiProvider).allTasks(projectId: projectId);
    });

/// Bảng điểm tháng; làm mới theo realtime việc (web: khoá `["tasks", …]`).
final pointsReportProvider = FutureProvider.autoDispose
    .family<PointsReport, String>((ref, month) {
      ref.watch(taskRealtimeSignalProvider);
      return ref.watch(workReportsApiProvider).pointsReport(month);
    });

final productivityProvider = FutureProvider.autoDispose<ProductivityReport>(
  (ref) => ref.watch(workReportsApiProvider).productivity(),
);

final allocationProvider = FutureProvider.autoDispose.family<AllocView, String>(
  (ref, month) => ref.watch(workReportsApiProvider).allocation(month),
);

/// `tenant.settings` (Mốc thưởng). Không có `system_options.read` → rỗng,
/// không gọi mạng (API 403).
final tenantSettingsProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
  (ref) async {
    if (!ref.watch(workReportPermsProvider).settingsRead) return const {};
    return ref.watch(workReportsApiProvider).tenantSettings();
  },
);

/// Lượt GHI của Báo cáo / Cài đặt: màn không gọi thẳng
/// `workReportsApiProvider`; ghi xong làm mới đúng thứ đã đổi.
class WorkReportsActions {
  const WorkReportsActions(this._ref);

  final Ref _ref;

  WorkReportsApi get _api => _ref.read(workReportsApiProvider);

  Future<void> setTarget({
    required String month,
    required String userId,
    required int? target,
  }) async {
    await _api.setTarget(month: month, userId: userId, target: target);
    _ref.invalidate(pointsReportProvider(month));
  }

  void _allocChanged() {
    _ref.invalidate(allocationProvider);
    // Chi phí trung bình của Năng suất cộng phần chia tháng đã chốt (web).
    _ref.invalidate(productivityProvider);
  }

  Future<AllocOptions> saveAllocOptions(AllocOptions opt) async {
    final out = await _api.saveAllocOptions(opt);
    _allocChanged();
    return out;
  }

  Future<AllocView> lock(String month) async {
    final v = await _api.lockAllocation(month);
    _allocChanged();
    return v;
  }

  Future<AllocView> unlock(String month) async {
    final v = await _api.unlockAllocation(month);
    _allocChanged();
    return v;
  }

  Future<void> saveBonusTiers(Map<String, int> tiers) async {
    await _api.saveBonusTiers(tiers);
    _ref.invalidate(tenantSettingsProvider);
    _ref.invalidate(workshopKpiProvider);
  }
}

final workReportsActionsProvider = Provider<WorkReportsActions>(
  WorkReportsActions.new,
);
