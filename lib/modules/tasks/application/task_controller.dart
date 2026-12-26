import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/error/crash_reporting.dart';
import '../../../core/storage/preferences_store.dart';
import '../../../core/storage/storage_keys.dart';
import '../../../core/utils/client_id.dart';
import '../data/tasks_api.dart';
import '../domain/task.dart';
import '../domain/task_reminder.dart';
import 'tasks_providers.dart';

/// A tick that has not been confirmed by the server yet.
///
/// Kept as its own record rather than a flag on the subtask because the reason
/// a tick failed has to survive alongside it — a worker needs to see that it
/// did not go through, not just that the box is unchecked again.
class PendingTick {
  const PendingTick({
    required this.subtaskId,
    required this.done,
    required this.clientRequestId,
    this.error,
  });

  final String subtaskId;
  final bool done;

  /// Reused on every retry of the same tick, so a repeat cannot be counted as
  /// a second completion.
  final String clientRequestId;

  final String? error;

  bool get failed => error != null;

  PendingTick copyWith({String? error}) => PendingTick(
    subtaskId: subtaskId,
    done: done,
    clientRequestId: clientRequestId,
    error: error,
  );

  /// Ba thứ phải sống sót qua một lần đóng app: tick nào, bật hay tắt, và
  /// khoá của chính lần gửi đó. Khoá phải là khoá CŨ — sinh khoá mới lúc mở
  /// lại thì lần gửi lại thành một lần gửi khác trong mắt server.
  Map<String, dynamic> toJson() => {
    'subtask_id': subtaskId,
    'done': done,
    'client_request_id': clientRequestId,
  };

  /// Lý do lỗi KHÔNG đọc lại từ đĩa: lý do cũ ("Hết thời gian chờ") mô tả một
  /// lần gửi đã kết thúc từ lâu. Điều duy nhất còn đúng khi mở lại là "chưa có
  /// xác nhận nào của server", nên mọi bản đọc về mang đúng lý do đó.
  ///
  /// Và nó BẮT BUỘC có lý do, chứ không trở về ở trạng thái đang gửi: không
  /// còn request nào chạy để làm nó xong, mà ô đang gửi thì chỉ quay vòng và
  /// không hiện nút "Thử lại" — người thợ sẽ ngồi nhìn một cái ô quay mãi.
  static PendingTick? fromJson(Object? json) {
    if (json is! Map) return null;

    final subtaskId = '${json['subtask_id'] ?? ''}';
    final clientRequestId = '${json['client_request_id'] ?? ''}';
    if (subtaskId.isEmpty || clientRequestId.isEmpty) return null;

    return PendingTick(
      subtaskId: subtaskId,
      done: json['done'] == true,
      clientRequestId: clientRequestId,
      error: 'lần trước chưa gửi xong',
    );
  }
}

/// Hàng chờ tick, ghi xuống ĐĨA.
///
/// [taskDetailProvider] là autoDispose: rời màn chi tiết là provider bị huỷ và
/// cả hàng chờ đi theo — kể cả tick đã báo lỗi. Ở xưởng sóng chập chờn, người
/// thợ tick rồi bỏ máy xuống làm tiếp; lúc quay lại, ô đã tự bỏ tick và không
/// còn gì nói rằng nó chưa lưu. Đó đúng là cách một cây đàn bị bỏ sót.
///
/// Một khoá cho MỘT công việc, không phải một khoá cho tất cả: mở một công
/// việc thì không phải đọc rồi ghi lại hàng chờ của mọi công việc khác.
class SubtaskOutbox {
  const SubtaskOutbox(this._store);

  final PreferencesStore _store;

  List<PendingTick> read(String taskId) {
    final raw = _store.getString(_key(taskId));
    if (raw == null || raw.isEmpty) return const [];

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];

      final ticks = <PendingTick>[];
      for (final entry in decoded) {
        final tick = PendingTick.fromJson(entry);
        if (tick != null) ticks.add(tick);
      }

      return ticks;
    } on FormatException {
      // Một chuỗi hỏng trên đĩa không được phép làm màn chi tiết không mở lên
      // được. Mất hàng chờ đã tệ; không vào nổi công việc còn tệ hơn.
      return const [];
    }
  }

  Future<void> write(String taskId, List<PendingTick> ticks) {
    return _store.setString(
      _key(taskId),
      ticks.isEmpty
          ? null
          : jsonEncode([for (final tick in ticks) tick.toJson()]),
    );
  }

  static String _key(String taskId) => '${StorageKeys.subtaskOutbox}.$taskId';
}

final subtaskOutboxProvider = Provider<SubtaskOutbox>((ref) {
  return SubtaskOutbox(ref.watch(preferencesStoreProvider));
});

