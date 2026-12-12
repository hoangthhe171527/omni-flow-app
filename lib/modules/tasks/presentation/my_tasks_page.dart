import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/error/crash_reporting.dart';
import '../../../core/files/file_io.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../core/utils/client_id.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/platform/omni_motion_scope.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../sales/sales.dart';
import '../application/task_bulk_actions.dart';
import '../application/tasks_providers.dart';
import '../data/tasks_api.dart';
import '../domain/task.dart';
import '../domain/task_status_labels.dart';
import '../routes.dart';
import '../tasks_module.dart';
import 'create_task_page.dart';
import 'widgets/task_card.dart';

/// The work assigned to whoever is signed in.
///
/// Four buckets in the order a worker actually asks the question: what is due
/// now, what am I late on, what is coming, and everything. This mirrors the
/// tool the workshop already uses, so nobody has to be retrained.
class MyTasksPage extends ConsumerStatefulWidget {
  const MyTasksPage({super.key, this.allowBack = false});

  /// Mở từ ⋯ trang Dự án (đẩy trong tab, VIEC-6): có nút quay lại.
  final bool allowBack;

  @override
  ConsumerState<MyTasksPage> createState() => _MyTasksPageState();
}

class _MyTasksPageState extends ConsumerState<MyTasksPage> {
  final _scrollController = ScrollController();

  /// Việc đang chọn (chạm giữ một thẻ để bắt đầu chọn — artifact
  /// viec-cua-toi). Rỗng = không ở chế độ chọn.
  final _selected = <String>{};

  /// Lượt làm hàng loạt đang chạy: khoá cả khay.
  bool _bulkBusy = false;

