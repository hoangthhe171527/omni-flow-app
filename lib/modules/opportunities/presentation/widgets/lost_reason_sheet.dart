import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../application/lost_reasons_provider.dart';
import '../../domain/opportunity.dart';

/// Sheet "Khách không mua" (Bản Chính 6A, artifact A2-1 `w2-khong-mua`): chọn
/// một lý do (bắt buộc — API 422 `lost_reason` khi thiếu), "Ghi không mua".
/// Trả mã lý do, null khi đóng sheet.
Future<String?> pickLostReason(BuildContext context, Opportunity opportunity) =>
    showOmniSheet<String>(
      context: context,
      builder: (_) => _LostReasonSheet(opportunity: opportunity),
    );

class _LostReasonSheet extends ConsumerStatefulWidget {
  const _LostReasonSheet({required this.opportunity});

  final Opportunity opportunity;

  @override
  ConsumerState<_LostReasonSheet> createState() => _LostReasonSheetState();
}

class _LostReasonSheetState extends ConsumerState<_LostReasonSheet> {
  String? _code;

  @override
  Widget build(BuildContext context) {
    final reasons =
        ref.watch(lostReasonsProvider).valueOrNull ?? lostReasonDefaults;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Khách không mua',
        subtitle: widget.opportunity.title,
      ),
      footer: FilledButton(
        key: const ValueKey('opp-lost-save'),
        onPressed: _code == null ? null : () => Navigator.pop(context, _code),
        child: const Text('Ghi không mua', maxLines: 1),
      ),
      children: [
        OmniGroupSection(
          key: const ValueKey('opp-lost-reasons'),
          title: 'Lý do',
          children: [
            for (final r in reasons)
              OmniGroupRow(
                key: ValueKey('opp-lost-${r.code}'),
                icon: _code == r.code
                    ? LucideIcons.circleCheck
                    : LucideIcons.circle,
                title: r.name,
                selected: _code == r.code,
                chevron: false,
                onTap: () => setState(() => _code = r.code),
              ),
          ],
        ),
      ],
    );
  }
}
