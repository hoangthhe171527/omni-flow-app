import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/org_units_api.dart';
import '../domain/org_unit.dart';
import 'plans_providers.dart';

/// Lượt ghi của Cơ cấu tổ chức (phòng ban, nhóm làm việc — Cài đặt công việc).
/// Màn không gọi thẳng `xxxApiProvider` (`test/architecture/core_layer_test.dart`);
/// ghi xong làm mới danh sách đơn vị. Phần dự án (sửa, nhân bản, yêu thích,
/// chuyển chủ, xoá) đã bỏ cùng mục Dự án (15/12/2026).
///
/// Không route nào ở đây có middleware `idempotency` bên API
/// (`modules/Organization/Interfaces/routes.php`): không gửi
/// `Idempotency-Key`; màn khoá nút khi đang gửi.
class ProjectActions {
  const ProjectActions(this._ref);

  final Ref _ref;

  OrgUnitsApi get _org => _ref.read(orgUnitsApiProvider);

  void _orgChanged() => _ref.invalidate(orgUnitsProvider);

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
}

final projectActionsProvider = Provider<ProjectActions>(ProjectActions.new);
