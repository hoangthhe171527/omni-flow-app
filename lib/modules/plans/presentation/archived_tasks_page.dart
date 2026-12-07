import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/text_search.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../tasks/application/tasks_providers.dart';
import '../../tasks/tasks.dart';
import '../../tasks/domain/task.dart';
import '../../tasks/tasks_module.dart';
import '../application/plans_providers.dart';
import '../domain/board_filter.dart' show boardStatusLabels;
import '../domain/plan.dart';
import '../domain/plan_permissions.dart';

/// Việc đã lưu trữ (artifact viec-luu-tru, web `archived-tasks-page.tsx`):
/// mở từ menu Công việc › Dự án và tài liệu (xem tất cả, lọc dự án + trạng
/// thái) hoặc lọc sẵn một kế hoạch (`planId`).
///
/// `GET /tasks?[project_id=]&archived=archived`. "Bỏ lưu trữ" gửi
/// `PUT /tasks/{id} {archived:false}` — API `UpdateTask` đòi QUẢN LÝ nơi chứa
/// việc (`assertCanManageTasks`: chủ / quản lý dự án hoặc `manage.all`; việc
/// ngoài dự án: người tạo hoặc `manage.all`) và việc KHÔNG khoá
/// (`TaskLock::assertUnlocked`). Web cho mọi người không phải "Chỉ xem" — lệch,
/// app theo API. Thùng rác việc ở ⋯ bảng (không tab riêng ở đây).
class ArchivedTasksPage extends ConsumerStatefulWidget {
  const ArchivedTasksPage({super.key, this.planId, this.canRestore});

  /// Null khi mở trực tiếp từ menu Vận hành (xem tất cả hoặc chọn kế hoạch).
  final String? planId;

  /// Có `tasks.write` và không phải người xem của kế hoạch — đúng điều kiện
  /// `ProjectAccessService::assertCanEditTasks` phía API.
  /// Khi null (mở từ menu Vận hành), tự suy ra theo từng việc và quyền
  /// `taskAccessProvider.canUpdate`.
  final bool? canRestore;

  @override
  ConsumerState<ArchivedTasksPage> createState() => _ArchivedTasksPageState();
}

class _ArchivedTasksPageState extends ConsumerState<ArchivedTasksPage> {
  /// Từ khoá tìm tại chỗ: tên việc, kế hoạch / nhóm (bỏ dấu).
  String _q = '';

  /// Đã khôi phục trong phiên này: ẩn ngay, không chờ danh sách tải lại.
  final _restored = <String>{};

  /// Đang gửi: nút tắt để không gửi hai lần.
  final _busy = <String>{};

  late String? _selectedPlanId = widget.planId;

  /// Trạng thái đang lọc (`status` của việc); null = mọi trạng thái.
  String? _status;

