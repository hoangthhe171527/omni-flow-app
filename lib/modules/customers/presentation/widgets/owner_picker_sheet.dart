import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../team/application/team_providers.dart';
import '../../../../core/search/omni_fold.dart';

/// Chọn người phụ trách khách. Trả về `null` khi đóng mà không đổi gì;
/// `(id: null, name: null)` là "Bỏ gán".
///
/// `id` LUÔN là `TeamMember.userId` — máy chủ (`ActiveTenantSalesRep`) kiểm
/// `User.id`; `membershipId` sẽ bị 422 hoặc, tệ hơn, ghi sai người.
Future<({String? id, String? name})?> showOwnerPicker(
  BuildContext context, {
  String? currentId,
  String? currentName,
  String clearLabel = 'Bỏ gán',
}) {
  return showOmniSheet<({String? id, String? name})>(
    context: context,
    builder: (_) => _OwnerPickerSheet(
      currentId: currentId,
      currentName: currentName,
      clearLabel: clearLabel,
    ),
  );
}

class _OwnerPickerSheet extends ConsumerStatefulWidget {
  const _OwnerPickerSheet({
    required this.currentId,
    required this.clearLabel,
    this.currentName,
  });

  final String? currentId;
  final String? currentName;
  final String clearLabel;

  @override
  ConsumerState<_OwnerPickerSheet> createState() => _OwnerPickerSheetState();
}

class _OwnerPickerSheetState extends ConsumerState<_OwnerPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(teamMembersProvider);
    final scheme = Theme.of(context).colorScheme;
    final hasCurrent =
        widget.currentId != null ||
        (widget.currentName?.trim().isNotEmpty ?? false);

    Widget message(String text) => Padding(
      padding: const EdgeInsets.all(OmniSpacing.xxl),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
      ),
    );

    return OmniSheetBody(
      // Đầu sheet tự có nút ✕ tròn xám (spec phong cách iOS §3.4).
      header: const OmniSheetHeader(title: 'Chọn người phụ trách'),
      children: [
        // Ô tìm nền xám bo 10 (spec phong cách iOS §3.4).
        OmniSearchBottom(
          hint: 'Tìm người',
          debounce: Duration.zero,
          onChanged: (v) => setState(() => _query = v),
        ),
        members.when(
          data: (all) {
            final shown = [
              for (final m in all)
                if (omniMatches(m.name, _query)) m,
            ];
            return OmniGroupSection(
              dividerIndent: 62,
              children: [
                if (hasCurrent)
                  OmniGroupRow(
                    icon: LucideIcons.userX,
                    title: widget.clearLabel,
                    chevron: false,
                    onTap: () =>
                        Navigator.of(context).pop((id: null, name: null)),
                  ),
                for (final member in shown)
                  OmniGroupRow(
                    leading: OmniAvatar(
                      name: member.name,
                      imageUrl: member.avatarUrl,
                      size: 36,
                    ),
                    title: member.name,
                    chevron: false,
                    selected: member.userId == widget.currentId,
                    onTap: () => Navigator.of(
                      context,
                    ).pop((id: member.userId, name: member.name)),
                  ),
                if (shown.isEmpty)
                  message(
                    _query.isEmpty
                        ? 'Chưa có ai trong workspace'
                        : 'Không tìm thấy ai',
                  ),
              ],
            );
          },
          loading: () => const Padding(
            padding: EdgeInsets.all(OmniSpacing.xxl),
            child: Center(child: CircularProgressIndicator.adaptive()),
          ),
          // Thiếu `membership.members.read` cũng rơi vào đây: báo đúng lý do
          // (403 không có "Thử lại"), không có mục nào để chọn nhầm.
          error: (e, _) => OmniErrorView(
            error: e,
            onRetry: () => ref.invalidate(teamDirectoryProvider),
          ),
        ),
      ],
    );
  }
}
