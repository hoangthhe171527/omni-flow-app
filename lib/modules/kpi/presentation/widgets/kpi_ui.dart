import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/nav/shell_bar_inset.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/kpi_format.dart';
import '../../domain/kpi_models.dart';

/// Khung dùng chung của các màn KPI (artifact K0 `kpi-app.html`): vòng %,
/// thanh mảnh có vạch chỉ tiêu, dòng mục tiêu, nhãn kỳ, các trạng thái.
/// Ít màu: mực cho tiến độ, xanh chỉ để bấm, đỏ chỉ cho phạt, xanh lá chỉ khi
/// vượt (kèm ▲).

/// Đệm danh sách của màn KPI (không có nút +).
EdgeInsets kpiListPadding(BuildContext context, double top, {double? bottom}) =>
    EdgeInsets.fromLTRB(
      OmniSpacing.lg,
      top + OmniSpacing.sm,
      OmniSpacing.lg,
      bottom ?? ShellBarInset.coveredBottom(context) + OmniSpacing.xxl,
    );

/// Vị trí vạch chỉ tiêu trên thanh: 100% nằm ở 4/5 thanh, phần vượt (tới
/// 125%) vẫn thấy được.
const double kpiTargetMark = .8;

/// Phần thanh đã tô cho [pct] % hoàn thành.
double kpiBarFill(double pct) => (pct / 100 * kpiTargetMark).clamp(0.0, 1.0);

/// Nhãn kỳ: "Tạm tính" tới khi chốt, "Đã chốt" có khoá, "Chưa giao".
Widget kpiPeriodBadge({required bool closed, bool empty = false, String? at}) {
  if (empty) return const OmniStatusLabel(label: 'Chưa giao');
  if (closed) {
    return OmniStatusLabel(
      label: at == null ? 'Đã chốt' : 'Đã chốt $at',
      icon: LucideIcons.lock,
    );
  }
  return const OmniStatusLabel(label: 'Tạm tính');
}

/// Thanh chọn tháng: tên kỳ + nhãn trạng thái, ‹ › (không đi tới tương lai).
class KpiMonthBar extends StatelessWidget {
  const KpiMonthBar({
    super.key,
    required this.period,
    required this.thisMonth,
    required this.onChanged,
    this.badge,
  });

  final String period;
  final String thisMonth;
  final ValueChanged<String> onChanged;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final atNow = period.compareTo(thisMonth) >= 0;
    return OmniPeriodBar(
      label: KpiFormat.monthLabel(period),
      badge: badge,
      prevTooltip: 'Tháng trước',
      nextTooltip: 'Tháng sau',
      prevKey: const ValueKey('kpi-month-prev'),
      nextKey: const ValueKey('kpi-month-next'),
      onPrev: () => onChanged(KpiFormat.shift(period, -1)),
      // Không đi tới tương lai: tháng chưa tới luôn trống.
      onNext: atNow ? null : () => onChanged(KpiFormat.shift(period, 1)),
    );
  }
}

/// Vòng % hoàn thành tổng — số là nhân vật chính, mực trên rãnh xám.
class KpiRing extends StatelessWidget {
  const KpiRing({
    super.key,
    required this.percent,
    this.size = 104,
    this.caption = 'hoàn thành',
  });

  final double percent;
  final double size;

