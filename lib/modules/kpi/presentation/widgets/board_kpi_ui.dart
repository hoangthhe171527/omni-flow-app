import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/kpi_providers.dart';
import '../../domain/board_kpi.dart';
import '../../domain/kpi_format.dart';
import 'kpi_ui.dart';

/// Thanh KPI tháng của một bảng việc + sheet "KPI tháng" chỉ xem.
/// Giao / sửa KPI chỉ nằm ở Cài đặt xưởng (`WorkSettingsPage`).

/// Một giai đoạn của bảng (giữ export cho tương thích chữ ký cũ).
typedef BoardKpiStage = ({String id, String name});

String _num(double v) => KpiFormat.number(v);
String _unitText(double v, BoardUnit u) => '${_num(v)} ${u.short}';

/// Thanh KPI tháng ở đầu bảng: "34 / 60 điểm", vạch mốc, "còn 6 · mốc 40".
/// Chạm → [onOpen]. Chưa giao KPI hoặc công ty tắt KPI / API cũ: không vẽ gì.
class BoardKpiBar extends ConsumerWidget {
  const BoardKpiBar({
    super.key,
    required this.projectId,
    required this.onOpen,
    this.onCover = false,
  });

  final String projectId;

  /// Mở sheet KPI tháng (chỉ xem).
  final VoidCallback onOpen;

  /// Nằm trên ảnh bìa (chữ trắng, nền trắng mờ).
  final bool onCover;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(boardKpiOnProvider) || projectId.isEmpty) {
      return const SizedBox.shrink();
    }
    final month = ref.watch(kpiThisMonthProvider);
    final q = ref.watch(boardKpiProvider((projectId: projectId, month: month)));
    final scheme = Theme.of(context).colorScheme;
    final ink = onCover ? Colors.white : scheme.onSurface;
    final fill = onCover
        ? Colors.white.withValues(alpha: .12)
        : scheme.surfaceContainerHighest;

    Widget shell({required Widget child, VoidCallback? onTap, String? label}) =>
        Semantics(
          button: onTap != null,
          label: label,
          excludeSemantics: label != null,
          child: Material(
            color: fill,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const Key('board-kpi-bar'),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                  child: child,
                ),
              ),
            ),
          ),
        );

    final k = q.valueOrNull;
    if (k == null) {
      if (q.hasError) {
        return shell(
          onTap: () => ref.invalidate(boardKpiProvider),
          label: 'KPI tháng chưa tải được. Thử lại',
          child: Row(
            children: [
              Icon(LucideIcons.refreshCw, size: 16, color: ink),
              const SizedBox(width: 8),
              Text(
                'KPI · thử lại',
                style: OmniType.bodySm.copyWith(color: ink),
              ),
            ],
          ),
        );
      }
      // Đang tải: giữ chỗ đúng cỡ để hàng chip không nhảy.
      return q.isLoading
          ? shell(child: const SizedBox(height: 32))
          : const SizedBox.shrink();
    }
    if (!k.assigned) return const SizedBox.shrink();

    final next = k.nextTier;
    final nextText = next == null
        ? (k.tiers.isEmpty ? null : 'Đã đạt mốc cuối')
        : 'còn ${_num(next.need)} · mốc ${_num(next.at)}';
    final label =
        'KPI ${KpiFormat.monthLabel(k.period).toLowerCase()}: '
        '${_num(k.achieved)} trên ${_unitText(k.target, k.unit)}'
        '${next == null ? '' : ', còn ${_unitText(next.need, k.unit)} tới mốc ${_num(next.at)}'}'
        '. Mở KPI tháng';
    final tabular = OmniType.tabular;
    return shell(
      onTap: onOpen,
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                _num(k.achieved),
                style: OmniType.body.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabular,
                ),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '/ ${_unitText(k.target, k.unit)}',
                  key: const Key('board-kpi-of'),
                  maxLines: 1,
                  style: OmniType.bodySm.copyWith(
                    color: ink,
                    fontFeatures: tabular,
                  ),
                ),
              ),
              const Spacer(),
              if (nextText != null)
                Text(
                  nextText,
                  key: const Key('board-kpi-next'),
                  maxLines: 1,
                  style: OmniType.caption.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                    fontFeatures: tabular,
                  ),
                ),
              // Dấu bấm được: mở KPI tháng.
              Icon(LucideIcons.chevronRight, size: 16, color: ink),
            ],
          ),
          const SizedBox(height: 6),
          _Track(kpi: k, onCover: onCover),
        ],
      ),
    );
  }
}

