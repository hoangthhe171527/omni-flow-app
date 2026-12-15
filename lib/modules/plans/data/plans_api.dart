import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/json.dart';
import '../../tasks/tasks_domain.dart';
import '../domain/board_unit.dart';
import '../domain/plan.dart';
import '../domain/trashed_item.dart';

/// Đọc / ghi bảng việc (ba bảng hệ thống Đàn cơ, Đàn điện, Việc lẻ — cùng
/// collection `projects` bên API, phân biệt bằng `kind`) và việc trong bảng.
class PlansApi {
  PlansApi(this._client);

  static const _tasks = '/tasks';

  final ApiClient _client;

  static const _maxPages = 50;

  /// Mọi kế hoạch (`GET /projects`, đủ các trang). Chỗ gọi lọc lấy bảng hệ
  /// thống ([Plan.isSystem]).
  Future<List<Plan>> plans() async {
    final all = <Plan>[];
    var page = 1;
    while (page <= _maxPages) {
      final response = await _client.get(
        '/projects',
        query: {'page': page, 'per_page': AppConfig.maxPerPage},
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
/// Khoá theo `UpdateProjectRequest`. Sửa tên, thành viên, trường, trạng thái
/// riêng, ảnh bìa, team của dự án đã bỏ cùng mục Dự án (15/12/2026): ba bảng
/// hệ thống chỉ còn mở lại bảng và điểm KPI mặc định.
class PlanPatch {
  PlanPatch({this.status, this.defaultPoints});

  final PlanStatus? status;

  /// Điểm KPI mặc định mỗi việc (`default_points`, 0–100.000; 0 = không dùng
  /// điểm). Chỉ chủ / quản lý kế hoạch.
  final int? defaultPoints;

  bool get isEmpty => toJson().isEmpty;

  Map<String, dynamic> toJson() => {
    if (status != null) 'status': status!.name,
    'default_points': ?defaultPoints,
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
