part of 'task_detail_page.dart';

/// "Thông tin thêm" của một việc (artifact viec-the-them; web
/// `detail-fields.tsx`, `description-section.tsx`, `loose-section.tsx`,
/// `task-social-bar.tsx`, `activity-section.tsx`).
///
/// Mọi ô web: Trạng thái, Ưu tiên, Thời gian, Hoàn thành, Lặp lại, Phụ thuộc,
/// Nhắc việc, Nhãn, Liên quan, Đánh giá; Trường tuỳ chỉnh; khối Việc lẻ (chỉ
/// việc của bảng Việc lẻ); Mô tả; Theo dõi · thích · đã xem ở đầu Lịch sử
/// hoạt động. Quyền như chi tiết việc ([_TaskPerms]).
class TaskMoreInfoPage extends ConsumerWidget {
  const TaskMoreInfoPage({super.key, required this.taskId});

  final String taskId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(taskDetailProvider(taskId));

    return Scaffold(
      appBar: OmniAppBar(
        title: detail.valueOrNull?.visible.title ?? 'Thông tin thêm',
        showAccount: false,
      ),
      body: OmniAsyncView(
        value: detail,
        onRetry: () => ref.invalidate(taskDetailProvider(taskId)),
        data: (state) => _MoreBody(taskId: taskId, task: state.visible),
      ),
    );
  }
}

class _MoreBody extends ConsumerWidget {
  const _MoreBody({required this.taskId, required this.task});

  final String taskId;
  final Task task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(taskAccessProvider);
    final me = ref.watch(sessionProvider.select((s) => s.user?.id));
    final p = _TaskPerms.of(ref, task, me, access);
    final controller = ref.read(taskDetailProvider(taskId).notifier);
    final actions = TaskDetailActions(controller);
    final project = _projectOf(ref, task);
    bool api(String name) => ref.watch(apiSupportsProvider(name));
    final scheme = Theme.of(context).colorScheme;
    final messenger = ScaffoldMessenger.of(context);

    // Trạng thái: quản lý đổi mọi trạng thái; người được giao đổi giữa các
    // trạng thái chưa xong của việc mình (`UpdateTaskStatus.php:85-89`).
    final assignee = me != null && task.assigneeIds.contains(me);
    final statusOptions = _statusOptions(project);
    final canStatus = p.edit || (assignee && p.write && !task.isDone);
    String statusName(String id) =>
        statusOptions.where((o) => o.id == id).firstOrNull?.name ??
        taskStatusLabels[id] ??
        id;

    final projectId = task.projectId;
    final canRemind = api(ApiCapability.taskReminders) && access.canRead;
    final reminders = canRemind
        ? ref.watch(taskRemindersProvider(taskId)).valueOrNull
        : null;
    final deps = task.dependsOn;
    final siblings = projectId == null || deps.isEmpty
        ? null
        : ref
              .watch(
                taskSiblingsProvider((
                  projectId: projectId,
                  taskId: taskId,
                  q: '',
                )),
              )
              .valueOrNull;
    final waiting = siblings
        ?.where((t) => deps.contains(t.id) && !t.isDone)
        .length;

    final catalog = ref.watch(taskLabelsProvider).valueOrNull ?? const [];
    final canLabels = p.edit && (access.canReadLabels || catalog.isNotEmpty);
    final canOpenCustomer =
        ref.watch(accessProvider).canAny(TaskPermissions.openCustomer) &&
        GoRouter.maybeOf(context) != null;
    final customerId = task.customerId ?? task.unit?.customerId;
    final customerName = task.customerName ?? task.unit?.customerName;
    final picker = ref.watch(customerPickerProvider);
    final canPickCustomer =
        picker != null && p.edit && task.unit?.customerId == null;
    final description = task.description?.trim() ?? '';