/// Rãnh mảnh + phần đã đạt + vạch mốc. Thang = mục tiêu (hoặc mốc cuối nếu
/// mốc vượt mục tiêu).
class _Track extends StatelessWidget {
  const _Track({required this.kpi, required this.onCover});

  final BoardKpi kpi;
  final bool onCover;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tops = [kpi.target, for (final t in kpi.tiers) t.at];
    final scale = tops.fold<double>(0, (a, b) => b > a ? b : a);
    double at(double v) => scale <= 0 ? 0 : (v / scale).clamp(0.0, 1.0);
    return ExcludeSemantics(
      child: SizedBox(
        height: 8,
        child: CustomPaint(
          painter: _TrackPainter(
            fill: at(kpi.achieved),
            ticks: [
              for (final t in kpi.tiers)
                if (at(t.at) < 1) at(t.at),
            ],
            track: onCover
                ? Colors.white.withValues(alpha: .25)
                : OmniColors.trackOf(context),
            ink: onCover ? Colors.white : scheme.onSurface,
            tick: onCover
                ? Colors.black.withValues(alpha: .35)
                : scheme.surface,
          ),
        ),
      ),
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.fill,
    required this.ticks,
    required this.track,
    required this.ink,
    required this.tick,
  });

  final double fill;
  final List<double> ticks;
  final Color track;
  final Color ink;
  final Color tick;

  @override
  void paint(Canvas canvas, Size size) {
    const h = 6.0;
    final top = (size.height - h) / 2;
    const r = Radius.circular(h / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, top, size.width, h), r),
      Paint()..color = track,
    );
    if (fill > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, top, size.width * fill, h), r),
        Paint()..color = ink,
      );
    }
    final p = Paint()
      ..color = tick
      ..strokeWidth = 2;
    for (final t in ticks) {
      final x = size.width * t;
      canvas.drawLine(Offset(x, top), Offset(x, top + h), p);
    }
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.fill != fill ||
      old.ink != ink ||
      old.track != track ||
      old.tick != tick ||
      old.ticks.length != ticks.length;
}

/// Mở sheet KPI tháng của bảng [projectId] (chỉ xem).
Future<void> showBoardKpiSheet(
  BuildContext context, {
  required String projectId,
  required String boardName,
}) => showOmniSheet<void>(
  context: context,
  expand: true,
  builder: (_) => BoardKpiSheet(projectId: projectId, boardName: boardName),
);

/// Sheet KPI tháng (chỉ xem). Giao / sửa KPI chỉ ở Cài đặt xưởng.
class BoardKpiSheet extends ConsumerStatefulWidget {
  const BoardKpiSheet({
    super.key,
    required this.projectId,
    required this.boardName,
  });

  final String projectId;
  final String boardName;

  @override
  ConsumerState<BoardKpiSheet> createState() => _BoardKpiSheetState();
}

class _BoardKpiSheetState extends ConsumerState<BoardKpiSheet> {
  late String _month = ref.read(kpiThisMonthProvider);

