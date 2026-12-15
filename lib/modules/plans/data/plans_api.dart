import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/json.dart';
import '../../../design/tokens/omni_covers.dart';
import '../../tasks/tasks_domain.dart';
import '../domain/board_unit.dart';
import '../domain/plan.dart';
import '../domain/feed_entry.dart';
import '../domain/trashed_item.dart';
import '../domain/workshop_kpi.dart';
import '../domain/team.dart';

/// Dòng việc của xưởng, kèm câu trả lời cho "đã thấy hết chưa".
typedef WorkshopFeed = ({List<FeedEntry> entries, bool truncated});

/// Những loại dòng màn Dòng việc cần.
///
/// `attachment_added` có mặt dù màn hình KHÔNG vẽ nó thành một loại riêng:
/// server gộp ảnh vào chính dòng việc xong (`FeedPhotoMerge`), và nó cần những
/// dòng ảnh đó để gộp. Gỡ khỏi danh sách này thì ảnh biến mất khỏi dòng việc —
/// không lỗi, không log, chỉ là những tấm ảnh không bao giờ hiện.
const kFeedCompletionTypes = <String>[
  'subtask_completed',
  'piano_done',
  'attachment_added',
];

/// Đọc cây Team → Dự án → Công việc.
///
/// Ba trong bốn tầng đã có sẵn ở API từ lâu — `projects` mang `sections` và
/// `member_roles`, `tasks` mang `section_id`. App chỉ chưa từng hỏi tới.
class PlansApi {
  PlansApi(this._client);

  static const _tasks = '/tasks';

  final ApiClient _client;

  static const _maxPages = 50;

