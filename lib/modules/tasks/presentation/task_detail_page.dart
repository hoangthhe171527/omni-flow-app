import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/config/web_links.dart';
import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/module/customer_picker.dart';
import '../../../core/module/workshop_points.dart';
import '../../../core/utils/copy_link.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/platform/omni_motion_scope.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/api_capabilities.dart';
import '../../../security/session/session_controller.dart';
import '../../customers/routes.dart';
import '../../plans/routes.dart';
import '../application/task_controller.dart';
import '../application/task_detail_actions.dart';
import '../application/tasks_providers.dart';
import '../data/tasks_api.dart';
import '../domain/custom_field.dart';
import '../domain/task.dart';
import '../domain/task_permissions.dart';
import '../domain/task_points.dart';
import '../domain/task_project.dart';
import '../domain/task_status_labels.dart';
import '../domain/task_unit_option.dart';
import '../routes.dart';
import 'widgets/activity_log.dart';
import 'widgets/assign_task_sheet.dart';
import 'widgets/comment_section.dart';
import 'widgets/due_chip.dart';
import 'widgets/edit_sheets.dart';
import 'widgets/followers_sheet.dart';
import 'widgets/labels_sheet.dart';
import 'widgets/reminder_sheet.dart';
import 'widgets/task_detail/breadcrumb.dart';
import 'widgets/task_detail/comment_bar.dart';
import 'widgets/task_detail/copy_task_sheet.dart';
import 'widgets/task_detail/custom_fields_card.dart';
import 'widgets/task_detail/description_card.dart';
import 'widgets/task_detail/detail_header.dart';
import 'widgets/task_detail/files_card.dart';
import 'widgets/task_detail/label_strip.dart';
import 'widgets/task_detail/option_sheet.dart';
import 'widgets/task_detail/depends_sheet.dart';
import 'widgets/task_detail/points_sheet.dart';
import 'widgets/task_detail/repeat_sheet.dart';
import 'widgets/task_detail/unit_link_sheet.dart';
import 'widgets/task_detail/subtasks_card.dart';
import 'widgets/task_detail/task_info_card.dart';
import 'widgets/task_detail/task_menu_sheet.dart';
import 'widgets/task_detail/title_row.dart';
import 'widgets/task_detail/issue_widgets.dart';

part 'task_more_page.dart';

part 'task_detail_loaded.dart';
part 'task_detail_helpers.dart';

/// Chi tiết một việc (`TaskDetail.dc.html`).
///
/// Nửa trên (Task 8 của Việc mới): header kính có tên việc hiện khi cuộn,
/// dải nhãn, tiêu đề có ô tích, breadcrumb kế hoạch › nhóm, thẻ thông tin
/// (người làm, thời gian, đánh giá + thích, ưu tiên) và thẻ mô tả. Nửa dưới
/// (Task 9): trường tuỳ chỉnh, việc con, tệp, bình luận, nhật ký; ô bình luận
/// cố định ở đáy; ⋯ mở menu việc chia nhóm.
///
/// Từng khối là một widget riêng dưới `widgets/task_detail/`; file này chỉ
/// XẾP chúng và nối sheet với controller / [TaskDetailActions].
class TaskDetailPage extends ConsumerStatefulWidget {
  const TaskDetailPage({super.key, required this.taskId});

  final String taskId;

  @override
  ConsumerState<TaskDetailPage> createState() => _TaskDetailPageState();
}

