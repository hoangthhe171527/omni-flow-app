import '../../../core/utils/json.dart';
import 'custom_field.dart';

/// Kế hoạch chứa một việc, như module tasks cần: chủ, thành viên, vai, định
/// nghĩa trường tuỳ chỉnh — đọc thẳng `GET /projects/{id}`.
///
/// Bản sao nhỏ CÓ CHỦ Ý của `Plan` bên module plans: tasks không import plans
/// (`module_cycle_test`). Luật vai chép từ `ProjectAccessService` bên API, KHÔNG
/// từ `Plan.roleOf` của app: server coi người ngoài danh sách là "không vai"
/// (vẫn sửa việc được), chỉ `viewer` ghi rõ mới bị chặn.
class TaskProject {
  const TaskProject({
    this.ownerId,
    this.memberIds = const [],
    this.memberRoles = const {},
    this.customFields = const [],
    this.defaultPoints = 0,
    this.statuses = const [],
    this.kpiSectionNames = const [],
    this.kind,
  });

  factory TaskProject.fromJson(Map<String, dynamic> json) => TaskProject(
    ownerId: json.str('owner_id'),
    memberIds: json.strList('member_ids'),
    // Như `roleFromAttributes` (`isset && !== ''`): vai null hoặc rỗng là
    // KHÔNG có vai ghi rõ — rơi về `member_ids`.
    memberRoles: {
      for (final e in json.child('member_roles').entries)
        if (e.value != null && '${e.value}'.isNotEmpty) e.key: '${e.value}',
    },
    customFields: json
        .mapList('custom_fields')
        .map(CustomFieldDef.fromJson)
        .toList(),
    defaultPoints: json.intOr('default_points'),
    // Bộ trạng thái riêng của kế hoạch (`statuses`), theo `order`. Rỗng =
    // bộ mặc định (`taskStatusLabels`), như web `resolveStatuses`.
    statuses: [
      for (final st in [
        ...json.mapList('statuses'),
      ]..sort((a, b) => a.intOr('order').compareTo(b.intOr('order'))))
        if ((st.str('id') ?? '').isNotEmpty)
          (id: st.str('id')!, name: st.strOr('name', st.str('id')!)),
    ],
    kpiSectionNames: [
      for (final sec in json.mapList('sections'))
        if (sec.flag('counts_for_kpi')) sec.strOr('name', ''),
    ],
    kind: json.str('kind'),
  );

  final String? ownerId;
  final List<String> memberIds;
  final Map<String, String> memberRoles;
  final List<CustomFieldDef> customFields;

  /// Điểm KPI mặc định mỗi việc (`default_points`); 0 = không dùng điểm.
  final int defaultPoints;

  /// Bộ trạng thái riêng (`statuses`): id + tên. Rỗng = bộ mặc định.
  final List<({String id, String name})> statuses;

  /// Tên các nhóm việc "Đếm vào KPI tháng" (`sections[].counts_for_kpi`).
  final List<String> kpiSectionNames;

  /// `kind` của kế hoạch hệ thống (`loose_tasks`…); null với dự án thường.
  final String? kind;

  /// Kế hoạch "Việc lẻ" (`SystemProjects::KIND_LOOSE`).
  bool get isLoose => kind == 'loose_tasks';

  /// Bảng xưởng Đàn cơ / Đàn điện (dọn Công việc 15/12/2026, đồng bộ web
  /// `isWorkshopKind`): KPI tính theo tổ — chi tiết việc không có người phụ
  /// trách, nhóm công việc, lặp lại, nhãn, phụ thuộc, khoá, ghim.
  bool get isWorkshop => kind == 'ap_refurb' || kind == 'ep_refurb';

  /// `kind` của ba bảng hệ thống (API `SystemProjects`): Đàn cơ, Đàn điện,
  /// Việc lẻ. Mục Dự án tự tạo đã bỏ (15/12/2026) — ô chọn bảng chỉ còn ba.
  static const systemKinds = {'ap_refurb', 'ep_refurb', 'loose_tasks'};

  /// `ProjectAccessService::roleFromAttributes`: chủ, rồi vai ghi rõ, rồi
  /// `member` nếu có trong `member_ids`, còn lại null.
  String? roleOf(String? userId) {
    if (userId == null) return null;
    if (ownerId == userId) return 'owner';
    final role = memberRoles[userId];
    if (role != null) return role;

    return memberIds.contains(userId) ? 'member' : null;
  }

  /// `assertCanManage`: `manage.all` hoặc vai owner / manager. Kế hoạch cũ
  /// chưa có chủ KHÔNG mở cho mọi người (API `roleFromAttributes` trả null
  /// → 403), như `PlanPermissions` bên plans.
  bool canManage(String? userId, {required bool manageAll}) =>
      manageAll || const {'owner', 'manager'}.contains(roleOf(userId));

  /// `assertCanEditTasks`: chỉ vai `viewer` ghi rõ là chỉ xem.
  bool isViewer(String? userId) => roleOf(userId) == 'viewer';

  /// `member_ids` ∪ chủ.
  List<String> get memberIdsWithOwner => [
    ...memberIds,
    if (ownerId case final owner? when owner.isNotEmpty)
      if (!memberIds.contains(owner)) owner,
  ];
}
