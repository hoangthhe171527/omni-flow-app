import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/files/file_io.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/theme/omni_theme.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/api_capabilities.dart';
import '../../../security/session/session_controller.dart';
import '../../tasks/routes.dart';
import '../../tasks/tasks.dart';
import '../application/board_actions.dart';
import '../application/plans_providers.dart';
import '../data/plans_api.dart';
import '../domain/board_drop.dart';
import '../domain/board_filter.dart';
import '../domain/board_person.dart';
import '../domain/board_views.dart';
import '../domain/plan.dart';
import '../routes.dart';
import 'board/board_common.dart';
import 'board/board_menu_sheet.dart';
import 'board/board_more_menu.dart';
import 'board/calendar_view.dart';
import 'board/filter_sheet.dart';
import 'board/kanban_view.dart';
import 'board/move_sheet.dart';
import 'board/overview_view.dart';
import 'board/people_view.dart';
import 'board/quick_task_sheet.dart';
import 'board/schedule_sheet.dart';
import 'board/table_view.dart';
import 'board/timeline_view.dart';
import 'edit_plan_page.dart';
import 'plan_files_page.dart';
import 'sections_page.dart';
import 'trash_page.dart';
import 'widgets/add_task_sheet.dart';
import 'widgets/project_cover.dart';

/// Khả năng API của KPI điểm (`tasks.points`).
const _pointsCapability = 'tasks.points';

/// Bảng việc của một kế hoạch trên điện thoại (VIEC-1, artifact viec-daco…
/// viec-tong-quan; web `project-board-page.tsx`).
///
/// D1 (duyệt 07/12/2026): bảy chế độ xem web gom thành ba kiểu xem —
/// **Bảng** (Xếp thẻ theo Kanban · Theo người · Bảng biểu), **Lịch** (Lịch
/// tháng · Dòng thời gian) và **Tổng quan** (kèm Tệp đính kèm). Bộ lọc áp cho
/// mọi kiểu xem như web.
///
/// Bảng kiểu cũ (duyệt 09/12/2026, artifact "Bảng Đàn cơ"): Kanban vẽ trên
/// ảnh bìa dự án, các cột 300 lướt ngang, giữ thẻ để kéo sang cột khác
/// ([BoardKanbanTrack]). Không còn hàng lọc trên đầu: kiểu xem, Lọc, Tìm, Xem
/// tất cả nhóm, Xếp thẻ theo, Tuỳ chọn dự án nằm trong ⋮ ([showBoardMoreMenu]).
///
/// [root]: mở từ menu (Đàn cơ) — gốc tab, có chuông, không nút quay lại.
/// [initialView]: phân đoạn mở đầu — ⋯ dự án › "Báo cáo kế hoạch" mở thẳng
/// Tổng quan (`/plans/{id}?view=overview`, VIEC-6).
class PlanBoardPage extends ConsumerStatefulWidget {
  const PlanBoardPage({
    super.key,
    required this.planId,
    this.root = false,
    this.initialView = BoardView.board,
  });

  final String planId;
  final bool root;
  final BoardView initialView;

  @override
  ConsumerState<PlanBoardPage> createState() => _PlanBoardPageState();
}

class _PlanBoardPageState extends ConsumerState<PlanBoardPage> {
  late BoardView _view = widget.initialView;
  BoardLayout _layout = BoardLayout.kanban;
  BoardCalendarMode _calendarMode = BoardCalendarMode.month;
  BoardFilter _filter = BoardFilter.empty;
  BoardSort _sort = BoardSort.board;

  /// Nhóm việc đang xem (Kanban). null = nhóm đầu.
  String? _sectionId;

  /// Người đang xem (Theo người). null = người đầu dải.
  String? _personId;

  late DateTime _month = () {
    final t = VnTime.today();
    return DateTime.utc(t.year, t.month);
  }();
  late DateTime _day = VnTime.today();
  BoardZoom _zoom = BoardZoom.month;
  late DateTime _windowStart = boardWindowStart(_zoom, VnTime.today());

  /// Việc đang được gửi (chuyển cột, thứ tự, ghim) — khoá thao tác trên thẻ.
  final _busy = <String>{};

  /// Dải cột Kanban — "Xem tất cả nhóm" lướt tới cột.
  final _trackKey = GlobalKey<BoardKanbanTrackState>();

  /// Ô "Tìm việc" đang mở (gõ vào = [BoardFilter.query]).
  bool _searching = false;