class _TaskDetailPageState extends ConsumerState<TaskDetailPage> {
  final _scroll = ScrollController();
  final _titleShown = ValueNotifier(false);
  final _titleKey = GlobalKey();
  final _menuButtonKey = GlobalKey(debugLabel: 'TaskMenuButton');

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _titleShown.dispose();
    super.dispose();
  }

  /// Tên việc lên header khi dòng tiêu đề trong thân đã khuất dưới header.
  void _onScroll() {
    // Vị trí cuộn đổi TRƯỚC khi khung mới được xếp: đo sau khung đó, nếu
    // không thì đọc vị trí cũ của dòng tiêu đề.
    if (_measureQueued) return;
    _measureQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureQueued = false;
      _measure();
    });
  }

  bool _measureQueued = false;

  void _measure() {
    final box = _titleKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !mounted) return;
    final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    final headerBottom =
        MediaQuery.paddingOf(context).top + DetailHeader.height;
    _titleShown.value = bottom <= headerBottom;
  }

  @override
  Widget build(BuildContext context) {
    final taskId = widget.taskId;
    final detail = ref.watch(taskDetailProvider(taskId));
    final access = ref.watch(taskAccessProvider);
    final loadedTask = detail.valueOrNull?.visible;
    final me = ref.watch(sessionProvider.select((s) => s.user?.id));
    bool api(String name) => ref.watch(apiSupportsProvider(name));
    // ⋯ việc (artifact viec-the-menu): chỉ quản lý kế hoạch thấy các mục
    // ghi; ai cũng còn "Sao chép liên kết".
    final manager =
        loadedTask != null && _canEditTask(ref, loadedTask, me, access);
    // Việc Đàn cơ / Đàn điện (artifact Dt3vr79U9HmHjf2wyY7GZf): không Ghim,
    // không Khoá (việc đã khoá vẫn có Mở khoá).
    final workshop =
        loadedTask != null &&
        (_projectOf(ref, loadedTask)?.isWorkshop ?? false);
    final groups = loadedTask == null
        ? const <List<TaskMenuAction>>[]
        : taskMenuGroups(
            canManage: manager,
            archived: loadedTask.archived,
            canPin: api(ApiCapability.taskPin) && !workshop,
            pinned: loadedTask.isPinned,
            canLock:
                api(ApiCapability.taskLock) &&
                manager &&
                (!workshop || loadedTask.isLocked),
            locked: loadedTask.isLocked,
            canResolveIssue: loadedTask.issue != null && manager,
          );

    return Scaffold(
      // Nền xám để các thẻ nhóm lồng nổi lên.
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      // Nội dung chạy dưới các nút kính và nhoè dần (OmniScrollEdge).
      extendBodyBehindAppBar: true,
      appBar: DetailHeader(
        title: loadedTask?.title ?? '',
        titleShown: _titleShown,
        // Không mục nào hiện thì không có ⋯.
        menu: groups.isEmpty
            ? null
            : IconButton(
                key: _menuButtonKey,
                tooltip: 'Tuỳ chọn công việc',
                onPressed: () => _openMenu(context, loadedTask!, groups),
                style: IconButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  maximumSize: const Size(44, 44),
                  padding: EdgeInsets.zero,
                  shape: const CircleBorder(),
                ),
                icon: Icon(
                  LucideIcons.ellipsis,
                  size: OmniIconSize.lg,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
      ),
      body: OmniTopBarOverlap.wrap(
        child: OmniAsyncView(
          value: detail,
          onRetry: () => ref.invalidate(taskDetailProvider(taskId)),
          data: (state) => _Loaded(
            taskId: taskId,
            state: state,
            scroll: _scroll,
            titleKey: _titleKey,
          ),
        ),
      ),
    );
  }

  /// Menu ⋯ việc (artifact viec-the-menu): sheet có tên việc + "Tạo lúc …
  /// · Hạn …", rồi chạy mục đã chọn.
  Future<void> _openMenu(
    BuildContext context,
    Task task,
    List<List<TaskMenuAction>> groups,
  ) async {
    final controller = ref.read(taskDetailProvider(widget.taskId).notifier);
    final copySheet = ref.read(apiSupportsProvider(ApiCapability.taskCopy));
    final action = await showTaskMenuSheet(
      context,
      title: task.title,
      subtitle: _menuSubtitle(task),
      groups: groups,
      copySheet: copySheet,
    );
    if (action == null || !context.mounted) return;

    switch (action) {
      case TaskMenuAction.resolveIssue:
        await _flag(
          context,
          controller.resolveIssue,
          'Đã tắt cờ vấn đề.',
          bumpBoard: true,
        );
      case TaskMenuAction.pin:
      case TaskMenuAction.unpin:
        await _flag(
          context,
          () => controller.setPinned(action == TaskMenuAction.pin),
          action == TaskMenuAction.pin ? 'Đã ghim lên đầu cột.' : 'Đã bỏ ghim.',
          bumpBoard: true,
        );
      case TaskMenuAction.lock:
      case TaskMenuAction.unlock:
        await _flag(
          context,
          () => controller.setLocked(action == TaskMenuAction.lock),
          action == TaskMenuAction.lock
              ? 'Đã khoá công việc.'
              : 'Đã mở khoá công việc.',
        );
      case TaskMenuAction.copy:
        // Có `tasks.copy`: sheet chọn kế hoạch / nhóm; không thì nhân bản
        // nhanh "(bản sao)" như web `handleDuplicate`.
        await (copySheet
            ? _copy(context, task)
            : _duplicate(context, controller));
      case TaskMenuAction.copyLink:
        await copyLinkToClipboard(
          ScaffoldMessenger.of(context),
          WebLinks.task(task.id),
        );
      case TaskMenuAction.archive:
        await _archive(context, controller, archived: true);
      case TaskMenuAction.unarchive:
        await _archive(context, controller, archived: false);
      case TaskMenuAction.delete:
        await _deleteTask(context, task);
    }
  }

  /// "Tạo lúc 01/12 09:12 · Hạn 06/12" (web `detail.createdAt` + `dueSuffix`).
  static String? _menuSubtitle(Task task) {
    final created = task.createdAt;
    final due = task.dueDate;
    final parts = [
      if (created != null)
        'Tạo lúc ${Formatters.dayMonth(created)} ${Formatters.time(created)}',
      if (due != null) 'Hạn ${Formatters.dayMonth(due)}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// Nhân bản nhanh: tạo "(bản sao)" rồi báo bảng tải lại; SnackBar có "Mở".
  Future<void> _duplicate(
    BuildContext context,
    TaskController controller,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    final router = GoRouter.maybeOf(context);
    try {
      final copy = await controller.duplicate();
      if (copy == null) return;
      container.read(taskRealtimeSignalProvider.notifier).bump();
      showOmniToast(
        null,
        'Đã nhân bản công việc.',
        messenger: messenger,
        actionLabel: copy.id.isEmpty || router == null ? null : 'Mở',
        onAction: copy.id.isEmpty || router == null
            ? null
            : () => unawaited(
                router.pushNamed(
                  TaskRoutes.detail,
                  pathParameters: {'id': copy.id},
                ),
              ),
      );
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  /// Sao chép việc (`POST /tasks/{id}/copy`) qua sheet "Sao chép công việc".
  /// Xong thì báo bảng tải lại và hiện SnackBar có nút "Mở" — KHÔNG tự mở
  /// việc mới (R15).
  Future<void> _copy(BuildContext context, Task task) async {
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    final router = GoRouter.maybeOf(context);
    final navigator = Navigator.of(context);
    final result = await showCopyTaskSheet(context, task: task);
    if (result == null) return;

    try {
      final copy = await container
          .read(tasksApiProvider)
          .copyTask(task.id, result.request);
      container.read(taskRealtimeSignalProvider.notifier).bump();
      void open() {
        if (router != null) {
          unawaited(
            router.pushNamed(
              TaskRoutes.detail,
              pathParameters: {'id': copy.id},
            ),
          );
        } else {
          unawaited(
            navigator.push(
              omniPageRoute<void>(
                context: context,
                builder: (_) => TaskDetailPage(taskId: copy.id),
              ),
            ),
          );
        }
      }

      showOmniToast(
        null,
        switch (result.placeName) {
          final place? => 'Đã tạo bản sao trong “$place”.',
          null => 'Đã tạo bản sao.',
        },
        messenger: messenger,
        actionLabel: copy.id.isEmpty ? null : 'Mở',
        onAction: copy.id.isEmpty ? null : open,
      );
    } on ValidationException catch (e) {
      // Nhóm việc không thuộc kế hoạch đích (người khác vừa xoá nhóm): câu
      // của server cho khoá `section_id`.
      final section = e.firstFor('section_id');
      showOmniToast(
        null,
        section == null
            ? e.message
            : '$section Mở lại "Sao chép" để chọn nhóm khác.',
        messenger: messenger,
      );
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  /// Ghim / khoá: chờ server, báo [done]; lỗi thì câu của server. Ghim đổi
  /// thứ tự cột nên báo bảng tải lại.
  Future<void> _flag(
    BuildContext context,
    Future<void> Function() write,
    String done, {
    bool bumpBoard = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      await write();
      if (bumpBoard) container.read(taskRealtimeSignalProvider.notifier).bump();
      showOmniToast(null, done, messenger: messenger);
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  /// Gọi lại API để đảo thao tác vừa làm; màn có thể đã đóng nên chỉ dùng
  /// container + messenger đã lấy trước.
  Future<void> _undo(
    ProviderContainer container,
    ScaffoldMessengerState messenger,
    String taskId,
    Future<Task> Function(TasksApi api) call,
  ) async {
    try {
      await call(container.read(tasksApiProvider));
      container.invalidate(taskDetailProvider(taskId));
      container.read(taskRealtimeSignalProvider.notifier).bump();
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  /// Lưu trữ thì rời màn (việc biến khỏi bảng); bỏ lưu trữ thì ở lại.
  Future<void> _archive(
    BuildContext context,
    TaskController controller, {
    required bool archived,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      await controller.setArchived(archived);
      container.read(taskRealtimeSignalProvider.notifier).bump();
      if (archived) unawaited(navigator.maybePop());
      final taskId = controller.arg;
      showOmniToast(
        null,
        archived ? 'Đã lưu trữ.' : 'Đã bỏ lưu trữ.',
        messenger: messenger,
        actionLabel: omniUndoLabel,
        onAction: () => _undo(
          container,
          messenger,
          taskId,
          (api) => api.setArchived(taskId, !archived),
        ),
      );
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  Future<void> _deleteTask(BuildContext context, Task task) async {
    // Lấy mọi thứ cần dùng SAU khi await trước khi await: màn có thể đã rời
    // cây widget lúc người dùng xác nhận xong.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context);
    final confirmed = await showOmniConfirm(
      context: context,
      title: 'Xoá công việc “${task.title}”?',
      message:
          'Công việc sẽ biến mất trên web và điện thoại. Bạn có thể khôi phục từ thùng rác trên web.',
      confirmLabel: 'Xoá công việc',
      destructive: true,
    );
    if (!confirmed) return;

    try {
      await container.read(tasksApiProvider).deleteTask(task.id);
      container.read(subtaskOutboxProvider).write(task.id, const []);
      container.invalidate(taskDetailProvider(task.id));
      container.read(taskRealtimeSignalProvider.notifier).bump();
      navigator.pop();
      showOmniToast(null, 'Đã xoá công việc.', messenger: messenger);
    } on AppException catch (error) {
      showOmniToast(null, error.message, messenger: messenger);
    }
  }
}
