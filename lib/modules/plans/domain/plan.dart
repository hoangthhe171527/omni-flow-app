import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../tasks/tasks_domain.dart';

/// Trạng thái ghi được của kế hoạch — đúng ba giá trị `UpdateProjectRequest`
/// nhận (`in:active,done,archived`).
enum PlanStatus {
  active,
  done,
  archived;

  /// Giá trị lạ rơi về [active]: một kế hoạch đọc không ra trạng thái vẫn
  /// phải hiện trên danh sách.
  static PlanStatus parse(String? raw) => switch (raw?.trim()) {
    'done' => done,
    'archived' => archived,
    _ => active,
  };
}

/// Vai của một người TRONG MỘT KẾ HOẠCH.
///
/// Khác với quyền toàn hệ thống (`tasks.read`, `tasks.projects.manage.all`):
/// một người có thể là quản đốc của dự án "Đàn cơ" mà chỉ là người xem ở
/// dự án "Đàn điện".
///
/// Bốn giá trị này do API định nghĩa — `member_roles` trong
/// `CreateProjectRequest.php` giới hạn đúng `owner|manager|member|viewer`.
/// Đây là chỗ duy nhất phía client được phép có enum vai, và nó hợp lệ vì
/// những vai này KHÔNG do tenant tự cấu hình như vai hệ thống.
enum PlanRole {
  owner,
  manager,
  member,
  viewer;

  /// Sửa được dự án: đổi nhóm việc, thêm người, gán việc.
  ///
  /// Khớp với `ProjectAccessService` phía API — nó cũng chỉ cho owner và
  /// manager. Đây là bản sao để giao diện biết trước; API vẫn kiểm lại.
  bool get canManagePlan => this == owner || this == manager;

  /// Giá trị lạ rơi về [viewer].
  ///
  /// Hướng ít quyền nhất: một client cũ đọc phải một vai mới không được tự
  /// cho mình thêm quyền. Chiều ngược lại — đoán rộng ra — là cách một người
  /// xem bỗng thấy nút xoá.
  static PlanRole parse(String? value) => switch (value?.trim()) {
    'owner' => owner,
    'manager' => manager,
    'member' => member,
    _ => viewer,
  };
}

/// Một cột trên bảng: một công đoạn của xưởng.
///
/// "Nhập xưởng", "Đang phục chế", "Chờ QC", "Hoàn thiện", "Đã giao". Mỗi màn
/// lướt ngang là một nhóm việc.
class PlanSection {
  const PlanSection({
    required this.id,
    required this.name,
    this.order,
    this.requiresChecklist = false,
    this.countsForKpi = false,
    this.progressBy,
    this.progressMin,
    this.progressMax,
    this.approval = false,
    this.visibleDays,
    this.extra = const {},
  });

  factory PlanSection.fromJson(Map<String, dynamic> json) => PlanSection(
    id: json.strOr('id', ''),
    name: json.strOr('name', 'Nhóm chưa đặt tên'),
    // null chứ không 0: "chưa đặt thứ tự" khác "đứng đầu", và phân biệt được
    // hai cái đó là điều giữ cho thứ tự API trả về không bị xáo lại.
    order: json['order'] is num ? (json['order'] as num).toInt() : null,
    requiresChecklist: json.flag('requires_checklist'),
    countsForKpi: json.flag('counts_for_kpi'),
    progressBy: SectionProgressBy.parse(json['progress_by']),
    progressMin: _intOrNull(json['progress_min']),
    progressMax: _intOrNull(json['progress_max']),
    approval: json.flag('approval'),
    visibleDays: _intOrNull(json['visible_days']),
    extra: {
      for (final e in json.entries)
        if (!_known.contains(e.key)) e.key: e.value,
    },
  );

  /// Khoá app đọc thành trường; mọi khoá khác đi vào [extra].
  static const _known = {
    'id',
    'name',
    'order',
    'requires_checklist',
    'counts_for_kpi',
    'progress_by',
    'progress_min',
    'progress_max',
    'approval',
    'visible_days',
  };

