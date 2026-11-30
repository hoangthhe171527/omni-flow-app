import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/kpi_providers.dart';
import '../../domain/kpi_format.dart';
import '../../routes.dart';
import 'kpi_ui.dart';

/// Thẻ KPI ở trang chủ (quyết định K0 §8): vòng % + thưởng dự kiến (nhãn
/// "Tạm tính"), chạm mở "KPI của tôi". Không quyền / chưa có chỉ tiêu / lỗi →
/// không vẽ gì (trang chủ không bị một thẻ phụ làm ồn).
class KpiHomeCard extends ConsumerWidget {
  const KpiHomeCard({super.key});

  /// Thẻ có gì để vẽ không — trang chủ dùng để biết còn "trống" hay không.
  static bool visible(WidgetRef ref) {
    if (!ref.watch(kpiAccessProvider).self) return false;
    final my = ref.watch(kpiMyProvider(ref.watch(kpiThisMonthProvider)));
    return my.valueOrNull?.primary != null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(kpiAccessProvider).self) return const SizedBox.shrink();
    final period = ref.watch(kpiThisMonthProvider);
    final my = ref.watch(kpiMyProvider(period)).valueOrNull;
    final lead = my?.primary;
    if (my == null || lead == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final amount = lead.mine?.amount ?? lead.pool;
    final closed = lead.closed;
    final money = KpiFormat.money(amount);
    final title = 'KPI ${KpiFormat.monthWord(period)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: OmniSpacing.md),
      child: OmniGroupSection(
        key: const ValueKey('kpi-home-card'),
        title: title,
        children: [
          Semantics(
            button: true,
            label:
                '$title: hoàn thành ${KpiFormat.pct(lead.score)}, '
                '${closed ? 'thưởng đã chốt' : 'thưởng dự kiến'} $money. '
                'Mở KPI của tôi',
            excludeSemantics: true,
            child: InkWell(
              onTap: () => context.goNamed(KpiRoutes.my),
              child: Padding(
                padding: const EdgeInsets.all(OmniSpacing.md),
                child: Row(
                  children: [
                    KpiRing(percent: lead.score, size: 60, caption: null),
                    const SizedBox(width: OmniSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            closed ? 'Thưởng đã chốt' : 'Thưởng dự kiến',
                            style: OmniType.caption.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          omniMoneyText(
                            money,
                            unitColor: scheme.onSurfaceVariant,
                            style: OmniType.title.copyWith(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                              fontFeatures: OmniType.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: OmniSpacing.sm),
                    kpiPeriodBadge(closed: closed),
                    const SizedBox(width: OmniSpacing.xs),
                    Icon(
                      LucideIcons.chevronRight,
                      size: OmniIconSize.sm,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
