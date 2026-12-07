import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../tasks/application/tasks_providers.dart';
import '../../tasks/tasks.dart' show showTextEditSheet;
import '../application/plans_providers.dart';
import '../application/project_actions.dart';
import '../domain/org_unit.dart';
import 'widgets/create_team_sheet.dart';

/// Số dự án (cả đã đóng / lưu trữ) của mỗi team — chặn xoá team còn dự án
/// trước khi gọi API (web `requestDeleteTeam`; API `DeleteTeam` vẫn trả 409).
Map<String, int> projectCountByTeam(List<TeamWithPlans> groups) => {
  for (final g in groups)
    if (g.team.id.isNotEmpty) g.team.id: g.plans.length + g.closedPlans.length,
};

/// Cơ cấu tổ chức: Phòng ban › Team (artifact viec-to-chuc, web
/// `org-structure-dialog.tsx`). Đọc `GET /org-units` — chỉ mở được khi có
/// `organization.org_units.read` (lối vào ở ⋯ trang Dự án ẩn khi thiếu).
///
/// - Thêm phòng ban / team: `organization.org_units.create`.
/// - Đổi tên (chạm tên): `.update`.
/// - Xoá phòng ban: `.delete`; còn team → không xoá, nêu lý do (viec-xn-3).
///   API trả 409 RFC 9457 kèm câu tiếng Việt — hiện nguyên câu đó.
/// - Xoá team (vuốt trái): `tasks.write` + `.delete`, qua `DELETE /teams/{id}`
///   (API cấm xoá team qua `/org-units`); còn dự án → nêu lý do (viec-xn-2).
class OrgStructurePage extends ConsumerStatefulWidget {
  const OrgStructurePage({super.key});

  @override
  ConsumerState<OrgStructurePage> createState() => _OrgStructurePageState();
}

class _OrgStructurePageState extends ConsumerState<OrgStructurePage> {
  bool _busy = false;

