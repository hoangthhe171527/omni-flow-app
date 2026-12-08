import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../team/team.dart';
import '../application/plans_providers.dart';
import '../application/project_actions.dart';
import '../application/work_reports_providers.dart';
import '../domain/org_unit.dart';
import '../routes.dart';

/// Một nhóm làm việc (artifact viec-nhom-lv, duyệt 07/12/2026; web
/// `work-teams-panel.tsx` `TeamDetail`): tên, thuộc phòng (không đổi được),
/// trưởng nhóm (phải là thành viên), thành viên (thêm / bỏ + Hoàn tác), ba
/// công tắc "Nhóm này dùng cho", số dự án gắn nhóm.
///
/// Mỗi thay đổi lưu ngay bằng một `PUT /org-units/{id}` chỉ mang khoá đổi
/// (API gộp nông `metadata`); lượt lưu chạy lần lượt — đang lưu thì khoá ô.
/// Bỏ đúng trưởng nhóm thì bỏ luôn `leader_user_id` trong cùng lượt (API 422
/// nếu trưởng nhóm không còn trong nhóm).
class WorkTeamPage extends ConsumerStatefulWidget {
  const WorkTeamPage({super.key, required this.teamId});

  final String teamId;

  @override
  ConsumerState<WorkTeamPage> createState() => _WorkTeamPageState();
}

class _WorkTeamPageState extends ConsumerState<WorkTeamPage> {
  bool _busy = false;
  String? _nameError;

  /// Công tắc đang chờ lưu: hiện ngay giá trị mới, lỗi thì trả về.
  final _pending = <String, bool>{};

