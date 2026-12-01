import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../security/session/session_controller.dart';
import '../../../team/team.dart';
import '../../../../core/search/omni_fold.dart';

class AssignResult {
  const AssignResult({required this.assigneeId, this.note});

  final String? assigneeId;
  final String? note;
}

/// Hand a conversation to a colleague.
///
/// Shows each person's current load, because the useful question isn't "who
/// exists" but "who can take this now".
class AssignSheet extends ConsumerStatefulWidget {
  const AssignSheet({super.key, this.currentAssigneeId});

  final String? currentAssigneeId;

  @override
  ConsumerState<AssignSheet> createState() => _AssignSheetState();
}

class _AssignSheetState extends ConsumerState<AssignSheet> {
  final _note = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(teamMembersProvider);
    final myId = ref.watch(sessionProvider).user?.id;

    return OmniSheetBody(
      // Đầu sheet tự có nút ✕ tròn xám (spec phong cách iOS §3.4).
      header: const OmniSheetHeader(title: 'Gán nhân viên'),
      children: [
        // Ô tìm nền xám bo 10 (spec phong cách iOS §3.4).
        OmniSearchBottom(
          hint: 'Tìm nhân viên...',
          debounce: const Duration(milliseconds: 150),
          onChanged: (value) => setState(() => _search = value),
        ),
        OmniGroupSection(
          title: 'Ghi chú bàn giao',
          dividerIndent: 14,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: TextField(
                controller: _note,
                decoration: const InputDecoration(
                  hintText: 'Ghi chú bàn giao (tuỳ chọn)',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                ),
                maxLines: 2,
              ),
            ),
          ],
        ),
        OmniAsyncView(
          value: members,
          loading: const Column(
            children: [
              OmniSkeletonBox(height: 48),
              SizedBox(height: 8),
              OmniSkeletonBox(height: 48),
              SizedBox(height: 8),
              OmniSkeletonBox(height: 48),
            ],
          ),
          onRetry: () => ref.invalidate(teamDirectoryProvider),
          data: (list) {
            final filtered = list
                .where(
                  (member) =>
                      // `teamMembersProvider` chỉ có người chọn được
                      // (đang làm, đã nhận lời mời — APP-I10).
                      _search.isEmpty || omniMatches(member.name, _search),
                )
                .toList();

            return OmniGroupSection(
              dividerIndent: 62,
              children: [
                // Lối tắt nhận việc về mình (xa-hoi-chat Áp CRM #2).
                if (_search.isEmpty &&
                    myId != null &&
                    myId != widget.currentAssigneeId &&
                    list.any((m) => m.userId == myId))
                  OmniGroupRow(
                    icon: LucideIcons.userCheck,
                    title: 'Giao cho tôi',
                    chevron: false,
                    onTap: () => Navigator.pop(
                      context,
                      AssignResult(assigneeId: myId, note: _noteText),
                    ),
                  ),
                OmniGroupRow(
                  icon: LucideIcons.userX,
                  title: 'Bỏ gán',
                  subtitle: 'Trả hội thoại về hàng chờ',
                  chevron: false,
                  onTap: () => Navigator.pop(
                    context,
                    AssignResult(assigneeId: null, note: _noteText),
                  ),
                ),
                for (final member in filtered)
                  OmniGroupRow(
                    leading: OmniAvatar(
                      name: member.name,
                      imageUrl: member.avatarUrl,
                      size: 36,
                    ),
                    title: member.name,
                    subtitle: member.roleLabel,
                    selected: member.userId == widget.currentAssigneeId,
                    chevron: false,
                    onTap: () => Navigator.pop(
                      context,
                      AssignResult(assigneeId: member.userId, note: _noteText),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  String? get _noteText {
    final text = _note.text.trim();
    return text.isEmpty ? null : text;
  }
}