class TaskDetailState {
  const TaskDetailState({required this.task, this.pending = const []});

  final Task task;

  /// Ticks this device has made that the server has not confirmed.
  ///
  /// Deliberately separate from [task]: a refresh replaces the server's copy,
  /// and anything living inside it would be wiped. A failed tick vanishing
  /// while the worker believes the stage is done is the worst thing this screen
  /// can do — it is how a piano gets skipped.
  final List<PendingTick> pending;

  PendingTick? pendingFor(String subtaskId) {
    for (final tick in pending) {
      if (tick.subtaskId == subtaskId) return tick;
    }

    return null;
  }

  /// What the screen renders: the server's task with local ticks applied on top.
  ///
  /// A failed tick keeps showing the state the worker chose, not the server's,
  /// so the row reads "this is what you did, and it did not save" rather than
  /// quietly reverting under their hand.
  Task get visible {
    if (pending.isEmpty) return task;

    final nextSubtasks = [
      for (final subtask in task.subtasks)
        switch (pendingFor(subtask.id)) {
          final tick? => subtask.copyWith(done: tick.done),
          null => subtask,
        },
    ];
    final nextStatus = nextSubtasks.isNotEmpty
        ? (nextSubtasks.every((s) => s.done)
              ? 'done'
              : (task.status == 'done' ? 'doing' : task.status))
        : task.status;

    return task.copyWith(subtasks: nextSubtasks, status: nextStatus);
  }

  TaskDetailState copyWith({Task? task, List<PendingTick>? pending}) =>
      TaskDetailState(
        task: task ?? this.task,
        pending: pending ?? this.pending,
      );
}

