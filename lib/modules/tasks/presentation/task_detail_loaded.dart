part of 'task_detail_page.dart';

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

    // Việc Đàn cơ / Đàn điện (artifact Dt3vr79U9HmHjf2wyY7GZf duyệt
    // 15/12/2026): Điểm KPI ghi nguồn ("theo loại Upright"), Khách, Giao bởi,
    // Ưu tiên lên thẻ; không Nhóm công việc, không Người phụ trách.
    final workshop = project?.isWorkshop ?? false;
    final pointsPort = project?.kind == 'ap_refurb'
        ? ref.watch(workshopPointsProvider)
        : null;
    final wp = pointsPort?.watch(ref, taskId);
    final picker = workshop ? ref.watch(customerPickerProvider) : null;
    final canPickCustomer =
        picker != null && p.edit && task.unit?.customerId == null;
    final canOpenCustomer =
        workshop &&
        ref.watch(accessProvider).canAny(TaskPermissions.openCustomer) &&
        GoRouter.maybeOf(context) != null;
    final customerId = task.customerId ?? task.unit?.customerId;
    final customerName = task.customerName ?? task.unit?.customerName;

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
          workshop: workshop,
          sectionName: workshop ? null : sectionName,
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
          unitSpecs: unit?.specText,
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
          pointsLabel: wp != null
              ? '${formatPoints(wp.value)} điểm'
              : showPoints
              ? '${formatPoints(effective)} điểm'
              : null,
          pointsNote: wp == null ? null : wp.note ?? 'chưa có điểm',
          pointsDanger: wp != null && wp.value < 1,
          onPoints: wp != null
              ? (wp.canEdit
                    ? () => showPointsSheet(
                        context,
                        points: wp.own ? wp.value : null,
                        defaultPoints: wp.preset,
                        people: 0,
                        kpiSections: const [],
                        defaultLabel: wp.presetLabel,
                        resetLabel: wp.presetLabel.startsWith('Theo')
                            ? 'Về theo loại'
                            : 'Về mặc định',
                        explain:
                            'Cây xong được tính số điểm này vào KPI đội thợ.',
                        onSave: (n) async {
                          await controller.setPoints(n);
                          if (context.mounted) pointsPort?.refresh(ref);
                        },
                      )
                    : null)
              : canEditPoints
              ? () => showPointsSheet(
                  context,
                  points: task.points,
                  defaultPoints: project?.defaultPoints ?? 0,
                  people: task.assigneeIds.length,
                  kpiSections: project?.kpiSectionNames ?? const [],
                  onSave: controller.setPoints,
                )
              : null,
          customerLabel: workshop
              ? customerName ??
                    (customerId != null
                        ? 'Khách đã xoá'
                        : canPickCustomer
                        ? 'Chọn khách'
                        : 'Chưa có')
              : null,
          onCustomer: canPickCustomer
              ? () => _pickCustomer(context, picker, controller, task)
              : canOpenCustomer && customerId != null
              ? () => context.pushNamed(
                  CustomerRoutes.detail,
                  pathParameters: {'id': customerId},
                )
              : null,
          priority: workshop ? taskPriorityChip(task.priority) : null,
          onPriority: workshop && p.edit
              ? () => _editPriority(context, actions, task)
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