  @override
  void didUpdateWidget(covariant ArchivedTasksPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.planId != widget.planId) {
      _selectedPlanId = widget.planId;
    }
  }

  Future<void> _restore(Task task) async {
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    setState(() => _busy.add(task.id));
    try {
      await container.read(tasksApiProvider).setArchived(task.id, false);
      if (mounted) setState(() => _restored.add(task.id));
      final targetPlanId = task.projectId ?? _selectedPlanId;
      if (targetPlanId != null && targetPlanId.isNotEmpty) {
        container.invalidate(planTasksProvider(targetPlanId));
      }
      showOmniToast(
        null,
        'Đã bỏ lưu trữ “${task.title}”.',
        messenger: messenger,
      );
    } on AppException catch (error) {
      showOmniToast(null, error.message, messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy.remove(task.id));
    }
  }

  Future<void> _pickPlan(List<Plan> plans) async {
    final picked = await showOmniSheet<String?>(
      context: context,
      builder: (sheetContext) => OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Chọn dự án',
          closeButton: OmniSheetCloseButton(
            onPressed: () => Navigator.of(sheetContext).pop(_selectedPlanId),
          ),
        ),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                title: 'Tất cả dự án',
                selected: _selectedPlanId == null,
                chevron: false,
                onTap: () => Navigator.of(sheetContext).pop(null),
              ),
              for (final plan in plans)
                OmniGroupRow(
                  title: plan.name,
                  selected: _selectedPlanId == plan.id,
                  chevron: false,
                  onTap: () => Navigator.of(sheetContext).pop(plan.id),
                ),
            ],
          ),
        ],
      ),
    );
    if (!mounted || picked == _selectedPlanId) return;
    setState(() => _selectedPlanId = picked);
  }

  void _invalidateCurrent() {
    final planId = _selectedPlanId;
    if (planId != null && planId.isNotEmpty) {
      ref.invalidate(archivedTasksProvider(planId));
    } else {
      ref.invalidate(allArchivedTasksProvider);
    }
  }

  bool _canRestoreTask(
    Task task,
    Map<String, Plan> planById,
    PlanPermissions rights,
  ) {
    if (task.isLocked) return false;
    final explicit = widget.canRestore;
    if (explicit != null) return explicit;
    if (!rights.canWrite) return false;
    final planId = task.projectId;
    if (planId == null || planId.isEmpty) {
      return rights.manageAll ||
          (rights.userId != null && task.createdBy == rights.userId);
    }
    final plan = planById[planId];
    if (plan == null) return rights.manageAll;
    return rights.canManage(plan);
  }

  /// Tên trạng thái: của dự án (trạng thái riêng) hoặc bộ mặc định.
  String _statusLabel(String status, Plan? plan) =>
      plan?.effectiveStatuses.where((s) => s.id == status).firstOrNull?.name ??
      boardStatusLabels[status] ??
      status;

  String? _subtitleOf(Task task, Map<String, Plan> planById) {
    final section = (task.sectionName ?? '').trim();
    if (_selectedPlanId != null) {
      return section.isEmpty ? null : section;
    }
    final planName = (planById[task.projectId]?.name ?? '').trim();
    if (planName.isNotEmpty && section.isNotEmpty) {
      return '$planName · $section';
    }
    if (planName.isNotEmpty) return planName;
    return section.isEmpty ? null : section;
  }

  @override
  Widget build(BuildContext context) {
    final planId = _selectedPlanId;
    final archived = planId != null && planId.isNotEmpty
        ? ref.watch(archivedTasksProvider(planId))
        : ref.watch(allArchivedTasksProvider);

    final showPlanFilter = widget.planId == null;
    final groups = showPlanFilter
        ? ref.watch(teamsWithPlansProvider).valueOrNull ??
              const <TeamWithPlans>[]
        : const <TeamWithPlans>[];
    final allPlans = [
      for (final g in groups) ...[...g.plans, ...g.closedPlans],
    ];
    final planById = {for (final p in allPlans) p.id: p};

    final rights = ref.watch(planPermissionsProvider);

    final scheme = Theme.of(context).colorScheme;
    final bottomPadding = math.max(
      OmniSpacing.bottomSafe,
      ShellBarInset.of(context) + MediaQuery.viewPaddingOf(context).bottom + 24,
    );

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Việc đã lưu trữ',
        centerTitle: widget.planId == null,
        fallbackBack: widget.planId == null
            ? null
            : () => context.go('/plans/${widget.planId}'),
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('archived-search'),
          hint: 'Tìm việc',
          debounce: const Duration(milliseconds: 200),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () async => _invalidateCurrent(),
        child: OmniAsyncView(
          value: archived,
          onRetry: _invalidateCurrent,
          data: (result) {
            final all = [
              for (final t in result.tasks)
                if (!_restored.contains(t.id)) t,
            ];
            // Trạng thái có mặt + số việc mỗi trạng thái (viên lọc).
            final statusCounts = <String, int>{};
            for (final t in all) {
              statusCounts[t.status] = (statusCounts[t.status] ?? 0) + 1;
            }
            final statusIds = statusCounts.keys.toList();
            final status = statusIds.contains(_status) ? _status : null;
            final tasks = [
              for (final t in all)
                if ((status == null || t.status == status) &&
                    matchesQuery(
                      label: t.title,
                      subtitle: _subtitleOf(t, planById),
                      query: _q,
                    ))
                  t,
            ];
            Plan? planOf(Task t) => planById[t.projectId ?? _selectedPlanId];
            final statusPills = statusIds.length < 2
                ? null
                : OmniPillFilter(
                    key: const Key('archived-status'),
                    semanticsLabel: 'Lọc trạng thái',
                    padding: EdgeInsets.zero,
                    index: status == null ? 0 : statusIds.indexOf(status) + 1,
                    onChanged: (i) => setState(
                      () => _status = i == 0 ? null : statusIds[i - 1],
                    ),
                    items: [
                      OmniPillFilterItem('Mọi trạng thái', tally: all.length),
                      for (final id in statusIds)
                        OmniPillFilterItem(
                          _statusLabel(
                            id,
                            all
                                .where((t) => t.status == id)
                                .map(planOf)
                                .firstOrNull,
                          ),
                          tally: statusCounts[id],
                        ),
                    ],
                  );

            final planRow = showPlanFilter
                ? OmniGroupSection(
                    children: [
                      OmniGroupRow(
                        title: 'Dự án',
                        value: planId == null
                            ? 'Tất cả dự án'
                            : (planById[planId]?.name ?? 'Tất cả dự án'),
                        onTap: allPlans.isEmpty
                            ? null
                            : () => _pickPlan(allPlans),
                      ),
                    ],
                  )
                : null;
            final filterSection = planRow == null && statusPills == null
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ?planRow,
                      if (planRow != null && statusPills != null)
                        const SizedBox(height: OmniSpacing.sm),
                      ?statusPills,
                    ],
                  );

            if (all.isNotEmpty && tasks.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  if (filterSection != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        OmniSpacing.lg,
                        OmniSpacing.md,
                        OmniSpacing.lg,
                        0,
                      ),
                      child: filterSection,
                    ),
                  OmniEmptyState.filtered(title: 'Không có việc khớp "$_q"'),
                ],
              );
            }
            if (tasks.isEmpty) {
              if (!showPlanFilter) {
                return const OmniEmptyState(
                  icon: LucideIcons.package,
                  title: 'Chưa có việc nào được lưu trữ',
                );
              }
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  OmniSpacing.lg,
                  OmniSpacing.md,
                  OmniSpacing.lg,
                  bottomPadding,
                ),
                children: [
                  filterSection!,
                  const SizedBox(height: OmniSpacing.xl),
                  const OmniEmptyState(
                    icon: LucideIcons.package,
                    title: 'Chưa có việc nào được lưu trữ',
                  ),
                ],
              );
            }

            // Tới 500 việc lưu trữ: nhóm LƯỜI chỉ dựng dòng trong tầm nhìn
            // (rà soát kiến trúc 27/11/2026).
            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    OmniSpacing.lg,
                    OmniSpacing.md,
                    OmniSpacing.lg,
                    bottomPadding,
                  ),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      if (filterSection != null)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(
                              bottom: OmniGroupSection.gap,
                            ),
                            child: filterSection,
                          ),
                        ),
                      // Dừng ở trần mà server còn nữa: nói ra ở ĐẦU danh sách,
                      // không lặng lẽ dừng ở việc thứ 500.
                      if (result.truncated)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                            child: Text(
                              'Chỉ hiện $kMaxArchivedTasks việc lưu trữ đầu tiên. '
                              'Tìm việc cũ hơn trên web.',
                              style: OmniType.caption.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      OmniSliverGroup(
                        dividerIndent: 14,
                        itemCount: tasks.length,
                        itemBuilder: (context, i) {
                          final task = tasks[i];
                          final sub = [
                            _statusLabel(task.status, planOf(task)),
                            ?_subtitleOf(task, planById),
                          ].join(' · ');
                          return _canRestoreTask(task, planById, rights)
                              ? Stack(
                                  key: ValueKey('archived-${task.id}'),
                                  alignment: Alignment.centerRight,
                                  children: [
                                    OmniGroupRow(
                                      title: task.title,
                                      subtitle: sub,
                                      chevron: false,
                                      onTap: () => context.pushNamed(
                                        TasksModule.detail,
                                        pathParameters: {'id': task.id},
                                      ),
                                      trailing: const SizedBox(
                                        width: 108,
                                        height: 32,
                                      ),
                                    ),
                                    Positioned(
                                      right: 14,
                                      child: _RestoreGlassPill(
                                        taskTitle: task.title,
                                        busy: _busy.contains(task.id),
                                        onPressed: () => _restore(task),
                                      ),
                                    ),
                                  ],
                                )
                              : OmniGroupRow(
                                  key: ValueKey('archived-${task.id}'),
                                  title: task.title,
                                  subtitle: sub,
                                  chevron: true,
                                  onTap: () => context.pushNamed(
                                    TasksModule.detail,
                                    pathParameters: {'id': task.id},
                                  ),
                                );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _RestoreGlassPill extends StatelessWidget {
  const _RestoreGlassPill({
    required this.taskTitle,
    required this.busy,
    required this.onPressed,
  });

  final String taskTitle;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      container: true,
      button: true,
      label: 'Bỏ lưu trữ $taskTitle',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Center(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: busy ? null : onPressed,
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                // Nút phụ: nền xanh nhạt + chữ xanh (spec phong cách iOS §3.2).
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(
                    alpha: Theme.of(context).brightness == Brightness.dark
                        ? .18
                        : .10,
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Bỏ lưu trữ',
                  style: OmniType.caption.copyWith(
                    color: busy ? scheme.onSurfaceVariant : scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