  /// Id của cột ảo "Đã giao" — chỉ có ở client (như web `DELIVERED_STAGE`),
  /// không phải nhóm việc của kế hoạch và không bao giờ gửi lên server.
  static const deliveredId = '__delivered';

  /// Cột ảo cuối bảng: việc tân trang mà cây đã giao khách (Kho nối Xưởng).
  static const delivered = PlanSection(id: deliveredId, name: 'Đã giao');

  /// Cột ảo: không đổi tên, không xoá, không thả thẻ vào, không tạo việc.
  bool get isDelivered => id == deliveredId;

  final String id;
  final String name;
  final int? order;

  /// Cổng: vào nhóm này thì mọi việc con phải xong trước (§B3).
  ///
  /// App không tự đặt cờ này ở đâu ngoài lúc tạo dự án, nhưng nó PHẢI đọc
  /// được: `PUT /projects/{id}` thay cả mảng `sections`, nên sửa tên một nhóm
  /// mà không mang cờ theo là xoá sạch cổng QC của cả dự án — im lặng.
  final bool requiresChecklist;

  /// Nhóm này là ĐÍCH đếm KPI tháng (§B4). Mất nó thì thẻ KPI về 0 và trông
  /// hệt như một tháng chưa ai làm được gì.
  final bool countsForKpi;

  /// Bảng theo tiến độ (15/12/2026): việc tự vào nhóm khi số / % việc con đã
  /// xong nằm trong [progressMin]–[progressMax], hoặc khi xong hết (`all`).
  final SectionProgressBy? progressBy;
  final int? progressMin;
  final int? progressMax;

  /// Nhóm duyệt: việc vào khi quản lý bấm Xác nhận (đích KPI của Đàn cơ).
  final bool approval;

  /// Nhóm duyệt chỉ hiện việc xác nhận trong ngần này ngày gần nhất.
  final int? visibleDays;

  /// Khoá server mà app chưa biết (vd `ap_role`). `PUT /projects` THAY cả
  /// mảng nhóm: ghi lại mà bỏ khoá nào là xoá khoá đó — im lặng. Nên mọi khoá
  /// lạ đi theo nhóm, nguyên vẹn, trong [toJson].
  final Map<String, dynamic> extra;

  /// Nhóm gửi lên `PUT /projects` ở vị trí [order]: đủ mọi khoá đã đọc.
  Map<String, dynamic> toJson(int order) => {
    ...extra,
    'id': id,
    'name': name,
    'order': order,
    if (requiresChecklist) 'requires_checklist': true,
    if (countsForKpi) 'counts_for_kpi': true,
    if (progressBy != null) 'progress_by': progressBy!.name,
    'progress_min': ?progressMin,
    'progress_max': ?progressMax,
    if (approval) 'approval': true,
    'visible_days': ?visibleDays,
  };

  /// Bản sao đổi tên / cổng / KPI — giữ nguyên luật tiến độ và khoá lạ.
  PlanSection copyWith({
    String? id,
    String? name,
    int? order,
    bool? requiresChecklist,
    bool? countsForKpi,
  }) => PlanSection(
    id: id ?? this.id,
    name: name ?? this.name,
    order: order ?? this.order,
    requiresChecklist: requiresChecklist ?? this.requiresChecklist,
    countsForKpi: countsForKpi ?? this.countsForKpi,
    progressBy: progressBy,
    progressMin: progressMin,
    progressMax: progressMax,
    approval: approval,
    visibleDays: visibleDays,
    extra: extra,
  );
}

/// Cách nhóm nhận việc theo việc con đã xong (`progress_by`).
enum SectionProgressBy {
  count,
  percent,
  all;

  static SectionProgressBy? parse(Object? v) => switch (v) {
    'count' => count,
    'percent' => percent,
    'all' => all,
    _ => null,
  };
}

/// Kiểu bảng của kế hoạch (`board_mode`): tự do (kéo tay) hay theo tiến độ.
enum BoardMode {
  free,
  progress;

  static BoardMode? parse(Object? v) => switch (v) {
    'free' => free,
    'progress' => progress,
    _ => null,
  };
}

