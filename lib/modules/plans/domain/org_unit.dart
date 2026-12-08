import 'dart:math' as math;

import '../../../core/utils/json.dart';
import '../../../core/utils/text_search.dart';

/// Một đơn vị trong cơ cấu tổ chức (`GET /org-units`, `OrgUnitDTO`): phòng
/// ban (`department`) chứa team (`team`); team là chỗ chứa dự án.
///
/// Màn Cơ cấu tổ chức (artifact viec-to-chuc) chỉ vẽ hai loại này, như web
/// `org-structure-dialog.tsx`.
class OrgUnit {
  const OrgUnit({
    required this.id,
    required this.name,
    required this.type,
    this.parentId,
    this.memberIds = const [],
    this.leaderUserId,
    this.useSales = false,
    this.useInbox = false,
    this.leaderScope = true,
  });

  /// Cờ của nhóm nằm trong `metadata` (web `readWorkTeamMeta`):
  /// `leader_scope` mặc định BẬT (chỉ `false` mới tắt), hai cờ kia mặc định
  /// tắt.
  factory OrgUnit.fromJson(Map<String, dynamic> json) {
    final meta = json.child('metadata');
    return OrgUnit(
      id: json.strOr('id', ''),
      name: json.strOr('name', 'Chưa đặt tên'),
      type: json.strOr('type', ''),
      parentId: json.str('parent_id'),
      memberIds: json.strList('member_ids'),
      leaderUserId: meta.str('leader_user_id'),
      useSales: meta['use_sales'] == true,
      useInbox: meta['use_inbox'] == true,
      leaderScope: meta['leader_scope'] != false,
    );
  }

  static const department = 'department';
  static const team = 'team';

  final String id;
  final String name;
  final String type;
  final String? parentId;
  final List<String> memberIds;

  /// Trưởng nhóm (phải là thành viên — API 422 `metadata.leader_user_id`).
  final String? leaderUserId;

  /// Nhóm dùng cho Kinh doanh (KPI, Doanh số).
  final bool useSales;

  /// Chia lần lượt hội thoại Inbox mới cho thành viên.
  final bool useInbox;

  /// Trưởng nhóm xem dữ liệu của nhóm.
  final bool leaderScope;

  bool get isDepartment => type == department;
  bool get isTeam => type == team;
}

/// Mã đơn vị bắt buộc của `CreateOrgUnitRequest` (`code` ≤64): tên bỏ dấu
/// nối gạch (≤40) + 4 ký tự ngẫu nhiên — đúng `orgCodeFrom` của web.
String orgCodeFrom(String name, {math.Random? random}) {
  final slug = foldDiacritics(name)
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final cut = slug.length > 40
      ? slug.substring(0, 40).replaceAll(RegExp(r'-+$'), '')
      : slug;
  final rnd = random ?? math.Random();
  const chars = '0123456789abcdefghijklmnopqrstuvwxyz';
  final suffix = List.generate(4, (_) => chars[rnd.nextInt(36)]).join();
  return '${cut.isEmpty ? 'unit' : cut}-$suffix';
}
