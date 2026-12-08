import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/feedback_models.dart';

/// Tông trạng thái (artifact Góp ý app: xám · xanh · hổ phách · lục).
OmniTone feedbackStatusTone(String status) => switch (status) {
  FeedbackStatus.dangLam => OmniTone.info,
  FeedbackStatus.daSua => OmniTone.warning,
  FeedbackStatus.daKiemTra => OmniTone.success,
  _ => OmniTone.neutral,
};

class FeedbackStatusLabel extends StatelessWidget {
  const FeedbackStatusLabel({super.key, required this.status, this.label});

  final String status;
  final String? label;

  @override
  Widget build(BuildContext context) => OmniStatusLabel(
    label: label ?? FeedbackStatus.labelOf(status),
    tone: feedbackStatusTone(status),
  );
}

/// Ưu tiên: chỉ "Gấp" mang màu (cần chú ý); mức khác xám.
class FeedbackPriorityLabel extends StatelessWidget {
  const FeedbackPriorityLabel({
    super.key,
    required this.priority,
    required this.label,
  });

  final String priority;
  final String label;

  @override
  Widget build(BuildContext context) => OmniStatusLabel(
    label: label,
    tone: priority == FeedbackPriority.gap ? OmniTone.danger : OmniTone.neutral,
  );
}

/// Nhãn "Agent" / "Agent · PR #123" (§2.5) — không bấm được nên tông xám.
class FeedbackAgentBadge extends StatelessWidget {
  const FeedbackAgentBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => OmniStatusLabel(
    key: const ValueKey('feedback-agent-badge'),
    label: label,
    icon: LucideIcons.zap,
  );
}

/// "09:58" hôm nay, "08/12" ngày khác (giờ VN).
String feedbackStamp(DateTime? at) {
  if (at == null) return '';
  return Formatters.dayHeader(at) == 'Hôm nay'
      ? Formatters.time(at)
      : Formatters.dayMonth(at);
}

/// Tiến độ bốn bước (artifact `.hst`): chấm đặc + ✓ đã xong, vòng xanh bước
/// hiện tại, vòng xám bước chưa tới; dưới chấm là tên bước và giờ.
class FeedbackTimeline extends StatelessWidget {
  const FeedbackTimeline({super.key, required this.steps});

  final List<FeedbackStep> steps;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = OmniColors.primaryFillOf(context);
    final line = OmniColors.controlBorderOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OmniSpacing.sm,
        vertical: OmniSpacing.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, s) in steps.indexed)
            Expanded(
              child: Semantics(
                label:
                    '${s.label}: ${s.done
                        ? 'đã xong'
                        : s.current
                        ? 'đang ở bước này'
                        : 'chưa tới'}',
                excludeSemantics: true,
                child: Column(
                  key: ValueKey('feedback-step-${s.status}'),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: i == 0
                              ? const SizedBox.shrink()
                              : Container(height: 2, color: line),
                        ),
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: s.done ? fill : scheme.surface,
                            border: Border.all(
                              color: s.done || s.current ? fill : line,
                              width: 2,
                            ),
                          ),
                          child: s.done
                              ? Icon(
                                  LucideIcons.check,
                                  size: 13,
                                  color: OmniColors.primaryForeground,
                                )
                              : null,
                        ),
                        Expanded(
                          child: i == steps.length - 1
                              ? const SizedBox.shrink()
                              : Container(height: 2, color: line),
                        ),
                      ],
                    ),
                    const SizedBox(height: OmniSpacing.xs),
                    Text(
                      s.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: OmniType.caption.copyWith(
                        fontWeight: s.current
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: s.done || s.current
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    if (s.at != null)
                      Text(
                        feedbackStamp(s.at),
                        style: OmniType.micro.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Một mục trao đổi: ô đầu dòng (chữ tắt; trợ lý AI = ô ⚡), tên + nhãn Agent
/// + giờ, lời nhắn. Dòng đổi trạng thái ghi "Chuyển sang `bước`".
class FeedbackCommentRow extends StatelessWidget {
  const FeedbackCommentRow({super.key, required this.comment});

  final FeedbackComment comment;

  @override
  Widget build(BuildContext context) {
    final c = comment;
    final scheme = Theme.of(context).colorScheme;
    final name = c.author?.name ?? (c.byAgent ? 'Trợ lý AI' : 'Hệ thống');
    final badge = c.agentBadge;
    final body = c.body?.trim() ?? '';
    final statusLine = c.isStatus && c.toStatus != null
        ? 'Chuyển sang ${FeedbackStatus.labelOf(c.toStatus!)}'
        : null;
    return Padding(
      key: ValueKey('feedback-comment-${c.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: OmniSpacing.lg,
        vertical: OmniSpacing.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (c.byAgent)
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.surfaceContainerHighest,
              ),
              child: Icon(LucideIcons.zap, size: 16, color: scheme.onSurface),
            )
          else
            OmniAvatar(name: name, size: 32),
          const SizedBox(width: OmniSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: OmniSpacing.sm,
                  runSpacing: OmniSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      name,
                      style: OmniType.bodyStrong.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                    ?(badge == null ? null : FeedbackAgentBadge(label: badge)),
                    Text(
                      feedbackStamp(c.createdAt),
                      style: OmniType.caption.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                if (statusLine != null) ...[
                  const SizedBox(height: OmniSpacing.xxs),
                  Text(
                    statusLine,
                    style: OmniType.caption.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (body.isNotEmpty) ...[
                  const SizedBox(height: OmniSpacing.xxs),
                  Text(
                    body,
                    style: OmniType.rowBody.copyWith(color: scheme.onSurface),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ảnh thu nhỏ 64 bo 10 (ảnh đính kèm của góp ý); chạm mở trình xem.
class FeedbackThumb extends StatelessWidget {
  const FeedbackThumb({
    super.key,
    required this.child,
    this.onTap,
    this.semanticsLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticsLabel;

  static const double size = 64;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: onTap != null,
      label: semanticsLabel,
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: size,
            height: size,
            color: scheme.surfaceContainerHighest,
            child: child,
          ),
        ),
      ),
    );
  }
}