int? _intOrNull(Object? v) => v is num ? v.toInt() : null;

/// Một trạng thái công việc riêng của dự án (`statuses[]` của
/// `UpdateProjectRequest`: id ≤64, tên ≤64, màu hex ≤32, thứ tự).
///
/// Dự án chưa khai trạng thái nào dùng bộ mặc định [defaults] — đúng
/// `DEFAULT_STATUSES` của web (`task-shared.tsx`). "Hoàn thành" (`done`) là
/// trạng thái kết thúc: không xoá được.
class PlanTaskStatus {
  const PlanTaskStatus({
    required this.id,
    required this.name,
    required this.color,
    this.order,
  });

  factory PlanTaskStatus.fromJson(Map<String, dynamic> json) => PlanTaskStatus(
    id: json.strOr('id', ''),
    name: json.strOr('name', ''),
    color: json.strOr('color', customDefaultColor),
    order: json['order'] is num ? (json['order'] as num).toInt() : null,
  );

  /// Id trạng thái kết thúc — không xoá được (web `disabled={s.id === "done"}`).
  static const doneId = 'done';

  /// Màu trạng thái mới (web `PROJECT_STATUS_HEX.customDefault`). Dữ liệu
  /// API (chuỗi hex), không phải màu giao diện.
  static const customDefaultColor = '#8b5cf6';

  /// Bộ mặc định khi dự án chưa khai (`buildDefaultStatuses` của web).
  static const defaults = [
    PlanTaskStatus(id: 'todo', name: 'Cần làm', color: '#64748b', order: 0),
    PlanTaskStatus(id: 'doing', name: 'Đang làm', color: '#3b82f6', order: 1),
    PlanTaskStatus(
      id: 'waiting',
      name: 'Chờ phản hồi',
      color: '#f59e0b',
      order: 2,
    ),
    PlanTaskStatus(id: doneId, name: 'Hoàn thành', color: '#10b981', order: 3),
  ];

  final String id;
  final String name;
  final String color;
  final int? order;

  bool get isDone => id == doneId;

  PlanTaskStatus copyWith({String? name, String? color, int? order}) =>
      PlanTaskStatus(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        order: order ?? this.order,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'order': ?order,
  };
}

/// Một dự án — `project` phía API.
///
/// Với xưởng piano: "Đàn cơ" hoặc "Đàn điện". Bên trong là các nhóm việc
/// (công đoạn), và trong mỗi nhóm là các công việc (mỗi công việc là MỘT CÂY
/// ĐÀN).
class Plan {
  const Plan({
    required this.id,
    required this.name,
    this.description,
    this.color,
    this.cover,
    this.status = 'active',
    this.teamId,
    this.teamName,
    this.ownerId,
    this.sections = const [],
    this.memberIds = const [],
    this.memberRoles = const {},
    this.customFields = const [],
    this.startDate,
    this.endDate,
    this.taskCount = 0,
    this.doneCount = 0,
    this.overdueCount = 0,
    this.isFavorite,
    this.defaultPoints = 0,
    this.kind,
    this.isTemplate = false,
    this.statuses = const [],
    this.boardMode,
  });

  /// Loại kế hoạch hệ thống — có mục riêng ở menu Công việc nên không hiện ở
  /// trang Dự án (web `SYSTEM_PROJECT_KINDS`).
  static const systemKinds = {'ap_refurb', 'ep_refurb', 'loose_tasks'};

