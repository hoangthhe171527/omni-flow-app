part of 'tasks_api.dart';

mixin _TaskEditCalls on _TasksApiBase {
  Future<Task> setStatus(String taskId, String status) async {
    final response = await _client.patch(
      '$_base/${pathSegment(taskId)}/status',
      body: {'status': status},
    );

    return Task.fromJson(response.object);
  }

  /// Chuyển một công việc sang công đoạn khác.
  ///
  /// Thay cho kéo thả thẻ giữa các cột: trên điện thoại, kéo qua ranh giới
  /// trang là một cử chỉ tồi — nó tranh với chính cử chỉ lật trang của bảng.
  ///
  /// Đi qua PUT /tasks/{id} vì `section_id` là một trường thường của công
  /// việc, không phải một hành động riêng. Đặt ra một endpoint riêng cho nó
  /// nghĩa là có hai đường ghi cùng một trường.
  Future<Task> moveToSection(String taskId, String? sectionId) async {
    final response = await _client.put(
      '$_base/${pathSegment(taskId)}',
      // Luôn GỬI khoá `section_id`, kể cả khi gỡ. Server phân biệt "có gửi
      // khoá" với "không gửi khoá" chứ không nhìn giá trị — chuỗi rỗng bị
      // middleware của Laravel biến thành null trước khi tới controller.
      body: {'section_id': sectionId ?? ''},
    );

    return Task.fromJson(response.object);
  }

  /// Id bảng hệ thống Việc lẻ (`GET /tasks/loose/project`, `tasks.read`):
  /// server lấy hoặc tạo một lần mỗi công ty. Việc tạo ngoài bảng nào (Giao
  /// việc, từ khách, hội thoại, việc cá nhân) vào Việc lẻ — mục Dự án đã bỏ
  /// (15/12/2026).
  Future<String> loosePlanId() async =>
      (await _client.get('$_base/loose/project')).object.strOr('id', '');

  /// Tạo một công việc mới.
  ///
  /// Chỉ `title` là bắt buộc — đúng như API. Mọi thứ khác bỏ trống được, vì
  /// người tạo việc thường đang đứng giữa ca làm và chỉ kịp gõ cái tên; điền
  /// nốt là chuyện của màn chi tiết sau đó.
  ///
  /// Trường nào null thì KHÔNG gửi, chứ không gửi null: `UpdateTaskDTO` bỏ qua
  /// null, nên gửi cũng vô ích, và một thân request đầy null làm nhật ký khó
  /// đọc khi cần truy lại ai đã đặt gì.
  Future<Task> create({
    required String title,
    String? projectId,
    String? sectionId,
    double? order,
    List<String> assigneeIds = const [],
    DateTime? dueDate,
    TaskRecurrence? recurrence,
    String? checklistTemplateId,
    List<Map<String, dynamic>>? checklist,
  }) async {
    final response = await _client.post(
      _base,
      body: {
        'title': title,
        if (projectId != null && projectId.isNotEmpty) 'project_id': projectId,
        if (sectionId != null && sectionId.isNotEmpty) 'section_id': sectionId,
        'order': ?order,
        if (assigneeIds.isNotEmpty) 'assignee_ids': assigneeIds,
        // API nhận `YYYY-MM-DD` và tự hiểu theo múi giờ nghiệp vụ. Gửi cả giờ
        // là mời nó lệch một ngày ở hai đầu tháng.
        if (dueDate != null) 'due_date': ymd(dueDate),
        if (recurrence != null) 'recurrence': recurrence.toJson(),
        if (checklist != null)
          'checklist': checklist
        else if (checklistTemplateId != null && checklistTemplateId.isNotEmpty)
          'checklist_template_id': checklistTemplateId,
      },
    );

    return Task.fromJson(response.object);
  }

  /// Đổi tên công việc.
  Future<Task> setTitle(String taskId, String title) =>
      _patch(taskId, {'title': title});

  /// Đổi mô tả. Chuỗi rỗng là xoá mô tả — một lựa chọn hợp lệ.
  Future<Task> setDescription(String taskId, String description) =>
      _patch(taskId, {'description': description});

  /// Đổi mức ưu tiên. API nhận `low` | `med` | `high`.
  Future<Task> setPriority(String taskId, String priority) =>
      _patch(taskId, {'priority': priority});

  /// Chấm điểm QC, 0–5 sao. 0 = xoá điểm đã chấm.
  ///
  /// Gửi số 0 chứ không gửi null: `UpdateTaskDTO::toAttributes` lọc bỏ đúng
  /// những trường null, nên null sẽ lặng lẽ không làm gì. Cùng cái bẫy đã
  /// gặp ở `section_id` và `due_date`.
  Future<Task> setRating(String taskId, int rating) =>
      _patch(taskId, {'rating': rating.clamp(0, 5)});

  /// Đặt hoặc XOÁ hạn.
  ///
  /// null = xoá, gửi đi bằng chuỗi rỗng. Điều QUAN TRỌNG là gửi khoá đó lên —
  /// server phân biệt "có gửi khoá" với "không gửi khoá", chứ không nhìn giá
  /// trị: `ConvertEmptyStringsToNull` của Laravel biến chuỗi rỗng thành null
  /// trước khi tới controller, nên gửi '' hay null tới nơi đều là null.
  ///
  /// Chú thích cũ ở đây nói ngược lại — rằng chuỗi rỗng đi qua được còn null
  /// thì bị lọc. Suốt thời gian đó hạn KHÔNG xoá được: API trả 200 với dữ liệu
  /// y nguyên. Xem `ClearFieldWithEmptyStringTest` bên API.
  Future<Task> setDueDate(String taskId, DateTime? dueDate) =>
      _patch(taskId, {'due_date': dueDate == null ? '' : ymd(dueDate)});

  /// Đặt lại TOÀN BỘ danh sách người làm.
  ///
  /// API ghi đè `assignee_ids` chứ không thêm/bớt từng người, nên chỗ gọi phải
  /// gửi danh sách đầy đủ sau thay đổi. Gửi thiếu một người là gỡ họ ra khỏi
  /// việc — im lặng, và người đó mất luôn thông báo lẫn việc trong danh sách
  /// của mình.
  ///
  /// Danh sách rỗng gửi được và có nghĩa: trả việc về "chưa gán ai".
  Future<Task> setAssignees(String taskId, List<String> userIds) =>
      _patch(taskId, {'assignee_ids': userIds});

  /// Tự nhận việc: server THÊM người đang đăng nhập vào `assignee_ids` (CV-I2).
  ///
  /// Không gửi danh sách nào: một bản chụp gửi lên là đè người vừa được thêm
  /// giữa lúc mở màn và lúc bấm. API trước Đợt 5 chưa có route này (404).
  Future<Task> claim(String taskId) async {
    final response = await _client.post('$_base/${pathSegment(taskId)}/claim');

    return Task.fromJson(response.object);
  }

  /// Viết một bình luận, và nhận về công việc đã có nó.
  ///
  /// Khoá là `body`, KHÔNG phải `content`. Bản trước gửi `content` và server
  /// trả 422 cho mọi bình luận gửi từ app — không ai phát hiện vì chưa màn
  /// hình nào gọi tới hàm này. Xem `CreateTaskCommentRequest`.
  Future<Task> comment(
    String taskId,
    String body, {
    List<String> mentionedUserIds = const [],
  }) async {
    final response = await _client.post(
      '$_base/${pathSegment(taskId)}/comments',
      // §B3: QC trượt thì bình luận phải nhắc tên người phụ trách công đoạn
      // lỗi. Khoá server nhận là `mentioned_user_ids` (xem
      // `CreateTaskCommentRequest`). Không gửi thì tên chỉ là chữ trong câu:
      // không ai được báo, và không màn hình nào tô nó lên.
      body: {'body': body, 'mentioned_user_ids': mentionedUserIds},
    );

    return Task.fromJson(response.object);
  }

  /// Bình luận của một việc, MỚI NHẤT TRƯỚC, phân trang.
  ///
  /// Phản hồi chi tiết chỉ mang phần mới nhất; đây là đường đọc phần còn lại
  /// ngay trong app thay vì "xem trên web". Cùng hình dạng phần tử với
  /// `comments[]` trong chi tiết, nên [TaskComment.fromJson] dùng lại được.
  /// `per_page` trần 50 ở server — gửi hơn là bị cắt lặng lẽ, nên kẹp ở đây.
  Future<Paged<TaskComment>> comments(
    String taskId, {
    int page = 1,
    int perPage = AppConfig.defaultPerPage,
  }) async {
    final response = await _client.get(
      '$_base/${pathSegment(taskId)}/comments',
      query: {'page': page, 'per_page': perPage.clamp(1, 50)},
    );

    return Paged(
      items: response.list.map(TaskComment.fromJson).toList(),
      pagination: response.pagination ?? const ApiPagination.empty(),
    );
  }

  /// Đặt lại TOÀN BỘ nhãn của việc (`labels[]`).
  ///
  /// Danh sách rỗng vẫn gửi khoá: đó là "bỏ hết nhãn". Bỏ khoá thì server
  /// không đổi gì và trả 200 — lượt ghi bị nuốt lặng.
  Future<Task> setLabels(String taskId, List<String> labels) =>
      _patch(taskId, {'labels': labels});

  /// Bật/tắt thích của người đang đăng nhập. Server trả việc đầy đủ đã trang
  /// trí; chỗ gọi thay state bằng nó, không tải lại.
  Future<Task> toggleLike(String taskId) async {
    final response = await _client.post('$_base/${pathSegment(taskId)}/like');

    return Task.fromJson(response.object);
  }

  /// Lưu trữ hoặc bỏ lưu trữ. Gửi `bool` thật, không chuỗi.
  Future<Task> setArchived(String taskId, bool archived) =>
      _patch(taskId, {'archived': archived});

  /// Đặt hoặc XOÁ ngày bắt đầu. null = xoá, gửi khoá với giá trị null
  /// (`UpdateTaskDTO::$provided` giữ khoá đã gửi kể cả khi null).
  Future<Task> setStartDate(String taskId, DateTime? startDate) => _patch(
    taskId,
    <String, dynamic>{'start_date': startDate == null ? null : ymd(startDate)},
  );

  /// Đặt cả ngày bắt đầu lẫn hạn trong MỘT lượt (Dòng thời gian, như web
  /// `onReschedule`): hai PUT riêng lệch nhau một nhịp là có lúc bắt đầu sau
  /// hạn. null = xoá ngày đó (bắt đầu gửi null, hạn gửi '' — như hai hàm lẻ).
  Future<Task> setSchedule(String taskId, {DateTime? start, DateTime? due}) =>
      _patch(taskId, <String, dynamic>{
        'start_date': start == null ? null : ymd(start),
        'due_date': due == null ? '' : ymd(due),
      });

  /// Lặp lại (`recurrence`). null = không lặp: gửi mảng rỗng như web
  /// (`detail-fields.tsx`) — `UpdateTaskDTO` lọc null nên null không xoá.
  Future<Task> setRecurrence(String taskId, TaskRecurrence? recurrence) =>
      _patch(taskId, {'recurrence': recurrence?.toJson() ?? const <Object>[]});

  /// Việc phải xong trước (`depends_on`): gửi CẢ danh sách mới.
  Future<Task> setDependsOn(String taskId, List<String> ids) =>
      _patch(taskId, {'depends_on': ids});

  /// Loại việc lẻ (`loose_kind`); null = bỏ chọn — gửi chuỗi rỗng để khoá có
  /// mặt (Laravel đổi thành null, server xoá trường).
  Future<Task> setLooseKind(String taskId, String? kind) =>
      _patch(taskId, {'loose_kind': kind ?? ''});

  /// Khách của việc (`customer_id`, danh sách khách Bán hàng — server từ chối
  /// khách ngoài công ty); null = bỏ chọn (khoá có mặt, giá trị null).
  Future<Task> setCustomer(String taskId, String? customerId) =>
      _patch(taskId, {'customer_id': customerId});

  /// Chi phí việc lẻ (`cost`, đồng, `min:0`); null = xoá (chuỗi rỗng).
  Future<Task> setCost(String taskId, int? cost) =>
      _patch(taskId, {'cost': cost ?? ''});

  /// Điểm KPI của việc (`PUT /tasks/{id}/points`, R4): null = về mặc định
  /// kế hoạch. Khoá `points` luôn có (`present`). Chỉ quản lý việc; không
  /// bị khoá việc chặn.
  Future<Task> setPoints(String taskId, int? points) async {
    final response = await _client.put(
      '$_base/${pathSegment(taskId)}/points',
      body: <String, dynamic>{'points': points},
    );

    return Task.fromJson(response.object);
  }

  /// Gắn (hoặc gỡ, [unitId] null) cây trong Kho (`PUT /tasks/{id}/subject`).
  /// Cây đang có việc tân trang mở → 422 `errors.unit_id`.
  Future<Task> setSubject(String taskId, String? unitId) async {
    final response = await _client.put(
      '$_base/${pathSegment(taskId)}/subject',
      body: <String, dynamic>{'unit_id': unitId},
    );

    return Task.fromJson(response.object);
  }

  /// Tìm cây để gắn (`GET /kho/units?tab=all&q=`, cần `kho.read`), như web
  /// `tasksApi.searchUnits`.
  Future<List<TaskUnitOption>> searchUnits(String q, {int limit = 8}) async {
    final response = await _client.get(
      '/kho/units',
      query: {'tab': 'all', 'q': q, 'page': 1, 'per_page': limit},
    );

    return response.list.map(TaskUnitOption.fromJson).toList();
  }

  /// Nhân bản nhanh khi API không có `tasks.copy` (web `handleDuplicate`):
  /// `POST /tasks` với tên "(bản sao)", cùng kế hoạch / nhóm / người / ngày,
  /// việc con bỏ dấu xong.
  Future<Task> duplicate(Task task) async {
    final response = await _client.post(
      _base,
      body: <String, dynamic>{
        'title': '${task.title} (bản sao)',
        if ((task.description ?? '').isNotEmpty)
          'description': task.description,
        'priority': task.priority,
        if (task.projectId case final p? when p.isNotEmpty) 'project_id': p,
        if (task.sectionId case final s? when s.isNotEmpty) 'section_id': s,
        if (task.assigneeIds.isNotEmpty) 'assignee_ids': task.assigneeIds,
        if (task.startDate case final d?) 'start_date': ymd(d),
        if (task.dueDate case final d?) ...{
          'due_date': ymd(d),
          'deadline': ymd(d),
        },
        if (task.subtasks.isNotEmpty)
          'checklist': [
            for (final c in task.subtasks)
              // `id` UUID v4 như web `crypto.randomUUID()` (đường tạo kèm
              // việc con đòi `id` + `done`).
              {'id': newIdempotencyKey(), 'title': c.title, 'done': false},
          ],
      },
    );

    return Task.fromJson(response.object);
  }

  /// Ghi giá trị trường tuỳ chỉnh.
  ///
  /// Server THAY CẢ MAP `custom_fields`, nên [fields] phải là map đã gộp đủ
  /// mọi trường. Gửi một trường là xoá mọi trường còn lại — im lặng.
  Future<Task> setCustomFields(String taskId, Map<String, Object?> fields) =>
      _patch(taskId, {'custom_fields': fields});
}
