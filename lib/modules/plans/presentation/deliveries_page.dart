import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/work_services_providers.dart';
import '../domain/work_deliveries.dart';
import '../routes.dart';
import 'widgets/ep_sheets.dart' show epPushSub;

/// Màn "Giao hàng và lắp đặt" (artifact viec-giao, duyệt 07/12/2026; web
/// `/work/deliveries` `DeliveriesPage`): dải số (Chưa hẹn xe, Giao hôm nay,
/// Cước xe tháng này) · chip Chờ giao / Đã giao 14 ngày có số · đơn
/// theo ngày có chuyến, rồi "Chưa hẹn" (trễ hẹn khách tô đỏ). Chạm đơn →
/// Chuyến xe; nút xe tải (`work.deliveries.manage`) → Nhà xe thuê ngoài.
class DeliveriesPage extends ConsumerStatefulWidget {
  const DeliveriesPage({super.key});

  @override
  ConsumerState<DeliveriesPage> createState() => _DeliveriesPageState();
}

class _DeliveriesPageState extends ConsumerState<DeliveriesPage> {
  DeliveryTab _tab = DeliveryTab.pending;
  int _pages = 1;

  @override
  Widget build(BuildContext context) {
    final first = ref.watch(deliveryPageProvider((tab: _tab, page: 1)));
    DeliveryPage? merged = first.valueOrNull;
    var loadingMore = false;
    for (var p = 2; p <= _pages && merged != null; p++) {
      final next = ref.watch(deliveryPageProvider((tab: _tab, page: p)));
      if (next.valueOrNull == null) {
        loadingMore = true;
        break;
      }
      merged = merged.append(next.valueOrNull!);
    }
    final data = merged;
    final s = data?.stats;
    final can = data?.can ?? const DeliveryCan();
    final today = ref.watch(workTodayProvider);
    final bottom = OmniFabLayer.listBottom(context, hasFab: false);

    final body = RefreshIndicator.adaptive(
      onRefresh: () async {
        setState(() => _pages = 1);
        ref.invalidate(deliveryPageProvider);
      },
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.md,
              OmniSpacing.lg,
              0,
            ),
            // Đơn chờ giao đã đếm trên chip → dải giữ ba số còn lại (Lọc
            // gọn, duyệt 09/12/2026).
            sliver: SliverToBoxAdapter(
              child: OmniStatStrip(
                key: const ValueKey('dlv-tiles'),
                stats: [
                  OmniGridStat(
                    key: const ValueKey('dlv-tile-unscheduled'),
                    label: 'Chưa hẹn xe',
                    value: s == null ? '—' : '${s.unscheduled}',
                    tone: (s?.unscheduled ?? 0) > 0
                        ? OmniTone.warning
                        : OmniTone.neutral,
                  ),
                  OmniGridStat(
                    label: 'Giao hôm nay',
                    value: s == null ? '—' : '${s.today}',
                  ),
                  OmniGridStat(
                    key: const ValueKey('dlv-tile-fare'),
                    label: 'Cước xe tháng này',
                    value: s == null ? '—' : Formatters.vnd(s.fareMonth),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.only(top: OmniSpacing.sm),
            sliver: SliverToBoxAdapter(
              child: OmniPillFilter(
                key: const ValueKey('dlv-tabs'),
                semanticsLabel: 'Lọc đơn giao',
                // Header sạch (duyệt 09/12/2026): Nhà xe thuê ngoài cuối hàng lọc.
                trailing: can.manage
                    ? IconButton(
                        key: const ValueKey('dlv-carriers'),
                        tooltip: 'Nhà xe thuê ngoài',
                        onPressed: () =>
                            epPushSub(context, PlanRoutes.deliveryCarriersPath),
                        icon: const Icon(LucideIcons.truck),
                      )
                    : null,
                items: [
                  for (final t in DeliveryTab.values)
                    OmniPillFilterItem(
                      t.label,
                      key: ValueKey('dlv-tab-${t.name}'),
                      tally: s?.countOf(t),
                    ),
                ],
                index: _tab.index,
                onChanged: (i) => setState(() {
                  _tab = DeliveryTab.values[i];
                  _pages = 1;
                }),
              ),
            ),
          ),
          ...switch (first) {
            AsyncError(:final error) when data == null => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: OmniErrorView(
                  error: error,
                  onRetry: () => ref.invalidate(deliveryPageProvider),
                ),
              ),
            ],
            _ when data != null => _rows(
              context,
              data,
              today,
              bottom,
              loadingMore,
            ),
            _ => [
              const SliverPadding(
                padding: EdgeInsets.all(OmniSpacing.lg),
                sliver: SliverToBoxAdapter(
                  child: OmniSkeletonList(inline: true, height: 56),
                ),
              ),
            ],
          },
        ],
      ),
    );

    return Scaffold(
      appBar: OmniAppBar(title: 'Giao hàng và lắp đặt'),
      body: body,
    );
  }

  List<Widget> _rows(
    BuildContext context,
    DeliveryPage data,
    String today,
    double bottom,
    bool loadingMore,
  ) {
    if (data.rows.isEmpty) {
      return [
        const SliverFillRemaining(
          hasScrollBody: false,
          child: OmniEmptyState(
            icon: LucideIcons.truck,
            title: 'Không có đơn nào',
          ),
        ),
      ];
    }
    final groups = groupDeliveries(
      data.rows,
      today,
      done: _tab == DeliveryTab.done,
    );
    return [
      for (final g in groups) ...[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.lg,
            OmniSpacing.lg,
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: OmniGroupHeader(
              key: ValueKey('dlv-group-${g.key}'),
              title: g.title,
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
          sliver: OmniSliverGroup(
            dividerIndent: 54,
            itemCount: g.rows.length,
            itemBuilder: (context, i) => _row(context, g.rows[i], today),
          ),
        ),
      ],
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          OmniSpacing.md,
          OmniSpacing.lg,
          bottom,
        ),
        sliver: SliverToBoxAdapter(
          child: data.hasMore || loadingMore
              ? Center(
                  child: TextButton(
                    key: const ValueKey('dlv-more'),
                    onPressed: loadingMore
                        ? null
                        : () => setState(() => _pages++),
                    child: Text(loadingMore ? 'Đang tải…' : 'Xem thêm'),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ),
    ];
  }

  Widget _row(BuildContext context, DeliveryRow r, String today) {
    final sub = deliveryRowSubtitle(r, today, Formatters.vnd);
    final title = [?r.customerName, ?r.codeText].join(' · ');
    return OmniGroupRow(
      key: ValueKey('dlv-${r.rowKey}'),
      icon: LucideIcons.truck,
      title: title.isEmpty ? 'Đơn hàng' : title,
      // Trễ hẹn: dòng phụ đỏ (web tô đỏ ô ngày).
      subtitle: r.overdue || sub.isEmpty ? null : sub,
      error: r.overdue && sub.isNotEmpty ? sub : null,
      chevron: false,
      semanticsLabel: [title, r.status.label, sub].join(', '),
      trailing: OmniBadge(
        label: r.status.label,
        tone: switch (r.status) {
          DeliveryStatus.unscheduled => OmniTone.neutral,
          DeliveryStatus.scheduled => OmniTone.info,
          DeliveryStatus.shipping => OmniTone.warning,
          DeliveryStatus.delivered => OmniTone.success,
          DeliveryStatus.issue => OmniTone.danger,
        },
      ),
      onTap: () => epPushSub(
        context,
        r.orderId,
        query: {if (r.batchNo case final no?) 'dot': '$no'},
      ),
    );
  }
}