  @override
  Widget build(BuildContext context) {
    final planAsync = ref.watch(planProvider(widget.planId));
    final plan = planAsync.valueOrNull;
    final access = ref.watch(taskAccessProvider);
    // Luật quyền một chỗ (VIEC-6, `PlanPermissions` — nguồn API): quản lý =
    // chủ / quản lý dự án hoặc `manage.all`; ghi việc = không mang vai người
    // xem; xoá = chủ, dự án chưa có chủ hoặc `manage.all`.
    final rights = ref.watch(planPermissionsProvider);
    final canManage = plan != null && rights.canManage(plan);
    final canEdit = plan != null && rights.canEditTasks(plan);
    final canDelete = plan != null && rights.canDelete(plan);
    final canPin =
        canManage && ref.watch(apiSupportsProvider(ApiCapability.taskPin));

    final scope = (planId: widget.planId, archived: _filter.archive.name);
    final tasksAsync = ref.watch(planTasksScopedProvider(scope));

    final fab = canManage && _view != BoardView.overview
        ? OmniLiquidFab(
            key: const Key('board-add'),
            tooltip: 'Thêm ${Vocab.unit} hoặc việc',
            onPressed: (_) => _add(plan),
          )
        : null;

    // Bảng › Kanban (duyệt 09/12/2026, trả về kiểu bản cũ): ảnh bìa dự án
    // làm nền cả màn, thanh trên chữ trắng trên ảnh. Kiểu xem khác: nền màn.
    final onCover =
        _view == BoardView.board &&
        _layout == BoardLayout.kanban &&
        plan != null;

    PreferredSizeWidget appBar = OmniAppBar(
      title: plan?.name ?? 'Kế hoạch',
      showAccount: widget.root,
      fallbackBack: widget.root
          ? null
          : () => context.goNamed(PlanRoutes.teams),
    );
    if (onCover && Theme.of(context).brightness == Brightness.light) {
      final bar = appBar;
      appBar = PreferredSize(
        preferredSize: bar.preferredSize,
        child: Theme(
          data: OmniTheme.dark(Theme.of(context).platform),
          child: bar,
        ),
      );
    }

    Widget body = OmniFabLayer(
      fab: fab,
      body: OmniTopBarOverlap.wrap(
        child: OmniAsyncView(
          value: planAsync,
          onRetry: () => ref.invalidate(planProvider(widget.planId)),
          data: (plan) => OmniAsyncView(
            value: tasksAsync,
            onRetry: () => ref.invalidate(planTasksScopedProvider(scope)),
            data: (loaded) => Builder(
              builder: (context) => _body(
                context,
                plan,
                loaded,
                canManage: canManage,
                canEdit: canEdit,
                canPin: canPin,
                canComplete: canManage && access.canComplete,
                canDelete: canDelete,
                hasFab: fab != null,
              ),
            ),
          ),
        ),
      ),
    );
    if (onCover) {
      body = ProjectCoverSurface(
        key: const Key('board-background'),
        cover: plan.cover,
        color: plan.color,
        child: DecoratedBox(
          // Lớp tối trên ảnh: chữ trắng của thanh trên luôn đọc được.
          decoration: const BoxDecoration(gradient: OmniCovers.photoScrim),
          child: body,
        ),
      );
    }

    final scaffold = Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: onCover ? Colors.transparent : null,
      appBar: appBar,
      body: body,
    );
    return onCover
        ? AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: scaffold,
          )
        : scaffold;
  }

  Widget _body(
    BuildContext context,
    Plan plan,
    PlanTasks loaded, {
    required bool canManage,
    required bool canEdit,
    required bool canPin,
    required bool canComplete,
    required bool canDelete,
    required bool hasFab,
  }) {
    final top = OmniTopBarOverlap.of(context);
    final filtered = _filter.apply(loaded.tasks);
    final board = BoardBuckets.build(
      (tasks: filtered, truncated: loaded.truncated),
      plan.sections,
      BoardPerson.everyone,
    );
    final sectionNames = {for (final s in plan.sections) s.id: s.name};
    final selected = math.max(
      0,
      board.columns.indexWhere((c) => c.id == _sectionId),
    );

    final people = BoardPeopleView(
      tasks: filtered,
      selectedId: _personId,
      onSelect: (id) => setState(() => _personId = id),
      onOpen: _open,
      canComplete: canComplete,
      onAssign: canEdit ? _assign : null,
    );

    final emptyBoard = loaded.tasks.isEmpty && _filter.isEmpty;
    final emptyFilter = filtered.isEmpty && !_filter.isEmpty;

    // Dòng đầu chung: kế hoạch đóng, quá giới hạn, Đang lọc, ô Tìm việc.
    final kanban =
        _view == BoardView.board &&
        _layout == BoardLayout.kanban &&
        !emptyBoard &&
        !emptyFilter;
    // Hàng ⋮ dưới thanh trên (09/12/2026: không dồn vào header cạnh chuông);
    // đang lọc thì "Đang lọc" đứng bên trái ⋮.
    final controls = Row(
      children: [
        Expanded(
          child: _filter.isEmpty
              ? const SizedBox.shrink()
              : _FilterBar(
                  count: _filter.activeCount,
                  shown: filtered.length,
                  solid: kanban,
                  onClear: () => setState(() {
                    _filter = BoardFilter.empty;
                    _searching = false;
                  }),
                ),
        ),
        const SizedBox(width: OmniSpacing.sm),
        _moreButton(
          plan,
          loaded,
          canManage: canManage,
          canDelete: canDelete,
          onCover: kanban,
        ),
      ],
    );
    final heads = <Widget>[
      controls,
      if (plan.planStatus != PlanStatus.active)
        OmniBanner(
          key: const Key('plan-closed-banner'),
          icon: LucideIcons.lock,
          message: plan.planStatus == PlanStatus.archived
              ? 'Kế hoạch đã lưu trữ'
              : 'Kế hoạch đã đóng',
          actionLabel: canManage ? 'Mở lại' : null,
          onAction: canManage ? () => _reopen(plan) : null,
        ),
      if (loaded.truncated)
        const OmniBanner(
          tone: OmniBannerTone.warning,
          message:
              'Kế hoạch có hơn $kMaxTasksOnBoard việc — bảng chỉ '
              'hiện $kMaxTasksOnBoard việc đầu.',
        ),
      if (_searching)
        Row(
          children: [
            Expanded(
              child: OmniSearchField(
                key: const Key('board-search'),
                hint: 'Tìm việc, ${Vocab.unit}, serial',
                autofocus: true,
                onCover: kanban,
                value: _filter.query,
                onChanged: (v) =>
                    setState(() => _filter = _filter.copyWith(query: v)),
              ),
            ),
            TextButton(
              key: const Key('board-search-cancel'),
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                foregroundColor: kanban ? Colors.white : null,
              ),
              onPressed: () => setState(() {
                _searching = false;
                _filter = _filter.copyWith(query: '');
              }),
              child: const Text('Huỷ'),
            ),
          ],
        ),
    ];

    Future<void> refresh() async {
      ref.invalidate(planProvider(widget.planId));
      ref.invalidate(
        planTasksScopedProvider((
          planId: widget.planId,
          archived: _filter.archive.name,
        )),
      );
    }

    if (kanban) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: top + OmniSpacing.xs),
          for (final h in heads)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                0,
                OmniSpacing.lg,
                OmniSpacing.sm,
              ),
              child: h,
            ),
          Expanded(
            child: BoardKanbanTrack(
              key: _trackKey,
              board: board,
              initialIndex: selected,
              onColumnChanged: (i) => _sectionId = board.columns[i].id,
              onOpen: _open,
              canComplete: canComplete,
              busy: _busy,
              bottomPadding: OmniFabLayer.listBottom(context, hasFab: false),
              onDrop: canEdit
                  ? (t, i) => _moveTo(t, board.columns[i].id, board)
                  : null,
              dropBlockReason: (t, i) => boardDropBlockReason(board, t, i),
              onBlocked: (reason) => showOmniToast(context, reason),
              onQuickMenu: canEdit
                  ? (t, anchor) => _quickMenu(t, anchor, board, canPin: canPin)
                  : null,
            ),
          ),
        ],
      );
    }

    final List<Widget> slivers;
    Widget? strip;
    if (emptyBoard && _view != BoardView.overview) {
      slivers = [
        SliverToBoxAdapter(
          child: OmniEmptyState(
            key: const Key('board-empty'),
            icon: LucideIcons.squareKanban,
            title: 'Bắt đầu dự án của bạn',
            message:
                'Tạo việc đầu tiên để bắt đầu tổ chức công việc trên bảng.',
            actionLabel: canManage ? 'Tạo việc đầu tiên' : null,
            onAction: canManage ? () => _add(plan) : null,
          ),
        ),
      ];
    } else if (emptyFilter && _view != BoardView.overview) {
      slivers = [
        SliverToBoxAdapter(
          child: OmniEmptyState.filtered(
            key: const Key('board-filter-empty'),
            title: 'Không có việc khớp bộ lọc.',
            actionLabel: 'Xoá bộ lọc',
            onAction: () => setState(() {
              _filter = BoardFilter.empty;
              _searching = false;
            }),
          ),
        ),
      ];
    } else {
      switch (_view) {
        case BoardView.board:
          switch (_layout) {
            case BoardLayout.kanban:
              // Không tới đây: Kanban có dữ liệu dựng dải cột ở trên.
              slivers = const [];
            case BoardLayout.people:
              strip = people.strip();
              slivers = people.slivers(context);
            case BoardLayout.table:
              slivers = BoardTableView(
                board: board,
                sort: _sort,
                onOpen: _open,
              ).slivers(context);
          }
        case BoardView.calendar:
          strip = OmniPillFilter(
            key: const Key('board-calendar-mode'),
            semanticsLabel: 'Kiểu lịch',
            padding: EdgeInsets.zero,
            index: _calendarMode.index,
            onChanged: (i) =>
                setState(() => _calendarMode = BoardCalendarMode.values[i]),
            items: [
              for (final m in BoardCalendarMode.values)
                OmniPillFilterItem(m.label),
            ],
          );
          slivers = _calendarMode == BoardCalendarMode.month
              ? BoardCalendarView(
                  tasks: filtered,
                  month: _month,
                  day: _day,
                  onMonth: (m) => setState(() => _month = m),
                  onDay: (d) => setState(() {
                    _day = d;
                    _month = DateTime.utc(d.year, d.month);
                  }),
                  onOpen: _open,
                  sectionNames: sectionNames,
                ).slivers(context)
              : BoardTimelineView(
                  board: board,
                  zoom: _zoom,
                  windowStart: _windowStart,
                  onZoom: (z) => setState(() {
                    _zoom = z;
                    _windowStart = boardWindowStart(z, VnTime.today());
                  }),
                  onShift: (dir) => setState(
                    () => _windowStart = _windowStart.add(
                      Duration(days: dir * _zoom.days),
                    ),
                  ),
                  onOpen: _open,
                  onSchedule: canEdit ? _schedule : null,
                ).slivers(context);
        case BoardView.overview:
          slivers = BoardOverviewView(
            stats: BoardOverview.of(filtered, plan.sections),
            fileCount: [for (final t in loaded.tasks) ...t.attachments].length,
            onFiles: () => _files(plan, canEdit: canEdit),
          ).slivers(context);
      }
    }

    return RefreshIndicator(
      edgeOffset: top,
      onRefresh: refresh,
      child: CustomScrollView(
        key: const Key('board-scroll'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              top + OmniSpacing.xs,
              OmniSpacing.lg,
              OmniFabLayer.listBottom(context, hasFab: hasFab),
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                for (final h in heads)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: OmniSpacing.sm),
                      child: h,
                    ),
                  ),
                if (strip != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: OmniSpacing.xs),
                      child: strip,
                    ),
                  ),
                ...slivers,
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Nút ⋮ ────────────────────────────────────────────────────────────────

  Widget _moreButton(
    Plan plan,
    PlanTasks? loaded, {
    required bool canManage,
    required bool canDelete,
    bool onCover = false,
  }) => Builder(
    builder: (button) => IconButton(
      style: onCover
          ? IconButton.styleFrom(
              backgroundColor: OmniCovers.glass,
              foregroundColor: Colors.white,
            )
          : null,
      key: const Key('board-more'),
      tooltip: _filter.isEmpty
          ? 'Tuỳ chọn bảng'
          : 'Tuỳ chọn bảng, đang lọc ${_filter.activeCount}',
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      padding: EdgeInsets.zero,
      onPressed: () {
        final anchor = boardAnchorOf(button);
        if (anchor == null) return;
        _more(
          anchor,
          plan,
          loaded?.tasks ?? const [],
          canManage: canManage,
          canDelete: canDelete,
        );
      },
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const OmniMoreIcon(vertical: true),
          if (!_filter.isEmpty)
            const Positioned(right: -3, top: -3, child: OmniUnreadDot()),
        ],
      ),
    ),
  );

  Future<void> _more(
    Rect anchor,
    Plan plan,
    List<Task> tasks, {
    required bool canManage,
    required bool canDelete,
  }) async {
    final kanban = _view == BoardView.board && _layout == BoardLayout.kanban;
    final choice = await showBoardMoreMenu(
      context,
      anchor: anchor,
      view: _view,
      layout: _layout,
      filterCount: _filter.activeCount,
      showColumns: kanban && plan.sections.length > 1,
      showSort: _view == BoardView.board && _layout == BoardLayout.table,
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case BoardMoreView(:final view):
        if (view != _view) setState(() => _view = view);
      case BoardMorePick(:final action):
        switch (action) {
          case BoardMoreAction.filter:
            await _openFilter(tasks);
          case BoardMoreAction.search:
            setState(() => _searching = true);
          case BoardMoreAction.columns:
            await _pickColumn(anchor, plan, tasks);
          case BoardMoreAction.sort:
            await _pickSort();
          case BoardMoreAction.layout:
            await _pickLayout(anchor);
          case BoardMoreAction.project:
            await _menu(
              plan,
              tasks,
              canManage: canManage,
              canDelete: canDelete,
            );
        }
    }
  }

  /// "Xem tất cả nhóm": danh sách nhóm + số việc, chạm là lướt tới cột.
  Future<void> _pickColumn(Rect anchor, Plan plan, List<Task> tasks) async {
    final board = BoardBuckets.build(
      (tasks: _filter.apply(tasks), truncated: false),
      plan.sections,
      BoardPerson.everyone,
    );
    final picked = await showOmniAnchoredMenu<int>(
      context: context,
      anchor: anchor,
      width: 268,
      menuKey: const Key('board-columns-menu'),
      semanticsLabel: 'Nhóm việc',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < board.columns.length; i++)
            OmniAnchoredMenuItem(
              key: ValueKey('board-jump-${board.columns[i].id}'),
              icon:
                  board.columns[i].isDelivered ||
                      board.columns[i].requiresChecklist
                  ? LucideIcons.lock
                  : LucideIcons.columns3,
              label: board.columns[i].name,
              divider: i > 0,
              trailing: Text(
                '${board.countOf(i)}',
                style: OmniType.body.copyWith(
                  color: Theme.of(menu).colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              onTap: () => Navigator.of(menu).pop(i),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    _sectionId = board.columns[picked].id;
    _trackKey.currentState?.showColumn(picked);
  }

  /// "Xếp thẻ theo": Kanban · Theo người · Bảng biểu.
  Future<void> _pickLayout(Rect anchor) async {
    final picked = await showOmniAnchoredMenu<BoardLayout>(
      context: context,
      anchor: anchor,
      menuKey: const Key('board-layout-menu'),
      semanticsLabel: 'Xếp thẻ theo',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final l in BoardLayout.values)
            OmniAnchoredMenuItem(
              key: ValueKey('board-layout-${l.name}'),
              icon: switch (l) {
                BoardLayout.kanban => LucideIcons.squareKanban,
                BoardLayout.people => LucideIcons.users,
                BoardLayout.table => LucideIcons.table,
              },
              label: l.label,
              divider: l.index > 0,
              trailing: l == _layout
                  ? const Icon(LucideIcons.check, size: OmniIconSize.md)
                  : null,
              onTap: () => Navigator.of(menu).pop(l),
            ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _layout = picked);
  }

  // ── Thao tác ──────────────────────────────────────────────────────────────

  void _open(Task t) =>
      context.pushNamed(TaskRoutes.detail, pathParameters: {'id': t.id});

  Future<void> _openFilter(List<Task> tasks) async {
    final next = await showBoardFilterSheet(
      context,
      current: _filter,
      tasks: tasks,
    );
    if (next != null && mounted) setState(() => _filter = next);
  }

  Future<void> _pickSort() async {
    final picked = await showOmniSheet<BoardSort>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Sắp xếp'),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final s in BoardSort.values)
                OmniGroupRow(
                  key: ValueKey('board-sort-${s.name}'),
                  title: s.label,
                  selected: s == _sort,
                  onTap: () => Navigator.of(sheet).pop(s),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _sort = picked);
  }

  /// Nhóm đích cho việc mới: cột Kanban đang xem nếu là nhóm thật.
  String? _targetSection(Plan plan) {
    final id = _sectionId;
    if (id != null && plan.sections.any((s) => s.id == id)) return id;
    return plan.sections.firstOrNull?.id;
  }

  double? _nextOrder(String? sectionId) {
    final tasks =
        ref.read(planTasksProvider(widget.planId)).valueOrNull?.tasks ??
        const <Task>[];
    final ordered = [
      for (final t in tasks)
        if (t.sectionId == sectionId && t.hasOrder) t.order,
    ];
    return ordered.isEmpty ? null : ordered.reduce(math.max) + 1;
  }

  /// Nút +: Thêm cây (xem được Kho) hoặc Thêm việc mới.
  Future<void> _add(Plan? plan) async {
    if (plan == null) return;
    final section = _targetSection(plan);
    final sectionName =
        plan.sections.where((s) => s.id == section).firstOrNull?.name ??
        'Chưa phân nhóm';
    if (!ref.read(canPickUnitsProvider)) {
      await showQuickTaskSheet(
        context,
        plan: plan,
        sectionId: section,
        order: _nextOrder(section),
      );
      return;
    }
    final choice = await showAddTaskSheet(context, sectionName: sectionName);
    if (choice == null || !mounted) return;
    switch (choice) {
      case AddByTitle(:final title):
        await showQuickTaskSheet(
          context,
          plan: plan,
          sectionId: section,
          title: title,
          order: _nextOrder(section),
        );
      case AddUnitTasks(:final unitIds):
        final messenger = ScaffoldMessenger.of(context);
        try {
          final res = await ref
              .read(boardActionsProvider)
              .fromUnits(planId: plan.id, sectionId: section, unitIds: unitIds);
          final s = res.skipped.length;
          showOmniToast(
            null,
            res.created == 0
                ? 'Không thêm việc nào: $s ${Vocab.unit} đang có việc ${Vocab.refurb}.'
                : s > 0
                ? 'Đã thêm ${res.created} việc, bỏ qua $s ${Vocab.unit} đang có việc ${Vocab.refurb}.'
                : 'Đã thêm ${res.created} việc.',
            messenger: messenger,
          );
        } on AppException catch (e) {
          showOmniToast(null, e.message, messenger: messenger);
        }
    }
  }

  Future<void> _moveSheet(Task task, BoardBuckets board) async {
    final to = await showBoardMoveSheet(context, task: task, board: board);
    if (to == null || !mounted) return;
    await _moveTo(task, to, board);
  }

  /// Chuyển [task] sang nhóm [sectionId] (cuối cột); toast có Hoàn tác.
  Future<void> _moveTo(Task task, String sectionId, BoardBuckets board) async {
    if (!_busy.add(task.id)) return;
    setState(() {});
    final messenger = ScaffoldMessenger.of(context);
    final actions = ref.read(boardActionsProvider);
    final name =
        board.columns.where((c) => c.id == sectionId).firstOrNull?.name ?? '';
    final from = task.sectionId;
    try {
      await actions.move(
        task,
        sectionId: sectionId,
        order: _nextOrder(sectionId),
      );
      showOmniToast(
        null,
        'Đã chuyển sang $name.',
        messenger: messenger,
        actionLabel: omniUndoLabel,
        onAction: from == null
            ? null
            : () async {
                try {
                  await actions.move(
                    task,
                    sectionId: from,
                    order: task.hasOrder ? task.order : null,
                  );
                } on AppException catch (e) {
                  showOmniToast(null, e.message, messenger: messenger);
                }
              },
      );
    } on AppException catch (e) {
      // Lời của server (422 Cổng chất lượng, 423 khoá, 403 chỉ xem).
      showOmniToast(null, e.message, messenger: messenger);
    } finally {
      _busy.remove(task.id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _quickMenu(
    Task task,
    Rect anchor,
    BoardBuckets board, {
    required bool canPin,
  }) async {
    final col = board.buckets.indexWhere((b) => b.any((t) => t.id == task.id));
    if (col < 0) return;
    final list = board.buckets[col];
    final at = list.indexWhere((t) => t.id == task.id);
    bool sameZone(int i) =>
        i >= 0 && i < list.length && list[i].isPinned == task.isPinned;
    String? next;
    for (var i = col + 1; i < board.columns.length; i++) {
      final s = board.columns[i];
      if (!s.isDelivered &&
          s.id.isNotEmpty &&
          qualityGateReason(s, task) == null) {
        next = s.name;
        break;
      }
    }
    final action = await showBoardCardMenu(
      context,
      anchor: anchor,
      task: task,
      nextSection: next,
      canMove: !task.isLocked,
      canUp: sameZone(at - 1),
      canDown: sameZone(at + 1),
      canPin: canPin,
    );
    if (action == null || !mounted) return;
    switch (action) {
      case BoardCardAction.open:
        _open(task);
      case BoardCardAction.move:
        final target = board.columns
            .where((c) => c.name == next && !c.isDelivered)
            .firstOrNull;
        if (target == null) {
          await _moveSheet(task, board);
        } else {
          await _moveTo(task, target.id, board);
        }
      case BoardCardAction.up || BoardCardAction.down:
        await _reorder(task, list, action == BoardCardAction.up ? -1 : 1);
      case BoardCardAction.pin:
        await _run(
          task,
          () => ref.read(boardActionsProvider).setPinned(task, !task.isPinned),
          done: task.isPinned ? 'Đã bỏ ghim.' : 'Đã ghim lên đầu cột.',
        );
    }
  }

  /// Lên / xuống một bậc trong cột ([dir] −1 / +1), giữ trong vùng ghim.
  Future<void> _reorder(Task task, List<Task> column, int dir) async {
    final at = column.indexWhere((t) => t.id == task.id);
    final others = [
      for (final t in column)
        if (t.id != task.id) t,
    ];
    final index = clampToPinZone(others, task.isPinned, at + dir);
    final order = boardDropOrder(others, task, index);
    if (order == null) {
      showOmniToast(
        context,
        'Chưa sắp xếp được việc cũ này. Vui lòng thử lại.',
      );
      return;
    }
    await _run(
      task,
      () => ref
          .read(boardActionsProvider)
          .move(task, sectionId: task.sectionId ?? '', order: order),
    );
  }

  Future<void> _assign(Task task) async {
    final picked = await showAssignTaskSheet(
      context: context,
      currentIds: task.assigneeIds,
      title: 'Giao cho',
    );
    if (picked == null || !mounted) return;
    await _run(
      task,
      () => ref.read(boardActionsProvider).setAssignees(task, picked),
      done: 'Đã giao lại việc.',
    );
  }

  Future<void> _schedule(Task task) async {
    final saved = await showScheduleSheet(context, task: task);
    if (saved && mounted) showOmniToast(context, 'Đã lưu thời gian.');
  }

  /// Chạy một lượt ghi trên [task]: khoá thẻ, báo lỗi của server.
  Future<void> _run(
    Task task,
    Future<Object?> Function() run, {
    String? done,
  }) async {
    if (!_busy.add(task.id)) return;
    setState(() {});
    final messenger = ScaffoldMessenger.of(context);
    try {
      await run();
      if (done != null) showOmniToast(null, done, messenger: messenger);
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    } finally {
      _busy.remove(task.id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _reopen(Plan plan) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(boardActionsProvider)
          .patch(plan.id, PlanPatch(status: PlanStatus.active));
      showOmniToast(null, 'Đã mở lại kế hoạch.', messenger: messenger);
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  Future<void> _files(Plan plan, {required bool canEdit}) =>
      Navigator.of(context).push(
        omniPageRoute<void>(
          context: context,
          builder: (_) => PlanFilesPage(planId: plan.id, canDelete: canEdit),
        ),
      );

  Future<void> _menu(
    Plan plan,
    List<Task> tasks, {
    required bool canManage,
    required bool canDelete,
  }) async {
    int? trash;
    if (canManage) {
      try {
        trash =
            (await ref
                    .read(trashedTasksProvider(plan.id).future)
                    .timeout(const Duration(milliseconds: 600)))
                .length;
      } on Object {
        trash = null;
      }
    }
    if (!mounted) return;
    final points = ref.read(sessionProvider).apiSupports(_pointsCapability);
    final kpiGroups = plan.sections.where((s) => s.countsForKpi).length;
    final action = await showBoardMenuSheet(
      context,
      plan: plan,
      taskCount: tasks.length,
      canManage: canManage,
      canDelete: canDelete,
      trashCount: trash,
      pointsNote: points
          ? '${plan.defaultPoints} điểm · $kpiGroups nhóm'
          : null,
    );
    if (action == null || !mounted) return;
    await _menuAction(plan, tasks, action);
  }

  Future<void> _menuAction(
    Plan plan,
    List<Task> tasks,
    BoardMenuAction action,
  ) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final actions = ref.read(boardActionsProvider);
    switch (action) {
      case BoardMenuAction.sections:
        await navigator.push(
          omniPageRoute<void>(
            context: context,
            builder: (_) => PlanSectionsPage(planId: plan.id),
          ),
        );
      case BoardMenuAction.export:
        await _export(plan, tasks);
      case BoardMenuAction.edit:
        await navigator.push(
          omniPageRoute<bool>(
            context: context,
            builder: (_) => EditPlanPage(planId: plan.id),
          ),
        );
      case BoardMenuAction.duplicate || BoardMenuAction.saveTemplate:
        final template = action == BoardMenuAction.saveTemplate;
        try {
          final copy = await actions.copy(plan, asTemplate: template);
          showOmniToast(
            null,
            template ? 'Đã lưu thành mẫu' : 'Đã nhân bản dự án',
            messenger: messenger,
          );
          if (!template && mounted) {
            unawaited(
              GoRouter.of(context).pushReplacementNamed(
                PlanRoutes.board,
                pathParameters: {'id': copy.id},
              ),
            );
          }
        } on AppException catch (e) {
          showOmniToast(null, e.message, messenger: messenger);
        }
      case BoardMenuAction.trash:
        await navigator.push(
          omniPageRoute<void>(
            context: context,
            builder: (_) => PlanTrashPage(planId: plan.id),
          ),
        );
      case BoardMenuAction.delete:
        final ok = await showOmniConfirm(
          context: context,
          title: 'Xoá dự án “${plan.name}”?',
          message: tasks.isEmpty
              ? 'Khôi phục được ở Thùng rác.'
              : '${tasks.length} công việc cũng bị xoá. Khôi phục được ở '
                    'Thùng rác.',
          confirmLabel: 'Xoá dự án',
          destructive: true,
        );
        if (!ok || !mounted) return;
        try {
          await actions.deletePlan(plan.id);
          showOmniToast(null, 'Đã xoá dự án', messenger: messenger);
          if (!mounted) return;
          if (navigator.canPop()) {
            navigator.pop();
          } else {
            context.goNamed(PlanRoutes.teams);
          }
        } on AppException catch (e) {
          showOmniToast(null, e.message, messenger: messenger);
        }
    }
  }

  /// Xuất Excel (web `handleExport`, cùng cột): việc ĐANG lọc của bảng.
  Future<void> _export(Plan plan, List<Task> all) async {
    final tasks = _filter.apply(all);
    final names = {for (final s in plan.sections) s.id: s.name};
    final rows = [
      for (final t in tasks)
        {
          'Công việc': t.title,
          'Nhóm việc': names[t.sectionId] ?? 'Chưa phân nhóm',
          'Trạng thái': boardStatusLabel(t.status),
          'Ưu tiên': boardPriorityLabel(t.priority),
          'Người phụ trách': t.assigneeNames.join(', '),
          'Bắt đầu': t.startDate == null ? '' : Formatters.date(t.startDate),
          'Hạn chót': t.dueDate == null ? '' : Formatters.date(t.dueDate),
          'Việc con': '${t.doneCount}/${t.totalCount}',
        },
    ];
    final file = '${plan.name}-cong-viec.xlsx';
    try {
      final done = await ref.read(bytesFileSaverProvider)(
        fileName: file,
        bytes: buildXlsx('Công việc', rows),
      );
      if (done && mounted) {
        showOmniToast(context, 'Đã lưu $file · ${rows.length} việc');
      }
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    }
  }
}

/// Dòng "Đang lọc" dưới phân đoạn: số mặt lọc, số việc khớp, Xoá lọc.
class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.count,
    required this.shown,
    required this.onClear,
    this.solid = false,
  });

  final int count;
  final int shown;
  final VoidCallback onClear;

  /// Trên ảnh nền (Kanban): viên nền đặc để chữ đọc được.
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('board-filter-bar'),
      padding: solid
          ? const EdgeInsets.only(left: OmniSpacing.md)
          : EdgeInsets.zero,
      decoration: solid
          ? BoxDecoration(
              color: Theme.of(context).scaffoldBackgroundColor,
              borderRadius: OmniRadius.xlAll,
            )
          : null,
      child: Row(
        children: [
          Icon(
            LucideIcons.slidersHorizontal,
            size: 14,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Đang lọc ($count) · $shown việc',
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          TextButton(
            key: const Key('board-filter-bar-clear'),
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: onClear,
            child: const Text('Xoá lọc'),
          ),
        ],
      ),
    );
  }
}
