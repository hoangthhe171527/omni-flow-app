import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/opportunities_providers.dart';
import '../../domain/opportunity.dart';
import '../../domain/pipeline_catalog.dart';
import '../../opportunities_module.dart';
import 'stage_picker_sheet.dart';
import 'stage_strip.dart';

/// Dòng cơ hội của đoạn "Cơ hội": vòng % ở trái, tên + "khách · hạn" ở giữa,
/// giá trị và tên giai đoạn bên phải. Chạm mở chi tiết; bấm giữ đổi giai đoạn
/// khi [canMove].
class OpportunityRow extends ConsumerWidget {
  const OpportunityRow({
    super.key,
    required this.opportunity,
    required this.pipeline,
    this.canMove = false,
    this.divider = true,
  });

  final Opportunity opportunity;
  final PipelineDef? pipeline;
  final bool canMove;

  /// Vạch mảnh phía trên; dòng đầu của thẻ nhóm lồng thì không.
  final bool divider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final stage = pipeline?.stage(opportunity.stageCode);
    final rawColor = stageColorOf(stage, scheme);
    // Cung vòng cần 3:1, chữ tên giai đoạn cần 4.5:1 trên nền dòng.
    final arcColor = readableStageColor(rawColor, scheme.surface, minRatio: 3);
    // Giai đoạn là NHÃN có nền (duyệt 26/11/2026, rà soát mục 10), không còn
    // chữ màu đứng một mình: đang mở xám, thắng xanh, thua đỏ, huỷ xám — cùng
    // giọng với màn chi tiết.
    final stageTone = opportunity.isCancelled
        ? OmniTone.neutral
        : opportunity.isClosed
        ? (opportunity.isWon ? OmniTone.success : OmniTone.danger)
        : OmniTone.neutral;
    final overdue = opportunity.isOverdue;
    final due = opportunity.expectedCloseAt;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: divider
            ? Border(top: BorderSide(color: scheme.outlineVariant))
            : null,
      ),
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          context.pushNamed(
            OpportunitiesModule.detail,
            pathParameters: {'id': opportunity.id},
          );
        },
        onLongPress: canMove
            ? () {
                HapticFeedback.selectionClick();
                _moveStage(context, ref);
              }
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 9, 16, 9),
            child: Row(
              children: [
                OmniProgressRing(
                  percent: opportunity.displayPercent(pipeline),
                  color: arcColor,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        opportunity.title,
                        // Tên không cắt "…": tối đa 2 dòng (rà soát 12/11).
                        maxLines: 2,
                        overflow: TextOverflow.clip,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          opportunity.customerName ?? 'Chưa gắn khách hàng',
                          if (due != null) 'Hạn ${Formatters.dayMonth(due)}',
                        ].join(' · '),
                        // Tên khách không cắt "…" (soát 12/11): tối đa 2 dòng.
                        maxLines: 2,
                        style: OmniType.micro.copyWith(
                          color: overdue
                              ? OmniColors.dangerTextOf(context)
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      Formatters.vnd(opportunity.value),
                      style: OmniType.bodyStrong.copyWith(
                        color: scheme.onSurface,
                        fontFeatures: OmniType.tabular,
                      ),
                    ),
                    const SizedBox(height: 2),
                    OmniStatusLabel(
                      label: stage?.label ?? opportunity.stageCode,
                      tone: stageTone,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _moveStage(BuildContext context, WidgetRef ref) async {
    // Dòng có thể bị dựng lại (danh sách nạp lại) trước khi người dùng chọn
    // xong: giữ những thứ cần sau `await` từ trước.
    final messenger = ScaffoldMessenger.of(context);
    final actions = ref.read(opportunityActionsProvider);
    try {
      final pick = await pickOpportunityStage(context, ref, opportunity);
      if (pick == null) return;
      await actions.moveStage(
        opportunity,
        pick.stage.code,
        lostReason: pick.lostReason,
      );
      showOmniToast(
        null,
        'Đã chuyển sang "${pick.stage.label}".',
        messenger: messenger,
      );
    } on AppException catch (error) {
      showOmniToast(null, error.message, messenger: messenger);
    }
  }
}
