import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../data/work_reports_api.dart';
import '../domain/workshop_reports.dart';
import 'work_services_providers.dart' show workTodayProvider;

/// Quyền của nhóm Báo cáo Công việc (Năng suất xưởng, Phân bổ), theo route
/// API (xem `WorkReportsApi`) và luật hiện của web.
class WorkReportPerms {
  const WorkReportPerms({
    this.khoRead = false,
    this.khoCost = false,
    this.payrollRead = false,
    this.payrollLock = false,
  });

  final bool khoRead;
  final bool khoCost;

  /// Xem kỳ lương (`hr.payroll.read|manage|lock`) — cùng `kho.cost` mới vào
  /// được Phân bổ (web `NAV_PERMISSIONS_ALL`).
  final bool payrollRead;

  /// `hr.payroll.lock`: đổi cách chia, chốt / mở chốt.
  final bool payrollLock;

  bool get allocation => khoCost && payrollRead;
}

final workReportPermsProvider = Provider<WorkReportPerms>((ref) {
  final p = ref.watch(sessionProvider).policy;
  return WorkReportPerms(
    khoRead: p.can('kho.read'),
    khoCost: p.can('kho.cost'),
    payrollRead: p.canAny(const [
      'hr.payroll.read',
      'hr.payroll.manage',
      'hr.payroll.lock',
    ]),
    payrollLock: p.can('hr.payroll.lock'),
  );
});

/// Tháng hiện tại theo giờ VN (`YYYY-MM`).
final workMonthProvider = Provider<String>(
  (ref) => ref.watch(workTodayProvider).substring(0, 7),
);

final productivityProvider = FutureProvider.autoDispose<ProductivityReport>(
  (ref) => ref.watch(workReportsApiProvider).productivity(),
);

final allocationProvider = FutureProvider.autoDispose.family<AllocView, String>(
  (ref, month) => ref.watch(workReportsApiProvider).allocation(month),
);

/// Lượt GHI của Báo cáo / Cài đặt: màn không gọi thẳng
/// `workReportsApiProvider`; ghi xong làm mới đúng thứ đã đổi.
class WorkReportsActions {
  const WorkReportsActions(this._ref);

  final Ref _ref;

  WorkReportsApi get _api => _ref.read(workReportsApiProvider);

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
}

final workReportsActionsProvider = Provider<WorkReportsActions>(
  WorkReportsActions.new,
);
