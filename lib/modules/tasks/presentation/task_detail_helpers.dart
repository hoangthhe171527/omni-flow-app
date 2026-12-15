part of 'task_detail_page.dart';

/// Quyền trên MỘT việc cho các màn chi tiết, theo API:
/// - [manager]: `tasks.write` + quản lý được việc (`ProjectAccessService::
///   canManage` — chủ / quản lý kế hoạch, `manage.all`; việc cá nhân thì
///   người tạo). Điểm KPI, ghim, khoá, nhân bản, cây trong Kho.
/// - [edit]: [manager] + việc chưa khoá — mọi `PUT /tasks/{id}`
///   (`UpdateTask::assertCanManageTasks`).
/// - [write]: `tasks.write`, không phải người xem kế hoạch, việc chưa khoá.
/// - [moderate]: xoá bình luận người khác (quản lý được việc).
class _TaskPerms {
  const _TaskPerms({
    required this.viewer,
    required this.manager,
    required this.edit,
    required this.write,
    required this.complete,
    required this.completeParent,
    required this.comment,
    required this.like,
    required this.moderate,
  });

  factory _TaskPerms.of(
    WidgetRef ref,
    Task task,
    String? me,
    TaskAccess access,
  ) {
    // Người XEM của kế hoạch (vai đọc từ `GET /projects/{id}`): server chặn
    // MỌI lượt ghi việc, kể cả bình luận — nên ẩn hết như việc đã khoá.
    final viewer = _isPlanViewer(ref, task, me);
    final locked = task.isLocked;
    final moderate =
        !viewer && canManageTask(ref, task, me, manageAll: access.isAssigner);
    final manager = moderate && access.canUpdate;
    final edit = manager && !locked;
    final complete = access.canComplete && !locked && !viewer;

    return _TaskPerms(
      viewer: viewer,
      manager: manager,
      edit: edit,
      write: (access.canUpdate || access.canComplete) && !locked && !viewer,
      complete: complete,
      completeParent:
          complete &&
          task.canCompleteParentTask(canManage: moderate && !locked),
      comment: access.canComplete && !viewer,
      like: (access.canUpdate || access.canComplete) && !viewer,
      moderate: moderate,
    );
  }

  final bool viewer;
  final bool manager;
  final bool edit;
  final bool write;
  final bool complete;
  final bool completeParent;
  final bool comment;
  final bool like;
  final bool moderate;
}

/// Quản lý được việc + `tasks.write`, không phải người xem (⋯ việc).
bool _canEditTask(WidgetRef ref, Task task, String? me, TaskAccess access) =>
    access.canUpdate &&
    !_isPlanViewer(ref, task, me) &&
    canManageTask(ref, task, me, manageAll: access.isAssigner);

/// Mở "Thông tin thêm" (artifact viec-the-them).
void _openMore(BuildContext context, String taskId) {
  unawaited(
    Navigator.of(context).push(
      omniPageRoute<void>(
        context: context,
        builder: (_) => TaskMoreInfoPage(taskId: taskId),
      ),
    ),
  );
}

/// Ngày bắt đầu và hạn trong một sheet. Gửi `start_date` khi đổi ngày, rồi
/// đi đường đổi hạn hiện có (`due_date`, không bao giờ `due_at`).
Future<void> _editTime(
  BuildContext context,
  TaskDetailActions actions,
  Task task,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final chosen = await showTaskTimeSheet(
    context,
    start: task.startDate,
    due: task.dueDate,
  );
  if (chosen == null) return;

  await _guard(messenger, () async {
    await actions.editStartDate(task, chosen.start);
    await actions.editDueDate(task, chosen.due);
  });
}

/// Lỗi API hiện snackbar; mọi thứ khác nổ ra như một lỗi lập trình.
Future<void> _guard(
  ScaffoldMessengerState messenger,
  Future<void> Function() run,
) async {
  try {
    await run();
  } on AppException catch (e) {
    showOmniToast(null, e.message, messenger: messenger);
  }
}

