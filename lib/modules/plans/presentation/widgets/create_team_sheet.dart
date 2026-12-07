import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../team/team.dart';
import '../../application/project_actions.dart';
import '../../domain/org_unit.dart';

/// Tạo nhóm làm việc (artifact viec-team-tao — một sheet cho Cơ cấu tổ chức,
/// gộp viec-nhom-lv-tao): tên nhóm, thuộc phòng (không đổi sau khi tạo),
/// thành viên. Gửi `POST /org-units {type: team, name, code, parent_id,
/// member_ids}` (web `work-teams-panel.tsx` CreateTeamDialog; API
/// `CreateOrgUnitRequest` nhận luôn `member_ids`). Trả nhóm đã tạo.
Future<OrgUnit?> showCreateTeamSheet(
  BuildContext context, {
  required List<OrgUnit> departments,
  String? departmentId,
}) => showOmniSheet<OrgUnit>(
  context: context,
  builder: (_) =>
      _CreateTeamSheet(departments: departments, departmentId: departmentId),
);

class _CreateTeamSheet extends ConsumerStatefulWidget {
  const _CreateTeamSheet({required this.departments, this.departmentId});

  final List<OrgUnit> departments;
  final String? departmentId;

  @override
  ConsumerState<_CreateTeamSheet> createState() => _CreateTeamSheetState();
}

class _CreateTeamSheetState extends ConsumerState<_CreateTeamSheet> {
  final _name = TextEditingController();
  late String? _dept = widget.departmentId;
  final _members = <String>{};
  bool _sending = false;
  String? _nameError;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickDept() async {
    const none = OrgUnit(id: '', name: 'Không thuộc phòng', type: '');
    final picked = await showOmniSheet<OrgUnit>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Thuộc phòng'),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final d in [...widget.departments, none])
                OmniGroupRow(
                  key: ValueKey('team-dept-${d.id}'),
                  title: d.name,
                  selected: d.id == (_dept ?? ''),
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(d),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      setState(() => _dept = picked.id.isEmpty ? null : picked.id);
    }
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (name.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _nameError = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final created = await ref
          .read(projectActionsProvider)
          .createTeam(
            name: name,
            departmentId: _dept,
            memberIds: _members.toList(),
          );
      showOmniToast(null, 'Đã tạo nhóm', messenger: messenger);
      navigator.pop(created);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _nameError = e.firstFor('name') ?? e.message;
      });
    } on AppException catch (e) {
      if (mounted) setState(() => _sending = false);
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final people = ref.watch(teamMembersProvider);
    final deptName = widget.departments
        .where((d) => d.id == _dept)
        .firstOrNull
        ?.name;
    return OmniSheetBody(
      semanticsLabel: 'Tạo nhóm làm việc',
      header: const OmniSheetHeader(title: 'Tạo nhóm làm việc'),
      footer: FilledButton(
        key: const Key('team-create-submit'),
        onPressed: _name.text.trim().isEmpty || _sending ? null : _submit,
        child: const Text('Tạo nhóm'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Tên nhóm',
                    style: OmniType.caption.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  TextField(
                    key: const Key('team-create-name'),
                    controller: _name,
                    maxLength: 255,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      counterText: '',
                      isDense: true,
                      filled: false,
                      contentPadding: EdgeInsets.symmetric(vertical: 4),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                    onChanged: (_) => setState(() => _nameError = null),
                  ),
                  if (_nameError case final e?)
                    Text(
                      e,
                      style: OmniType.caption.copyWith(
                        color: OmniColors.dangerTextOf(context),
                      ),
                    ),
                ],
              ),
            ),
            OmniGroupRow(
              key: const Key('team-create-dept'),
              title: 'Thuộc phòng',
              value: deptName ?? 'Không thuộc phòng',
              subtitle: 'Không đổi được phòng sau khi tạo nhóm.',
              chevron: true,
              onTap: _sending ? null : _pickDept,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(
            'Thành viên · ${_members.length}',
            style: OmniType.bodyStrong.copyWith(color: scheme.onSurface),
          ),
        ),
        OmniAsyncView(
          value: people,
          loading: const OmniSkeletonBox(height: 120),
          onRetry: () => ref.invalidate(teamDirectoryProvider),
          isEmpty: (rows) => rows.isEmpty,
          empty: const OmniEmptyState(
            icon: LucideIcons.users,
            title: 'Chưa có người để thêm',
            compact: true,
            tone: OmniEmptyTone.neutral,
          ),
          data: (rows) => OmniGroupSection(
            dividerIndent: 62,
            children: [
              for (final m in rows)
                OmniGroupRow(
                  key: ValueKey('team-member-${m.userId}'),
                  leading: OmniAvatar(
                    name: m.name,
                    imageUrl: m.avatarUrl,
                    size: 36,
                  ),
                  title: m.name,
                  selected: _members.contains(m.userId),
                  chevron: false,
                  onTap: _sending
                      ? null
                      : () => setState(() {
                          if (!_members.remove(m.userId)) {
                            _members.add(m.userId);
                          }
                        }),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
