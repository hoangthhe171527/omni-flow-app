import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../domain/org_unit.dart';

/// Cơ cấu tổ chức (`/org-units`, module Organization của API) cho màn Cơ cấu
/// tổ chức (artifact viec-to-chuc, web `org-structure-dialog.tsx`).
///
/// Quyền theo route API (`Organization/Interfaces/routes.php`): đọc
/// `organization.org_units.read`, tạo `.create`, sửa `.update`, xoá
/// `.delete`. Team (`type=team`) KHÔNG xoá qua đây — API trả 409
/// `org-unit-delete-conflict` lý do `team`; team xoá qua `DELETE /teams/{id}`
/// (kiểm còn dự án). Không route nào có middleware `idempotency`.
class OrgUnitsApi {
  OrgUnitsApi(this._client);

  final ApiClient _client;

  static const _maxPages = 20;

  /// Mọi đơn vị đang hoạt động (phân trang tới hết, trần [_maxPages]).
  Future<List<OrgUnit>> list() async {
    final all = <OrgUnit>[];
    var page = 1;
    while (page <= _maxPages) {
      final response = await _client.get(
        '/org-units',
        query: {'page': page, 'per_page': AppConfig.maxPerPage},
      );
      all.addAll(response.list.map(OrgUnit.fromJson));
      final pagination = response.pagination;
      if (pagination == null ||
          !pagination.hasMore ||
          pagination.nextPage <= page) {
        break;
      }
      page = pagination.nextPage;
    }
    return all;
  }

  /// Tạo phòng ban (`parentId` null) hoặc nhóm làm việc (`type=team`, thuộc
  /// phòng [parentId]). `CreateOrgUnitRequest` nhận luôn `member_ids`.
  Future<OrgUnit> create({
    required String type,
    required String name,
    String? parentId,
    List<String> memberIds = const [],
  }) async {
    final response = await _client.post(
      '/org-units',
      body: {
        'type': type,
        'name': name,
        'code': orgCodeFrom(name),
        'parent_id': parentId,
        if (memberIds.isNotEmpty) 'member_ids': memberIds,
      },
    );
    return OrgUnit.fromJson(response.object);
  }

  /// Đổi tên (`PUT /org-units/{id} {name}`).
  Future<OrgUnit> rename(String id, String name) async {
    final response = await _client.put(
      '/org-units/${pathSegment(id)}',
      body: {'name': name},
    );
    return OrgUnit.fromJson(response.object);
  }

  /// Sửa nhóm làm việc (`PUT /org-units/{id}`, `UpdateOrgUnitRequest`): chỉ
  /// khoá đổi — `name`, `member_ids` (cả danh sách), `metadata`
  /// (`leader_user_id` | `use_sales` | `use_inbox` | `leader_scope`, API gộp
  /// nông vào metadata cũ). Trưởng nhóm không còn là thành viên → 422
  /// `metadata.leader_user_id`.
  Future<OrgUnit> update(String id, Map<String, Object?> body) async {
    final response = await _client.put(
      '/org-units/${pathSegment(id)}',
      body: body,
    );
    return OrgUnit.fromJson(response.object);
  }

  /// Xoá phòng ban. Còn team / đơn vị con → 409 RFC 9457, câu tiếng Việt
  /// của API trong `message` (`organization.delete_has_teams`).
  Future<void> delete(String id) async {
    await _client.delete('/org-units/${pathSegment(id)}');
  }
}

final orgUnitsApiProvider = Provider<OrgUnitsApi>(
  (ref) => OrgUnitsApi(ref.watch(apiClientProvider)),
);
