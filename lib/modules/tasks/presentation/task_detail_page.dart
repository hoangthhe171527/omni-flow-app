import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/config/web_links.dart';
import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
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
    final groups = loadedTask == null
        ? const <List<TaskMenuAction>>[]
        : taskMenuGroups(
            canManage: manager,
            archived: loadedTask.archived,
            canPin: api(ApiCapability.taskPin),
            pinned: loadedTask.isPinned,
            canLock: api(ApiCapability.taskLock) && manager,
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

/// Hiệu ứng `rise` của khối trên: mờ → rõ, trượt lên 8px, 350ms
/// cubic(.2,.8,.2,1). Tắt hẳn khi người dùng giảm chuyển động.
class _Rise extends StatelessWidget {
  const _Rise({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Bậc hiệu năng thấp: hiện ngay (mỗi mục hiện dần = một lớp vẽ mờ).
    if (!OmniMotion.enabled(context) ||
        !OmniPerformance.riseOnScroll(context)) {
      return child;
    }

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 350),
      curve: OmniCurves.standard,
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - t)),
          child: child,
        ),
      ),
    );
  }
}

class _Loaded extends ConsumerWidget {
  const _Loaded({
    required this.taskId,
    required this.state,
    required this.scroll,
    required this.titleKey,
  });

  final String taskId;
  final TaskDetailState state;
  final ScrollController scroll;
  final GlobalKey titleKey;

  static const _gap = SizedBox(height: OmniGroupSection.gap);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final task = state.visible;
    final access = ref.watch(taskAccessProvider);
    // `select`: màn này chỉ cần id người đang cầm máy.
    final myUserId = ref.watch(sessionProvider.select((s) => s.user?.id));
    final p = _TaskPerms.of(ref, task, myUserId, access);
    final controller = ref.read(taskDetailProvider(taskId).notifier);
    final actions = TaskDetailActions(controller);
    final project = _projectOf(ref, task);

    // §3 là pull-based: ai rảnh TỰ NHẬN (`POST /tasks/{id}/claim`). Chỉ khi
    // mình CHƯA có tên trong việc và không sửa được việc.
    final canClaim =
        !p.edit &&
        p.write &&
        myUserId != null &&
        !task.assigneeIds.contains(myUserId);

    final projectId = task.projectId;
    final canOpenBoard =
        access.canRead &&
        projectId != null &&
        GoRouter.maybeOf(context) != null;
    final sectionName =
        task.sectionName ??
        (task.planSections.isNotEmpty ? 'Chưa xếp nhóm việc' : null);

    // Cây trong Kho (viec-gan-cay): gắn / gỡ cần quản lý việc + `kho.read`
    // (tìm cây gọi `/kho/units`); mở cây cần `kho.read`.
    final canSeeStock = ref.watch(accessProvider).can('kho.read');
    final canLinkUnit = p.edit && canSeeStock;
    final unit = task.unit;
    final unitLabel = task.subject != null
        ? (unit == null
              ? '${Vocab.unitCap} không còn trong Kho'
              : canSeeStock
              ? 'Mở ${Vocab.unit}'
              : [unit.name, ?unit.serial].join(' · '))
        : canLinkUnit
        ? 'Gắn ${Vocab.unit}'
        : null;

    // Điểm KPI (viec-diem): khả năng `tasks.points` + khoá `points` trong
    // việc. Sửa: `tasks.write` + quản lý được việc — KHÔNG bị khoá chặn.
    final hasPoints =
        task.hasPoints &&
        ref.watch(apiSupportsProvider(ApiCapability.taskPoints));
    final effective = effectiveTaskPoints(task, project);
    final canEditPoints = hasPoints && p.manager;
    final showPoints = hasPoints && (canEditPoints || effective > 0);

    final next = _nextSection(task);

