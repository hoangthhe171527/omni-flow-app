import 'plan.dart';

/// Ai được làm gì với MỘT dự án — bản sao luật API để giao diện biết trước
/// (API vẫn kiểm lại). Một chỗ cho mọi màn (danh sách Dự án, ⋯ dự án, bảng,
/// sửa dự án) để các màn không tự suy mỗi màn một kiểu.
///
/// Nguồn (omni-flow-api):
/// - Quản lý (sửa cài đặt, thành viên, nhóm việc, trạng thái, đóng / mở lại,
///   chuyển team, nhân bản): `ProjectAccessService::assertCanManage`
///   (`modules/Tasks/Application/Services/ProjectAccessService.php:213-229`) —
///   vai `owner` / `manager` của dự án HOẶC `tasks.projects.manage.all`; route
///   `PUT /projects/{id}` đòi thêm `tasks.write` (`Interfaces/routes.php:122`).
///   Dự án cũ chưa có chủ KHÔNG mở cho mọi người ở đây (web
///   `canManageProject` mở — lệch, theo API).
/// - Xoá: `DeleteProject.php:33-36` — chủ, dự án chưa có chủ, hoặc
///   `manage.all` (+ `tasks.write`).
/// - Chuyển chủ: `TransferProjectOwner.php:45-49` — chủ hiện tại hoặc
///   `manage.all`; dự án chưa có chủ chỉ `manage.all`.
/// - Ghi việc: `assertCanEditTasks` — chỉ vai `viewer` ghi rõ bị chặn.
class PlanPermissions {
  const PlanPermissions({
    required this.userId,
    required this.canWrite,
    required this.manageAll,
  });

  /// Người đang đăng nhập (null khi phiên chưa có người).
  final String? userId;

  /// `tasks.write`.
  final bool canWrite;

  /// `tasks.projects.manage.all`.
  final bool manageAll;

  /// Chủ / quản lý dự án hoặc `manage.all`.
  bool canManage(Plan plan) {
    if (!canWrite) return false;
    if (manageAll) return true;
    final me = userId;
    return me != null && plan.roleOf(me).canManagePlan;
  }

  /// Xoá dự án (vào thùng rác).
  bool canDelete(Plan plan) {
    if (!canWrite) return false;
    if (manageAll) return true;
    final owner = plan.ownerId;
    if (owner == null || owner.isEmpty) return true;
    return owner == userId;
  }

  /// Chuyển chủ dự án.
  bool canTransferOwner(Plan plan) {
    if (!canWrite) return false;
    if (manageAll) return true;
    final owner = plan.ownerId;
    return owner != null && owner.isNotEmpty && owner == userId;
  }

  /// Ghi việc trong dự án (tạo, sửa, chuyển cột).
  bool canEditTasks(Plan plan) => canWrite && !plan.isTaskViewer(userId);
}