  Future<void> _guard(Future<void> Function() body) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await body();
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addDepartment() async {
    final name = await showTextEditSheet(
      context: context,
      title: 'Thêm phòng ban mới',
      initial: '',
      hint: 'Tên phòng ban',
      maxLength: 255,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    await _guard(
      () => ref.read(projectActionsProvider).createDepartment(name.trim()),
    );
  }

  Future<void> _rename(OrgUnit unit) async {
    final name = await showTextEditSheet(
      context: context,
      title: unit.isTeam ? 'Đổi tên team' : 'Đổi tên phòng ban',
      initial: unit.name,
      hint: unit.isTeam ? 'Tên team' : 'Tên phòng ban',
      maxLength: 255,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    await _guard(
      () => ref.read(projectActionsProvider).rename(unit.id, name.trim()),
    );
  }

  Future<void> _addTeam(List<OrgUnit> departments, String? deptId) async {
    await showCreateTeamSheet(
      context,
      departments: departments,
      departmentId: deptId,
    );
  }

  Future<void> _deleteDepartment(OrgUnit dept, int teamCount) async {
    if (teamCount > 0) {
      await showOmniNotice(
        context: context,
        title: 'Chưa xoá được “${dept.name}”',
        message: 'Phòng còn $teamCount team. Xoá hoặc chuyển team trước.',
      );
      return;
    }
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá phòng ban “${dept.name}”?',
      message: 'Phòng đang trống.',
      confirmLabel: 'Xoá phòng',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _deleteWithNotice(
      dept.name,
      () => ref.read(projectActionsProvider).deleteDepartment(dept.id),
      done: 'Đã xoá phòng ban',
    );
  }

  Future<void> _deleteTeam(OrgUnit team, int projects) async {
    if (projects > 0) {
      await showOmniNotice(
        context: context,
        title: 'Chưa xoá được “${team.name}”',
        message: 'Team còn $projects dự án. Chuyển dự án sang team khác trước.',
      );
      return;
    }
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá team “${team.name}”?',
      message:
          'Team sẽ biến mất trên cả web và điện thoại. Hành động này không '
          'thể hoàn tác.',
      confirmLabel: 'Xoá team',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _deleteWithNotice(
      team.name,
      () => ref.read(projectActionsProvider).deleteTeam(team.id),
      done: 'Đã xoá team',
    );
  }

  /// Xoá; 409 (còn team / còn dự án) → hộp "Chưa xoá được" với lời API.
  Future<void> _deleteWithNotice(
    String name,
    Future<void> Function() body, {
    required String done,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await body();
      showOmniToast(null, done, messenger: messenger);
    } on RequestRejectedException catch (e) {
      if (mounted && e.code == '409') {
        await showOmniNotice(
          context: context,
          title: 'Chưa xoá được “$name”',
          message: e.message,
        );
      } else {
        showOmniToast(null, e.message, messenger: messenger);
      }
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(accessProvider);
    final canRead = access.can(orgUnitsReadPermission);
    final canCreate = access.can('organization.org_units.create');
    final canUpdate = access.can('organization.org_units.update');
    final canDelete = access.can('organization.org_units.delete');
    final canDeleteTeam = canDelete && ref.watch(taskAccessProvider).canUpdate;
    final units = ref.watch(orgUnitsProvider);
    final counts = projectCountByTeam(
      ref.watch(teamsWithPlansProvider).valueOrNull ?? const [],
    );
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: OmniAppBar(title: 'Cơ cấu tổ chức', showAccount: false),
      body: !canRead
          ? const OmniEmptyState(
              icon: LucideIcons.lock,
              title: 'Bạn chưa có quyền xem cơ cấu tổ chức',
              tone: OmniEmptyTone.neutral,
            )
          : RefreshIndicator.adaptive(
              onRefresh: () async => ref.invalidate(orgUnitsProvider),
              child: OmniAsyncView(
                value: units,
                loading: const Padding(
                  padding: EdgeInsets.all(OmniSpacing.lg),
                  child: OmniSkeletonBox(height: 240),
                ),
                onRetry: () => ref.invalidate(orgUnitsProvider),
                data: (all) {
                  final depts = [
                    for (final u in all)
                      if (u.isDepartment) u,
                  ];
                  final deptIds = {for (final d in depts) d.id};
                  List<OrgUnit> teamsOf(String? deptId) => [
                    for (final u in all)
                      if (u.isTeam &&
                          (deptId == null
                              ? !deptIds.contains(u.parentId)
                              : u.parentId == deptId))
                        u,
                  ];
                  final loose = teamsOf(null);

                  Widget teamRow(OmniGroupRow row, OrgUnit team) =>
                      canDeleteTeam
                      ? OmniSwipeActions(
                          key: ValueKey('org-team-${team.id}'),
                          actions: [
                            OmniSwipeAction(
                              label: 'Xoá',
                              icon: LucideIcons.trash2,
                              color: OmniColors.dangerTextOf(context),
                              onTap: () =>
                                  _deleteTeam(team, counts[team.id] ?? 0),
                            ),
                          ],
                          child: row,
                        )
                      : KeyedSubtree(
                          key: ValueKey('org-team-${team.id}'),
                          child: row,
                        );

                  List<Widget> teamRows(String? deptId) => [
                    for (final t in teamsOf(deptId))
                      teamRow(
                        OmniGroupRow(
                          title: t.name,
                          value: '${counts[t.id] ?? 0} dự án',
                          chevron: false,
                          onTap: canUpdate && !_busy ? () => _rename(t) : null,
                        ),
                        t,
                      ),
                    if (canCreate)
                      OmniGroupRow.add(
                        title: 'Thêm team',
                        onTap: () => _addTeam(depts, deptId),
                      )
                    else if (teamsOf(deptId).isEmpty)
                      const OmniGroupRow(title: 'Chưa có team'),
                  ];

                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      OmniSpacing.lg,
                      OmniSpacing.sm,
                      OmniSpacing.lg,
                      OmniSpacing.bottomSafe,
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                        child: Text(
                          'Tổ chức › Phòng ban › Team › Kế hoạch',
                          style: OmniType.caption.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (depts.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'Chưa có phòng ban nào. Thêm phòng ban đầu tiên '
                            'bên dưới.',
                            style: OmniType.bodySm.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      for (final d in depts) ...[
                        const SizedBox(height: OmniGroupSection.gap),
                        OmniGroupSection(
                          key: ValueKey('org-dept-${d.id}'),
                          title: d.name,
                          trailingTitle: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (canUpdate)
                                TextButton(
                                  key: ValueKey('org-dept-rename-${d.id}'),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(44, 44),
                                  ),
                                  onPressed: _busy ? null : () => _rename(d),
                                  child: const Text('Đổi tên'),
                                ),
                              if (canDelete)
                                TextButton(
                                  key: ValueKey('org-dept-delete-${d.id}'),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(44, 44),
                                    foregroundColor: OmniColors.dangerTextOf(
                                      context,
                                    ),
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () => _deleteDepartment(
                                          d,
                                          teamsOf(d.id).length,
                                        ),
                                  child: const Text('Xoá phòng'),
                                ),
                            ],
                          ),
                          children: teamRows(d.id),
                        ),
                      ],
                      if (loose.isNotEmpty) ...[
                        const SizedBox(height: OmniGroupSection.gap),
                        OmniGroupSection(
                          title: 'Chưa thuộc phòng',
                          children: teamRows(null),
                        ),
                      ],
                      if (canCreate) ...[
                        const SizedBox(height: OmniGroupSection.gap),
                        OmniGroupSection(
                          children: [
                            OmniGroupRow.add(
                              title: 'Thêm phòng ban mới',
                              onTap: _addDepartment,
                            ),
                          ],
                        ),
                      ],
                      if (canDeleteTeam)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                LucideIcons.info,
                                size: OmniIconSize.sm,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Vuốt trái team để xoá; còn dự án thì '
                                  'không xoá được',
                                  style: OmniType.caption.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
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
