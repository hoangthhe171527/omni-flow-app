import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../team/application/team_providers.dart';
import '../../tasks/domain/task.dart';
import '../../tasks/routes.dart';
import '../application/plans_providers.dart';
import '../application/work_services_providers.dart';
import '../domain/loose_tasks.dart';
import '../domain/plan.dart';
import '../domain/work_services.dart' show workDm;
import '../routes.dart';
import 'widgets/ep_sheets.dart' show epPushSub;
import 'widgets/no_workflow_page.dart';
import 'widgets/work_pickers.dart';

/// Màn "Việc lẻ" (artifact viec-le, duyệt 07/12/2026; web `/work/loose`
/// `LooseTasksPage`): bốn ô số của server (Chưa xong, Quá hạn, Xong tháng
/// này, Chi phí tháng này) · phân đoạn Chưa xong / Đã xong / Tất cả · lọc
/// Người làm + loại việc · mỗi việc một dòng (loại, cây hoặc người làm, chi
/// phí, trạng thái; hạn đỏ khi quá). Chạm dòng mở thẻ việc; nút bảng mở
/// nguyên bảng của kế hoạch Việc lẻ; nút + (người ghi được việc) → Tạo việc.
class LooseTasksPage extends ConsumerStatefulWidget {
  const LooseTasksPage({super.key});

  @override
  ConsumerState<LooseTasksPage> createState() => _LooseTasksPageState();
}

class _LooseTasksPageState extends ConsumerState<LooseTasksPage> {
  LooseTab _tab = LooseTab.open;
  String? _assignee;
  String? _kind;

  Future<void> _pickAssignee(List<WorkOption<String>> people) async {
    final picked = await showWorkPicker<String>(
      context,
      title: 'Người làm',
      options: people,
      selected: _assignee,
      noneLabel: 'Tất cả',
      searchable: people.length > 8,
    );
    if (picked == null || !mounted) return;
    setState(() => _assignee = picked.value);
  }