  /// Dòng nhỏ dưới số; null với vòng nhỏ (thẻ trang chủ).
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final big = size >= 96;
    final number = (big ? OmniType.largeTitle : OmniType.bodyStrong).copyWith(
      fontWeight: FontWeight.w700,
      height: 1.1,
      color: scheme.onSurface,
      fontFeatures: OmniType.tabular,
    );
    return Semantics(
      label: 'Hoàn thành ${KpiFormat.pct(percent)}',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RingPainter(
            track: OmniColors.trackOf(context),
            arc: scheme.onSurface,
            fraction: (percent / 100).clamp(0.0, 1.0),
            stroke: big ? 8 : 5,
          ),
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(big ? OmniSpacing.md : OmniSpacing.xs),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(KpiFormat.pct(percent), style: number),
                    if (caption != null && big)
                      Text(
                        caption!,
                        style: OmniType.micro.copyWith(
                          fontWeight: FontWeight.w400,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.track,
    required this.arc,
    required this.fraction,
    required this.stroke,
  });

  final Color track;
  final Color arc;
  final double fraction;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    if (fraction <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * fraction,
      false,
      base
        ..color = arc
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.arc != arc || old.track != track;
}

/// Thanh mảnh có vạch chỉ tiêu ([kpiTargetMark]).
class KpiBar extends StatelessWidget {
  const KpiBar({super.key, required this.pct, this.thin = false});

  final double pct;
  final bool thin;

  @override
  Widget build(BuildContext context) {
    final h = thin ? 4.0 : 6.0;
    return ExcludeSemantics(
      child: SizedBox(
        height: h + 6,
        width: double.infinity,
        child: CustomPaint(
          painter: _BarPainter(
            fill: kpiBarFill(pct),
            ticks: const [kpiTargetMark],
            height: h,
            track: OmniColors.trackOf(context),
            ink: Theme.of(context).colorScheme.onSurface,
            tick: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.fill,
    required this.ticks,
    required this.height,
    required this.track,
    required this.ink,
    required this.tick,
  });

  final double fill;
  final List<double> ticks;
  final double height;
  final Color track;
  final Color ink;
  final Color tick;

  @override
  void paint(Canvas canvas, Size size) {
    final top = (size.height - height) / 2;
    final r = Radius.circular(height / 2);
    final bar = Rect.fromLTWH(0, top, size.width, height);
    canvas.drawRRect(RRect.fromRectAndRadius(bar, r), Paint()..color = track);
    if (fill > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, size.width * fill, height),
          r,
        ),
        Paint()..color = ink,
      );
    }
    final p = Paint()
      ..color = tick
      ..strokeWidth = 1.5;
    for (final t in ticks) {
      final x = size.width * t;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.fill != fill ||
      old.ink != ink ||
      old.track != track ||
      old.ticks.length != ticks.length;
}

/// Thanh mốc thưởng của đội: vạch + số ở từng mốc (artifact `.k-tier`).
/// Thang = mốc cuối × 1,2 để mốc cuối không dính mép.
class KpiTierBar extends StatelessWidget {
  const KpiTierBar({super.key, required this.value, required this.tiers});

  final double value;
  final List<double> tiers;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scale = (tiers.isEmpty ? value : tiers.last) * 1.2;
    double at(double v) => scale <= 0 ? 0 : (v / scale).clamp(0.0, 1.0);
    final label = OmniType.micro.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: OmniType.tabular,
    );
    return Semantics(
      label:
          'Mốc ${tiers.map(KpiFormat.number).join(', ')}; '
          'đang ${KpiFormat.number(value)}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 14,
            child: CustomPaint(
              painter: _BarPainter(
                fill: at(value),
                ticks: [for (final t in tiers) at(t)],
                height: 6,
                track: OmniColors.trackOf(context),
                ink: scheme.onSurface,
                tick: scheme.onSurfaceVariant,
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, box) => SizedBox(
              height: OmniSpacing.xl,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final t in tiers)
                    Positioned(
                      left: box.maxWidth * at(t) - OmniSpacing.xxl,
                      width: OmniSpacing.xxl * 2,
                      top: OmniSpacing.xxs,
                      child: Text(
                        KpiFormat.number(t),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        style: label,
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

/// `92%` — vượt chỉ tiêu thì tam giác + `109%` xanh lá (màu không bao giờ đứng một
/// mình: có ▲).
class KpiPctText extends StatelessWidget {
  const KpiPctText(this.pct, {super.key});

  final double pct;

  @override
  Widget build(BuildContext context) {
    final over = pct >= 100;
    final color = over
        ? OmniColors.successTextOf(context)
        : Theme.of(context).colorScheme.onSurface;
    final text = Text(
      KpiFormat.pct(pct),
      style: OmniType.bodyStrong.copyWith(
        color: color,
        fontFeatures: OmniType.tabular,
      ),
    );
    if (!over) return text;
    // ▲ bằng icon (Be Vietnam Pro không có glyph U+25B2).
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.triangle, size: OmniIconSize.xs, color: color),
        const SizedBox(width: OmniSpacing.xxs),
        text,
      ],
    );
  }
}

/// Một mục tiêu: tên (+ trọng số), %, thanh có vạch, đã đạt / chỉ tiêu.
/// Chạm → bằng chứng.
class KpiGoalTile extends StatelessWidget {
  const KpiGoalTile({
    super.key,
    required this.goal,
    required this.metric,
    this.label,
    this.showWeight = false,
    this.onTap,
  });

  final KpiGoal goal;
  final KpiMetric metric;

  /// Tên hiện ra (mặc định tên chỉ số).
  final String? label;
  final bool showWeight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = label ?? metric.label;
    final muted = OmniType.caption.copyWith(color: scheme.onSurfaceVariant);
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.md,
        OmniSpacing.md,
        OmniSpacing.md,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: name,
                          children: [
                            if (showWeight)
                              TextSpan(
                                text: '  ${KpiFormat.number(goal.weight)}%',
                                style: muted,
                              ),
                          ],
                        ),
                        style: OmniType.listTitle.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: OmniSpacing.sm),
                    KpiPctText(goal.pct),
                  ],
                ),
                const SizedBox(height: OmniSpacing.xs),
                KpiBar(pct: goal.pct),
                const SizedBox(height: OmniSpacing.xs),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: OmniSpacing.sm,
                  children: [
                    Text(
                      KpiFormat.withNoun(goal.value, metric),
                      style: OmniType.caption.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                        fontFeatures: OmniType.tabular,
                      ),
                    ),
                    Text(
                      '/ ${KpiFormat.withNoun(goal.target, metric)}',
                      style: muted.copyWith(fontFeatures: OmniType.tabular),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: OmniSpacing.xs),
            Icon(
              LucideIcons.chevronRight,
              size: OmniIconSize.sm,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
    return Semantics(
      button: onTap != null,
      label:
          '$name ${KpiFormat.pct(goal.pct)}'
          '${onTap != null ? ', xem bằng chứng' : ''}',
      excludeSemantics: true,
      child: onTap == null ? body : InkWell(onTap: onTap, child: body),
    );
  }
}

/// Một hàng xếp hạng ẩn danh: hạng · "Thành viên" / "Bạn" · thanh · %.
/// Hàng của tôi nền nhấn nhạt (như hàng `accent` của OmniGroup), chữ đậm.
class KpiRankTile extends StatelessWidget {
  const KpiRankTile({super.key, required this.row});

