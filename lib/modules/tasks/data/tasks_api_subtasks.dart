part of 'tasks_api.dart';

mixin _TaskSubtaskCalls on _TasksApiBase {
  /// Ticks or un-ticks one stage.
  ///
  /// [clientRequestId] is the idempotency key. A worker on bad workshop wifi
  /// retries, and a stage counted twice moves the monthly piano count that the
  /// team bonus is paid on — so a repeat must resolve to the same result rather
  /// than a second completion.
  Future<Task> setSubtaskDone(
    String taskId,
    String subtaskId, {
    required bool done,
    String? clientRequestId,
  }) async {
    final response = await _client.patch(
      '$_base/${pathSegment(taskId)}/checklist/${pathSegment(subtaskId)}',
      body: {
        'done': done,
        if (clientRequestId != null && clientRequestId.isNotEmpty)
          'client_request_id': clientRequestId,
      },
    );

    return Task.fromJson(response.object);
  }

  /// Thêm một việc con vào cuối danh sách.
  ///
  /// Id do SERVER sinh: hai người thêm cùng lúc mà client tự sinh id thì có thể
  /// trùng, và một checklist có hai mục cùng id thì mọi lệnh sau đó trỏ nhầm.
  Future<Task> addSubtask(String taskId, String title) async {
    final response = await _client.post(
      '$_base/${pathSegment(taskId)}/checklist',
      body: {'title': title},
    );

    return Task.fromJson(response.object);
  }

  /// Đổi tên một việc con.
  ///
  /// Một lệnh cho một việc con, không PUT cả mảng checklist: hai người sửa hai
  /// mục khác nhau trên cùng công việc sẽ ghi đè nhau, vì mỗi bên gửi lên một
  /// bản chụp của cả mảng.
  Future<Task> renameSubtask(
    String taskId,
    String subtaskId,
    String title,
  ) async {
    final response = await _client.patch(
      '$_base/${pathSegment(taskId)}/checklist/${pathSegment(subtaskId)}',
      body: {'title': title},
    );

    return Task.fromJson(response.object);
  }

  /// Giao (hoặc gỡ, khi [userId] null) người làm MỘT việc con.
  ///
  /// Khoá `assignee_id` LUÔN có mặt: máy chủ hỏi `has('assignee_id')`, và null
  /// là "gỡ người" có chủ ý (`UpdateChecklistItem` dùng array_key_exists).
  /// Server chỉ nhận thành viên đang làm của workspace — người khác → 422.
  ///
  /// Cùng một lệnh PATCH với tick, KHÔNG phải PUT cả mảng checklist: giao việc
  /// và tick xảy ra cùng lúc ở xưởng, nên một bản chụp cả mảng sẽ xoá mất dấu
  /// tick người khác vừa đánh — im lặng.
  Future<Task> assignSubtask(
    String taskId,
    String subtaskId,
    String? userId,
  ) async {
    final response = await _client.patch(
      '$_base/${pathSegment(taskId)}/checklist/${pathSegment(subtaskId)}',
      body: <String, dynamic>{'assignee_id': userId},
    );

    return Task.fromJson(response.object);
  }

  /// Ai thuộc dự án: `member_ids` ∪ `owner_id` từ `GET /projects/{id}`.
  ///
  /// Đọc thẳng ở đây chứ không qua `PlansApi`: plans đã import tasks, và
  /// tasks import ngược lại là một chu trình (`module_cycle_test.dart`).
  Future<List<String>> projectMemberIds(String projectId) async {
    final response = await _client.get('/projects/${pathSegment(projectId)}');
    final json = response.object;
    final ids = <String>[...json.strList('member_ids')];
    final owner = json.str('owner_id');
    if (owner != null && owner.isNotEmpty && !ids.contains(owner)) {
      ids.add(owner);
    }
    return ids;
  }

  Future<Task> removeSubtask(String taskId, String subtaskId) async {
    final response = await _client.delete(
      '$_base/${pathSegment(taskId)}/checklist/${pathSegment(subtaskId)}',
    );

    return Task.fromJson(response.object);
  }

  // ── Nhóm 2, Task 11 (`ApiCapability`: subtaskFields, checklistMove, taskCopy,
  // taskReminders, commentAttachments). Chỗ gọi chỉ gọi khi phiên khai khả
  // năng tương ứng.

  /// Tạo việc con ĐỦ trường trong MỘT lượt `POST /tasks/{id}/checklist`
  /// (`CreateChecklistItemRequest`). Trường trống không gửi. `assignee_id`
  /// phải là thành viên đang làm (422 `errors.assignee_id`).
  Future<Task> createSubtask(
    String taskId, {
    required String title,
    String? description,
    DateTime? startDate,
    DateTime? dueDate,
    String? assigneeId,
  }) async {
    final note = description?.trim() ?? '';
    final response = await _client.post(
      '$_base/${pathSegment(taskId)}/checklist',
      body: {
        'title': title,
        if (note.isNotEmpty) 'description': note,
        if (startDate != null) 'start_date': ymd(startDate),
        if (dueDate != null) 'due_date': ymd(dueDate),
        if (assigneeId != null && assigneeId.isNotEmpty)
          'assignee_id': assigneeId,
      },
    );

    return Task.fromJson(response.object);
  }

  /// Đặt / XOÁ hạn một việc con. Khoá LUÔN gửi: null = xoá
  /// (`UpdateChecklistItemRequest`, `array_key_exists`).
  Future<Task> setSubtaskDueDate(
    String taskId,
    String subtaskId,
    DateTime? dueDate,
  ) => _patchSubtask(taskId, subtaskId, {
    'due_date': dueDate == null ? null : ymd(dueDate),
  });

  /// Đặt / xoá ngày bắt đầu một việc con (null = xoá).
  Future<Task> setSubtaskStartDate(
    String taskId,
    String subtaskId,
    DateTime? startDate,
  ) => _patchSubtask(taskId, subtaskId, {
    'start_date': startDate == null ? null : ymd(startDate),
  });

  /// Sửa ghi chú việc con; rỗng = xoá (gửi null).
  Future<Task> setSubtaskDescription(
    String taskId,
    String subtaskId,
    String? description,
  ) {
    final note = description?.trim() ?? '';
    return _patchSubtask(taskId, subtaskId, {
      'description': note.isEmpty ? null : note,
    });
  }

  Future<Task> _patchSubtask(
    String taskId,
    String subtaskId,
    Map<String, dynamic> body,
  ) async {
    final response = await _client.patch(
      '$_base/${pathSegment(taskId)}/checklist/${pathSegment(subtaskId)}',
      body: body,
    );

    return Task.fromJson(response.object);
  }

  /// Kéo thả: đặt MỘT việc con ngay sau [afterId] (null = lên đầu) —
  /// `POST …/checklist/{itemId}/move`. Khoá `after_id` LUÔN có (`present`).
  /// Không PUT cả mảng `checklist`.
  Future<Task> moveSubtask(
    String taskId,
    String subtaskId, {
    required String? afterId,
  }) async {
    final response = await _client.post(
      '$_base/${pathSegment(taskId)}/checklist/${pathSegment(subtaskId)}/move',
      body: <String, dynamic>{'after_id': afterId},
    );

    return Task.fromJson(response.object);
  }

  /// Danh sách Mẫu việc con (`GET /tasks/checklist-templates`).
  /// Khi truyền [projectId], server xếp mẫu riêng của bảng lên trước rồi mới đến mẫu dùng chung.
  Future<List<ChecklistTemplate>> checklistTemplates({
    String? projectId,
    int perPage = 100,
  }) async {
    final response = await _client.get(
      '$_base/checklist-templates',
      query: {
        if (projectId != null && projectId.isNotEmpty) 'project_id': projectId,
        'per_page': perPage,
      },
    );

    return response.list.map(ChecklistTemplate.fromJson).toList();
  }

  /// Áp dụng một mẫu việc con vào công việc đang mở (`POST /tasks/{id}/checklist/apply-template`).
  /// [mode]: `'append'` (mặc định, nối vào cuối) hoặc `'replace'` (thay thế).
  Future<Task> applyChecklistTemplate(
    String taskId, {
    required String templateId,
    String mode = 'append',
    bool force = false,
  }) async {
    final response = await _client.post(
      '$_base/${pathSegment(taskId)}/checklist/apply-template',
      body: <String, dynamic>{
        'template_id': templateId,
        'mode': mode,
        if (force) 'force': true,
      },
      headers: idempotencyHeaders(newIdempotencyKey()),
    );

    return Task.fromJson(response.object);
  }
}