    final rows = <Widget>[
      TaskInfoRow(
        key: const Key('more-status'),
        label: 'Trạng thái',
        icon: LucideIcons.circleDot,
        onTap: canStatus
            ? () => _pickStatus(
                context,
                controller,
                statusOptions,
                includeDone: p.edit,
              )
            : null,
        child: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: task.isDone
              ? TaskPillChip.none(statusName(task.status))
              : TaskPillChip.upcoming(statusName(task.status)),
        ),
      ),
      TaskInfoRow(
        key: const Key('more-priority'),
        label: 'Ưu tiên',
        icon: LucideIcons.flag,
        onTap: p.edit ? () => _editPriority(context, actions, task) : null,
        child: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: taskPriorityChip(task.priority),
        ),
      ),
      TaskInfoRow(
        label: 'Thời gian',
        icon: LucideIcons.calendarDays,
        onTap: p.edit ? () => _editTime(context, actions, task) : null,
        child: TaskTimeValue(task: task, canEdit: p.edit),
      ),
      if (api(ApiCapability.taskCompletedAt))
        TaskInfoRow(
          key: const Key('more-completed'),
          label: 'Hoàn thành',
          icon: LucideIcons.circleCheck,
          child: TaskInfoText(switch (task.completedAt) {
            final at? => Formatters.date(at),
            null when task.isDone => 'Đã xong (chưa ghi ngày)',
            null => 'Chưa',
          }),
        ),
      TaskInfoRow(
        key: const Key('more-repeat'),
        label: 'Lặp lại',
        icon: LucideIcons.repeat,
        onTap: p.edit
            ? () => showRepeatSheet(
                context,
                current: task.recurrence,
                onSave: controller.setRecurrence,
              )
            : null,
        child: TaskInfoText(
          task.recurrence?.summary ?? 'Không lặp',
          link: p.edit,
        ),
      ),
      if (projectId != null)
        TaskInfoRow(
          key: const Key('more-depends'),
          label: 'Phụ thuộc',
          icon: LucideIcons.link,
          onTap: p.edit
              ? () => showDependsSheet(
                  context,
                  projectId: projectId,
                  taskId: taskId,
                  current: deps,
                  statusName: statusName,
                  onSave: controller.setDependsOn,
                )
              : null,
          child: TaskInfoText(
            deps.isEmpty
                ? 'Không có'
                : waiting != null && waiting > 0
                ? 'Chờ $waiting việc'
                : waiting == 0
                ? '${deps.length} việc đã xong'
                : '${deps.length} việc',
            link: p.edit,
            color: waiting != null && waiting > 0
                ? OmniColors.warningTextOf(context)
                : null,
          ),
        ),
      if (canRemind)
        TaskInfoRow(
          key: const Key('more-reminders'),
          label: 'Nhắc việc',
          icon: LucideIcons.bell,
          onTap: () => showReminderSheet(
            context,
            taskId: taskId,
            myUserId: me,
            canEveryone: p.write,
            canManage: p.moderate,
          ),
          child: TaskInfoText(switch (reminders?.length) {
            null || 0 => 'Chưa có',
            final n => '$n lời nhắc',
          }, link: true),
        ),
      TaskInfoRow(
        key: const Key('more-labels'),
        label: 'Nhãn',
        icon: LucideIcons.tag,
        // Có nhãn thì dải nhãn tự có nút + (giữ ngữ nghĩa "Thêm nhãn"
        // riêng); chưa có thì cả dòng là nút.
        onTap: canLabels && task.labels.isEmpty
            ? () => _openLabels(context, taskId, controller, task)
            : null,
        child: task.labels.isEmpty
            ? TaskInfoText(canLabels ? 'Thêm nhãn' : 'Chưa có', link: canLabels)
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: LabelStrip(
                  codes: task.labels,
                  catalog: catalog,
                  onAdd: canLabels
                      ? () => _openLabels(context, taskId, controller, task)
                      : null,
                ),
              ),
      ),
      // Khách (14/12): chọn / tìm / tạo trong danh sách khách Bán hàng, không
      // gõ tay, không bắt buộc. Cây đang thuộc khách thì khách theo cây.
      TaskInfoRow(
        key: const Key('more-customer'),
        label: 'Khách',
        icon: LucideIcons.users,
        onTap: canPickCustomer
            ? () => _pickCustomer(context, picker, controller, task)
            : canOpenCustomer && customerId != null
            ? () => context.pushNamed(
                CustomerRoutes.detail,
                pathParameters: {'id': customerId},
              )
            : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: TaskInfoText(
                customerName ??
                    (customerId != null
                        ? 'Khách đã xoá'
                        : canPickCustomer
                        ? 'Chọn khách'
                        : 'Chưa có'),
                link: canPickCustomer,
              ),
            ),
            if (canPickCustomer && canOpenCustomer && customerId != null)
              IconButton(
                key: const Key('more-customer-open'),
                tooltip: 'Xem hồ sơ khách',
                icon: const Icon(
                  LucideIcons.externalLink,
                  size: OmniIconSize.md,
                ),
                onPressed: () => context.pushNamed(
                  CustomerRoutes.detail,
                  pathParameters: {'id': customerId},
                ),
              ),
          ],
        ),
      ),
      TaskInfoRow(
        label: 'Đánh giá',
        icon: LucideIcons.star,
        child: TaskRatingValue(
          rating: task.rating,
          likes: task.likes.length,
          likedByMe: me != null && task.isLikedBy(me),
          onRate: p.edit ? (n) => _rate(context, controller, task, n) : null,
          onLike: null,
          showLikes: false,
        ),
      ),
    ];

    final looseKind = task.looseKind;
    final followers = task.followers.length;
    final following = me != null && (task.followerIds ?? const []).contains(me);
    final likedByMe = me != null && task.isLikedBy(me);
    final canFollow = api(ApiCapability.taskFollow) && access.canRead;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++)
                i == 0 ? rows[i] : TaskInfoDivided(child: rows[i]),
            ],
          ),
        ),
        CustomFieldsCard(
          task: task,
          showCustomer: false,
          onEdit: p.edit
              ? (def) => _editField(context, controller, task, def)
              : null,
          onManageFields:
              p.moderate &&
                  projectId != null &&
                  GoRouter.maybeOf(context) != null
              ? () async {
                  await context.pushNamed(
                    PlanRoutes.fields,
                    pathParameters: {'id': projectId},
                  );
                  // Trang trường lưu thẳng vào kế hoạch; đọc lại để thẻ hiện
                  // ngay các trường vừa thêm.
                  ref.invalidate(taskProjectProvider(projectId));
                }
              : null,
        ),
        // Việc lẻ: chỉ việc của bảng Việc lẻ (web `task-detail-sheet.tsx`).
        if (project?.isLoose ?? false) ...[
          const OmniGroupHeader(title: 'Việc lẻ'),
          OmniGroupSection(
            key: const Key('more-loose'),
            children: [
              OmniGroupRow(
                key: const Key('more-loose-kind'),
                title: 'Loại việc',
                value: looseKind == null ? 'Chưa chọn' : kLooseKinds[looseKind],
                onTap: p.edit
                    ? () => _pickLooseKind(context, controller, looseKind)
                    : null,
              ),
              OmniGroupRow(
                key: const Key('more-loose-cost'),
                title: 'Chi phí vật tư, thuê ngoài',
                subtitle:
                    'Xong việc tự cộng vào chi phí ${Vocab.refurb} của ${Vocab.unit}',
                value: task.cost == null
                    ? 'Chưa nhập'
                    : Formatters.vnd(task.cost),
                onTap: p.edit
                    ? () => _editCost(context, controller, task.cost)
                    : null,
              ),
            ],
          ),
        ],
        const SizedBox(height: OmniGroupSection.gap),
        DescriptionCard(
          text: description,
          onCopy: description.isEmpty
              ? null
              : () => _copyDescription(messenger, description),
          onEdit: p.edit
              ? () => _editDescription(context, actions, task)
              : null,
        ),
        // Đầu Lịch sử hoạt động (web `task-social-bar.tsx`): theo dõi, thích,
        // đã xem.
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          children: [
            if (canFollow)
              OmniGroupRow(
                key: const Key('more-follow'),
                icon: LucideIcons.eye,
                title: following ? 'Đang theo dõi' : 'Theo dõi',
                value: '$followers người · ${task.viewers.length} đã xem',
                onTap: () => showFollowersSheet(
                  context,
                  taskId: taskId,
                  myUserId: me,
                  canEditOthers: p.edit,
                ),
              ),
            OmniGroupRow(
              key: const Key('more-like'),
              icon: LucideIcons.heart,
              title: likedByMe ? 'Đã thích' : 'Thích',
              value: '${task.likes.length} lượt',
              selected: likedByMe,
              chevron: false,
              semanticsLabel: 'Thích việc này, ${task.likes.length} lượt',
              onTap: p.like && me != null
                  ? () => _like(context, controller, me)
                  : null,
            ),
          ],
        ),
        if (task.activity.isNotEmpty || task.viewers.isNotEmpty) ...[
          const SizedBox(height: OmniGroupSection.gap),
          ActivityCard(task: task),
        ],
      ],
    );
  }

  /// Bộ trạng thái của kế hoạch (`statuses`), rỗng thì bộ mặc định như web
  /// `resolveStatuses`.
  static List<({String id, String name})> _statusOptions(TaskProject? p) =>
      (p?.statuses.isNotEmpty ?? false)
      ? p!.statuses
      : [for (final e in taskStatusLabels.entries) (id: e.key, name: e.value)];

  /// Chọn trạng thái → `PATCH /tasks/{id}/status`. Người được giao (không
  /// quản lý) không thấy "Hoàn thành" (server: chỉ quản lý tích Xong).
  Future<void> _pickStatus(
    BuildContext context,
    TaskController controller,
    List<({String id, String name})> options, {
    required bool includeDone,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final scheme = Theme.of(context).colorScheme;
    final shown = [
      for (final o in options)
        if (includeDone || o.id != 'done') o,
    ];
    final picked = await showOptionSheet(
      context,
      title: 'Trạng thái',
      selected: shown.indexWhere((o) => o.id == task.status),
      items: [
        for (final o in shown)
          OptionItem(
            label: o.name,
            round: true,
            color: o.id == 'done'
                ? OmniColors.successMarkOf(context)
                : scheme.primary,
          ),
      ],
    );
    if (picked == null || shown[picked].id == task.status) return;

    await _guard(messenger, () => controller.setStatus(shown[picked].id));
  }

  Future<void> _pickLooseKind(
    BuildContext context,
    TaskController controller,
    String? current,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final keys = [...kLooseKinds.keys];
    final picked = await showOptionSheet(
      context,
      title: 'Loại việc',
      selected: current == null ? keys.length : keys.indexOf(current),
      items: [
        for (final k in keys)
          OptionItem(label: kLooseKinds[k]!, color: muted, round: true),
        OptionItem(label: 'Chưa chọn', color: muted, round: true),
      ],
    );
    if (picked == null) return;
    final next = picked < keys.length ? keys[picked] : null;
    if (next == current) return;

    await _guard(messenger, () => controller.setLooseKind(next));
  }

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

  /// Chi phí việc lẻ: số nguyên đồng ≥ 0 (`cost` `integer min:0`); rỗng =
  /// xoá.
  Future<void> _editCost(
    BuildContext context,
    TaskController controller,
    int? current,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final typed = await showTextEditSheet(
      context: context,
      title: 'Chi phí vật tư, thuê ngoài',
      initial: current?.toString() ?? '',
      hint: 'Số tiền (đồng)',
      allowEmpty: true,
      keyboardType: TextInputType.number,
    );
    if (typed == null) return;
    final digits = typed.replaceAll(RegExp(r'[^0-9]'), '');
    final next = digits.isEmpty ? null : int.tryParse(digits);
    if (digits.isNotEmpty && next == null) {
      showOmniToast(null, 'Nhập một số tiền.', messenger: messenger);
      return;
    }
    if (next == current) return;

    await _guard(messenger, () => controller.setCost(next));
  }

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

  Future<void> _editDescription(
    BuildContext context,
    TaskDetailActions actions,
    Task task,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final chosen = await showTextEditSheet(
      context: context,
      title: 'Mô tả',
      initial: task.description ?? '',
      hint: 'Ghi chú, yêu cầu, lưu ý khi làm…',
      multiline: true,
      // Xoá sạch mô tả là một lựa chọn hợp lệ, khác với tên việc.
      allowEmpty: true,
      // `UpdateTaskRequest` `description` `max:10000`.
      maxLength: 10000,
    );

    await _guard(messenger, () => actions.editDescription(task, chosen));
  }

  /// Chép mô tả. Kênh clipboard có thể ném (nền tảng từ chối, máy hạn chế):
  /// báo bằng lời thay vì để lỗi trôi lặng.
  Future<void> _copyDescription(
    ScaffoldMessengerState messenger,
    String text,
  ) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } on Object {
      showOmniToast(null, 'Không chép được mô tả.', messenger: messenger);
      return;
    }
    showOmniToast(null, 'Đã chép mô tả.', messenger: messenger);
  }

  Future<void> _like(
    BuildContext context,
    TaskController controller,
    String myUserId,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      unawaited(HapticFeedback.selectionClick());
      await controller.toggleLike(myUserId);
    } on Object {
      showOmniToast(null, 'Không thích được.', messenger: messenger);
    }
  }

  /// Chấm điểm QC (quản lý việc). Chạm lại đúng sao đang chọn là XOÁ điểm:
  /// chấm nhầm phải gỡ được, và không có nút nào khác để làm việc đó.
  Future<void> _rate(
    BuildContext context,
    TaskController controller,
    Task task,
    int star,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final next = task.rating == star ? 0 : star;
    unawaited(HapticFeedback.selectionClick());
    try {
      await controller.setRating(next);
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    } on Object {
      showOmniToast(
        null,
        'Chưa lưu được. Thử lại khi có mạng.',
        messenger: messenger,
      );
    }
  }

  /// Sửa một trường tuỳ chỉnh theo kiểu: chữ / số qua ô nhập, ngày qua lịch,
  /// lựa chọn qua bảng chọn. Gửi map ĐÃ GỘP (`setCustomField`).
  Future<void> _editField(
    BuildContext context,
    TaskController controller,
    Task task,
    CustomFieldDef def,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final raw = task.customFields[def.id];
    final current = raw?.toString() ?? '';

    Object? value;
    switch (def.type) {
      case CustomFieldType.text:
      case CustomFieldType.number:
        final number = def.type == CustomFieldType.number;
        final typed = await showTextEditSheet(
          context: context,
          title: def.name,
          initial: number ? (displayCustomValue(def, raw) ?? '') : current,
          hint: 'Nhập ${def.name.toLowerCase()}',
          allowEmpty: true,
          keyboardType: number
              ? const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                )
              : null,
        );
        if (typed == null) return;
        if (typed.isEmpty) {
          value = null;
        } else if (number) {
          final parsed = num.tryParse(typed.replaceAll(',', '.'));
          if (parsed == null) {
            showOmniToast(null, 'Nhập một số.', messenger: messenger);
            return;
          }
          value = parsed;
        } else {
          value = typed;
        }
      case CustomFieldType.date:
        final now = DateTime.now();
        final initial = DateUtilsX.parse(current) ?? now;
        // Khoảng lịch luôn chứa ngày đang có: ngày đặt từ web có thể nằm xa.
        final first = DateTime(now.year - 5);
        final last = DateTime(now.year + 5, 12, 31);
        final picked = await pickOmniDate(
          context: context,
          initialDate: initial,
          firstDate: initial.isBefore(first) ? initial : first,
          lastDate: initial.isAfter(last) ? initial : last,
        );
        if (picked == null) return;
        value =
            '${picked.year.toString().padLeft(4, '0')}-'
            '${picked.month.toString().padLeft(2, '0')}-'
            '${picked.day.toString().padLeft(2, '0')}';
      case CustomFieldType.select:
        final scheme = Theme.of(context).colorScheme;
        // Đã có giá trị thì thêm dòng cuối "Xoá giá trị" (gửi null): chọn
        // nhầm phải gỡ được, như chữ / số xoá được bằng ô rỗng.
        final canClear = current.isNotEmpty;
        final picked = await showOptionSheet(
          context,
          title: def.name,
          emptyMessage: 'Trường này chưa có lựa chọn nào.',
          selected: def.options.indexOf(current),
          items: [
            for (final o in def.options)
              // Chấm chỉ là nhãn, không bấm riêng: trung tính.
              OptionItem(label: o, color: scheme.onSurfaceVariant, round: true),
            if (canClear)
              OptionItem(
                label: 'Xoá giá trị',
                color: scheme.onSurfaceVariant,
                round: true,
              ),
          ],
        );
        if (picked == null) return;
        value = picked < def.options.length ? def.options[picked] : null;
    }
    if (value == raw || (value == null && current.isEmpty)) return;

    await _guard(messenger, () => controller.setCustomField(def.id, value));
  }
}
