import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/text_search.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../tasks/tasks.dart' show MyTasksPage;
import '../../team/team.dart';
import '../application/plans_providers.dart';
import '../domain/plan.dart';
import '../plans_module.dart';
import 'org_structure_page.dart';
import 'projects/project_menu_actions.dart';
import 'timeline_page.dart';
import 'trash_page.dart';
import 'widgets/project_cover.dart';
import 'widgets/quick_create_sheets.dart';

/// Phân đoạn của trang Dự án — đúng `TABS` của web `projects-page.tsx`.
enum ProjectTab {
  active('Đang chạy'),
  done('Đã xong'),
  archived('Lưu trữ'),
  templates('Mẫu');

  const ProjectTab(this.label);
  final String label;

  /// Dự án [plan] thuộc phân đoạn này không (mẫu tải riêng).
  bool holds(Plan plan) => switch (this) {
    ProjectTab.active => plan.planStatus == PlanStatus.active,
    ProjectTab.done => plan.planStatus == PlanStatus.done,
    ProjectTab.archived => plan.planStatus == PlanStatus.archived,
    ProjectTab.templates => plan.isTemplate,
  };
}

/// Lọc team của trang Dự án: null = mọi team, '' = chưa xếp team.
typedef ProjectTeamFilter = String?;

/// Một khối trên trang: tiêu đề (team / Yêu thích) và các dự án của nó.
typedef ProjectSection = ({String key, String title, List<Plan> plans});

/// Dựng các khối của trang Dự án từ cây team (thuần, test được):
/// bỏ kế hoạch hệ thống (Đàn cơ, Đàn điện, Việc lẻ — có mục riêng), lọc theo
/// phân đoạn, team, chữ tìm (bỏ dấu, theo tên dự án hoặc tên team); Yêu thích
/// đứng đầu (vẫn nằm ở team của nó, như web); quá hạn nhiều lên trước.
List<ProjectSection> buildProjectSections(
  List<TeamWithPlans> groups, {
  required ProjectTab tab,
  ProjectTeamFilter team,
  String query = '',
  bool Function(Plan plan)? isFavorite,
}) {
  final needle = foldDiacritics(query.trim());
  bool hit(Plan p, String teamName) =>
      needle.isEmpty ||
      foldDiacritics(p.name).contains(needle) ||
      foldDiacritics(teamName).contains(needle);
  int byOverdue(Plan a, Plan b) => b.overdueCount.compareTo(a.overdueCount);

  final out = <ProjectSection>[];
  final favorites = <Plan>[];
  for (final g in groups) {
    if (team != null && (g.team.id) != team) continue;
    final plans = [
      for (final p in [...g.plans, ...g.closedPlans])
        if (!p.isSystem && tab.holds(p) && hit(p, g.team.name)) p,
    ]..sort(byOverdue);
    if (plans.isEmpty) continue;
    if (isFavorite != null) favorites.addAll(plans.where(isFavorite));
    out.add((key: 'team-${g.team.id}', title: g.team.name, plans: plans));
  }
  if (favorites.isNotEmpty) {
    out.insert(0, (key: 'favorites', title: 'Yêu thích', plans: favorites));
  }
  return out;
}

/// Số dự án mỗi phân đoạn (không tính kế hoạch hệ thống; mẫu đếm riêng).
Map<ProjectTab, int> projectTabCounts(List<TeamWithPlans> groups) {
  final counts = {for (final t in ProjectTab.values) t: 0};
  for (final g in groups) {
    for (final p in [...g.plans, ...g.closedPlans]) {
      if (p.isSystem) continue;
      for (final t in const [
        ProjectTab.active,
        ProjectTab.done,
        ProjectTab.archived,
      ]) {
        if (t.holds(p)) counts[t] = counts[t]! + 1;
      }
    }
  }
  return counts;
}

/// Trang Dự án (artifact viec-du-an, web `projects-page.tsx`): Đang chạy · Đã
/// xong · Lưu trữ · Mẫu, theo team, tìm, lọc team, Yêu thích; ⋯ mỗi dòng mở
/// ⋯ dự án (viec-du-an-menu); ⋯ đầu trang (viec-du-an-trang): Việc của tôi,
/// Dòng thời gian, Cơ cấu tổ chức, Thùng rác. Nút + "Tạo dự án" khi có
/// `tasks.write` (API `POST /projects`).
///
/// Màn con đẩy trong navigator của tab nên thanh tab giữ mục Dự án.
class TeamsPage extends ConsumerStatefulWidget {
  const TeamsPage({super.key});

  @override
  ConsumerState<TeamsPage> createState() => _TeamsPageState();
}

class _TeamsPageState extends ConsumerState<TeamsPage> {
  ProjectTab _tab = ProjectTab.active;
  String _query = '';
  ProjectTeamFilter _team;

  void _openBoard(Plan plan) =>
      context.pushNamed(PlansModule.board, pathParameters: {'id': plan.id});

