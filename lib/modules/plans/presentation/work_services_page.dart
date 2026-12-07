import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/work_services_providers.dart';
import '../domain/work_services.dart';
import '../routes.dart';
import 'widgets/ep_sheets.dart' show epPushSub;

/// Màn "Phiếu dịch vụ" (artifact viec-dv, duyệt 07/12/2026; web
/// `/work/services` `ServicesPage`): ô tìm (khách, mã phiếu — API `q`) · bốn
/// ô số (Đang mở, Xong tháng này, Doanh thu dịch vụ tháng này, Chưa thu tiền)
/// · phân đoạn Đang mở / Đã xong / Tất cả · phiếu chưa thu tiền lên đầu, còn
/// lại theo ngày hẹn · 50 phiếu mỗi trang, "Xem thêm". Chạm phiếu → Phiếu
/// (sửa, thu tiền, xoá); nút + (`work.services`) → Phiếu mới.
class WorkServicesPage extends ConsumerStatefulWidget {
  const WorkServicesPage({super.key});

  @override
  ConsumerState<WorkServicesPage> createState() => _WorkServicesPageState();
}

class _WorkServicesPageState extends ConsumerState<WorkServicesPage> {
  ServiceTab _tab = ServiceTab.open;
  String _q = '';
  int _pages = 1;

  ServiceQuery _key(int page) => (tab: _tab, q: _q, page: page);

  @override
  Widget build(BuildContext context) {
    final first = ref.watch(servicePageProvider(_key(1)));
    // Trang đã tải: ghép 1..n; trang đang tải thì dừng ở trang trước nó.
    ServicePage? merged = first.valueOrNull;
    var loadingMore = false;
    for (var p = 2; p <= _pages && merged != null; p++) {
      final next = ref.watch(servicePageProvider(_key(p)));
      if (next.valueOrNull == null) {
        loadingMore = true;
        break;
      }
      merged = merged.append(next.valueOrNull!);
    }
    final data = merged;
    final can = data?.can ?? const ServiceCan();
    final s = data?.stats;
    final today = ref.watch(workTodayProvider);
    final bottom = OmniFabLayer.listBottom(context, hasFab: can.write);
    final scheme = Theme.of(context).colorScheme;

    final body = RefreshIndicator.adaptive(
      onRefresh: () async {
        setState(() => _pages = 1);
        ref.invalidate(servicePageProvider);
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
            sliver: SliverToBoxAdapter(
              child: OmniStatGrid(
                key: const ValueKey('svc-tiles'),
                stats: [
                  OmniGridStat(
                    label: 'Đang mở',
                    value: s == null ? '—' : '${s.open}',
                  ),
                  OmniGridStat(
                    label: 'Xong tháng này',
                    value: s == null ? '—' : '${s.doneMonth}',
                    tone: OmniTone.success,
                  ),
                  OmniGridStat(
                    key: const ValueKey('svc-tile-revenue'),
                    label: 'Doanh thu dịch vụ tháng này',
                    value: s == null ? '—' : Formatters.vnd(s.revenueMonth),
                  ),
                  OmniGridStat(
                    key: const ValueKey('svc-tile-unpaid'),
                    label: 'Chưa thu tiền',
                    value: s == null ? '—' : Formatters.vnd(s.unpaidAmount),
                    tone: (s?.unpaid ?? 0) > 0
                        ? OmniTone.warning
                        : OmniTone.neutral,
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.md,
              OmniSpacing.lg,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: OmniSegmented(
                key: const ValueKey('svc-tabs'),
                labels: [for (final t in ServiceTab.values) t.label],
                counts: s == null
                    ? null
                    : [for (final t in ServiceTab.values) s.countOf(t)],
                index: _tab.index,
                onChanged: (i) => setState(() {
                  _tab = ServiceTab.values[i];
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
                  onRetry: () => ref.invalidate(servicePageProvider),
                ),
              ),
            ],
            _ when data != null => _rows(
              context,
              data,
              today,
              bottom,
              loadingMore,
              scheme,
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
      appBar: OmniAppBar(
        title: 'Phiếu dịch vụ',
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('svc-search'),
          hint: 'Tìm khách, mã phiếu',
          onChanged: (v) => setState(() {
            _q = v.trim();
            _pages = 1;
          }),
        ),
      ),
      body: OmniFabLayer(
        fab: can.write
            ? OmniLiquidFab(
                key: const ValueKey('svc-create'),
                tooltip: 'Tạo phiếu',
                onPressed: (_) =>
                    epPushSub(context, PlanRoutes.serviceCreatePath),
              )
            : null,
        body: body,
      ),
    );
  }

  List<Widget> _rows(
    BuildContext context,
    ServicePage data,
    String today,
    double bottom,
    bool loadingMore,
    ColorScheme scheme,
  ) {
    if (data.rows.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _q.isEmpty
              ? const OmniEmptyState(
                  icon: LucideIcons.wrench,
                  title: 'Không có phiếu nào',
                )
              : const OmniEmptyState.filtered(
                  title: 'Không có phiếu nào',
                  actionLabel: null,
                ),
        ),
      ];
    }
    final groups = groupServices(data.rows, today);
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
              key: ValueKey('svc-group-${g.key}'),
              title: g.title,
              trailing: g.sum == null
                  ? null
                  : Text(
                      Formatters.vnd(g.sum),
                      style: OmniType.money.copyWith(
                        color: OmniColors.warningTextOf(context),
                      ),
                    ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
          sliver: OmniSliverGroup(
            dividerIndent: 54,
            itemCount: g.rows.length,
            itemBuilder: (context, i) => _row(context, g.rows[i], scheme),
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
                    key: const ValueKey('svc-more'),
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

  Widget _row(BuildContext context, ServiceTicket t, ColorScheme scheme) {
    final sub = [
      if (t.code.isNotEmpty) t.code,
      ?t.time,
      t.kind.label,
      if (t.instrument != null) t.instrument!,
      if (t.assigneeName != null) t.assigneeName!,
    ].join(' · ');
    final status = serviceRowStatus(t);
    final tone = t.unpaid
        ? OmniTone.warning
        : t.paid != null
        ? OmniTone.success
        : switch (t.status) {
            ServiceStatus.fresh => OmniTone.neutral,
            ServiceStatus.scheduled => OmniTone.info,
            ServiceStatus.inProgress => OmniTone.warning,
            ServiceStatus.done => OmniTone.success,
            ServiceStatus.cancelled => OmniTone.neutral,
          };
    return OmniGroupRow(
      key: ValueKey('svc-${t.id}'),
      icon: LucideIcons.wrench,
      title: t.customer,
      subtitle: sub,
      chevron: false,
      semanticsLabel: [
        t.customer,
        status,
        sub,
        if (t.fee > 0) Formatters.vnd(t.fee),
      ].join(', '),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (t.fee > 0) ...[
            Text(
              Formatters.vnd(t.fee),
              style: OmniType.money.copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: OmniSpacing.xs),
          ],
          OmniBadge(label: status, tone: tone),
        ],
      ),
      onTap: () => epPushSub(context, t.id),
    );
  }
}