/// One task's detail, plus the outbox of ticks waiting on the network.
///
/// The workshop has poor wifi and a worker ticks a stage with dirty hands and
/// walks away. Waiting on a round trip before the box moves would make the app
/// feel broken; losing the tick silently would be worse.
class TaskController
    extends AutoDisposeFamilyAsyncNotifier<TaskDetailState, String> {
  bool _disposed = false;

  @override
  Future<TaskDetailState> build(String taskId) async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    // An open detail must reconcile a delete/update performed on web or on
    // another phone. Pending ticks live in the outbox and are restored below.
    ref.watch(taskRealtimeSignalProvider);

    final task = await ref.watch(tasksApiProvider).get(taskId);

    return TaskDetailState(task: task, pending: _restore(taskId, task));
  }

  /// Đọc lại hàng chờ trên đĩa rồi đối chiếu với bản server vừa lấy về.
  ///
  /// Bỏ đi tick nào server ĐÃ ở đúng trạng thái đó: lệnh ấy tới nơi rồi, chỉ
  /// là phản hồi không về được (người thợ rời màn hình giữa chừng, hoặc app bị
  /// thu hồi). Giữ lại thì màn hình báo "chưa lưu được" cho một việc đã lưu,
  /// đẩy người thợ bấm "Thử lại" cho thứ không cần thử lại — và dạy họ rằng
  /// cảnh báo đó không đáng tin, đúng thứ phải giữ cho đáng tin nhất.
  ///
  /// Bỏ luôn tick của việc con không còn trong checklist: không còn gì để thử
  /// lại nữa, cùng lý do đã ghi ở [removeSubtask].
  List<PendingTick> _restore(String taskId, Task task) {
    final outbox = ref.read(subtaskOutboxProvider);
    final saved = outbox.read(taskId);
    if (saved.isEmpty) return const [];

    final onServer = {
      for (final subtask in task.subtasks) subtask.id: subtask.done,
    };
    final unconfirmed = [
      for (final tick in saved)
        if (onServer.containsKey(tick.subtaskId) &&
            onServer[tick.subtaskId] != tick.done)
          tick,
    ];

    if (unconfirmed.length != saved.length) outbox.write(taskId, unconfirmed);

    return unconfirmed;
  }

  /// Pulls the server's copy without touching the outbox.
  ///
  /// Called when a realtime event says the task changed. Invalidating the
  /// provider instead would throw away pending and failed ticks — the same
  /// mistake the inbox thread made with unsent messages.
  Future<void> refresh() async {
    final fresh = await ref.read(tasksApiProvider).get(arg);
    if (_disposed) return;

    final current = state.valueOrNull;
    state = AsyncData(
      TaskDetailState(
        task: current == null ? fresh : _keepInFlight(fresh, current.task),
        pending: current?.pending ?? const [],
      ),
    );
  }

  Future<void> toggleSubtask(String subtaskId, {required bool done}) async {
    final current = state.valueOrNull;
    if (current == null) return;

    // A retry reuses the key of the attempt it is retrying, so the server can
    // recognise it. A fresh tick gets a new one.
    final existing = current.pendingFor(subtaskId);
    final tick = PendingTick(
      subtaskId: subtaskId,
      done: done,
      clientRequestId: existing?.clientRequestId ?? newClientId(),
    );

    // Ghi xuống đĩa TRƯỚC khi gọi mạng: giữa lúc này và lúc có phản hồi,
    // người thợ có thể rời màn hình hoặc hệ điều hành có thể thu hồi app, và
    // tick vẫn phải còn đó khi họ mở lại.
    _publish(current.copyWith(pending: _upsert(current.pending, tick)));

    try {
      final updated = await ref
          .read(tasksApiProvider)
          .setSubtaskDone(
            arg,
            subtaskId,
            done: done,
            clientRequestId: tick.clientRequestId,
          );
      _settle(subtaskId, updated);
      _unitWorkChanged(updated);
    } on AppException catch (error) {
      _fail(subtaskId, error.message);
    } on Object catch (error, stackTrace) {
      // Anything else is a bug, but the tick must still land on "failed" and
      // stay visible. A box that silently springs back reads as "it saved".
      _fail(subtaskId, 'Không lưu được. Vui lòng thử lại.');
      CrashReporting.recordHandled(
        error,
        stackTrace,
        reason: 'tasks: ticking a subtask',
      );
    }
  }

  /// Drops a failed tick the worker chose not to retry.
  void discard(String subtaskId) {
    final current = state.valueOrNull;
    if (current == null) return;

    _publish(
      current.copyWith(
        pending: [
          for (final tick in current.pending)
            if (tick.subtaskId != subtaskId) tick,
        ],
      ),
    );
  }

  Future<void> setStatus(String status) async {
    if (state.valueOrNull == null) return;

    final updated = await ref.read(tasksApiProvider).setStatus(arg, status);
    if (_disposed) return;
    _adopt(updated);
    _unitWorkChanged(updated);
  }

  /// Việc gắn với cây trong Kho vừa đổi trạng thái (tick, xong, mở lại):
  /// server đổi tình trạng cây theo việc. Đọc lại việc để `unit.condition` là
  /// số mới, và báo các màn Kho tải lại.
  void _unitWorkChanged(Task updated) {
    if (_disposed || updated.subject == null) return;
    ref.read(unitWorkRevisionProvider.notifier).state++;
    unawaited(refresh().catchError((Object _) {}));
  }

  /// Chuyển công việc sang công đoạn khác.
  ///
  /// KHÔNG lạc quan như [toggleSubtask]: tick một công đoạn là việc người thợ
  /// làm hàng chục lần một ca ở chỗ sóng yếu, nên nó phải nhúc nhích ngay.
  /// Chuyển công đoạn là việc quản đốc làm vài lần một ngày ở văn phòng, và
  /// một cây đàn nhảy cột rồi nhảy ngược lại vì mạng hỏng là thứ khó tin hơn
  /// nhiều so với một giây chờ.
  Future<void> moveToSection(String? sectionId) async {
    if (state.valueOrNull == null) return;

    final updated = await ref
        .read(tasksApiProvider)
        .moveToSection(arg, sectionId);
    if (_disposed) return;

    _adopt(updated);
  }

  /// Đặt lại danh sách người làm.
  ///
  /// Chờ server như [moveToSection], không lạc quan: gán việc là lời hứa với
  /// một người khác, và một cái tên hiện lên rồi biến mất vì mạng hỏng còn tệ
  /// hơn một giây chờ.
  Future<void> setAssignees(List<String> userIds) =>
      _apply((api) => api.setAssignees(arg, userIds));

  /// Tự nhận việc qua `POST /tasks/{id}/claim` (CV-I2): server thêm mình vào
  /// danh sách, nên không còn bản chụp nào để đè người vừa được thêm.
  ///
  /// API cũ (trước Đợt 5) chưa có route này: Laravel trả 404 không envelope
  /// ([NotFoundException.routeMissing]). Khi đó làm như cũ: gửi
  /// lại cả danh sách đang thấy kèm id của mình. Việc đã bị xoá thì PUT cũng
  /// 404 và lỗi đó vẫn ném ra như trước.
  Future<void> claimSelf(String userId) => _apply((api) async {
    try {
      return await api.claim(arg);
    } on NotFoundException catch (e) {
      // Chỉ 404 "route chưa có" (API cũ) mới đi đường cũ. 404 có envelope
      // của API (`guarded()` → "Not found.") là từ chối thật: PUT bản chụp ở
      // đây chính là lỗi CV-I2 quay lại.
      if (!e.routeMissing) rethrow;
      final ids = state.valueOrNull?.task.assigneeIds ?? const <String>[];
      return api.setAssignees(arg, [...ids, if (!ids.contains(userId)) userId]);
    }
  });

  Future<void> setTitle(String title) =>
      _apply((api) => api.setTitle(arg, title));

  Future<void> setDescription(String description) =>
      _apply((api) => api.setDescription(arg, description));

  Future<void> setPriority(String priority) =>
      _apply((api) => api.setPriority(arg, priority));

  /// null = xoá hạn.
  Future<void> setDueDate(DateTime? dueDate) =>
      _apply((api) => api.setDueDate(arg, dueDate));

  /// Chấm điểm QC. 0 = xoá điểm.
  Future<void> setRating(int rating) =>
      _apply((api) => api.setRating(arg, rating));

  /// Viết một bình luận.
  ///
  /// §B3: QC không đạt thì bình luận rồi kéo cây về. Đây là chỗ duy nhất trong
  /// cả luồng ghi lại LÝ DO — nhật ký hoạt động chỉ biết cây đã bị chuyển cột.
  Future<void> comment(
    String body, {
    List<String> mentionedUserIds = const [],
  }) => _apply(
    (api) => api.comment(arg, body, mentionedUserIds: mentionedUserIds),
  );

  /// Thêm việc con; trả bản server của lượt POST (id việc con mới nằm ở
  /// đó), null khi màn chưa có dữ liệu. Chỗ gọi lấy id từ phản hồi này chứ
  /// không từ state: realtime có thể thay state giữa chừng.
  Future<Task?> addSubtask(String title) =>
      _apply((api) => api.addSubtask(arg, title));

  /// Áp dụng mẫu việc con vào công việc đang mở (nối vào cuối hoặc thay thế).
  Future<Task?> applyChecklistTemplate({
    required String templateId,
    String mode = 'append',
    bool force = false,
  }) => _apply(
    (api) => api.applyChecklistTemplate(
      arg,
      templateId: templateId,
      mode: mode,
      force: force,
    ),
  );

  Future<void> renameSubtask(String subtaskId, String title) =>
      _apply((api) => api.renameSubtask(arg, subtaskId, title));

  /// Giao/gỡ người làm một việc con. Không lạc quan: hiện lại đúng cái máy
  /// chủ trả về (tên người do server tra), lỗi thì ném cho chỗ gọi báo.
  Future<void> assignSubtask(String subtaskId, String? userId) =>
      _apply((api) => api.assignSubtask(arg, subtaskId, userId));

  /// Xoá một việc con.
  ///
  /// Dọn luôn tick đang chờ của nó nếu có: giữ lại một dòng lỗi "chưa lưu
  /// được" cho một việc con vừa biến mất là để người dùng bấm "Thử lại" vào
  /// một thứ không còn tồn tại.
  Future<void> removeSubtask(String subtaskId) async {
    await _apply((api) => api.removeSubtask(arg, subtaskId));
    discard(subtaskId);
  }

  /// Đặt lại nhãn của việc. LẠC QUAN: dải nhãn đổi ngay dưới ngón tay, rồi
  /// theo bản server. Lỗi thì hoàn tác về nhãn cũ và NÉM lại để chỗ gọi báo
  /// ("Không lưu được nhãn.") — một nhãn lặng lẽ biến mất đọc như đã lưu.
  ///
  /// Các lượt NỐI ĐUÔI nhau như [setCustomField]: dải nhãn đổi ngay, nhưng
  /// lượt gửi sau chờ lượt trước về. Lượt cuối hỏng thì dải về nhãn SERVER
  /// ĐÃ XÁC NHẬN gần nhất ([_labelsConfirmed]) — không về nhãn lượt liền
  /// trước đã xin: lượt đó có thể cũng đã hỏng, và hiện nó là hiện thứ chưa
  /// từng được lưu.
  Future<void> setLabels(List<String> labels) {
    final current = state.valueOrNull;
    if (current == null) return Future<void>.value();

    final next = List<String>.unmodifiable(labels);
    // Đầu chuỗi: nhãn đang hiện là bản server (không lượt nào bay).
    if ((_inFlight[_Field.labels] ?? 0) == 0) {
      _labelsConfirmed = current.task.labels;
    }
    state = AsyncData(
      current.copyWith(task: current.task.copyWith(labels: next)),
    );
    _inFlight[_Field.labels] = (_inFlight[_Field.labels] ?? 0) + 1;

    final run = _labelsQueue.then((_) => _sendLabels(next));
    // Hàng đợi không mang lỗi: lượt trước hỏng thì lượt sau vẫn chạy.
    _labelsQueue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> _labelsQueue = Future<void>.value();

  /// Nhãn server xác nhận gần nhất trong chuỗi lượt nhãn đang bay.
  List<String> _labelsConfirmed = const [];

  Future<void> _sendLabels(List<String> labels) async {
    void land() => _inFlight[_Field.labels] = _inFlight[_Field.labels]! - 1;

    try {
      final updated = await ref.read(tasksApiProvider).setLabels(arg, labels);
      land();
      _labelsConfirmed = updated.labels;
      _adopt(updated);
    } on Object {
      land();
      final latest = state.valueOrNull;
      // Còn lượt sau đang bay thì lượt sau quyết dải nhãn; lượt cuối hỏng thì
      // về nhãn server đã xác nhận.
      if (!_disposed &&
          latest != null &&
          (_inFlight[_Field.labels] ?? 0) == 0) {
        state = AsyncData(
          latest.copyWith(task: latest.task.copyWith(labels: _labelsConfirmed)),
        );
      }
      rethrow;
    }
  }

  /// Bật/tắt thích của [userId] (người đang đăng nhập). Lạc quan như
  /// [setLabels]; lỗi thì hoàn tác và ném ("Không thích được.").
  Future<void> toggleLike(String userId) => _optimistic(
    _Field.likes,
    (task) => task.copyWith(
      likes: task.isLikedBy(userId)
          ? [
              for (final id in task.likes)
                if (id != userId) id,
            ]
          : [...task.likes, userId],
    ),
    (api) => api.toggleLike(arg),
    (before, latest) => latest.copyWith(likes: before.likes),
  );

  Future<void> setArchived(bool archived) =>
      _apply((api) => api.setArchived(arg, archived));

  /// null = xoá ngày bắt đầu.
  Future<void> setStartDate(DateTime? startDate) =>
      _apply((api) => api.setStartDate(arg, startDate));

  /// Ghi MỘT trường tuỳ chỉnh.
  ///
  /// Server thay CẢ map `custom_fields`, nên gộp giá trị mới vào map đang có
  /// rồi gửi cả map. Gửi riêng một trường là xoá mọi trường khác — trả 200,
  /// không ai biết. null = xoá giá trị của trường này (giữ khoá với null).
  ///
  /// Các lượt nối đuôi nhau: lượt sau chờ lượt trước xong rồi mới gộp vào map
  /// LÚC ĐÓ (đã có giá trị lượt trước nếu server nhận). Chạy song song thì hai
  /// lượt cùng gộp từ map cũ, và lượt về sau xoá giá trị của lượt kia.
  Future<void> setCustomField(String fieldId, Object? value) {
    final run = _customFieldsQueue.then(
      (_) => _apply((api) {
        final current = state.valueOrNull?.task.customFields ?? const {};
        return api.setCustomFields(arg, {...current, fieldId: value});
      }),
    );
    // Hàng đợi không mang lỗi: lượt trước hỏng thì lượt sau vẫn chạy. Lỗi vẫn
    // tới chỗ gọi qua `run`.
    _customFieldsQueue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> _customFieldsQueue = Future<void>.value();

  /// Ghim / bỏ ghim lên đầu cột. Chờ server: thứ tự do server sắp.
  /// Nhân bản nhanh khi API không có `tasks.copy` (web `handleDuplicate`):
  /// `POST /tasks` "(bản sao)". Trả việc mới; việc đang mở không đổi.
  Future<Task?> duplicate() async {
    final task = state.valueOrNull?.task;
    if (task == null) return null;
    return ref.read(tasksApiProvider).duplicate(task);
  }

  /// Lặp lại (`recurrence`); null = không lặp.
  Future<void> setRecurrence(TaskRecurrence? recurrence) =>
      _apply((api) => api.setRecurrence(arg, recurrence));

  /// Việc phải xong trước (`depends_on`, cả danh sách).
  Future<void> setDependsOn(List<String> ids) =>
      _apply((api) => api.setDependsOn(arg, ids));

  /// Loại việc lẻ; null = bỏ chọn.
  Future<void> setLooseKind(String? kind) =>
      _apply((api) => api.setLooseKind(arg, kind));

  /// Khách của việc trong danh sách khách Bán hàng; null = bỏ chọn.
  Future<void> setCustomer(String? customerId) =>
      _apply((api) => api.setCustomer(arg, customerId));

  /// Chi phí việc lẻ (đồng); null = xoá.
  Future<void> setCost(int? cost) => _apply((api) => api.setCost(arg, cost));

  /// Điểm KPI (`PUT /tasks/{id}/points`); null = về mặc định kế hoạch.
  Future<void> setPoints(int? points) =>
      _apply((api) => api.setPoints(arg, points));

  /// Gắn / gỡ cây trong Kho (`PUT /tasks/{id}/subject`). Cây đổi việc nên
  /// báo Kho tải lại.
  Future<void> setSubject(String? unitId) async {
    final updated = await _apply((api) => api.setSubject(arg, unitId));
    if (updated == null || _disposed) return;
    // Gỡ cây thì `subject` đã null — vẫn báo Kho (cây cũ hết việc).
    ref.read(unitWorkRevisionProvider.notifier).state++;
    unawaited(refresh().catchError((Object _) {}));
  }

  Future<void> setPinned(bool pinned) =>
      _apply((api) => api.setPinned(arg, pinned));

  /// Báo vấn đề (ghi chú + ảnh) — ai sửa được việc, kể cả việc khoá.
  Future<void> reportIssue(
    String note, {
    List<CommentUpload> photos = const [],
  }) => _apply((api) => api.reportIssue(arg, note, photos: photos));

  /// Tắt cờ vấn đề — chỉ quản lý kế hoạch.
  Future<void> resolveIssue() => _apply((api) => api.resolveIssue(arg));

  /// Khoá / mở khoá (chủ / quản lý kế hoạch).
  Future<void> setLocked(bool locked) =>
      _apply((api) => api.setLocked(arg, locked));

  /// Tự theo dõi / bỏ theo dõi.
  Future<void> setFollowing(bool following) =>
      _apply((api) => api.setFollowing(arg, following));

  /// Đặt lại TOÀN BỘ người theo dõi.
  Future<void> setFollowers(List<String> userIds) =>
      _apply((api) => api.setFollowers(arg, userIds));

  /// Tạo việc con đủ trường trong MỘT lượt POST (Nhóm 2). Trả bản server
  /// như [addSubtask].
  Future<Task?> createSubtask({
    required String title,
    String? description,
    DateTime? startDate,
    DateTime? dueDate,
    String? assigneeId,
  }) => _apply(
    (api) => api.createSubtask(
      arg,
      title: title,
      description: description,
      startDate: startDate,
      dueDate: dueDate,
      assigneeId: assigneeId,
    ),
  );

  /// null = xoá hạn việc con.
  Future<void> setSubtaskDueDate(String subtaskId, DateTime? dueDate) =>
      _apply((api) => api.setSubtaskDueDate(arg, subtaskId, dueDate));

  /// null = xoá ngày bắt đầu việc con.
  Future<void> setSubtaskStartDate(String subtaskId, DateTime? startDate) =>
      _apply((api) => api.setSubtaskStartDate(arg, subtaskId, startDate));

  /// Rỗng = xoá ghi chú việc con.
  Future<void> setSubtaskDescription(String subtaskId, String description) =>
      _apply((api) => api.setSubtaskDescription(arg, subtaskId, description));

  /// Kéo thả việc con: [subtaskId] đứng ngay sau [afterId] (null = đầu).
  ///
  /// LẠC QUAN: danh sách đổi chỗ ngay dưới ngón tay (thả xong mà dòng nhảy
  /// về chỗ cũ một giây là thả lại lần nữa). Lỗi thì trả THỨ TỰ cũ trên bản
  /// mới nhất — không trả cả ảnh chụp cũ, kẻo xoá tick vừa về — rồi ném.
  Future<void> moveSubtask(String subtaskId, {required String? afterId}) =>
      _optimistic(
        _Field.order,
        (task) => task.copyWith(
          subtasks: _placeAfter(task.subtasks, subtaskId, afterId),
        ),
        (api) => api.moveSubtask(arg, subtaskId, afterId: afterId),
        (before, latest) => latest.copyWith(
          subtasks: _ordered(latest.subtasks, [
            for (final s in before.subtasks) s.id,
          ]),
        ),
      );

  /// Bình luận kèm tệp (multipart `files[]`). Thân rỗng được.
  Future<void> commentWithFiles(
    String body, {
    List<String> mentionedUserIds = const [],
    required List<CommentUpload> files,
  }) => _apply(
    (api) => api.commentWithFiles(
      arg,
      body,
      mentionedUserIds: mentionedUserIds,
      files: files,
    ),
  );

  /// Gỡ một tệp kèm bình luận.
  Future<void> deleteCommentAttachment(String commentId, String attachmentId) =>
      _apply(
        (api) => api.deleteCommentAttachment(arg, commentId, attachmentId),
      );

  Future<void> deleteAttachment(String attachmentId) =>
      _apply((api) => api.deleteAttachment(arg, attachmentId));

  /// Đính ảnh/tệp vào việc con (`checklist_item_id`) và nạp lại chi tiết.
  Future<void> attachToSubtask(
    String itemId,
    String filePath, {
    String? filename,
  }) async {
    final api = ref.read(tasksApiProvider);
    await api.attach(
      arg,
      filePath,
      filename: filename,
      checklistItemId: itemId,
    );
    await refresh();
  }

  Future<void> deleteComment(String commentId) =>
      _apply((api) => api.deleteComment(arg, commentId));

  /// Hiện [change] ngay, gọi API, rồi theo bản server. Lỗi thì ném lại cho chỗ
  /// gọi báo, sau khi [revert] trả ĐÚNG trường đã đổi về giá trị trước
  /// ([before]) trên bản MỚI NHẤT ([latest]).
  ///
  /// Không đặt lại cả việc về ảnh chụp cũ: trong lúc lượt này bay, một lượt
  /// ghi khác có thể đã được server xác nhận và nằm trong state — ảnh chụp cũ
  /// sẽ xoá nó đi mà không ai hay.
  Future<void> _optimistic(
    _Field field,
    Task Function(Task task) change,
    Future<Task> Function(TasksApi api) call,
    Task Function(Task before, Task latest) revert,
  ) async {
    final current = state.valueOrNull;
    if (current == null) return;

    state = AsyncData(current.copyWith(task: change(current.task)));
    _inFlight[field] = (_inFlight[field] ?? 0) + 1;
    var landed = false;
    void land() {
      if (landed) return;
      landed = true;
      _inFlight[field] = _inFlight[field]! - 1;
    }

    try {
      final updated = await call(ref.read(tasksApiProvider));
      land();
      if (_disposed) return;
      final latest = state.valueOrNull ?? current;
      state = AsyncData(
        latest.copyWith(task: _keepInFlight(updated, latest.task)),
      );
    } on Object {
      land();
      if (!_disposed) {
        final latest = state.valueOrNull ?? current;
        state = AsyncData(
          latest.copyWith(task: revert(current.task, latest.task)),
        );
      }
      rethrow;
    }
  }

  /// Gọi API rồi thay công việc trong state bằng bản server trả về.
  ///
  /// Không lạc quan, và có lý do: mọi thứ đi qua đây đều là sửa dữ liệu điều
  /// phối — hạn, ưu tiên, người làm. Chúng được sửa vài lần một ngày, và một
  /// giá trị hiện lên rồi lặng lẽ quay về cũ vì mạng hỏng thì tệ hơn nhiều so
  /// với một giây chờ. Tick việc con thì ngược lại, nên nó có đường riêng.
  Future<Task?> _apply(Future<Task> Function(TasksApi api) call) async {
    if (state.valueOrNull == null) return null;

    final Task updated;
    try {
      updated = await call(ref.read(tasksApiProvider));
    } on AppException catch (error) {
      // 423: ai đó vừa khoá việc ở máy khác. Lỗi vẫn ném (câu của server
      // hiện lên), và bản mới được tải để màn ẩn nút sửa, hiện "Đã khoá".
      if (isTaskLockedError(error) && !_disposed) {
        unawaited(refresh().catchError((Object _) {}));
      }
      rethrow;
    }
    if (_disposed) return updated;

    _adopt(updated);
    return updated;
  }

  /// Nhận bản server trả về cho một lượt ghi chờ server.
  ///
  /// Áp lên state MỚI NHẤT, không lên ảnh chụp trước `await`: trong lúc lượt
  /// này bay, người thợ có thể đã tick một việc con (hàng chờ `pending`) hoặc
  /// tick đã báo lỗi. Ghi lại ảnh chụp cũ là xoá dòng "chưa lưu được" khỏi màn
  /// hình trong khi đĩa vẫn nhớ — đúng kiểu tick bị bỏ sót lặng lẽ. Chỉ thay
  /// `task`; `pending` giữ nguyên nên không cần ghi lại đĩa.
  void _adopt(Task updated) {
    final latest = state.valueOrNull;
    if (_disposed || latest == null) return;
    // Phản hồi này là nhãn SERVER mới nhất: lượt nhãn đang bay mà hỏng thì
    // về đây, không về ảnh chụp đầu chuỗi (rà soát Task 10).
    _labelsConfirmed = updated.labels;
    state = AsyncData(
      latest.copyWith(task: _keepInFlight(updated, latest.task)),
    );
  }

  /// Số lượt lạc quan đang bay, theo từng trường.
  final _inFlight = <_Field, int>{};

  /// Bản [server] nhưng GIỮ trường đang có lượt lạc quan bay (lấy từ [shown]).
  ///
  /// Bản server của một lượt ghi khác có thể được dựng TRƯỚC khi server nhận
  /// lượt nhãn / thích, nên mang giá trị cũ. Áp thẳng nó là nhãn vừa chọn bật
  /// về cũ, và ở lại cũ nếu lượt kia về sau cùng. Lượt lạc quan tự về (hoặc
  /// tự hoàn tác) sẽ đặt trường của nó.
  Task _keepInFlight(Task server, Task shown) => server.copyWith(
    labels: (_inFlight[_Field.labels] ?? 0) > 0 ? shown.labels : null,
    likes: (_inFlight[_Field.likes] ?? 0) > 0 ? shown.likes : null,
    // Thứ tự đang kéo: nội dung việc con theo server, THỨ TỰ theo màn.
    subtasks: (_inFlight[_Field.order] ?? 0) > 0
        ? _ordered(server.subtasks, [for (final s in shown.subtasks) s.id])
        : null,
  );

  /// [items] với [id] chuyển tới ngay sau [afterId] (null = đầu).
  static List<Subtask> _placeAfter(
    List<Subtask> items,
    String id,
    String? afterId,
  ) {
    final moving = items.where((s) => s.id == id).toList();
    if (moving.isEmpty) return items;
    final rest = [
      for (final s in items)
        if (s.id != id) s,
    ];
    final at = afterId == null
        ? 0
        : rest.indexWhere((s) => s.id == afterId) + 1;

    return [...rest]..insert(at.clamp(0, rest.length), moving.first);
  }

  /// [items] xếp theo [ids]; việc con không có trong [ids] (vừa thêm ở máy
  /// khác) giữ thứ tự server, đứng cuối.
  static List<Subtask> _ordered(List<Subtask> items, List<String> ids) {
    final rank = {for (var i = 0; i < ids.length; i++) ids[i]: i};
    final known = [
      for (final s in items)
        if (rank.containsKey(s.id)) s,
    ]..sort((a, b) => rank[a.id]!.compareTo(rank[b.id]!));

    return [
      ...known,
      for (final s in items)
        if (!rank.containsKey(s.id)) s,
    ];
  }

  /// Đặt state mới VÀ ghi hàng chờ xuống đĩa, trong một lời gọi.
  ///
  /// Mọi chỗ đổi `pending` phải đi qua đây. Để hai việc đó ở hai chỗ là mời
  /// một chỗ nào đó quên ghi, và khi ấy màn hình nói một đằng còn đĩa nhớ một
  /// nẻo — sai lặng lẽ, đúng kiểu đã làm mất tick ngay từ đầu.
  void _publish(TaskDetailState next) {
    state = AsyncData(next);

    // Không chờ lần ghi đĩa: ô phải nhúc nhích ngay dưới ngón tay. Lần đọc kế
    // tiếp vẫn thấy giá trị mới, vì SharedPreferences cập nhật bộ nhớ đệm ngay
    // khi được gọi chứ không đợi ghi xong.
    //
    // Và ghi đĩa hỏng thì KHÔNG được kéo theo thao tác chính. Ghi hàng chờ là
    // hiệu ứng phụ: mất nó thì tick vẫn gửi lên server bình thường, chỉ là
    // không sống sót qua một lần đóng app. Ném ra ở đây sẽ biến một sự cố lưu
    // trữ thành một cái tick không bấm được — đổi một mất mát nhỏ lấy một mất
    // mát lớn. Cùng lập luận với `TaskActivityService::safely()` bên API.
    try {
      ref.read(subtaskOutboxProvider).write(arg, next.pending);
    } on Object {
      // Cố ý nuốt: không có gì người dùng làm được với lỗi này.
    }
  }

  /// The server confirmed the tick: take it out of the outbox and adopt the
  /// server's copy of the task.
  void _settle(String subtaskId, Task updated) {
    final current = state.valueOrNull;
    if (_disposed || current == null) return;

    _publish(
      TaskDetailState(
        task: updated,
        pending: [
          for (final tick in current.pending)
            if (tick.subtaskId != subtaskId) tick,
        ],
      ),
    );
  }

  void _fail(String subtaskId, String reason) {
    final current = state.valueOrNull;
    if (_disposed || current == null) return;

    _publish(
      current.copyWith(
        pending: [
          for (final tick in current.pending)
            if (tick.subtaskId == subtaskId)
              tick.copyWith(error: reason)
            else
              tick,
        ],
      ),
    );
  }

  static List<PendingTick> _upsert(
    List<PendingTick> pending,
    PendingTick tick,
  ) {
    return [
      for (final existing in pending)
        if (existing.subtaskId != tick.subtaskId) existing,
      tick,
    ];
  }
}

final taskDetailProvider =
    AutoDisposeAsyncNotifierProvider.family<
      TaskController,
      TaskDetailState,
      String
    >(TaskController.new);

/// Trường có đường ghi lạc quan riêng trong [TaskController].
enum _Field { labels, likes, order }