  @override
  Widget build(BuildContext context) {
    final key = (projectId: widget.projectId, month: _month);
    final q = ref.watch(boardKpiProvider(key));
    final k = q.valueOrNull;
    final thisMonth = ref.watch(kpiThisMonthProvider);
    final maxMonth = KpiFormat.shift(thisMonth, 1);
    return OmniSheetBody(
      fill: true,
      header: OmniSheetHeader(title: widget.boardName, closeLabel: 'Đóng'),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: OmniPeriodBar(
            label: 'KPI · ${KpiFormat.monthShort(_month)}',
            badge: k != null && k.closed ? kpiPeriodBadge(closed: true) : null,
            prevTooltip: 'Tháng trước',
            nextTooltip: 'Tháng sau',
            prevKey: const ValueKey('board-kpi-prev'),
            nextKey: const ValueKey('board-kpi-next-month'),
            onPrev: () => setState(() => _month = KpiFormat.shift(_month, -1)),
            onNext: _month.compareTo(maxMonth) >= 0
                ? null
                : () => setState(() => _month = KpiFormat.shift(_month, 1)),
          ),
        ),
        if (k != null)
          _MonthFace(kpi: k)
        else if (q.hasError)
          Padding(
            padding: const EdgeInsets.all(OmniSpacing.lg),
            child: OmniErrorView(
              error: q.error!,
              onRetry: () => ref.invalidate(boardKpiProvider(key)),
            ),
          )
        else
          const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: OmniSkeletonList(inline: true, count: 4, height: 52),
          ),
      ],
    );
  }
}

/// Mặt KPI tháng: số đạt, mốc, thưởng đội, phần tạm của mình.
class _MonthFace extends StatelessWidget {
  const _MonthFace({required this.kpi});

  final BoardKpi kpi;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final k = kpi;
    if (!k.assigned) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
        child: Text(
          'Chưa giao KPI tháng này cho bảng.',
          key: const Key('board-kpi-none'),
          textAlign: TextAlign.center,
          style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
        ),
      );
    }
    final reached = k.tier?.at ?? -1;
    final money = <(String, String, Key)>[
      if (k.gross != null)
        ('Thưởng đội', KpiFormat.money(k.gross!), const Key('board-kpi-gross')),
      if (k.deducted != null && k.deducted! > 0)
        (
          'Trừ chất lượng',
          '−${KpiFormat.money(k.deducted!)}',
          const Key('board-kpi-deducted'),
        ),
      if (k.mine != null)
        ('Phần của tôi', KpiFormat.money(k.mine!), const Key('board-kpi-mine')),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: _num(k.achieved),
                  style: OmniType.largeTitle.copyWith(
                    color: scheme.onSurface,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
                TextSpan(
                  text: ' / ${_unitText(k.target, k.unit)}',
                  style: OmniType.body.copyWith(fontFeatures: OmniType.tabular),
                ),
                if (k.teamName != null)
                  TextSpan(
                    text: ' · ${k.teamName}',
                    style: OmniType.body.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            key: const Key('board-kpi-hero'),
          ),
        ),
        if (k.tiers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: KpiTierBar(
              value: k.achieved,
              tiers: [for (final t in k.tiers) t.at],
            ),
          ),
        if (k.tiers.isNotEmpty) ...[
          const OmniFilterGroupLabel(
            title: 'Mốc thưởng',
            padding: EdgeInsets.fromLTRB(18, 16, 18, 8),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OmniGroupSection(
              children: [
                for (final t in k.tiers)
                  OmniGroupRow(
                    key: Key('board-kpi-tier-${_num(t.at)}'),
                    leading: _TierMark(done: t.at <= reached),
                    title: 'Đạt ${_unitText(t.at, k.unit)}',
                    subtitle: k.nextTier != null && k.nextTier!.at == t.at
                        ? 'còn ${_unitText(k.nextTier!.need, k.unit)}'
                        : null,
                    value: KpiFormat.money(t.amount),
                    chevron: false,
                  ),
              ],
            ),
          ),
        ],
        if (money.isNotEmpty) ...[
          const OmniFilterGroupLabel(
            title: 'Tháng này · tạm tính',
            padding: EdgeInsets.fromLTRB(18, 20, 18, 8),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OmniGroupSection(
              children: [
                for (final (label, value, key) in money)
                  OmniGroupRow(
                    key: key,
                    title: label,
                    value: value,
                    chevron: false,
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}

/// Ô đầu dòng của mốc: ✓ khi đã đạt, vòng rỗng khi chưa.
class _TierMark extends StatelessWidget {
  const _TierMark({required this.done});

  final bool done;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? scheme.onSurface : null,
        border: done ? null : Border.all(color: scheme.outline, width: 1.5),
      ),
      child: done
          ? Icon(LucideIcons.check, size: 14, color: scheme.surface)
          : null,
    );
  }
}