  Future<bool> _save(
    OrgUnit team,
    Map<String, Object?> body, {
    String? flag,
  }) async {
    if (_busy) return false;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(projectActionsProvider).updateTeam(team.id, body);
      return true;
    } on ValidationException catch (e) {
      if (e.errors.containsKey('metadata.leader_user_id')) {
        showOmniToast(
          null,
          'Trưởng nhóm phải là thành viên của nhóm.',
          messenger: messenger,
        );
      } else if (e.firstFor('name') case final m?) {
        if (mounted) setState(() => _nameError = m);
      } else {
        showOmniToast(null, e.message, messenger: messenger);
      }
      return false;
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
      return false;
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          if (flag != null) _pending.remove(flag);
        });
      }
    }
  }

  Future<void> _rename(OrgUnit team) async {
    final name = await showOmniPrompt(
      context: context,
      title: 'Tên nhóm',
      confirmLabel: 'Lưu',
      initialValue: team.name,
      maxLength: 255,
      fieldKey: const ValueKey('team-name-field'),
    );
    final n = name?.trim() ?? '';
    if (n.isEmpty || n == team.name || !mounted) return;
    setState(() => _nameError = null);
    await _save(team, {'name': n});
  }

  Future<TeamMember?> _pickPerson(String title, List<TeamMember> people) =>
      showOmniSheet<TeamMember>(
        context: context,
        builder: (sheet) => OmniSheetBody(
          header: OmniSheetHeader(title: title),
          children: [
            if (people.isEmpty)
              const OmniEmptyState(
                icon: LucideIcons.users,
                tone: OmniEmptyTone.neutral,
                compact: true,
                title: 'Không còn ai để thêm',
              )
            else
              OmniGroupSection(
                dividerIndent: 62,
                children: [
                  for (final m in people)
                    OmniGroupRow(
                      key: ValueKey('team-pick-${m.userId}'),
                      leading: OmniAvatar(
                        name: m.name,
                        imageUrl: m.avatarUrl,
                        size: 34,
                      ),
                      title: m.name,
                      subtitle: m.email,
                      chevron: false,
                      onTap: () => Navigator.of(sheet).pop(m),
                    ),
                ],
              ),
          ],
        ),
      );

  Future<void> _pickLeader(OrgUnit team, Map<String, TeamMember> byId) async {
    final members = [for (final id in team.memberIds) ?byId[id]];
    final picked = await _pickPerson('Trưởng nhóm', members);
    if (picked == null || picked.userId == team.leaderUserId) return;
    await _save(team, {
      'metadata': {'leader_user_id': picked.userId},
    });
  }

  Future<void> _add(OrgUnit team) async {
    final people = await ref.read(teamMembersProvider.future);
    if (!mounted) return;
    final picked = await _pickPerson('Thêm người vào nhóm', [
      for (final m in people)
        if (!team.memberIds.contains(m.userId)) m,
    ]);
    if (picked == null) return;
    await _save(team, {
      'member_ids': [...team.memberIds, picked.userId],
    });
  }

  Future<void> _remove(OrgUnit team, String uid, String name) async {
    final prevIds = team.memberIds;
    final wasLeader = uid == team.leaderUserId;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await _save(team, {
      'member_ids': [
        for (final id in prevIds)
          if (id != uid) id,
      ],
      if (wasLeader) 'metadata': {'leader_user_id': null},
    });
    if (!ok) return;
    showOmniToast(
      null,
      'Đã bỏ $name khỏi nhóm',
      messenger: messenger,
      actionLabel: 'Hoàn tác',
      onAction: () => _save(team, {
        'member_ids': prevIds,
        if (wasLeader) 'metadata': {'leader_user_id': uid},
      }),
    );
  }

  Future<void> _flag(OrgUnit team, String key, bool value) async {
    final flag = key;
    if (_pending.containsKey(flag)) return;
    setState(() => _pending[flag] = value);
    await _save(team, {
      'metadata': {key: value},
    }, flag: flag);
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(workReportPermsProvider);
    final units = ref.watch(orgUnitsProvider);
    final team = units.valueOrNull
        ?.where((u) => u.id == widget.teamId && u.isTeam)
        .firstOrNull;
    if (team == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Nhóm làm việc'),
        body: switch (units) {
          AsyncError(:final error) => OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(orgUnitsProvider),
          ),
          AsyncData() => const OmniEmptyState(
            key: ValueKey('team-missing'),
            icon: LucideIcons.usersRound,
            tone: OmniEmptyTone.neutral,
            title: 'Không tìm thấy nhóm',
          ),
          _ => const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: OmniSkeletonList(inline: true, height: 56),
          ),
        },
      );
    }
    return Scaffold(
      appBar: OmniAppBar(title: team.name),
      body: _body(context, team, units.valueOrNull ?? const [], perms),
    );
  }

  Widget _body(
    BuildContext context,
    OrgUnit team,
    List<OrgUnit> units,
    WorkReportPerms perms,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final canEdit = perms.orgUpdate && !_busy;
    final directory = ref.watch(teamDirectoryProvider);
    final byId = ref.watch(teamMemberByIdProvider);
    final peopleReady = perms.membersRead && directory.hasValue;
    final dept = units
        .where((u) => u.id == team.parentId && u.isDepartment)
        .firstOrNull;
    String nameOf(String uid) => byId[uid]?.name ?? 'Không rõ tên';
    final projects = [
      for (final t in ref.watch(teamsWithPlansProvider).valueOrNull ?? const [])
        if (t.team.id == team.id) ...t.plans,
    ].length;

    bool flagValue(String key, bool saved) => _pending[key] ?? saved;
    Widget flagRow(String key, String title, String note, bool saved) =>
        OmniGroupRow(
          key: ValueKey('team-flag-$key'),
          title: title,
          subtitle: note,
          chevron: false,
          trailing: Switch.adaptive(
            key: ValueKey('team-switch-$key'),
            value: flagValue(key, saved),
            onChanged: perms.orgUpdate && !_pending.containsKey(key) && !_busy
                ? (v) => _flag(team, key, v)
                : null,
          ),
        );

    return ListView(
      padding: EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.md,
        OmniSpacing.lg,
        OmniFabLayer.listBottom(context, hasFab: false),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniGroupRow(
              key: const ValueKey('team-name'),
              title: 'Tên nhóm',
              value: team.name,
              error: _nameError,
              chevron: canEdit,
              onTap: canEdit ? () => _rename(team) : null,
            ),
            OmniGroupRow(
              key: const ValueKey('team-dept'),
              title: 'Thuộc phòng',
              value: dept?.name ?? 'Không thuộc phòng',
              subtitle: 'Không đổi được sau khi tạo nhóm',
              chevron: false,
            ),
            OmniGroupRow(
              key: const ValueKey('team-leader'),
              title: 'Trưởng nhóm',
              value: team.leaderUserId == null
                  ? 'Chưa chọn'
                  : nameOf(team.leaderUserId!),
              chevron: canEdit && peopleReady,
              onTap: canEdit && peopleReady
                  ? () => _pickLeader(team, byId)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupHeader(
          title: 'Thành viên · ${team.memberIds.length}',
          trailing: perms.orgUpdate && peopleReady
              ? TextButton(
                  key: const ValueKey('team-add'),
                  onPressed: _busy ? null : () => _add(team),
                  child: const Text('+ Thêm người'),
                )
              : null,
        ),
        if (!perms.membersRead || directory.hasError)
          Padding(
            padding: const EdgeInsets.only(bottom: OmniSpacing.sm),
            child: OmniBanner(
              key: const ValueKey('team-people-note'),
              tone: OmniBannerTone.warning,
              message: perms.membersRead
                  ? 'Không tải được danh bạ nhân sự — tên có thể thiếu; tạm '
                        'chưa thêm người hay chọn trưởng nhóm được.'
                  : 'Bạn không có quyền xem danh bạ nhân sự nên không thấy '
                        'tên, không thêm người hay chọn trưởng nhóm được.',
            ),
          ),
        if (team.memberIds.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
            child: Text(
              'Nhóm chưa có thành viên.',
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          )
        else
          OmniGroupSection(
            dividerIndent: 62,
            children: [
              for (final uid in team.memberIds)
                OmniGroupRow(
                  key: ValueKey('team-member-$uid'),
                  leading: OmniAvatar(
                    name: nameOf(uid),
                    imageUrl: byId[uid]?.avatarUrl,
                    size: 34,
                  ),
                  title: nameOf(uid),
                  subtitle: byId[uid]?.email,
                  chevron: false,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (uid == team.leaderUserId)
                        const OmniStatusLabel(
                          label: 'Trưởng nhóm',
                          tone: OmniTone.info,
                        ),
                      if (perms.orgUpdate)
                        TextButton(
                          key: ValueKey('team-remove-$uid'),
                          onPressed: _busy
                              ? null
                              : () => _remove(team, uid, nameOf(uid)),
                          child: Text(
                            'Bỏ',
                            semanticsLabel: 'Bỏ ${nameOf(uid)} khỏi nhóm',
                            style: TextStyle(
                              color: OmniColors.dangerTextOf(context),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        const SizedBox(height: OmniGroupSection.gap),
        const OmniGroupHeader(title: 'Nhóm này dùng cho'),
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            flagRow(
              'use_sales',
              'Kinh doanh',
              'Tính là nhân viên kinh doanh, có KPI',
              team.useSales,
            ),
            flagRow(
              'use_inbox',
              'Chia hội thoại Inbox',
              'Chia lần lượt hội thoại mới cho thành viên',
              team.useInbox,
            ),
            flagRow(
              'leader_scope',
              'Trưởng nhóm xem dữ liệu nhóm',
              'Khách, cơ hội, báo giá của thành viên',
              team.leaderScope,
            ),
            OmniGroupRow(
              key: const ValueKey('team-projects'),
              title: 'Dự án',
              subtitle: '$projects dự án gắn nhóm này',
              trailing: Text(
                'Xem dự án',
                style: OmniType.body.copyWith(color: scheme.primary),
              ),
              chevron: false,
              onTap: () => context.goNamed(PlanRoutes.teams),
            ),
          ],
        ),
      ],
    );
  }
}
