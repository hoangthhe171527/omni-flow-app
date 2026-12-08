import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../tasks/application/tasks_providers.dart';
import '../data/org_units_api.dart';
import '../data/plans_api.dart';
import '../domain/org_unit.dart';
import '../domain/plan.dart';
import 'plans_providers.dart';

/// Lượt ghi của trang Dự án, ⋯ dự án và Cơ cấu tổ chức (VIEC-6): màn không
/// gọi thẳng `xxxApiProvider` (`test/architecture/core_layer_test.dart`); ghi
/// xong làm mới đúng những gì đã đổi.
///
/// Không route nào ở đây có middleware `idempotency` bên API
/// (`modules/Tasks/Interfaces/routes.php:115-160`,
/// `modules/Organization/Interfaces/routes.php`): không gửi
/// `Idempotency-Key`; màn khoá nút khi đang gửi.
class ProjectActions {
  const ProjectActions(this._ref);

  final Ref _ref;

  PlansApi get _plans => _ref.read(plansApiProvider);
  OrgUnitsApi get _org => _ref.read(orgUnitsApiProvider);

  void _listChanged() {
    _ref.invalidate(teamsWithPlansProvider);
    _ref.invalidate(planTemplatesProvider);
  }

  void _planChanged(String planId) {
    _ref.invalidate(planProvider(planId));
    _listChanged();
  }

  void _orgChanged() {
    _ref.invalidate(orgUnitsProvider);
    _ref.invalidate(teamsWithPlansProvider);
  }

  // ── Dự án ────────────────────────────────────────────────────────────────

  /// Sửa vài khoá (`PUT /projects/{id}`, chỉ khoá đã đặt).
  Future<Plan> patch(String planId, PlanPatch patch) async {
    final plan = await _plans.updatePlan(planId, patch);
    _planChanged(planId);
    return plan;
  }

  /// Đóng (`done`, sang Đã xong) / Mở lại (`active`) / Lưu trữ (`archived`)
  /// — D2: `PUT /projects/{id} {status}`.
  Future<Plan> setStatus(String planId, PlanStatus status) =>
      patch(planId, PlanPatch(status: status));

  /// Chuyển team; [teamId] null = "Chưa xếp team" (`team_id: null`).
  Future<Plan> moveTeam(String planId, String? teamId) => patch(
    planId,
    teamId == null || teamId.isEmpty
        ? PlanPatch(clearTeam: true)
        : PlanPatch(teamId: teamId),
  );

  /// Yêu thích (`POST|DELETE /projects/{id}/favorite`). Trả giá trị server.
  Future<bool> setFavorite(String planId, bool favorite) async {
    final on = await _plans.setFavorite(planId, favorite);
    _listChanged();
    return on;
  }

  /// Nhân bản / Lưu thành mẫu (`POST /projects/{id}/copy`, tên server đặt).
  Future<Plan> copy(String planId, {required bool asTemplate}) async {
    final copy = await _plans.copyPlan(planId, asTemplate: asTemplate);
    _listChanged();
    return copy;
  }

  /// Dùng mẫu này: dự án mới từ mẫu (`POST /projects/{id}/copy
  /// {as_template:false}`, web `applyTemplate`).
  Future<Plan> useTemplate(String templateId) =>
      copy(templateId, asTemplate: false);

  /// Chuyển chủ (`POST /projects/{id}/transfer-owner`). 422 `errors.owner_id`
  /// khi chủ mới không còn làm; 403 khi không phải chủ / quản trị.
  Future<Plan> transferOwner(
    String planId, {
    required String ownerId,
    required PlanRole previousOwnerRole,
  }) async {
    final plan = await _plans.transferOwner(
      planId,
      ownerId: ownerId,
      previousOwnerRole: previousOwnerRole,
    );
    _planChanged(planId);
    return plan;
  }

  /// Xoá dự án — vào thùng rác kèm công việc, khôi phục được.
  Future<void> delete(String planId) async {
    await _plans.deletePlan(planId);
    _listChanged();
    _ref.invalidate(trashedPlansProvider);
    _ref.read(taskRealtimeSignalProvider.notifier).bump();
  }

  // ── Cơ cấu tổ chức ───────────────────────────────────────────────────────

  /// Thêm phòng ban (`POST /org-units {type: department}`).
  Future<OrgUnit> createDepartment(String name) async {
    final unit = await _org.create(type: OrgUnit.department, name: name);
    _orgChanged();
    return unit;
  }

  /// Tạo nhóm làm việc (`POST /org-units {type: team, parent_id,
  /// member_ids}`) — một sheet cho Cơ cấu tổ chức (artifact viec-team-tao).
  Future<OrgUnit> createTeam({
    required String name,
    String? departmentId,
    List<String> memberIds = const [],
  }) async {
    final unit = await _org.create(
      type: OrgUnit.team,
      name: name,
      parentId: departmentId,
      memberIds: memberIds,
    );
    _orgChanged();
    return unit;
  }

  /// Đổi tên phòng ban / team (`PUT /org-units/{id} {name}`).
  Future<void> rename(String unitId, String name) async {
    await _org.rename(unitId, name);
    _orgChanged();
  }

  /// Sửa nhóm làm việc (`PUT /org-units/{id}`, chỉ khoá đổi — Cài đặt công
  /// việc › Nhóm làm việc, artifact viec-nhom-lv).
  Future<OrgUnit> updateTeam(String unitId, Map<String, Object?> body) async {
    final unit = await _org.update(unitId, body);
    _orgChanged();
    return unit;
  }

  /// Xoá phòng ban (`DELETE /org-units/{id}`): còn team → 409, lời API.
  Future<void> deleteDepartment(String unitId) async {
    await _org.delete(unitId);
    _orgChanged();
  }

  /// Xoá team (`DELETE /teams/{id}`): còn dự án → 409, lời API.
  Future<void> deleteTeam(String teamId) async {
    await _plans.deleteTeam(teamId);
    _orgChanged();
  }
}

final projectActionsProvider = Provider<ProjectActions>(ProjectActions.new);
