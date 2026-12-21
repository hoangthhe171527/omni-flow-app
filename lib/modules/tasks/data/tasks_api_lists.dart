part of 'tasks_api.dart';

mixin _TaskListCalls on _TasksApiBase {
  /// Sao chép việc phía server (`POST /tasks/{id}/copy`, 201 + việc mới).
  /// Tên rỗng = tên mặc định của server. Không chép bình luận, tệp, ghim,
  /// khoá, người theo dõi. Các khoá mới (ngày, `assignee_ids`,
  /// `keep_custom_fields`) chỉ được đặt khi có `ApiCapability.taskCopyOptions`.
  Future<Task> copyTask(String taskId, TaskCopyRequest request) async {
    final response = await _client.post(
      '$_base/${pathSegment(taskId)}/copy',
      body: request.toJson(),
    );

    return Task.fromJson(response.object);
  }

  /// Kéo thẻ trên bảng: đổi nhóm và/hoặc vị trí trong một lời gọi
  /// (`PUT /tasks/{id}` nhận `section_id` + `order` cùng lúc). [order] null =
  /// chỉ đổi nhóm.
  Future<Task> moveOnBoard(
    String taskId, {
    required String sectionId,
    double? order,
  }) => _patch(taskId, {'section_id': sectionId, 'order': ?order});

  /// Lời nhắc người này thấy được trên việc: của mình, và `everyone`.
  Future<List<TaskReminder>> reminders(String taskId) async {
    final response = await _client.get(
      '$_base/${pathSegment(taskId)}/reminders',
    );

    return response.list.map(TaskReminder.fromJson).toList();
  }

  /// Đặt lời nhắc lúc [at]. Gửi ISO **UTC có `Z`** — regex server bắt buộc
  /// có múi giờ; phải sau bây giờ và trong 366 ngày. [everyone] cần quyền
  /// sửa việc (người xem → 403); tối đa 20 lời nhắc đang chờ / người / việc
  /// (422 `reminder_limit_reached`).
  Future<TaskReminder> addReminder(
    String taskId,
    DateTime at, {
    bool everyone = false,
  }) async {
    final response = await _client.post(
      '$_base/${pathSegment(taskId)}/reminders',
      body: {
        'remind_at': at.toUtc().toIso8601String(),
        'audience': everyone ? 'everyone' : 'me',
      },
    );

    return TaskReminder.fromJson(response.object);
  }

  /// Xoá lời nhắc (người đặt; `everyone` của người khác cần quản lý việc).
  Future<void> deleteReminder(String taskId, String reminderId) async {
    await _client.delete(
      '$_base/${pathSegment(taskId)}/reminders/${pathSegment(reminderId)}',
    );
  }

  /// Bình luận KÈM tệp: multipart `files[]` (≤10 tệp, mỗi tệp ≤25MB, cả
  /// request ≤64MB) trên CÙNG `POST /tasks/{id}/comments`. Thân rỗng thì
  /// không gửi `body` (`required_without_all:attachment_ids,files`).
  Future<Task> commentWithFiles(
    String taskId,
    String body, {
    List<String> mentionedUserIds = const [],
    required List<CommentUpload> files,
  }) async {
    final text = body.trim();
    final response = await _client.uploadMany(
      '$_base/${pathSegment(taskId)}/comments',
      files: [
        for (final f in files)
          (field: 'files[]', path: f.path, filename: f.name),
      ],
      fields: [
        if (text.isNotEmpty) MapEntry('body', text),
        for (final id in mentionedUserIds) MapEntry('mentioned_user_ids[]', id),
      ],
    );

    return Task.fromJson(response.object);
  }

  /// Báo vấn đề (TNP_DON_HANG_THEO_CAY §4.3): multipart `note` (≤ 2000) +
  /// `files[]` ảnh (≤ 10) trên `POST /tasks/{id}/issue`. Server ghi bình luận
  /// `kind: issue` và đặt cờ; báo lại thì thay cờ cũ. Việc khoá vẫn báo được.
  Future<Task> reportIssue(
    String taskId,
    String note, {
    List<CommentUpload> photos = const [],
  }) async {
    final response = await _client.uploadMany(
      '$_base/${pathSegment(taskId)}/issue',
      files: [
        for (final f in photos)
          (field: 'files[]', path: f.path, filename: f.name),
      ],
      fields: [MapEntry('note', note.trim())],
    );

    return Task.fromJson(response.object);
  }

  /// Tắt cờ vấn đề ("Đã xử lý") — chỉ quản lý kế hoạch, người khác 403.
  Future<Task> resolveIssue(String taskId) async {
    final response = await _client.post(
      '$_base/${pathSegment(taskId)}/issue/resolve',
    );

    return Task.fromJson(response.object);
  }

  /// Gỡ một tệp kèm bình luận (người tải hoặc quản lý; việc khoá vẫn được).
  Future<Task> deleteCommentAttachment(
    String taskId,
    String commentId,
    String attachmentId,
  ) async {
    final response = await _client.delete(
      '$_base/${pathSegment(taskId)}/comments/${pathSegment(commentId)}/attachments/${pathSegment(attachmentId)}',
    );

    return Task.fromJson(response.object);
  }

  /// Việc của một kế hoạch, có tìm theo chữ và lọc lưu trữ.
  ///
  /// [archived] mặc định `active` — đúng mặc định của server, nên khi đó
  /// KHÔNG gửi khoá. `search` rỗng cũng không gửi: rỗng ở server là "không
  /// lọc", gửi đi chỉ thêm nhiễu.
  Future<Paged<Task>> list({
    required String projectId,
    String? search,
    TaskArchiveScope archived = TaskArchiveScope.active,
    int page = 1,
    int perPage = AppConfig.maxPerPage,
  }) async {
    final query = search?.trim() ?? '';
    final response = await _client.get(
      _base,
      query: {
        'project_id': projectId,
        if (query.isNotEmpty) 'search': query,
        if (archived != TaskArchiveScope.active) 'archived': archived.name,
        'page': page,
        'per_page': perPage,
      },
    );

    return Paged(
      items: response.list.map(Task.fromJson).toList(),
      pagination: response.pagination ?? const ApiPagination.empty(),
    );
  }

  /// Việc đã lưu trữ trên toàn bộ các kế hoạch đọc được (hoặc một kế hoạch
  /// cụ thể khi truyền [projectId]).
  Future<Paged<Task>> archived({
    String? projectId,
    int page = 1,
    int perPage = AppConfig.maxPerPage,
  }) async {
    final project = projectId?.trim() ?? '';
    final response = await _client.get(
      _base,
      query: {
        if (project.isNotEmpty) 'project_id': project,
        'archived': TaskArchiveScope.archived.name,
        'page': page,
        'per_page': perPage,
      },
    );

    return Paged(
      items: response.list.map(Task.fromJson).toList(),
      pagination: response.pagination ?? const ApiPagination.empty(),
    );
  }

  /// Kế hoạch chứa việc: chủ, thành viên, vai, trường tuỳ chỉnh — một lượt
  /// `GET /projects/{id}`. Đọc thẳng ở đây: tasks không import plans.
  Future<TaskProject> project(String projectId) async {
    final response = await _client.get('/projects/${pathSegment(projectId)}');

    return TaskProject.fromJson(response.object);
  }

  static const _maxMovePages = 50;

  /// Ba bảng hệ thống (Đàn cơ, Đàn điện, Việc lẻ) người dùng đọc được, kèm
  /// nhóm việc — cho sheet "Sao chép việc". Gom hết các trang; dừng theo dữ
  /// liệu nhận được. Dự án tự tạo bị bỏ qua (mục Dự án đã bỏ 15/12/2026).
  Future<List<MovablePlan>> projectsForMove() async {
    final all = <MovablePlan>[];
    var page = 1;
    while (page <= _maxMovePages) {
      final response = await _client.get(
        '/projects',
        query: {'page': page, 'per_page': AppConfig.maxPerPage},
      );
      final rows = response.list;
      for (final json in rows) {
        final kind = json.str('kind');
        if (!TaskProject.systemKinds.contains(kind)) continue;
        final access = TaskProject.fromJson(json);
        all.add((
          id: json.strOr('id', ''),
          name: json.strOr('name', ''),
          kind: kind,
          ownerId: access.ownerId,
          memberRoles: access.memberRoles,
          sections: json.mapList('sections').map(TaskSection.fromJson).toList(),
        ));
      }
      final pagination = response.pagination;
      if (rows.length < AppConfig.maxPerPage ||
          pagination == null ||
          !pagination.hasMore ||
          pagination.nextPage <= page) {
        break;
      }
      page = pagination.nextPage;
    }

    return all;
  }

  /// Bộ nhãn việc của công ty, chỉ nhãn đang bật.
  ///
  /// `group_key` BẮT BUỘC (thiếu → 422). Người thiếu `system_options.read`
  /// nhận 403: trả rỗng thay vì ném — họ vẫn làm việc được, chỉ không có tên
  /// và màu cho nhãn.
  Future<List<TaskLabel>> taskLabels() async {
    try {
      final response = await _client.get(
        '/system-options',
        query: {'group_key': TasksApi.labelGroup, 'active_only': 1},
      );

      return response.list.map(TaskLabel.fromJson).toList();
    } on ForbiddenException {
      return const [];
    }
  }

  /// Bộ nhãn cho người chỉ có `tasks.read` (thợ): `GET
  /// /system-options/task-labels` → `[{code, label, color, sort_order}]`, chỉ
  /// nhãn đang bật. Không có `id`, nên KHÔNG dùng để sửa nhãn.
  ///
  /// Chỉ gọi khi phiên khai `system_options.task_labels`. Phòng khi API vẫn
  /// lùi bản giữa phiên: API cũ KHÔNG có `GET /system-options/{id}` (chỉ
  /// `PUT`/`DELETE /{id}`), nên đường này ra 405; tắt `feature:tasks` hay
  /// thiếu quyền ra 403; route lạ ra 404. Cả ba ra rỗng như trước đây.
  Future<List<TaskLabel>> taskLabelsForReaders() async {
    try {
      final response = await _client.get('/system-options/task-labels');

      return response.list.map(TaskLabel.fromJson).toList();
    } on ForbiddenException {
      return const [];
    } on NotFoundException {
      return const [];
    } on RequestRejectedException catch (e) {
      if (e.code == '405') return const [];
      rethrow;
    }
  }

  /// Ghim / bỏ ghim việc lên đầu cột (`POST|DELETE /tasks/{id}/pin`). Không
  /// body; server trả việc đầy đủ. Việc đã khoá → 423.
  Future<Task> setPinned(String taskId, bool pinned) =>
      _toggle('$_base/${pathSegment(taskId)}/pin', pinned);

  /// Khoá / mở khoá việc (`POST|DELETE /tasks/{id}/lock`, chủ / quản lý kế
  /// hoạch; người khác 403 kèm câu của server).
  Future<Task> setLocked(String taskId, bool locked) =>
      _toggle('$_base/${pathSegment(taskId)}/lock', locked);

  /// Tự theo dõi / bỏ theo dõi (`POST|DELETE /tasks/{id}/follow`, chỉ cần
  /// `tasks.read`; việc đã khoá vẫn được).
  Future<Task> setFollowing(String taskId, bool following) =>
      _toggle('$_base/${pathSegment(taskId)}/follow', following);

  /// Đặt lại TOÀN BỘ người theo dõi (`PUT /tasks/{id}` `follower_ids[]`).
  /// Rỗng vẫn gửi khoá: đó là "bỏ hết". Mọi id phải là thành viên đang làm
  /// (422 `errors.follower_ids`), tối đa 50.
  Future<Task> setFollowers(String taskId, List<String> userIds) =>
      _patch(taskId, {'follower_ids': userIds});

  /// Mã của mọi nhãn trong nhóm, đang bật lẫn đã tắt. Thiếu quyền đọc (403)
  /// thì rỗng: vẫn tạo được, chỉ không tránh trùng được.
  Future<Set<String>> _allLabelCodes() async {
    try {
      final response = await _client.get(
        '/system-options',
        query: {'group_key': TasksApi.labelGroup},
      );

      return {for (final l in response.list.map(TaskLabel.fromJson)) l.code};
    } on ForbiddenException {
      return const {};
    }
  }

  /// Tạo một nhãn mới (`system_options.write`).
  ///
  /// Mã sinh từ [label] ([TaskLabel.codeFor]), tránh MỌI mã đã có trong nhóm
  /// — kể cả nhãn đã tắt, nên đọc danh mục KHÔNG `active_only` ngay trước khi
  /// gửi. Server không kiểm trùng mã; dùng lại mã của một nhãn đã tắt là gắn
  /// tên/màu mới lên các việc cũ còn mang mã đó. [color] null thì không gửi
  /// khoá.
  Future<TaskLabel> createLabel({required String label, String? color}) async {
    final taken = await _allLabelCodes();
    final response = await _client.post(
      '/system-options',
      body: {
        'group_key': TasksApi.labelGroup,
        'code': TaskLabel.codeFor(label, taken: taken),
        'label': label,
        if (color != null && color.isNotEmpty) 'color': color,
      },
    );

    return TaskLabel.fromJson(response.object);
  }

  /// Sửa tên / màu một nhãn theo [id] bản ghi. Server KHÔNG nhận `code` hay
  /// `group_key` ở đây — mã trên các việc cũ giữ nguyên.
  Future<TaskLabel> updateLabel(
    String id, {
    required String label,
    String? color,
  }) async {
    final response = await _client.put(
      '/system-options/${pathSegment(id)}',
      body: {'label': label, 'color': color},
    );

    return TaskLabel.fromJson(response.object);
  }

  Future<void> attach(
    String taskId,
    String filePath, {
    String? filename,
    String? checklistItemId,
  }) => _client.upload(
    '$_base/${pathSegment(taskId)}/attachments',
    field: 'file',
    filePath: filePath,
    filename: filename,
    fields: checklistItemId != null && checklistItemId.isNotEmpty
        ? {'checklist_item_id': checklistItemId}
        : const {},
  );

  /// Cây / công việc đã xác nhận hoặc hoàn thành của kế hoạch — cho bộ chọn
  /// của màn Chốt thưởng tháng (chỉ chọn, không nhập tay).
  Future<List<Map<String, dynamic>>> approvedByProject(
    String projectId, {
    String? q,
    int page = 1,
    int perPage = 50,
  }) async {
    final response = await _client.get(
      '/projects/${pathSegment(projectId)}/approved',
      query: {
        if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
        'page': page,
        'per_page': perPage.clamp(1, 100),
      },
    );
    return response.list;
  }
}