  void _toggle(Task task) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.remove(task.id)) _selected.add(task.id);
    });
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 400) {
      ref.read(myTasksProvider.notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bucket = ref.watch(taskBucketProvider);
    final tasks = ref.watch(myTasksProvider);
    final currentUserId = ref.watch(sessionProvider.select((s) => s.user?.id));
    final canManageAll = ref.watch(
      taskAccessProvider.select((a) => a.isAssigner),
    );
    // Đơn cần xử lý (Bán hàng Đợt 3, câu chốt 1): chỉ người có quyền Việc cần
    // làm của Bán hàng — thợ không thấy thẻ, tab Việc của họ như cũ.
    final salesCard = ref.watch(salesAccessProvider.select((a) => a.todo));
    final canCreate = ref.watch(taskAccessProvider.select((a) => a.canCreate));

    return Scaffold(
      // Thanh trên kiểu B: tiêu đề lớn, chuông, tài khoản; dưới là ô tìm cây
      // đàn + Chia sẻ, rồi bốn nhóm việc. Danh sách chạy dưới thanh.
      extendBodyBehindAppBar: true,
      appBar: OmniTopBar(
        semanticsTitle: 'Việc của tôi',
        allowBack: widget.allowBack,
        // Header sạch (duyệt 09/12/2026): thanh trên chỉ tên màn, chuông, tài
        // khoản; "Bỏ chọn" chỉ khi đang chọn nhiều (thanh đổi hẳn chế độ).
        actions: [
          if (_selected.isNotEmpty)
            OmniTopBarAction(
              icon: LucideIcons.x,
              tooltip: 'Bỏ chọn',
              onPressed: () => setState(_selected.clear),
            ),
        ],
        searchBottom: false,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(
            OmniSearchBottom.height + OmniSpacing.sm + OmniTabStrip.height,
          ),
          child: Column(
            children: [
              // Tìm cây đàn luôn hiện: câu "cây SN 471302 ở đâu" hỏi giữa lúc
              // làm. Ô là lối vào màn Tìm cây đàn; Chia sẻ Excel cuối hàng.
              OmniRowActions.trail(
                OmniSearchBottom(
                  fieldKey: const ValueKey('my-tasks-search'),
                  hint: 'Tìm ${Vocab.unitNoun}',
                  onChanged: (_) {},
                  onOpen: () => context.pushNamed(TaskRoutes.search),
                ),
                [
                  OmniRowIcon(
                    key: const ValueKey('my-tasks-share'),
                    icon: const Icon(LucideIcons.share),
                    tooltip: 'Chia sẻ Excel',
                    onPressed: () =>
                        _export(tasks.valueOrNull?.items ?? const <Task>[]),
                  ),
                ],
              ),
              const SizedBox(height: OmniSpacing.sm),
              _BucketBar(
                selected: bucket,
                counts: {
                  TaskBucket.overdue: ?ref
                      .watch(taskOverdueCountProvider)
                      .valueOrNull,
                  if (tasks.valueOrNull case final state? when !state.hasMore)
                    bucket: state.items.length,
                },
                onSelect: (next) =>
                    ref.read(taskBucketProvider.notifier).state = next,
              ),
            ],
          ),
        ),
      ),
      body: OmniDockLayer(
        dock: _selected.isEmpty
            ? null
            : _bulkDock(tasks.valueOrNull?.items ?? const <Task>[]),
        body: OmniTopBarOverlap.wrap(
          child: Builder(
            builder: (context) => RefreshIndicator.adaptive(
              edgeOffset: OmniTopBarOverlap.of(context),
              onRefresh: () => ref.read(myTasksProvider.notifier).refresh(),
              child: OmniAsyncView(
                value: tasks,
                onRetry: () => ref.invalidate(myTasksProvider),
                // Có thẻ đơn thì danh sách trống vẫn vẽ thẻ + câu trống bên dưới.
                isEmpty: (state) => state.items.isEmpty && !salesCard,
                empty: OmniEmptyState(
                  icon: LucideIcons.listChecks,
                  title: _emptyTitle(bucket),
                  message: _emptyMessage(bucket),
                ),
                data: (state) {
                  final groups = _groupByPlan(
                    state.items,
                    withPersonal: canCreate && state.items.isNotEmpty,
                  );
                  final scheme = Theme.of(context).colorScheme;
                  // Nhóm LƯỜI (rà soát kiến trúc 27/11/2026): một dự án có thể
                  // có hàng trăm việc qua nhiều trang; chỉ dựng thẻ trong tầm
                  // nhìn thay vì cả nhóm trong một Column.
                  return CustomScrollView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          OmniSpacing.lg,
                          OmniSpacing.lg + OmniTopBarOverlap.of(context),
                          OmniSpacing.lg,
                          state.hasMore
                              ? 0
                              : _selected.isNotEmpty
                              ? OmniDockLayer.listBottom(context, rows: 2)
                              : OmniFabLayer.listBottom(context, hasFab: false),
                        ),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            if (salesCard && _selected.isEmpty) ...[
                              const SliverToBoxAdapter(child: SalesTodoCard()),
                              const SliverToBoxAdapter(
                                child: SizedBox(height: OmniGroupSection.gap),
                              ),
                            ],
                            if (state.items.isEmpty)
                              SliverToBoxAdapter(
                                child: OmniEmptyState(
                                  compact: true,
                                  icon: LucideIcons.listChecks,
                                  title: _emptyTitle(bucket),
                                  message: _emptyMessage(bucket),
                                ),
                              ),
                            for (var g = 0; g < groups.length; g++) ...[
                              if (g > 0)
                                const SliverToBoxAdapter(
                                  child: SizedBox(height: OmniGroupSection.gap),
                                ),
                              _taskGroup(
                                groups[g],
                                scheme: scheme,
                                currentUserId: currentUserId,
                                canManageAll: canManageAll,
                                canCreate: canCreate,
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (state.hasMore)
                        SliverPadding(
                          padding: EdgeInsets.only(
                            bottom: OmniFabLayer.listBottom(
                              context,
                              hasFab: false,
                            ),
                          ),
                          sliver: const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.all(OmniSpacing.lg),
                              child: Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator.adaptive(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Khay chọn nhiều: "N đã chọn", Hoàn thành (hoặc Mở lại khi mọi việc
  /// chọn đã xong), Hạn hôm nay, Xoá. Bật khi MỌI việc chọn đều quản lý được
  /// (API `assertCanManageTasks` + không khoá); không thì nói vì sao.
  OmniBottomDock _bulkDock(List<Task> items) {
    final chosen = [
      for (final t in items)
        if (_selected.contains(t.id)) t,
    ];
    final me = ref.watch(sessionProvider.select((s) => s.user?.id));
    final manageAll = ref.watch(taskAccessProvider).isAssigner;
    bool? projectManage(Task t) {
      final id = t.projectId;
      if (id == null || id.isEmpty) return null;
      return ref
          .watch(taskProjectProvider(id))
          .valueOrNull
          ?.canManage(me, manageAll: false);
    }

    final allowed =
        chosen.isNotEmpty &&
        chosen.every(
          (t) => canBulkManage(
            t,
            me: me,
            manageAll: manageAll,
            projectManage: projectManage(t),
          ),
        );
    final allDone = chosen.isNotEmpty && chosen.every((t) => t.isDone);
    final on = allowed && !_bulkBusy;
    final ids = [for (final t in chosen) t.id];
    final danger = OmniColors.dangerTextOf(context);
    return OmniBottomDock(
      key: const Key('my-tasks-bulk'),
      title: '${_selected.length} đã chọn',
      subtitle: allowed
          ? null
          : 'Chỉ quản lý kế hoạch làm được, việc không khoá',
      extra: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('my-tasks-bulk-due'),
                onPressed: on ? () => _bulk(_BulkKind.dueToday, ids) : null,
                child: const Text('Hạn hôm nay', maxLines: 1, softWrap: false),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                key: const Key('my-tasks-bulk-delete'),
                style: OutlinedButton.styleFrom(foregroundColor: danger),
                onPressed: on ? () => _bulk(_BulkKind.delete, ids) : null,
                child: const Text('Xoá', maxLines: 1, softWrap: false),
              ),
            ),
          ],
        ),
      ],
      action: FilledButton(
        key: const Key('my-tasks-bulk-done'),
        onPressed: on
            ? () => _bulk(allDone ? _BulkKind.reopen : _BulkKind.done, ids)
            : null,
        child: Text(
          allDone ? 'Mở lại' : 'Hoàn thành',
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
  }

  Future<void> _bulk(_BulkKind kind, List<String> ids) async {
    if (ids.isEmpty || _bulkBusy) return;
    if (kind == _BulkKind.delete) {
      final ok = await showOmniConfirm(
        context: context,
        title: 'Xoá ${ids.length} công việc đã chọn?',
        message: 'Chuyển vào thùng rác.',
        confirmLabel: 'Xoá ${ids.length} việc',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _bulkBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    final bulk = ref.read(taskBulkActionsProvider);
    final result = await switch (kind) {
      _BulkKind.done => bulk.setDone(ids, done: true),
      _BulkKind.reopen => bulk.setDone(ids, done: false),
      _BulkKind.dueToday => bulk.dueToday(ids),
      _BulkKind.delete => bulk.delete(ids),
    };
    if (!mounted) return;
    setState(() {
      _bulkBusy = false;
      if (result.failed == 0) _selected.clear();
    });
    final ok = switch (kind) {
      _BulkKind.done => 'Đã hoàn thành',
      _BulkKind.reopen => 'Đã mở lại',
      _BulkKind.dueToday => 'Đã đặt hạn hôm nay',
      _BulkKind.delete => 'Đã xoá',
    };
    showOmniToast(
      null,
      result.failed == 0
          ? ok
          : '$ok ${result.done} việc · ${result.failed} việc chưa làm được: '
                '${result.firstError}',
      messenger: messenger,
    );
  }

  /// Chia sẻ Excel việc đang hiện (web `handleExport`, cùng cột).
  Future<void> _export(List<Task> items) async {
    final today = VnTime.today();
    final rows = [
      for (var i = 0; i < items.length; i++)
        {
          '#': i + 1,
          'Tiêu đề': items[i].title,
          'Dự án': items[i].projectName ?? '',
          'Bắt đầu': items[i].startDate == null
              ? ''
              : Formatters.date(items[i].startDate),
          'Kết thúc': items[i].dueDate == null
              ? ''
              : Formatters.date(items[i].dueDate),
          'Trạng thái': taskStatusLabels[items[i].status] ?? items[i].status,
          'Trễ':
              !items[i].isDone &&
                  items[i].dueDate != null &&
                  items[i].dueDate!.isBefore(today)
              ? 'Trễ'
              : '',
        },
    ];
    const file = 'viec-cua-toi.xlsx';
    try {
      final done = await ref.read(bytesFileSaverProvider)(
        fileName: file,
        bytes: buildXlsx('Việc của tôi', rows),
      );
      if (done && mounted) {
        showOmniToast(context, 'Đã lưu $file · ${rows.length} việc');
      }
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    }
  }

  Widget _taskGroup(
    ({String title, List<Task> tasks, bool personal}) group, {
    required ColorScheme scheme,
    required String? currentUserId,
    required bool canManageAll,
    required bool canCreate,
  }) {
    final tasks = group.tasks;
    // Nhóm việc cá nhân có dòng "Thêm việc cần làm" cuối nhóm (câu chốt 3).
    final addRow = group.personal && canCreate && _selected.isEmpty;
    return OmniSliverGroup(
      title: group.title,
      trailingTitle: tasks.isEmpty
          ? null
          : Text(
              '${tasks.length} việc',
              style: OmniType.caption.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: OmniType.tabular,
              ),
            ),
      dividerIndent: 14,
      itemCount: tasks.length + (addRow ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == tasks.length) {
          return OmniGroupRow.add(
            key: const ValueKey('my-tasks-add-personal'),
            title: 'Thêm việc cần làm',
            onTap: _addPersonal,
          );
        }
        final task = tasks[i];
        final selecting = _selected.isNotEmpty;
        final picked = _selected.contains(task.id);
        final card = TaskCard(
          task: task,
          showPlanName: false,
          onTap: selecting
              ? () => _toggle(task)
              : () => context.pushNamed(
                  TasksModule.detail,
                  pathParameters: {'id': task.id},
                ),
        );
        // Chạm giữ: bắt đầu / thêm vào lượt chọn (artifact viec-cua-toi).
        final selectable = Semantics(
          selected: picked,
          onLongPressHint: 'Chọn nhiều',
          child: GestureDetector(
            key: ValueKey('my-task-${task.id}'),
            onLongPress: _bulkBusy ? null : () => _toggle(task),
            child: selecting
                ? Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: OmniCheckMark(checked: picked),
                      ),
                      Expanded(child: card),
                    ],
                  )
                : card,
          ),
        );
        if (selecting) return selectable;
        return _TickOnSwipe(
          task: task,
          currentUserId: currentUserId,
          canManage: canManageAll,
          onTick: (next) => _tick(task, next, done: true),
          child: selectable,
        );
      },
    );
  }

  /// "Thêm việc cần làm": màn tạo việc ở chế độ cá nhân (giao cho chính mình,
  /// có Lặp lại); tạo xong thì nạp lại danh sách.
  Future<void> _addPersonal() async {
    final id = await context.pushNamed<String>(
      TaskRoutes.create,
      extra: const CreateTaskArgs(personal: true),
    );
    if (id != null && mounted) {
      await ref.read(myTasksProvider.notifier).refresh();
    }
  }

  /// Tick (hoặc bỏ tick) một công đoạn thẳng từ danh sách.
  ///
  /// Lạc quan: thẻ đổi NGAY, bản của server thay vào khi về tới. Không đi qua
  /// hàng chờ ngoại tuyến của màn chi tiết — một cú vuốt là thao tác "nhanh",
  /// và nếu mạng hỏng thì nói ngay tại chỗ rồi trả thẻ về như cũ, thay vì để
  /// một tick nằm chờ mà thẻ đã báo xong. Ai cần tick chắc chắn khi mất sóng
  /// thì mở thẻ ra: đường đó vẫn ghi xuống đĩa trước khi gọi mạng.
  Future<void> _tick(Task task, Subtask next, {required bool done}) async {
    final messenger = ScaffoldMessenger.of(context);
    final list = ref.read(myTasksProvider.notifier);
    final api = ref.read(tasksApiProvider);

    list.patch(
      task.copyWith(
        subtasks: [
          for (final s in task.subtasks)
            if (s.id == next.id) s.copyWith(done: done) else s,
        ],
      ),
    );

    try {
      final updated = await api.setSubtaskDone(
        task.id,
        next.id,
        done: done,
        clientRequestId: newClientId(),
      );
      if (!mounted) return;
      list.patch(updated);

      // Vuốt nhầm là chuyện của một buổi sáng. Không có đường lui thì người
      // ta không dám vuốt nữa, và tính năng chết dù vẫn chạy.
      if (done) {
        // Toast chung (G5): "Hoàn tác" chữ thường, thời lượng theo hệ thống.
        showOmniToast(
          context,
          'Đã xong: ${next.title}',
          actionLabel: omniUndoLabel,
          onAction: () => _tick(updated, next, done: false),
        );
      }
    } on AppException catch (error) {
      if (!mounted) return;
      list.patch(task);
      showOmniToast(null, error.message, messenger: messenger);
    } on Object catch (error, stackTrace) {
      // Lỗi lạ là một bug, nhưng thẻ vẫn phải về như cũ và người thợ vẫn
      // phải được báo. Một thẻ lặng lẽ nhảy về 1/3 đọc như "đã lưu rồi mà".
      if (!mounted) return;
      list.patch(task);
      showOmniToast(
        null,
        'Không lưu được. Vui lòng thử lại.',
        messenger: messenger,
      );
      CrashReporting.recordHandled(
        error,
        stackTrace,
        reason: 'tasks: swipe-ticking a subtask from the list',
      );
    }
  }

  /// An empty bucket is usually good news, and should read that way.
  String _emptyTitle(TaskBucket bucket) => switch (bucket) {
    TaskBucket.today => 'Hôm nay không có việc nào',
    TaskBucket.overdue => 'Không có việc quá hạn',
    TaskBucket.upcoming => 'Chưa có việc sắp tới',
    // `open` không có nút trên màn này (xem `TaskBucket.forMyWork`), nhưng
    // switch phải phủ hết: bỏ sót một case là một lỗi biên dịch hôm nay và
    // một dòng chữ trống nếu ai đó thêm `default`.
    TaskBucket.open => 'Không còn việc nào đang mở',
    TaskBucket.all => 'Chưa có việc nào được giao',
  };

  // Chỉ một tiêu đề ngắn (rà soát 26/11 mục 15): không câu giải thích kiểu
  // "Kéo xuống để làm mới" — người dùng iOS tự biết kéo làm mới.
  String? _emptyMessage(TaskBucket bucket) => switch (bucket) {
    TaskBucket.overdue => 'Bạn đang theo kịp tiến độ.',
    _ => null,
  };

  /// Việc không thuộc kế hoạch nào = việc cá nhân (web "Việc cần làm của
  /// tôi"). Tên cũ "Việc chung" đổi theo câu chốt 3 (Bán hàng Đợt 3).
  static const _personalTitle = 'Việc của tôi';

  /// Gom theo kế hoạch; [withPersonal] thêm nhóm việc cá nhân (rỗng) ở cuối
  /// khi chưa có, để luôn có dòng "Thêm việc cần làm".
  List<({String title, List<Task> tasks, bool personal})> _groupByPlan(
    List<Task> items, {
    bool withPersonal = false,
  }) {
    // Khoá null = việc cá nhân: kế hoạch nào tình cờ tên "Việc của tôi"
    // cũng không gộp nhầm vào nhóm cá nhân.
    final map = <String?, List<Task>>{};
    for (final task in items) {
      final raw = task.projectName?.trim();
      final key = (raw != null && raw.isNotEmpty) ? raw : null;
      map.putIfAbsent(key, () => []).add(task);
    }
    if (withPersonal) map.putIfAbsent(null, () => []);
    return [
      for (final entry in map.entries)
        (
          title: entry.key ?? _personalTitle,
          tasks: entry.value,
          personal: entry.key == null,
        ),
    ];
  }
}

/// Vuốt phải để tick công đoạn ĐANG MỞ đầu tiên của cây đàn.
///
/// Thao tác lặp nhiều nhất trong ngày của người thợ là "xong một công đoạn":
/// mở thẻ, cuộn tới việc con, tick, quay lại — bốn bước cho một cái tick, tay
/// còn dính dầu. Ở đây một thẻ là một cây đàn chứ không phải một việc, nên
/// vuốt không "xong cây đàn" mà xong công đoạn kế tiếp, và nhãn trên dải nói
/// rõ tên công đoạn đó TRƯỚC khi buông tay.
///
/// Thẻ không bao giờ bị gạt đi: `confirmDismiss` luôn trả false để thẻ trượt
/// về chỗ cũ, vì cây đàn vẫn còn đó — chỉ tiến độ trên thẻ đổi.
class _TickOnSwipe extends StatelessWidget {
  const _TickOnSwipe({
    required this.task,
    required this.currentUserId,
    required this.canManage,
    required this.onTick,
    required this.child,
  });

  final Task task;
  final String? currentUserId;
  final bool canManage;
  final ValueChanged<Subtask> onTick;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final next = task.nextOpenSubtaskFor(
      currentUserId: currentUserId,
      canManage: canManage,
    );
    // Không còn gì để tick thì không phải là thứ vuốt được — không dải, không
    // đàn hồi, để người dùng không tưởng mình vuốt hụt.
    if (next == null) return child;

    final text = Theme.of(context).textTheme;

    return Dismissible(
      key: ValueKey('tick:${task.id}'),
      direction: DismissDirection.startToEnd,
      // Trả false NGAY, không chờ mạng: thẻ trượt về chỗ, tiến độ trên thẻ đã
      // đổi lạc quan, và kết quả thật (hoặc lỗi) tới qua thanh thông báo.
      confirmDismiss: (_) {
        HapticFeedback.mediumImpact();
        onTick(next);
        return Future.value(false);
      },
      movementDuration: OmniMotion.of(context).base,
      background: Container(
        decoration: BoxDecoration(
          // Nền đặc theo chế độ + chữ trắng (G7).
          color: OmniColors.primaryFillOf(context),
          borderRadius: BorderRadius.circular(OmniRadius.xl),
        ),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(LucideIcons.circleCheck, color: Colors.white),
            const SizedBox(width: OmniSpacing.sm),
            Flexible(
              child: Text(
                'Xong: ${next.title}',
                style: text.labelLarge?.copyWith(color: Colors.white),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      child: child,
    );
  }
}

/// Bộ chọn bốn nhóm việc — cùng MỘT kiểu tab với cả app: bộ chọn đoạn kính
/// ([OmniTabStrip]). "Quá hạn" mang số đếm trong chip đỏ để
/// luôn đọc ra là chỗ cần xử lý; các nhóm khác số xám.
///
/// Số đếm chỉ hiện khi đã BIẾT chắc mà không phải gọi thêm API: số quá hạn đã
/// được đếm sẵn cho huy hiệu tab, và nhóm đang mở biết số của chính nó khi đã
/// tải hết trang. Nhóm khác không có số — đoán số là tệ hơn không có số.
class _BucketBar extends StatelessWidget {
  const _BucketBar({
    required this.selected,
    required this.onSelect,
    required this.counts,
  });

  final TaskBucket selected;
  final ValueChanged<TaskBucket> onSelect;
  final Map<TaskBucket, int> counts;

  @override
  Widget build(BuildContext context) {
    const buckets = TaskBucket.forMyWork;

    // Lọc viên thuốc như Nhắn tin (duyệt 04/12/2026): Quá hạn mang số đỏ,
    // nhóm khác số xám.
    return OmniPillFilter(
      // Thanh trên đã chừa lề hai bên.
      padding: EdgeInsets.zero,
      index: buckets.indexOf(selected),
      onChanged: (i) => onSelect(buckets[i]),
      items: [
        for (final bucket in buckets)
          bucket == TaskBucket.overdue
              ? OmniPillFilterItem(bucket.label, count: counts[bucket])
              : OmniPillFilterItem(bucket.label, tally: counts[bucket]),
      ],
    );
  }
}

enum _BulkKind { done, reopen, dueToday, delete }