  @override
  Widget build(BuildContext context) {
    // Gói ngành không có quy trình Việc lẻ (biết trước qua `workflows`, hoặc
    // API 404 RFC 9457): như màn Đàn cơ.
    if (!Vocab.catalogs.hasFlow(IndustryFlow.loose)) {
      return const NoWorkflowPage(
        title: 'Việc lẻ',
        stateKey: ValueKey('loose-no-workflow'),
      );
    }
    final idAsync = ref.watch(loosePlanIdProvider);
    if (isNoWorkflowError(idAsync.error)) {
      return const NoWorkflowPage(
        title: 'Việc lẻ',
        stateKey: ValueKey('loose-no-workflow'),
      );
    }
    final planId = idAsync.valueOrNull;
    if (planId == null || planId.isEmpty) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Việc lẻ'),
        body: switch (idAsync) {
          AsyncError(:final error) => OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(loosePlanIdProvider),
          ),
          AsyncData() => OmniEmptyState(
            title: 'Chưa mở được Việc lẻ',
            message: 'Thử lại sau.',
            actionLabel: 'Thử lại',
            onAction: () => ref.invalidate(loosePlanIdProvider),
          ),
          _ => const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: OmniSkeletonList(inline: true, height: 56),
          ),
        },
      );
    }
    return _body(context, planId);
  }

  Widget _body(BuildContext context, String planId) {
    final tasksAsync = ref.watch(planTasksProvider(planId));
    final plan = ref.watch(planProvider(planId)).valueOrNull;
    final perms = ref.watch(planPermissionsProvider);
    final canEdit = plan != null && perms.canEditTasks(plan);
    final summary = ref.watch(looseSummaryProvider).valueOrNull;
    final today = ref.watch(workTodayProvider);
    final pointsOn = ref.watch(sessionProvider).apiSupports('tasks.points');
    final all = tasksAsync.valueOrNull?.tasks ?? const <Task>[];
    final counts = looseCounts(all);
    final rows = filterLooseTasks(all, _tab, assignee: _assignee, kind: _kind);

    // "Người làm": danh bạ + người đang có việc (người cũ vẫn lọc được).
    final members = ref.watch(teamMembersProvider).valueOrNull ?? const [];
    final names = <String, String>{for (final m in members) m.userId: m.name};
    for (final t in all) {
      for (var i = 0; i < t.assigneeIds.length; i++) {
        final id = t.assigneeIds[i];
        if (names.containsKey(id)) continue;
        final n = i < t.assigneeNames.length ? t.assigneeNames[i] : '';
        names[id] = n.isEmpty ? id : n;
      }
    }
    final people = names.entries.map((e) => WorkOption(e.key, e.value)).toList()
      ..sort((a, b) => a.label.compareTo(b.label));
    String assigneeText(Task t) => [
      for (var i = 0; i < t.assigneeIds.length; i++)
        names[t.assigneeIds[i]] ??
            (i < t.assigneeNames.length ? t.assigneeNames[i] : ''),
    ].where((s) => s.isNotEmpty).join(', ');

    final bottom = OmniFabLayer.listBottom(context, hasFab: canEdit);
    final s = summary;

    final body = RefreshIndicator.adaptive(
      onRefresh: () async {
        ref
          ..invalidate(planTasksProvider(planId))
          ..invalidate(looseSummaryProvider);
      },
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.md,
              OmniSpacing.lg,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: OmniStatGrid(
                key: const ValueKey('loose-tiles'),
                stats: [
                  OmniGridStat(
                    label: 'Chưa xong',
                    value: s == null ? '—' : '${s.open}',
                  ),
                  OmniGridStat(
                    key: const ValueKey('loose-tile-overdue'),
                    label: 'Quá hạn',
                    value: s == null ? '—' : '${s.overdue}',
                    tone: (s?.overdue ?? 0) > 0
                        ? OmniTone.danger
                        : OmniTone.neutral,
                  ),
                  OmniGridStat(
                    label: 'Xong tháng này',
                    value: s == null ? '—' : '${s.doneMonth}',
                    tone: (s?.doneMonth ?? 0) > 0
                        ? OmniTone.success
                        : OmniTone.neutral,
                  ),
                  OmniGridStat(
                    key: const ValueKey('loose-tile-cost'),
                    label: 'Chi phí tháng này',
                    value: s == null ? '—' : Formatters.vnd(s.costMonth),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.md,
              OmniSpacing.lg,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: OmniSegmented(
                key: const ValueKey('loose-tabs'),
                labels: [for (final t in LooseTab.values) t.label],
                counts: tasksAsync.hasValue
                    ? [counts.open, counts.done, counts.all]
                    : null,
                index: _tab.index,
                onChanged: (i) => setState(() => _tab = LooseTab.values[i]),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 52,
              child: ListView(
                key: const ValueKey('loose-filters'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(
                  OmniSpacing.lg,
                  OmniSpacing.md,
                  OmniSpacing.lg,
                  0,
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: OmniSpacing.sm),
                    child: OmniPill(
                      key: const ValueKey('loose-f-assignee'),
                      label:
                          'Người làm: ${_assignee == null ? 'Tất cả' : (names[_assignee] ?? _assignee)}',
                      selected: _assignee != null,
                      leading: const Icon(
                        LucideIcons.chevronDown,
                        size: OmniIconSize.sm,
                      ),
                      onTap: () => _pickAssignee(people),
                    ),
                  ),
                  for (final e in kLooseKinds.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: OmniSpacing.sm),
                      child: OmniPill(
                        key: ValueKey('loose-f-${e.key}'),
                        label: e.value,
                        selected: _kind == e.key,
                        onTap: () => setState(
                          () => _kind = _kind == e.key ? null : e.key,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          ...switch (tasksAsync) {
            AsyncError(:final error) when !tasksAsync.hasValue => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: OmniErrorView(
                  error: error,
                  onRetry: () => ref.invalidate(planTasksProvider(planId)),
                ),
              ),
            ],
            _ when tasksAsync.hasValue => _rows(
              context,
              rows: rows,
              filtered: all.isNotEmpty && (_assignee != null || _kind != null),
              truncated: tasksAsync.valueOrNull?.truncated ?? false,
              total: all.length,
              today: today,
              plan: plan,
              pointsOn: pointsOn,
              assigneeText: assigneeText,
              bottom: bottom,
            ),
            _ => [
              const SliverPadding(
                padding: EdgeInsets.all(OmniSpacing.lg),
                sliver: SliverToBoxAdapter(
                  child: OmniSkeletonList(inline: true, height: 56),
                ),
              ),
            ],
          },
        ],
      ),
    );

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Việc lẻ',
        actions: [
          IconButton(
            key: const ValueKey('loose-board'),
            tooltip: 'Xem dạng bảng',
            onPressed: () => context.pushNamed(
              PlanRoutes.board,
              pathParameters: {'id': planId},
            ),
            icon: const Icon(LucideIcons.squareKanban),
          ),
        ],
      ),
      body: OmniFabLayer(
        fab: canEdit
            ? OmniLiquidFab(
                key: const ValueKey('loose-create'),
                tooltip: 'Tạo việc lẻ',
                onPressed: (_) =>
                    epPushSub(context, PlanRoutes.looseCreatePath),
              )
            : null,
        body: body,
      ),
    );
  }

  List<Widget> _rows(
    BuildContext context, {
    required List<Task> rows,
    required bool filtered,
    required bool truncated,
    required int total,
    required String today,
    required Plan? plan,
    required bool pointsOn,
    required String Function(Task) assigneeText,
    required double bottom,
  }) {
    if (rows.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: filtered
              ? OmniEmptyState.filtered(
                  title: 'Không có việc nào',
                  actionLabel: 'Bỏ lọc',
                  onAction: () => setState(() {
                    _assignee = null;
                    _kind = null;
                  }),
                )
              : const OmniEmptyState(
                  icon: LucideIcons.wrench,
                  title: 'Không có việc nào',
                ),
        ),
      ];
    }
    final scheme = Theme.of(context).colorScheme;
    return [
      if (truncated)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.md,
            OmniSpacing.lg,
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: Text(
              'Đang hiện $total việc đầu tiên.',
              key: const ValueKey('loose-truncated'),
              style: OmniType.caption.copyWith(
                color: OmniColors.warningTextOf(context),
              ),
            ),
          ),
        ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          OmniSpacing.md,
          OmniSpacing.lg,
          bottom,
        ),
        sliver: OmniSliverGroup(
          dividerIndent: 54,
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final t = rows[i];
            final st = looseStatusOf(t.status);
            final overdue = isLooseOverdue(t, today);
            final due = looseDueDay(t);
            final unit = t.unit;
            final who = assigneeText(t);
            final points = t.points ?? plan?.defaultPoints;
            final sub = [
              ?kLooseKinds[t.looseKind],
              if (unit != null)
                [if (unit.name.isNotEmpty) unit.name, ?unit.serial].join(' ')
              else if (who.isNotEmpty)
                who,
              if (unit != null && who.isNotEmpty) who,
              if (due != null && !overdue && st != LooseStatus.done)
                'hạn ${workDm(due)}',
              if (pointsOn && points != null && points > 0) '$points điểm',
            ].join(' · ');
            return OmniGroupRow(
              key: ValueKey('loose-${t.id}'),
              icon: LucideIcons.wrench,
              title: t.title,
              subtitle: sub.isEmpty ? null : sub,
              error: overdue && due != null
                  ? 'Quá hạn, hạn ${workDm(due)}'
                  : null,
              chevron: false,
              semanticsLabel: [
                t.title,
                st.label,
                if (sub.isNotEmpty) sub,
                if (overdue && due != null) 'quá hạn ${workDm(due)}',
                if ((t.cost ?? 0) > 0) Formatters.vnd(t.cost),
              ].join(', '),
              trailing: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if ((t.cost ?? 0) > 0)
                    Text(
                      Formatters.vnd(t.cost),
                      style: OmniType.money.copyWith(color: scheme.onSurface),
                    ),
                  if ((t.cost ?? 0) > 0) const SizedBox(height: OmniSpacing.xs),
                  OmniBadge(
                    label: st.label,
                    tone: switch (st) {
                      LooseStatus.todo => OmniTone.neutral,
                      LooseStatus.doing => OmniTone.info,
                      LooseStatus.done => OmniTone.success,
                    },
                  ),
                ],
              ),
              onTap: () => context.pushNamed(
                TaskRoutes.detail,
                pathParameters: {'id': t.id},
              ),
            );
          },
        ),
      ),
    ];
  }
}