  final KpiRankRow row;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = OmniType.caption.copyWith(
      fontWeight: row.me ? FontWeight.w700 : FontWeight.w500,
      color: row.me ? scheme.onSurface : scheme.onSurfaceVariant,
      fontFeatures: OmniType.tabular,
    );
    // Tên người khác chỉ khi chỉ tiêu bật `show.rank_names` (API gửi `name`).
    final name = row.me ? 'Bạn' : (row.name ?? 'Thành viên');
    final rank = row.position;
    return Semantics(
      label: 'Hạng $rank, $name, ${KpiFormat.pct(row.score)}',
      excludeSemantics: true,
      child: Container(
        key: row.me ? const ValueKey('kpi-rank-me') : null,
        color: row.me ? scheme.primary.withValues(alpha: .10) : null,
        padding: const EdgeInsets.symmetric(
          horizontal: OmniSpacing.lg,
          vertical: OmniSpacing.sm,
        ),
        child: Row(
          children: [
            SizedBox(
              width: OmniSpacing.xl,
              child: Text('$rank', style: style),
            ),
            Expanded(
              flex: 2,
              child: Text(
                name,
                style: style,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(flex: 3, child: KpiBar(pct: row.score, thin: true)),
            const SizedBox(width: OmniSpacing.sm),
            Text(KpiFormat.pct(row.score), style: style),
          ],
        ),
      ),
    );
  }
}

/// Lỗi 403 → trạng thái "không quyền" (không phải lỗi mạng).
bool kpiIsDenied(Object? error) => error is ForbiddenException;

/// Không quyền: một câu, không nút (quyền do quản lý cấp, không bấm thử lại).
class KpiDeniedState extends StatelessWidget {
  const KpiDeniedState({super.key, required this.title, this.message});

  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) => OmniEmptyState(
    key: const ValueKey('kpi-denied'),
    icon: LucideIcons.lock,
    tone: OmniEmptyTone.neutral,
    title: title,
    message: message ?? 'Nhờ quản lý cấp quyền KPI cho bạn.',
  );
}

/// Lỗi tải: một câu + "Thử lại" (artifact trạng thái "Lỗi").
class KpiErrorState extends StatelessWidget {
  const KpiErrorState({super.key, required this.onRetry, this.title});

  final VoidCallback onRetry;
  final String? title;

  @override
  Widget build(BuildContext context) => OmniEmptyState(
    key: const ValueKey('kpi-error'),
    icon: LucideIcons.wifiOff,
    tone: OmniEmptyTone.neutral,
    title: title ?? 'Không tải được KPI',
    message: 'Kiểm tra mạng rồi thử lại.',
    actionLabel: 'Thử lại',
    onAction: onRetry,
  );
}

/// Khung xương của màn KPI: khối đầu + một nhóm.
class KpiSkeleton extends StatelessWidget {
  const KpiSkeleton({super.key, this.hero = 150});

  final double hero;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Đang tải KPI',
    child: Column(
      key: const ValueKey('kpi-loading'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OmniSkeletonBox(height: hero, radius: OmniRadius.xl),
        const SizedBox(height: OmniSpacing.xxl),
        const OmniSkeletonBox(height: 14, width: 120),
        const SizedBox(height: OmniSpacing.sm),
        const OmniSkeletonBox(height: 160, radius: OmniRadius.xl),
      ],
    ),
  );
}