  Future<void> _create() async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.maybeOf(context);
    final created = await showQuickCreatePlan(context);
    if (created == null) return;
    showOmniToast(
      null,
      'Đã tạo dự án',
      messenger: messenger,
      actionLabel: router == null ? null : 'Mở bảng',
      onAction: router == null
          ? null
          : () => router.pushNamed(
              PlansModule.board,
              pathParameters: {'id': created.id},
            ),
    );
  }

  Future<void> _pickTeam(List<TeamWithPlans> groups) async {
    const all = '__all';
    final picked = await showOmniSheet<String>(
      context: context,
      builder: (sheet) {
        Widget row(String id, String title, bool on) => OmniGroupRow(
          key: ValueKey('projects-team-$id'),
          title: title,
          selected: on,
          chevron: false,
          onTap: () => Navigator.of(sheet).pop(id),
        );
        return OmniSheetBody(
          header: const OmniSheetHeader(title: 'Team'),
          children: [
            OmniGroupSection(
              dividerIndent: 16,
              children: [
                row(all, 'Tất cả team', _team == null),
                for (final g in groups)
                  if (g.team.id.isNotEmpty)
                    row(g.team.id, g.team.name, _team == g.team.id),
                row('', 'Chưa xếp team', _team == ''),
              ],
            ),
          ],
        );
      },
    );
    if (picked != null && mounted) {
      setState(() => _team = picked == all ? null : picked);
    }
  }

  Future<void> _pageMenu(Rect anchor, {required int trash}) async {
    final canOrg = ref.read(accessProvider).can(orgUnitsReadPermission);
    final choice = await showOmniAnchoredMenu<int>(
      context: context,
      anchor: anchor,
      width: 248,
      menuKey: const Key('projects-page-menu'),
      semanticsLabel: 'Tuỳ chọn trang Dự án',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OmniAnchoredMenuItem(
            icon: LucideIcons.squareCheck,
            label: 'Việc của tôi',
            onTap: () => Navigator.of(menu).pop(0),
          ),
          OmniAnchoredMenuItem(
            icon: LucideIcons.history,
            label: 'Dòng thời gian',
            divider: true,
            onTap: () => Navigator.of(menu).pop(1),
          ),
          if (canOrg)
            OmniAnchoredMenuItem(
              icon: LucideIcons.building2,
              label: 'Cơ cấu tổ chức',
              divider: true,
              onTap: () => Navigator.of(menu).pop(2),
            ),
          OmniAnchoredMenuItem(
            icon: LucideIcons.trash2,
            label: 'Thùng rác',
            divider: true,
            trailing: trash > 0
                ? Text(
                    '$trash',
                    style: OmniType.caption.copyWith(
                      fontFeatures: OmniType.tabular,
                    ),
                  )
                : null,
            onTap: () => Navigator.of(menu).pop(3),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    // Đẩy trong navigator của tab: thanh tab giữ mục Dự án.
    final Widget page = switch (choice) {
      0 => const MyTasksPage(allowBack: true),
      1 => const TimelinePage(),
      2 => const OrgStructurePage(),
      _ => const PlanTrashPage(planId: null),
    };
    await Navigator.of(
      context,
    ).push(omniPageRoute<void>(context: context, builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final groupsAsync = ref.watch(teamsWithPlansProvider);
    final groups = groupsAsync.valueOrNull ?? const <TeamWithPlans>[];
    final templates = _tab == ProjectTab.templates
        ? ref.watch(planTemplatesProvider)
        : null;
    final canWrite = ref.watch(planPermissionsProvider).canWrite;
    final trash = ref.watch(trashedPlansProvider).valueOrNull?.length ?? 0;
    final counts = projectTabCounts(groups);
    final byId = ref.watch(teamMemberByIdProvider);

    final body = _tab == ProjectTab.templates
        ? OmniAsyncView(
            value: templates!,
            onRetry: () => ref.invalidate(planTemplatesProvider),
            data: (list) => _list(
              [
                if (list.any((p) => _matches(p)))
                  (
                    key: 'templates',
                    title: 'Mẫu',
                    plans: [
                      for (final p in list)
                        if (_matches(p)) p,
                    ],
                  ),
              ],
              byId: byId,
              hasFab: canWrite,
            ),
          )
        : OmniAsyncView(
            value: groupsAsync,
            onRetry: () => ref.invalidate(teamsWithPlansProvider),
            data: (list) => _list(
              buildProjectSections(
                list,
                tab: _tab,
                team: _team,
                query: _query,
                isFavorite: (p) => p.isFavorite ?? false,
              ),
              byId: byId,
              hasFab: canWrite,
            ),
          );

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Dự án',
        actions: [
          Builder(
            builder: (button) => IconButton(
              key: const Key('projects-more'),
              tooltip: 'Tuỳ chọn: thùng rác, team',
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              padding: EdgeInsets.zero,
              onPressed: () {
                final box = button.findRenderObject()! as RenderBox;
                _pageMenu(
                  box.localToGlobal(Offset.zero) & box.size,
                  trash: trash,
                );
              },
              icon: const Icon(LucideIcons.ellipsis, size: OmniIconSize.md),
            ),
          ),
        ],
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('projects-search'),
          hint: 'Tìm dự án',
          debounce: const Duration(milliseconds: 200),
          onChanged: (v) => setState(() => _query = v),
          filterKey: const Key('projects-team-filter'),
          activeFilters: _team == null ? 0 : 1,
          onFilter: _tab == ProjectTab.templates
              ? null
              : () => _pickTeam(groups),
        ),
      ),
      body: OmniFabLayer(
        fab: canWrite
            ? OmniLiquidFab(
                key: const Key('projects-create'),
                tooltip: 'Tạo dự án',
                onPressed: (_) => _create(),
              )
            : null,
        body: Column(
          children: [
            // Viên lọc cuộn ngang (không phải bộ chọn đoạn chia đều): bốn
            // nhãn kèm số ở khổ 390 không bị cắt.
            Padding(
              padding: const EdgeInsets.only(top: OmniSpacing.sm),
              child: OmniPillFilter(
                key: const Key('projects-tabs'),
                semanticsLabel: 'Lọc dự án theo trạng thái',
                index: _tab.index,
                onChanged: (i) => setState(() => _tab = ProjectTab.values[i]),
                items: [
                  for (final t in ProjectTab.values)
                    OmniPillFilterItem(
                      t.label,
                      key: ValueKey('projects-tab-${t.name}'),
                      tally: t == ProjectTab.templates
                          ? templates?.valueOrNull?.length
                          : counts[t],
                    ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator.adaptive(
                onRefresh: () async {
                  ref.invalidate(teamsWithPlansProvider);
                  ref.invalidate(planTemplatesProvider);
                },
                child: body,
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _matches(Plan p) {
    final needle = foldDiacritics(_query.trim());
    return needle.isEmpty || foldDiacritics(p.name).contains(needle);
  }

  Widget _list(
    List<ProjectSection> sections, {
    required Map<String, TeamMember> byId,
    required bool hasFab,
  }) {
    final bottom = OmniFabLayer.listBottom(context, hasFab: hasFab);
    if (sections.isEmpty) {
      final searching = _query.trim().isNotEmpty || _team != null;
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 24, 16, bottom),
        children: [
          OmniEmptyState(
            key: const Key('projects-empty'),
            icon: LucideIcons.squareKanban,
            title: searching
                ? 'Không tìm thấy dự án phù hợp.'
                : switch (_tab) {
                    ProjectTab.active =>
                      'Chưa có dự án nào đang chạy — tạo dự án đầu tiên để '
                          'tổ chức công việc theo nhóm.',
                    ProjectTab.done => 'Chưa có dự án nào hoàn thành.',
                    ProjectTab.archived => 'Chưa có dự án nào được lưu trữ.',
                    ProjectTab.templates =>
                      'Chưa có mẫu nào. Mở tuỳ chọn một dự án, chọn Lưu thành mẫu.',
                  },
            compact: true,
            tone: OmniEmptyTone.neutral,
          ),
        ],
      );
    }
    return ListView(
      key: const Key('projects-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottom),
      children: [
        for (final s in sections) ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: ValueKey('projects-section-${s.key}'),
            title: s.title,
            dividerIndent: 62,
            children: [
              for (final p in s.plans)
                _ProjectRow(
                  key: ValueKey('project-row-${s.key}-${p.id}'),
                  plan: p,
                  subtitle: _subtitle(
                    p,
                    favorites: s.key == 'favorites',
                    byId: byId,
                  ),
                  onTap: () => _openBoard(p),
                  onMenu: () => openProjectMenu(context, ref, p),
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// Dòng phụ: Yêu thích → "Team · N quá hạn"; theo team → "Chủ dự án: X ·
  /// N quá hạn" (artifact viec-du-an).
  String _subtitle(
    Plan p, {
    required bool favorites,
    required Map<String, TeamMember> byId,
  }) {
    final owner = p.ownerId == null ? null : byId[p.ownerId]?.name;
    return [
      if (favorites)
        p.teamName ?? 'Chưa xếp team'
      else if (owner != null)
        'Chủ dự án: $owner',
      if (p.overdueCount > 0) '${p.overdueCount} quá hạn',
    ].join(' · ');
  }
}

/// Một dự án trên trang: ô bìa, tên (2 dòng), "N việc", dòng phụ, ⋯.
class _ProjectRow extends StatelessWidget {
  const _ProjectRow({
    super.key,
    required this.plan,
    required this.subtitle,
    required this.onTap,
    required this.onMenu,
  });

  final Plan plan;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OmniGroupRow(
      leading: ProjectCoverMarker(
        cover: plan.cover,
        color: plan.color,
        size: 36,
      ),
      title: plan.name,
      subtitle: subtitle,
      value: plan.isTemplate ? null : '${plan.taskCount} việc',
      chevron: false,
      onTap: onTap,
      trailing: IconButton(
        key: ValueKey('project-menu-${plan.id}'),
        tooltip: 'Tuỳ chọn dự án',
        onPressed: onMenu,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        icon: Icon(
          LucideIcons.ellipsis,
          size: OmniIconSize.md,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