  factory Plan.fromJson(Map<String, dynamic> json) {
    final sections = json
        .mapList('sections')
        .map(PlanSection.fromJson)
        .toList();
    final stats = json.child('stats');

    // Chỉ sắp lại khi MỌI nhóm đều có order. Thiếu dù một cái thì API đã sắp
    // sẵn rồi, và tự sắp lại là bịa ra một thứ tự mà xưởng không hề chọn.
    if (sections.isNotEmpty && sections.every((s) => s.order != null)) {
      sections.sort((a, b) => a.order!.compareTo(b.order!));
    }

    return Plan(
      id: json.strOr('id', ''),
      name: json.strOr('name', 'Kế hoạch chưa đặt tên'),
      description: json.str('description'),
      color: json.str('color'),
      status: json.strOr('status', 'active'),
      // null với mọi dự án tạo trước tầng Team — tức là gần như tất cả
      // những gì đang có trong cơ sở dữ liệu hôm nay.
      cover: json.str('cover'),
      teamId: json.str('team_id'),
      teamName: json.str('team_name'),
      ownerId: json.str('owner_id'),
      sections: sections,
      memberIds: json.strList('member_ids'),
      memberRoles: json
          .child('member_roles')
          .map((userId, role) => MapEntry(userId, PlanRole.parse('$role'))),
      customFields: json
          .mapList('custom_fields')
          .map(CustomFieldDef.fromJson)
          .toList(),
      startDate: DateUtilsX.parse(json['start_date']),
      endDate: DateUtilsX.parse(json['end_date']),
      // API gói ba con số này trong `stats`, không rải phẳng ra ngoài — xem
      // `MongoProjectRepository::attachStats()`. Bản đầu của file này đoán
      // `tasks_count`/`done_count`/`overdue_count` và mọi dự án hiện "Chưa
      // có việc nào" dù có 5 cây đàn. Đúng cái bẫy đã bắt `assignee=me`:
      // một cái tên đoán ra không báo lỗi, nó chỉ trả về 0 mãi mãi.
      taskCount: stats.intOr('total'),
      doneCount: stats.intOr('done'),
      overdueCount: stats.intOr('overdue'),
      // API Nhóm 2 gửi `is_favorite` (bool theo người xem) trên MỌI phản hồi
      // kế hoạch; API cũ không có khoá → null = ẩn sao và mục Yêu thích.
      isFavorite: json['is_favorite'] is bool
          ? json['is_favorite'] as bool
          : null,
      // KPI điểm (R4): API luôn gửi khoá (`ProjectDTO`), kế hoạch cũ = 0.
      defaultPoints: json.intOr('default_points'),
      kind: json.str('kind'),
      isTemplate: json.flag('is_template'),
      statuses: json.mapList('statuses').map(PlanTaskStatus.fromJson).toList(),
      boardMode: BoardMode.parse(json['board_mode']),
    );
  }

  /// Kiểu bảng (`board_mode`); null = API cũ / chưa đặt (coi như tự do).
  final BoardMode? boardMode;

  /// `kind` của kế hoạch hệ thống (`ap_refurb`…); null với dự án thường.
  final String? kind;

  /// Mẫu dự án (`is_template`, phân đoạn Mẫu).
  final bool isTemplate;

  /// Trạng thái công việc riêng (`statuses[]`); rỗng = dùng
  /// [PlanTaskStatus.defaults].
  final List<PlanTaskStatus> statuses;

  /// Kế hoạch hệ thống (Đàn cơ, Đàn điện, Việc lẻ).
  bool get isSystem => kind != null && systemKinds.contains(kind);

  /// Trạng thái hiệu lực: của dự án, hoặc bộ mặc định.
  List<PlanTaskStatus> get effectiveStatuses =>
      statuses.isEmpty ? PlanTaskStatus.defaults : statuses;

  final String id;
  final String name;
  final String? description;
  final String? color;

  /// Tên gradient cũ (`teal-1`) hoặc URL ảnh do `/projects/{id}/cover` sinh.
  ///
  /// Null với dự án chưa chọn ảnh. Token màu cũ (`teal-1`…) vẫn có thể xuất
  /// hiện trong dữ liệu lịch sử; tầng hiển thị phải coi chúng như null và dùng
  /// màu surface của theme, không cố tải như URL.
  final String? cover;

  final String status;
  final String? teamId;