  /// Mọi team, tuỳ chọn lọc theo tên ([search], LIKE ở server —
  /// `TeamController@index`). Rỗng thì không gửi khoá.
  Future<List<Team>> teams({String? search}) async {
    final query = search?.trim() ?? '';
    final all = <Team>[];
    var page = 1;
    while (page <= _maxPages) {
      final response = await _client.get(
        '/teams',
        query: {
          if (query.isNotEmpty) 'search': query,
          'page': page,
          'per_page': AppConfig.maxPerPage,
        },
      );
      all.addAll(response.list.map(Team.fromJson));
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

  /// Dự án, tuỳ chọn lọc theo team.
  ///
  /// Bỏ trống [teamId] thì trả về TẤT CẢ, kể cả dự án chưa thuộc team nào —
  /// mọi dự án tạo trước tầng Team đều vậy, và giấu chúng đi nghĩa là công
  /// việc đang chạy biến mất khỏi app.
  ///
  /// [search] lọc theo tên ở server (`ProjectController@index`); rỗng thì
  /// không gửi khoá.
  Future<List<Plan>> plans({String? teamId, String? search}) async {
    final query = search?.trim() ?? '';
    final all = <Plan>[];
    var page = 1;
    while (page <= _maxPages) {
      final response = await _client.get(
        '/projects',
        query: {
          if (teamId != null && teamId.isNotEmpty) 'team_id': teamId,
          if (query.isNotEmpty) 'search': query,
          'page': page,
          'per_page': AppConfig.maxPerPage,
        },
      );
      all.addAll(response.list.map(Plan.fromJson));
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

  /// Mẫu dự án (`GET /projects?templates=1`, phân đoạn Mẫu). Danh sách mặc
  /// định của [plans] KHÔNG có mẫu (API lọc `is_template`).
  Future<List<Plan>> templates() async {
    final all = <Plan>[];
    var page = 1;
    while (page <= _maxPages) {
      final response = await _client.get(
        '/projects',
        query: {'templates': 1, 'page': page, 'per_page': AppConfig.maxPerPage},
      );
      all.addAll(response.list.map(Plan.fromJson));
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

  Future<Team> createTeam({
    required String name,
    String? description,
    Set<String> memberIds = const {},
  }) async {
    final response = await _client.post(
      '/teams',
      body: {
        'name': name,
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
        // Không gửi một mảng RỖNG: "không chọn ai" và "chọn xong rồi bỏ hết"
        // là hai chuyện khác nhau với một API dùng `array_key_exists`.
        if (memberIds.isNotEmpty) 'member_ids': memberIds.toList(),
      },
    );

    return Team.fromJson(response.object);
  }

  /// Đổi tên team trên cùng thực thể tổ chức mà web đang dùng.
  ///
  /// API: `PUT /teams/{id}` — route yêu cầu đồng thời `tasks.write` và
  /// `organization.org_units.update`; phản hồi là team đã cập nhật.
  Future<Team> updateTeam(String teamId, {required String name}) async {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Tên team không được để trống');
    }

    final response = await _client.put(
      '/teams/${pathSegment(teamId)}',
      body: {'name': clean},
    );

    return Team.fromJson(response.object);
  }

  /// Xoá một team rỗng.
  ///
  /// Server trả 409 nếu team còn dự án, kể cả dự án đang ở thùng rác. Không
  /// xoá dây chuyền ở client: một lần dọn team không được làm biến mất cả xưởng.
  Future<void> deleteTeam(String teamId) async {
    await _client.delete('/teams/${pathSegment(teamId)}');
  }

  /// Tạo một dự án, kèm các nhóm việc của nó.
  ///
  /// Nhóm việc đi cùng lúc tạo chứ không thêm sau: một dự án không có công
  /// đoạn nào là một bảng chỉ có một cột, và người tạo sẽ phải quay lại làm
  /// nốt việc mà lẽ ra form đã hỏi xong.
  Future<Plan> createPlan({
    required String name,
    String? teamId,
    List<String> sectionNames = const [],
    Set<String> gatedSectionNames = const {},
    String? cover,
  }) async {
    final response = await _client.post(
      '/projects',
      body: {
        'name': name,
        if (teamId != null && teamId.isNotEmpty) 'team_id': teamId,
        // TÊN nền, không phải URL — client dịch nó thành gradient.
        if (cover != null && cover.isNotEmpty) 'cover': cover,
        if (sectionNames.isNotEmpty)
          'sections': [
            for (var i = 0; i < sectionNames.length; i++)
              // Id do client sinh, và API nhận nguyên: `section_id` trên công
              // việc trỏ vào chính những id này, nên chúng phải ổn định trong
              // suốt vòng đời dự án.
              {
                'id': 's${i + 1}',
                'name': sectionNames[i],
                'order': i,
                // Cổng QC là DỮ LIỆU trên từng công đoạn, không phải một vị
                // trí API suy ra. Gửi cờ chỉ khi bật: một `false` tường minh
                // trên mọi công đoạn làm tài liệu to ra mà không nói gì thêm.
                if (gatedSectionNames.contains(sectionNames[i]))
                  'requires_checklist': true,
              },
          ],
      },
    );

    return Plan.fromJson(response.object);
  }

  /// Xoá mềm dự án; server xoá mềm các công việc thuộc dự án cùng lượt.
  Future<void> deletePlan(String planId) async {
    await _client.delete('/projects/${pathSegment(planId)}');
  }

  /// Đặt lại danh sách nhóm việc của một dự án đã có.
  ///
  /// Nhóm việc trước đây chỉ khai được LÚC TẠO, nên một cái tên gõ nhầm hay
  /// một quy trình đổi đi là phải tạo lại cả dự án — mà công việc thì đã
  /// nằm trong đó rồi.
  ///
  /// Id GIỮ NGUYÊN với nhóm đã có: `section_id` trên từng công việc trỏ vào
  /// chính những id này. Sinh id mới cho một nhóm chỉ đổi tên là làm mọi công
  /// việc trong đó rơi về cột đầu.
  ///
  /// Nhóm mới nhận id chưa từng dùng trong dự án này — không dùng lại id
  /// của nhóm vừa xoá, vì công việc cũ vẫn đang trỏ vào đó.
  Future<Plan> updateSections(String planId, List<PlanSection> sections) async {
    final response = await _client.put(
      '/projects/${pathSegment(planId)}',
      body: {
        // Đủ mọi khoá của nhóm (luật tiến độ, nhóm duyệt, khoá server lạ):
        // API THAY cả mảng, bỏ khoá nào là xoá khoá đó.
        'sections': [
          for (var i = 0; i < sections.length; i++) sections[i].toJson(i),
        ],
      },
    );

    return Plan.fromJson(response.object);
  }

  /// Cài đặt bảng theo tiến độ (Đàn cơ, 15/12/2026): kiểu bảng + cả mảng nhóm
  /// + nền trong MỘT lượt `PUT` — API dời việc sang nhóm khớp ngay khi lưu.
  ///
  /// [cover]: null = không đổi; [BoardCover.clear] = về nền mặc định (gửi
  /// `cover: null`); còn lại là tên nền (`teal-1`…). Ảnh tải lên đi riêng qua
  /// [PlanCoverApi] trước lượt này.
  Future<Plan> updateBoard(
    String planId, {
    required BoardMode boardMode,
    required List<PlanSection> sections,
    BoardCover? cover,
  }) async {
    final response = await _client.put(
      '/projects/${pathSegment(planId)}',
      body: {
        'board_mode': boardMode.name,
        'sections': [
          for (var i = 0; i < sections.length; i++) sections[i].toJson(i),
        ],
        if (cover != null) 'cover': cover.name,
      },
    );

    return Plan.fromJson(response.object);
  }

  /// Sửa kế hoạch: CHỈ những khoá [patch] đã đặt.
  ///
  /// Server coi khoá gửi kèm null là XOÁ trường (`UpdateProjectDTO::$provided`),
  /// nên gửi cả bản ghi là mời xoá nhầm — xem [PlanPatch.toJson].
  Future<Plan> updatePlan(String planId, PlanPatch patch) async {
    final response = await _client.put(
      '/projects/${pathSegment(planId)}',
      body: patch.toJson(),
    );

    return Plan.fromJson(response.object);
  }

  /// Sao chép kế hoạch (`POST /projects/{id}/copy`, `CopyProjectRequest`).
  ///
  /// `copy_tasks` và `as_template` luôn gửi tường minh. [startDate] chỉ gửi
  /// khi có, dạng `YYYY-MM-DD` (luật `date`).
  Future<Plan> copyPlan(
    String planId, {
    String? name,
    bool copyTasks = true,
    bool asTemplate = false,
    DateTime? startDate,
  }) async {
    final response = await _client.post(
      '/projects/${pathSegment(planId)}/copy',
      body: {
        // Không tên: server tự đặt (như web "Nhân bản dự án" / "Lưu thành mẫu").
        'name': ?name,
        'copy_tasks': copyTasks,
        'as_template': asTemplate,
        if (startDate != null)
          'start_date':
              '${startDate.year.toString().padLeft(4, '0')}-'
              '${startDate.month.toString().padLeft(2, '0')}-'
              '${startDate.day.toString().padLeft(2, '0')}',
      },
    );

    return Plan.fromJson(response.object);
  }

  /// Đánh dấu / bỏ yêu thích (`POST|DELETE /projects/{id}/favorite`, sở thích
  /// riêng, chỉ cần `tasks.read`). Trả `data.is_favorite` của server.
  Future<bool> setFavorite(String planId, bool favorite) async {
    final path = '/projects/${pathSegment(planId)}/favorite';
    final response = favorite
        ? await _client.post(path)
        : await _client.delete(path);

    return response.object['is_favorite'] == true;
  }

  /// Chuyển chủ kế hoạch (`POST /projects/{id}/transfer-owner`). Chỉ chủ hiện
  /// tại hoặc `tasks.projects.manage.all` (người khác 403); chủ mới phải là
  /// thành viên đang làm (422 `errors.owner_id`).
  ///
  /// [previousOwnerRole] null thì KHÔNG gửi khoá: server cho chủ cũ làm
  /// `manager`. Server chỉ nhận `manager|member|viewer`.
  Future<Plan> transferOwner(
    String planId, {
    required String ownerId,
    PlanRole? previousOwnerRole,
  }) {
    assert(
      previousOwnerRole != PlanRole.owner,
      'previous_owner_role chỉ nhận manager, member hoặc viewer',
    );

    return _client
        .post(
          '/projects/${pathSegment(planId)}/transfer-owner',
          body: {
            'owner_id': ownerId,
            'previous_owner_role': ?previousOwnerRole?.name,
          },
        )
        .then((response) => Plan.fromJson(response.object));
  }

  /// "Tháng này xong bao nhiêu cây, còn bao xa tới mốc thưởng."
  ///
  /// Bỏ trống [planId] thì tính trên toàn bộ tenant — đúng cách xưởng đếm,
  /// vì thưởng theo TEAM chứ không theo từng dự án (§1 tài liệu xưởng).
  /// [month] là ngày bất kỳ trong tháng cần xem; bỏ trống là tháng đang chạy.
  ///
  /// Gửi dạng `YYYY-MM-01` chứ không gửi cả ngày giờ: server tự lấy đầu tháng
  /// theo giờ xưởng, và một chuỗi mang giờ UTC của máy người dùng có thể rơi
  /// sang tháng bên cạnh — 2026-10-01T00:00 giờ Việt Nam là 2026-09-30 theo
  /// UTC, và cả thẻ KPI sẽ trả lời cho tháng trước.
  Future<WorkshopKpi> kpi({String? planId, DateTime? month}) async {
    final response = await _client.get(
      '$_tasks/kpi',
      query: {
        if (planId != null && planId.isNotEmpty) 'project_id': planId,
        if (month != null)
          'month':
              '${month.year.toString().padLeft(4, '0')}-'
              '${month.month.toString().padLeft(2, '0')}-01',
      },
    );

    return WorkshopKpi.fromJson(response.object);
  }

  /// Dòng thời gian của cả xưởng, mới nhất trước.
  ///
  /// [days] là số ngày ngược về trước; server cắt theo NGÀY LỊCH giờ xưởng.
  /// [types] rỗng nghĩa là xin MỌI loại — không gửi khoá `types` trong trường
  /// hợp đó, vì một `types=` rỗng ở phía server là một bộ lọc không khớp gì.
  Future<WorkshopFeed> feed({
    List<String> types = const [],
    int days = 7,
    int limit = 30,
  }) async {
    final since = DateTime.now().subtract(Duration(days: days));

    // `$_tasks/feed`, không phải `/feed`. Bản đầu viết thiếu tiền tố và gọi
    // vào `/api/v1/feed` — một đường dẫn không tồn tại. Test hợp đồng không
    // bắt được vì nó đọc bản ghi từ FILE: nó kiểm hình dạng phản hồi, không
    // kiểm địa chỉ đã gửi đi. Xem `plans_api_paths_test.dart`.
    final response = await _client.get(
      '$_tasks/feed',
      query: {
        'limit': limit,
        if (types.isNotEmpty) 'types': types.join(','),
        'since':
            '${since.year.toString().padLeft(4, '0')}-'
            '${since.month.toString().padLeft(2, '0')}-'
            '${since.day.toString().padLeft(2, '0')}',
      },
    );

    return (
      entries: response.list.map(FeedEntry.fromJson).toList(),
      // Server nạp tối đa 200 việc cho cửa sổ này. Chạm trần nghĩa là những
      // cây đàn cũ nhất KHÔNG có mặt — và một dòng thời gian thiếu thì người
      // đọc không nhìn ra được là nó thiếu. Mang cờ về để màn hình nói ra.
      truncated: response.raw['truncated'] == true,
    );
  }

  Future<Plan> plan(String id) async {
    final response = await _client.get('/projects/${pathSegment(id)}');

    return Plan.fromJson(response.object);
  }

  /// Kế hoạch hệ thống Đàn cơ (`GET /tasks/ap/project`, `tasks.read`): server
  /// lấy hoặc tạo, trả bản ghi thô — app chỉ cần id rồi nạp như kế hoạch
  /// thường (`GET /projects/{id}` mang `stats`).
  Future<String> acousticPlanId() async {
    final response = await _client.get('$_tasks/ap/project');
    return response.object.strOr('id', '');
  }

  /// Thùng rác công việc của một kế hoạch (`GET /tasks/trashed?project_id`).
  Future<List<TrashedItem>> trashedTasks({String? planId}) async {
    final response = await _client.get(
      '$_tasks/trashed',
      query: {
        if (planId != null && planId.isNotEmpty) 'project_id': planId,
        'per_page': AppConfig.maxPerPage,
      },
    );
    return response.list.map(TrashedItem.task).toList();
  }

  /// Khôi phục việc (`POST /tasks/{id}/restore`): về đúng nhóm việc cũ. Chỉ
  /// chủ / quản lý kế hoạch hoặc người tạo (API `RestoreTask`, 403).
  Future<void> restoreTask(String taskId) async {
    await _client.post('$_tasks/${pathSegment(taskId)}/restore');
  }

  /// Thùng rác dự án (`GET /projects/trashed`).
  Future<List<TrashedItem>> trashedPlans() async {
    final response = await _client.get(
      '/projects/trashed',
      query: {'per_page': AppConfig.maxPerPage},
    );
    return response.list.map(TrashedItem.plan).toList();
  }

  /// Khôi phục dự án (`POST /projects/{id}/restore`), kèm công việc của nó.
  Future<void> restorePlan(String planId) async {
    await _client.post('/projects/${pathSegment(planId)}/restore');
  }

  /// Tìm cây trong kho cho "Thêm việc · Chọn đàn": `GET /kho/units?tab=all`
  /// (Kho mới, cần `kho.read`) — `all` = mọi cây còn trong kho. Kho cũ
  /// `/inventory/units` đã gỡ ngày 03/12/2026.
  Future<List<BoardUnit>> searchUnits(String q, {int limit = 20}) async {
    final response = await _client.get(
      '/kho/units',
      query: {'tab': 'all', 'q': q, 'per_page': limit},
    );
    return response.list.map(BoardUnit.fromJson).toList();
  }

  /// `POST /tasks/from-units` — mỗi cây một việc trong nhóm [sectionId] của
  /// kế hoạch. Cây đang có việc tân trang mở bị bỏ qua (`meta.skipped`).
  Future<UnitTasksResult> tasksFromUnits({
    required String planId,
    required List<String> unitIds,
    String? sectionId,
  }) async {
    final response = await _client.post(
      '/tasks/from-units',
      body: {
        'project_id': planId,
        'unit_ids': unitIds,
        if (sectionId != null && sectionId.isNotEmpty) 'section_id': sectionId,
      },
    );
    final meta = response.raw['meta'];
    final m = meta is Map
        ? meta.cast<String, dynamic>()
        : const <String, dynamic>{};
    return (
      created: m['created'] == null ? response.list.length : m.intOr('created'),
      skipped: m.strList('skipped'),
    );
  }

  /// Công việc trong một dự án, theo thứ tự bảng.
  ///
  /// Lọc theo `project_id` cũng chính là thứ làm API sắp theo `order` rồi
  /// `created_at` thay vì theo ngày tạo giảm dần — xem nhánh trong
  /// `MongoTaskRepository::paginate()`. Thứ tự đó LÀ thứ tự xưởng đã xếp, nên
  /// đừng sắp lại phía client.
  Future<Paged<Task>> tasksInPlan(
    String planId, {
    int page = 1,
    int perPage = AppConfig.defaultPerPage,
    String archived = 'active',
  }) async {
    final response = await _client.get(
      '/tasks',
      query: {
        'project_id': planId,
        // `active` là mặc định của server: không gửi khoá (Bộ lọc › Lưu trữ).
        if (archived != 'active') 'archived': archived,
        'page': page,
        'per_page': perPage,
        // Tường minh, dù lọc theo project_id đã ngầm cho ra thứ tự này. Một
        // hợp đồng ngầm là thứ đã hỏng một lần rồi: `assignee=me` từng được
        // ghi trong comment là "resolved server-side" cho một hành vi chưa
        // bao giờ tồn tại.
        'sort': 'queue',
      },
    );

    return Paged(
      items: response.list.map(Task.fromJson).toList(),
      pagination: response.pagination ?? const ApiPagination.empty(),
    );
  }
}

/// Nền đổi trong Cài đặt bảng: tên nền, hoặc [clear] (về nền mặc định).
class BoardCover {
  const BoardCover.named(String this.name);
  const BoardCover._clear() : name = null;

  static const clear = BoardCover._clear();

  /// Tên nền (`teal-1`…); null = xoá nền.
  final String? name;
}

/// Một lượt sửa kế hoạch: chỉ những trường được đặt (khác null) đi lên.
///
/// Khoá theo `UpdateProjectRequest`. Muốn XOÁ mô tả thì đặt chuỗi rỗng: Laravel
/// đổi nó thành null, và vì khoá có gửi nên server xoá trường đó.
///
/// [members] gộp `member_ids` và `member_roles` vào một chỗ: hai khoá ấy phải
/// đi cùng nhau — gửi danh sách người mà thiếu vai (hoặc ngược lại) là để
/// server giữ một nửa cũ, một nửa mới.
class PlanPatch {
  PlanPatch({
    this.name,
    this.description,
    this.cover,
    this.color,
    this.teamId,
    this.clearTeam = false,
    this.status,
    this.members,
    this.customFields,
    this.defaultPoints,
    this.statuses,
  }) : assert(
         cover == null || OmniCovers.names.contains(cover),
         'cover JSON phải là một tên trong OmniCovers.names, nhận "$cover"',
       ),
       assert(
         !(clearTeam && teamId != null),
         'teamId và clearTeam loại trừ nhau',
       );

  final String? name;
  final String? description;

  /// Token nền cũ (`teal-1`…). Ảnh mới PHẢI đi qua [PlanCoverApi]; API JSON
  /// chỉ nhận tối đa 32 ký tự và cố ý không nhận URL do client tự dựng.
  final String? cover;
  final String? color;
  final String? teamId;

  /// Đưa kế hoạch ra khỏi team ("Không team"): gửi `team_id: null`. Không
  /// gộp vào [teamId] vì null ở đó nghĩa là "không đổi".
  final bool clearTeam;
  final PlanStatus? status;

  /// Người trong kế hoạch và vai của họ: khoá = id người.
  final Map<String, PlanRole>? members;

  /// Cả mảng định nghĩa trường tuỳ chỉnh — server thay cả mảng.
  final List<CustomFieldDef>? customFields;

  /// Điểm KPI mặc định mỗi việc (`default_points`, 0–100.000; 0 = không dùng
  /// điểm). Chỉ chủ / quản lý kế hoạch.
  final int? defaultPoints;

  /// Cả mảng trạng thái công việc của dự án (`statuses[]`) — server thay cả
  /// mảng; thứ tự gửi = thứ tự hiện.
  final List<PlanTaskStatus>? statuses;

  bool get isEmpty => toJson().isEmpty;

  Map<String, dynamic> toJson() => {
    if (name != null) 'name': name,
    if (description != null) 'description': description,
    if (cover != null) 'cover': cover,
    if (color != null) 'color': color,
    if (teamId != null) 'team_id': teamId,
    if (clearTeam) 'team_id': null,
    if (status != null) 'status': status!.name,
    if (members != null) ...{
      'member_ids': members!.keys.toList(),
      'member_roles': {
        for (final entry in members!.entries) entry.key: entry.value.name,
      },
    },
    if (customFields != null)
      'custom_fields': [for (final field in customFields!) field.toJson()],
    'default_points': ?defaultPoints,
    if (statuses != null)
      'statuses': [
        for (var i = 0; i < statuses!.length; i++)
          statuses![i].copyWith(order: i).toJson(),
      ],
  };
}

/// Số việc tối đa bảng nạp về.
///
/// Xưởng piano có khoảng 60 cây đàn đang chạy; 500 là chỗ để lớn gấp tám lần
/// mà vẫn có trần. Vượt trần không phải "dự án to" mà là dữ liệu hỏng hoặc
/// một cách dùng khác hẳn — và lúc đó bảng phải NÓI RA thay vì lặng lẽ vẽ một
/// phần.
const kMaxTasksOnBoard = 500;

/// Trang xin mỗi lượt. 100 là trần API (`min($perPage, 100)`), nên đây là số
/// lượt đi mạng ít nhất có thể.
const _pageSize = 100;

/// Mọi việc trong một dự án, đã gom hết các trang.
typedef PlanTasks = ({List<Task> tasks, bool truncated});

/// Nạp TẤT CẢ việc của một dự án, không chỉ trang đầu.
///
/// Bảng trước đây gọi [PlansApi.tasksInPlan] đúng một lần và vẽ những gì nhận
/// được — 30 việc, vì đó là `AppConfig.defaultPerPage`. Xưởng có khoảng 60 cây
/// đàn, nên một nửa biến mất khỏi bảng mà KHÔNG có dấu hiệu nào: không nút tải
/// thêm, không con số, không dòng chữ. Quản đốc nhìn một bảng đầy và tưởng
/// mình đã thấy hết.
///
/// Nạp hết chứ không cuộn-vô-tận vì bảng chia theo cột: một việc chưa nạp là
/// một cột hiện sai số lượng, và không ai cuộn tới nó để phát hiện ra.
Future<PlanTasks> loadAllTasksInPlan(
  PlansApi api,
  String planId, {
  String archived = 'active',
}) async {
  final all = <Task>[];
  var reachedEnd = false;

  while (all.length < kMaxTasksOnBoard) {
    const page = 1;
    final result = await api.tasksInPlan(
      planId,
      page: page,
      perPage: _pageSize,
      archived: archived,
    );
    all.addAll(result.items);

    // Dừng theo DỮ LIỆU nhận được, không theo `last_page` API tự khai. Một
    // API cũ hoặc lỗi có thể khai còn 98 trang rồi trả về rỗng, và tin nó là
    // lặp vô hạn.
    if (result.items.length < _pageSize) {
      reachedEnd = true;
      break;
    }

    const maxPages = kMaxTasksOnBoard ~/ _pageSize;
    final declaredLast = result.pagination.lastPage;
    final targetLastPage = declaredLast > 1 && declaredLast <= maxPages
        ? declaredLast
        : maxPages;
    for (
      var nextPage = 2;
      nextPage <= targetLastPage && all.length < kMaxTasksOnBoard;
      nextPage += 2
    ) {
      final batchPages = <int>[
        nextPage,
        if (nextPage + 1 <= targetLastPage) nextPage + 1,
      ];
      final batchResults = await Future.wait(
        batchPages.map(
          (p) => api.tasksInPlan(
            planId,
            page: p,
            perPage: _pageSize,
            archived: archived,
          ),
        ),
      );
      for (final pageResult in batchResults) {
        all.addAll(pageResult.items);
        if (pageResult.items.length < _pageSize) {
          reachedEnd = true;
          break;
        }
      }
      if (reachedEnd) break;
    }
    if (declaredLast > 1 && declaredLast < maxPages) {
      reachedEnd = true;
    }
    break;
  }

  // Hai lý do vòng lặp kết thúc, và chỉ MỘT trong hai nghĩa là đã thấy hết.
  // Bản đầu suy `truncated` từ `all.length > trần` — nhưng vòng lặp dừng ĐÚNG
  // ở trần, nên điều kiện đó không bao giờ đúng và cái trần im lặng cắt dữ
  // liệu. Đúng thứ hàm này ra đời để ngăn.
  return (
    tasks: all.length > kMaxTasksOnBoard
        ? all.sublist(0, kMaxTasksOnBoard)
        : all,
    truncated: !reachedEnd,
  );
}

final plansApiProvider = Provider<PlansApi>(
  (ref) => PlansApi(ref.watch(apiClientProvider)),
);