    final top = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (task.isLocked) ...[
          const Align(
            alignment: Alignment.centerLeft,
            child: TaskPillChip.upcoming(
              'Đã khoá',
              key: Key('task-locked-chip'),
              icon: LucideIcons.lock,
            ),
          ),
          _gap,
        ],
        KeyedSubtree(
          key: titleKey,
          child: TaskTitleRow(
            task: task,
            taskId: taskId,
            canComplete: p.completeParent,
            // Chạm tên để đổi tên (hỏi lại như web): quản lý việc, việc chưa
            // khoá, không phải người xem kế hoạch.
            onRename: p.edit
                ? (next) => _guard(
                    ScaffoldMessenger.of(context),
                    () => actions.editTitle(task, next),
                  )
                : null,
          ),
        ),
        if (task.projectName != null) ...[
          _gap,
          TaskBreadcrumb(
            planName: task.projectName,
            sectionName: null,
            onPlan: canOpenBoard ? () => _openBoard(context, projectId) : null,
          ),
        ],
        _gap,
        TaskInfoCard(
          task: task,
          sectionName: sectionName,
          onSection: p.edit ? () => _moveSection(context, actions, task) : null,
          showAssigner: ref.watch(
            apiSupportsProvider(ApiCapability.taskAssignedBy),
          ),
          likedByMe: myUserId != null && task.isLikedBy(myUserId),
          onAddAssignee: p.edit
              ? (anchor) => _assign(context, actions, task, anchor)
              : canClaim
              ? (anchor) => _claimMenu(context, actions, task, anchor, myUserId)
              : null,
          onTime: p.edit ? () => _editTime(context, actions, task) : null,
          unitLabel: unitLabel,
          onUnit: unitLabel == null
              ? null
              : () => _openUnit(
                  context,
                  controller,
                  task,
                  canLink: canLinkUnit,
                  canSeeStock: canSeeStock,
                  allowBusy: project?.isLoose ?? false,
                ),
          pointsLabel: showPoints ? '${formatPoints(effective)} điểm' : null,
          onPoints: canEditPoints
              ? () => showPointsSheet(
                  context,
                  points: task.points,
                  defaultPoints: project?.defaultPoints ?? 0,
                  people: task.assigneeIds.length,
                  kpiSections: project?.kpiSectionNames ?? const [],
                  onSave: controller.setPoints,
                )
              : null,
          onMore: () => _openMore(context, taskId),
        ),
        // "Chuyển sang <nhóm kế>" (artifact viec-the, nút đáy): một chạm
        // sang nhóm việc kế tiếp. Cổng chất lượng do server kiểm (422 nói
        // lý do).
        if (p.edit && next != null && !task.isDone) ...[
          _gap,
          FilledButton(
            key: const Key('task-next-section'),
            onPressed: () => _guard(
              ScaffoldMessenger.of(context),
              () => actions.moveSection(task, next.id),
            ),
            child: Text(
              'Chuyển sang ${next.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );

    // Báo vấn đề (TNP_DON_HANG_THEO_CAY §4.3): ai sửa được việc báo được, kể
    // cả việc khoá (như bình luận); chỉ việc xưởng (gắn cây) có nút.
    final canReportIssue = task.subject != null && p.write;

    final bottom = [
      if (task.issue case final issue?)
        Padding(
          padding: const EdgeInsets.only(top: OmniGroupSection.gap),
          child: IssueCard(issue: issue),
        ),
      if (canReportIssue)
        Padding(
          padding: const EdgeInsets.only(top: OmniGroupSection.gap),
          child: OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('task-report-issue'),
                leading: const Icon(
                  LucideIcons.octagonAlert,
                  size: OmniIconSize.lg,
                ),
                title: task.issue == null ? 'Báo vấn đề' : 'Báo lại vấn đề',
                destructive: true,
                chevron: false,
                onTap: () => _reportIssue(context, controller),
              ),
            ],
          ),
        ),
      // Quản lý thấy thẻ việc con KỂ CẢ khi trống — nút + nằm BÊN TRONG thẻ.
      if (p.edit || task.hasSubtasks) ...[
        _gap,
        SubtasksCard(
          task: task,
          state: state,
          controller: controller,
          canTick: p.complete,
          canEdit: p.edit,
          details: ref.watch(apiSupportsProvider(ApiCapability.subtaskFields)),
          canReorder:
              p.edit &&
              ref.watch(apiSupportsProvider(ApiCapability.checklistMove)),
        ),
      ],
      _gap,
      FilesCard(
        task: task,
        canAttach: access.canAttach && !task.isLocked && !p.viewer,
      ),
      _gap,
      CommentSection(
        task: task,
        taskId: taskId,
        myUserId: myUserId,
        canWrite: p.comment,
        canModerate: p.moderate,
      ),
    ];

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator.adaptive(
            edgeOffset: OmniTopBarOverlap.of(context),
            onRefresh: controller.refresh,
            child: CustomScrollView(
              controller: scroll,
              // Luôn kéo được, kể cả khi nội dung ngắn hơn màn — nếu không thì
              // kéo-để-tải-lại không hoạt động đúng ở việc ít công đoạn.
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    12 + OmniTopBarOverlap.of(context),
                    16,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(child: _Rise(child: top)),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: bottom,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // Ô bình luận cố định đáy; bàn phím đẩy nó lên (Scaffold co thân).
        if (p.comment)
          CommentBar(
            task: task,
            taskId: taskId,
            canAttachFiles: ref.watch(
              apiSupportsProvider(ApiCapability.commentAttachments),
            ),
          ),
      ],
    );
  }

  /// Nhóm việc kế tiếp sau nhóm hiện tại (chưa xếp nhóm: nhóm đầu); hết thì
  /// null.
  static TaskSection? _nextSection(Task task) {
    final sections = task.planSections;
    if (sections.isEmpty) return null;
    final i = sections.indexWhere((s) => s.id == task.sectionId);
    return i + 1 < sections.length ? sections[i + 1] : null;
  }

  /// Chạm tên kế hoạch: mở bảng. Màn ngay dưới đã CHÍNH là bảng đó (mở việc
  /// từ bảng) thì quay lại, không chồng thêm một bảng thứ hai lên ngăn xếp.
  void _openBoard(BuildContext context, String projectId) {
    final router = GoRouter.of(context);
    final board = router.namedLocation(
      PlanRoutes.board,
      pathParameters: {'id': projectId},
    );
    final leaves = _leafMatches(
      router.routerDelegate.currentConfiguration.matches,
    ).toList();
    if (leaves.length >= 2 &&
        leaves[leaves.length - 2].matchedLocation == board &&
        router.canPop()) {
      router.pop();
      return;
    }
    context.pushNamed(PlanRoutes.board, pathParameters: {'id': projectId});
  }

  static Iterable<RouteMatch> _leafMatches(List<RouteMatchBase> matches) sync* {
    for (final m in matches) {
      if (m is ShellRouteMatch) {
        yield* _leafMatches(m.matches);
      } else if (m is RouteMatch) {
        yield m;
      }
    }
  }

  /// Giao việc cho ai, ngay tại chỗ.
  Future<void> _assign(
    BuildContext context,
    TaskDetailActions actions,
    Task task,
    Rect anchor,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final chosen = await showAssignTaskMenu(
      context: context,
      anchor: anchor,
      currentIds: task.assigneeIds,
    );

    await _guard(messenger, () => actions.assign(task, chosen));
  }

  /// "Nhận việc này": menu neo MỘT dòng, không phải bộ chọn người.
  ///
  /// Bộ chọn lấy danh sách từ `GET /memberships`, đường cần
  /// `membership.members.read` — quyền mà vai `worker` cố ý không có. Gán
  /// NGƯỜI KHÁC vẫn là việc của quản đốc.
  Future<void> _claimMenu(
    BuildContext context,
    TaskDetailActions actions,
    Task task,
    Rect anchor,
    String userId,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final claim = await showOmniAnchoredMenu<bool>(
      context: context,
      anchor: anchor,
      width: 264,
      menuKey: const Key('claim-task-menu'),
      semanticsLabel: 'Nhận việc',
      builder: (menuContext) => OmniAnchoredMenuItem(
        icon: LucideIcons.userPlus,
        label: 'Nhận việc này',
        onTap: () => Navigator.of(menuContext).pop(true),
      ),
    );
    if (claim != true) return;

    await _guard(messenger, () => actions.claim(task, userId));
  }

  Future<void> _moveSection(
    BuildContext context,
    TaskDetailActions actions,
    Task task,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final tones = OmniTaskTones.of(context);
    // Danh sách nhóm việc đi kèm phản hồi chi tiết — không gọi module plans.
    final sections = task.planSections;
    final picked = await showOptionSheet(
      context,
      title: 'Chuyển nhóm việc',
      emptyMessage: 'Kế hoạch này chưa khai báo nhóm việc nào.',
      selected: sections.indexWhere((s) => s.id == task.sectionId),
      items: [
        for (var i = 0; i < sections.length; i++)
          OptionItem(label: sections[i].name, color: tones.sectionColor(i)),
      ],
    );
    if (picked == null) return;

    await _guard(
      messenger,
      () => actions.moveSection(task, sections[picked].id),
    );
  }

  /// Sheet "Cây trong Kho": gắn / gỡ / mở cây.
  Future<void> _openUnit(
    BuildContext context,
    TaskController controller,
    Task task, {
    required bool canLink,
    required bool canSeeStock,
    required bool allowBusy,
  }) {
    final router = GoRouter.maybeOf(context);
    final unitId = task.unit?.id;
    return showUnitLinkSheet(
      context,
      unit: task.unit,
      linked: task.subject != null,
      canLink: canLink,
      allowBusy: allowBusy,
      onSave: controller.setSubject,
      onOpenUnit: canSeeStock && router != null && unitId != null
          ? () => unawaited(
              router.pushNamed(
                kTaskKhoUnitRoute,
                pathParameters: {'unitId': unitId},
              ),
            )
          : null,
    );
  }
}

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