  /// Tên tổ, do API giải sẵn.
  ///
  /// Đây là mảnh chữa tận gốc cho một lỗi im lặng: `team_id` từng được app tra
  /// trong `GET /teams` còn web tra trong `GET /org-units` — hai bảng khác
  /// nhau — nên mỗi dự án tạo ở bên này hiện "chưa xếp nhóm" ở bên kia. Chừng
  /// nào client còn phải tự tra id ra tên thì còn chỗ để tra nhầm bảng.
  ///
  /// null nghĩa là dự án thật sự chưa xếp tổ, hoặc tổ đã bị xoá. Hai chuyện
  /// khác nhau với cơ sở dữ liệu, cùng một câu trả lời với người dùng.
  final String? teamName;
  final String? ownerId;

  final List<PlanSection> sections;
  final List<String> memberIds;
  final Map<String, PlanRole> memberRoles;

  /// Định nghĩa trường tuỳ chỉnh (`custom_fields[]`). `PUT /projects/{id}`
  /// THAY cả mảng, nên sửa một trường là gửi lại đủ mảng.
  final List<CustomFieldDef> customFields;
  final DateTime? startDate;
  final DateTime? endDate;

  final int taskCount;
  final int doneCount;
  final int overdueCount;

  /// Kế hoạch tôi đã đánh dấu yêu thích; null = phản hồi không có khoá. Có
  /// vẽ sao hay không do khả năng `projects.favorite` của phiên quyết
  /// (`ApiCapability`), không do khoá này.
  final bool? isFavorite;

  /// Điểm KPI mặc định mỗi việc (`default_points`); 0 = không dùng điểm.
  final int defaultPoints;

  /// Vai của một người trong dự án này. Không có tên trong bảng thì là
  /// người xem — cùng lý do với [PlanRole.parse]. Có trong `member_ids` mà
  /// không có vai riêng là `member`, như API (`ProjectAccessService::
  /// roleFromAttributes`, CV-I14).
  PlanRole roleOf(String userId) => ownerId == userId
      ? PlanRole.owner
      : memberRoles[userId] ??
            (memberIds.contains(userId) ? PlanRole.member : PlanRole.viewer);

  /// Mang vai người xem GHI RÕ trong `member_roles` — đúng
  /// `ProjectAccessService::assertCanEditTasks`: chỉ vai `viewer` bị chặn;
  /// chủ và người ngoài danh sách thành viên vẫn ghi được việc.
  bool isTaskViewer(String? userId) =>
      userId != null &&
      ownerId != userId &&
      memberRoles[userId] == PlanRole.viewer;

  /// 0.0–1.0, và 0 chứ không phải NaN khi chưa có việc nào.
  double get progress => taskCount == 0 ? 0 : doneCount / taskCount;

  bool get isArchived => status == 'archived';

  PlanStatus get planStatus => PlanStatus.parse(status);

  /// Bản sao có sửa vài trường. Viết tay, nên `plans_api_viec_moi_contract_test`
  /// so TỪNG trường — quên một trường là mất nó sau lần cập nhật lạc quan đầu
  /// tiên, đúng như `Task.copyWith` từng làm rơi `planSections`.
  Plan copyWith({
    String? name,
    String? description,
    String? color,
    String? cover,
    String? status,
    String? teamId,
    String? teamName,
    String? ownerId,
    List<PlanSection>? sections,
    List<String>? memberIds,
    Map<String, PlanRole>? memberRoles,
    List<CustomFieldDef>? customFields,
    bool? isFavorite,
  }) => Plan(
    id: id,
    name: name ?? this.name,
    description: description ?? this.description,
    color: color ?? this.color,
    cover: cover ?? this.cover,
    status: status ?? this.status,
    teamId: teamId ?? this.teamId,
    teamName: teamName ?? this.teamName,
    ownerId: ownerId ?? this.ownerId,
    sections: sections ?? this.sections,
    memberIds: memberIds ?? this.memberIds,
    memberRoles: memberRoles ?? this.memberRoles,
    customFields: customFields ?? this.customFields,
    startDate: startDate,
    endDate: endDate,
    taskCount: taskCount,
    doneCount: doneCount,
    overdueCount: overdueCount,
    isFavorite: isFavorite ?? this.isFavorite,
    defaultPoints: defaultPoints,
    kind: kind,
    isTemplate: isTemplate,
    statuses: statuses,
    boardMode: boardMode,
  );
}
