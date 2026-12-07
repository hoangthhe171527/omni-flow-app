import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../team/team.dart';
import '../../application/project_actions.dart';
import '../../domain/plan.dart';
import '../plan_members_page.dart' show planRoleLabel;

/// Một ứng viên chủ mới: thành viên dự án đang làm (tra được tên).
typedef TransferCandidate = ({String userId, String name});

/// Ứng viên chuyển chủ — đúng `transferOwnerCandidates` của web: thành viên
/// của dự án (trừ chủ hiện tại) mà danh bạ đang làm tra ra tên. API còn kiểm
/// "đang làm" lần nữa (`activeUserIdsIn`, sai thì 422 `errors.owner_id`).
List<TransferCandidate> transferOwnerCandidates(
  Plan plan,
  Map<String, TeamMember> active,
) {
  final seen = <String>{};
  return [
    for (final id in [...plan.memberIds, ...plan.memberRoles.keys])
      if (id != plan.ownerId && seen.add(id))
        if (active[id] case final m? when m.isSelectable)
          (userId: id, name: m.name),
  ];
}

/// Chuyển chủ dự án (artifact viec-chuyen-chu, web `transfer-owner-dialog`):
/// chủ mới (thành viên kế hoạch), vai của chủ cũ sau khi chuyển (Quản lý /
/// Thành viên / Chỉ xem), nút ghi rõ người nhận. Gửi
/// `POST /projects/{id}/transfer-owner {owner_id, previous_owner_role}`.
/// Trả true khi đã chuyển.
Future<bool> showTransferOwnerSheet(
  BuildContext context, {
  required Plan plan,
  required List<TransferCandidate> candidates,
  required bool isOwner,
}) async =>
    await showOmniSheet<bool>(
      context: context,
      builder: (_) => _TransferOwnerSheet(
        plan: plan,
        candidates: candidates,
        isOwner: isOwner,
      ),
    ) ??
    false;

class _TransferOwnerSheet extends ConsumerStatefulWidget {
  const _TransferOwnerSheet({
    required this.plan,
    required this.candidates,
    required this.isOwner,
  });

  final Plan plan;
  final List<TransferCandidate> candidates;
  final bool isOwner;

  @override
  ConsumerState<_TransferOwnerSheet> createState() =>
      _TransferOwnerSheetState();
}

class _TransferOwnerSheetState extends ConsumerState<_TransferOwnerSheet> {
  static const _roles = [PlanRole.manager, PlanRole.member, PlanRole.viewer];

  TransferCandidate? _owner;
  PlanRole _role = PlanRole.manager;
  bool _sending = false;
  String? _error;

  Future<void> _pickOwner() async {
    final picked = await showOmniSheet<TransferCandidate>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Chủ mới'),
        children: [
          OmniGroupSection(
            dividerIndent: 62,
            children: [
              for (final c in widget.candidates)
                OmniGroupRow(
                  key: ValueKey('transfer-candidate-${c.userId}'),
                  leading: OmniAvatar(name: c.name, size: 36),
                  title: c.name,
                  selected: c.userId == _owner?.userId,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(c),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _owner = picked;
        _error = null;
      });
    }
  }

  Future<void> _submit() async {
    final owner = _owner;
    if (owner == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(projectActionsProvider)
          .transferOwner(
            widget.plan.id,
            ownerId: owner.userId,
            previousOwnerRole: _role,
          );
      showOmniToast(
        null,
        'Đã chuyển “${widget.plan.name}” cho ${owner.name}.',
        messenger: messenger,
      );
      navigator.pop(true);
    } on ValidationException catch (e) {
      // 422 `errors.owner_id`: lỗi dưới đúng ô.
      if (mounted) {
        setState(() {
          _sending = false;
          _error = e.firstFor('owner_id') ?? e.message;
        });
      }
    } on AppException catch (e) {
      if (mounted) setState(() => _sending = false);
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final owner = _owner;
    return OmniSheetBody(
      semanticsLabel: 'Chuyển chủ kế hoạch',
      header: OmniSheetHeader(title: 'Chuyển chủ', subtitle: widget.plan.name),
      footer: FilledButton(
        key: const Key('transfer-submit'),
        onPressed: owner == null || _sending ? null : _submit,
        child: Text(
          owner == null ? 'Chuyển chủ' : 'Chuyển cho ${owner.name}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const Key('transfer-owner-pick'),
              title: 'Chủ mới (thành viên kế hoạch)',
              value: owner?.name ?? 'Chọn người',
              error: _error,
              chevron: true,
              onTap: widget.candidates.isEmpty || _sending ? null : _pickOwner,
            ),
          ],
        ),
        if (widget.candidates.isEmpty)
          Text(
            'Kế hoạch chưa có thành viên nào khác.',
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(
            // Web `transfer.myRole` / `transfer.oldOwnerRole`.
            widget.isOwner
                ? 'Vai của bạn sau khi chuyển'
                : 'Vai của chủ cũ sau khi chuyển',
            style: OmniType.bodyStrong.copyWith(color: scheme.onSurface),
          ),
        ),
        OmniSegmented(
          key: const Key('transfer-role'),
          labels: [for (final r in _roles) planRoleLabel(r)],
          index: _roles.indexOf(_role),
          onChanged: (i) => setState(() => _role = _roles[i]),
        ),
        Row(
          children: [
            Icon(
              LucideIcons.info,
              size: OmniIconSize.sm,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Chỉ chủ hiện tại hoặc quản trị làm được',
                style: OmniType.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
