import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';

/// Doanh thu 6 tháng (Tổng quan bán hàng): cột tháng đang chọn đậm, số của
/// tháng đó ở đầu khối, đủ chữ số. Chạm cột để xem tháng khác — mặc định
/// tháng cuối (tháng đang xem).
class SalesMonthBars extends StatefulWidget {
  const SalesMonthBars({super.key, required this.title, required this.series});

  final String title;

  /// `month` = `yyyy-MM`, cũ trước.
  final List<({String month, int revenue})> series;

  @override
  State<SalesMonthBars> createState() => _SalesMonthBarsState();
}

class _SalesMonthBarsState extends State<SalesMonthBars> {
  int? _picked;

  @override
  void didUpdateWidget(SalesMonthBars old) {
    super.didUpdateWidget(old);
    if (old.series.length != widget.series.length ||
        (old.series.lastOrNull?.month != widget.series.lastOrNull?.month)) {
      _picked = null;
    }
  }

  static (int, int) _ym(String m) {
    final p = m.split('-');
    return (int.tryParse(p.first) ?? 0, int.tryParse(p.last) ?? 0);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.series;
    if (s.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final i = (_picked ?? s.length - 1).clamp(0, s.length - 1);
    final top = math.max(1, s.map((e) => e.revenue).fold(0, math.max));
    final (y, m) = _ym(s[i].month);

    return OmniGroupSection(
      title: widget.title,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  // Nhãn co lại (xuống dòng) khi chữ to; số tiền luôn đủ.
                  Expanded(
                    child: Text(
                      'Tháng $m/$y',
                      style: OmniType.caption.copyWith(color: muted),
                    ),
                  ),
                  const SizedBox(width: OmniSpacing.sm),
                  Text(
                    Formatters.money(s[i].revenue, trueMinus: true),
                    key: const ValueKey('sales-bars-value'),
                    style: OmniType.caption.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w600,
                      fontFeatures: OmniType.tabular,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 120,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (j, e) in s.indexed)
                      Expanded(
                        child: _Bar(
                          key: ValueKey('sales-bar-$j'),
                          label: 'T${_ym(e.month).$2}',
                          fraction: math.max(0, e.revenue) / top,
                          on: j == i,
                          semantics:
                              'Tháng ${_ym(e.month).$2}: '
                              '${Formatters.money(e.revenue, trueMinus: true)}',
                          onTap: () => setState(() => _picked = j),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    super.key,
    required this.label,
    required this.fraction,
    required this.on,
    required this.semantics,
    required this.onTap,
  });

  final String label;
  final double fraction;
  final bool on;
  final String semantics;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      label: semantics,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: OmniRadius.mdAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: FractionallySizedBox(
                  heightFactor: math.max(.04, fraction),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 30),
                    decoration: BoxDecoration(
                      color: on
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant.withValues(alpha: .3),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                        bottom: Radius.circular(3),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: OmniType.caption.copyWith(
                  color: on ? scheme.onSurface : scheme.onSurfaceVariant,
                  fontWeight: on ? FontWeight.w600 : null,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