/// Sheet Nhãn màu ở chế độ bật/tắt; mỗi lần bật/tắt gửi cả danh sách mới
/// (`labels[]`) tính từ bản đang hiện — lạc quan, lỗi thì hoàn tác và báo.
Future<void> _openLabels(
  BuildContext context,
  String taskId,
  TaskController controller,
  Task task,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context);

  await showLabelsSheet(
    context,
    selected: task.labels.toSet(),
    onToggle: (code) {
      final current =
          container.read(taskDetailProvider(taskId)).valueOrNull?.task.labels ??
          task.labels;
      final next = current.contains(code)
          ? [
              for (final c in current)
                if (c != code) c,
            ]
          : [...current, code];
      unawaited(
        controller
            .setLabels(next)
            .then<void>(
              (_) {},
              onError: (Object _) => showOmniToast(
                null,
                'Không lưu được nhãn.',
                messenger: messenger,
              ),
            ),
      );
    },
  );
}

/// Kế hoạch chứa việc (null: việc cá nhân, hoặc chưa đọc được kế hoạch).
TaskProject? _projectOf(WidgetRef ref, Task task) {
  final projectId = task.projectId;
  if (projectId == null) return null;

  return ref.watch(taskProjectProvider(projectId)).valueOrNull;
}

/// Người đang cầm máy mang vai `viewer` ghi rõ trong kế hoạch của việc
/// (`assertCanEditTasks`). Chưa đọc được kế hoạch thì không coi là viewer —
/// server vẫn chặn, và câu 403 của nó hiện lên.
bool _isPlanViewer(WidgetRef ref, Task task, String? me) =>
    _projectOf(ref, task)?.isViewer(me) ?? false;

/// Quản lý được việc (`ProjectAccessService::canManage`): `manage.all`; việc
/// cá nhân thì người tạo; việc trong kế hoạch thì chủ / quản lý, hoặc kế
/// hoạch legacy không chủ. Kế hoạch chưa đọc được thì chỉ `manage.all`.
bool canManageTask(
  WidgetRef ref,
  Task task,
  String? me, {
  required bool manageAll,
}) {
  if (manageAll) return true;
  if (task.projectId == null) return me != null && task.createdBy == me;

  return _projectOf(ref, task)?.canManage(me, manageAll: false) ?? false;
}

/// Báo vấn đề: tấm ghi chú + ảnh → `POST /tasks/{id}/issue`. Bảng và đơn đọc
/// lại để nổi cờ đỏ.
Future<void> _reportIssue(
  BuildContext context,
  TaskController controller,
) async {
  final draft = await showReportIssueSheet(context, taskId: controller.arg);
  if (draft == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context);
  try {
    await controller.reportIssue(draft.note, photos: draft.photos);
    container.read(taskRealtimeSignalProvider.notifier).bump();
    showOmniToast(null, 'Đã báo vấn đề.', messenger: messenger);
  } on AppException catch (e) {
    showOmniToast(null, e.message, messenger: messenger);
  }
}

/// Chọn khách của việc (danh sách khách Bán hàng) → `controller.setCustomer`.
Future<void> _pickCustomer(
  BuildContext context,
  CustomerPicker picker,
  TaskController controller,
  Task task,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final picked = await picker(context, selectedId: task.customerId);
  if (picked == null) return;
  final next = picked.cleared ? null : picked.id;
  if (next == task.customerId) return;

  await _guard(messenger, () => controller.setCustomer(next));
}

/// Chọn mức ưu tiên → `actions.editPriority`.
Future<void> _editPriority(
  BuildContext context,
  TaskDetailActions actions,
  Task task,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final tones = OmniTaskTones.of(context);
  // Khoá lấy từ `kPriorities` (high / med / low): đúng giá trị
  // `actions.editPriority` vẫn gửi từ trước tới nay, không phải "medium".
  final keys = kPriorities.keys.toList();
  final picked = await showOptionSheet(
    context,
    title: 'Mức ưu tiên',
    selected: keys.indexOf(task.priority == 'medium' ? 'med' : task.priority),
    items: [
      for (final key in keys)
        OptionItem(
          label: kPriorities[key]!,
          round: true,
          color: switch (key) {
            'high' => tones.priorityHigh,
            'med' => tones.priorityNormal,
            _ => tones.priorityLow,
          },
        ),
    ],
  );
  if (picked == null) return;

  await _guard(messenger, () => actions.editPriority(task, keys[picked]));
}
