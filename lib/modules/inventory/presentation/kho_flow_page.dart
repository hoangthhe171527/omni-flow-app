import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../orders/routes.dart';
import '../application/kho_moi_providers.dart';
import '../application/kho_report_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_moi_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/kho_report_ui.dart';

/// Luồng hàng (KHO-7, artifact kho-flow; web `reports/flow-page.tsx` +
/// `flow-pipeline.tsx`): năm bước một cây đi qua — Mua hàng → Nhập kho → Tân
/// trang → Bán → Giao hàng — mỗi bước một dòng có số và lối sang màn của bước;
/// rồi "Trong kỳ" (tồn đầu → nguồn vào / đi ra → tồn cuối, theo sổ) và "Theo
/// lô". Viên kỳ + "Kho · Loại" + Cây / Hàng mới. Số đọc từ ô tổng của server:
/// `/kho/reports/flow`, `/kho/units/summary`, `/kho/units/work-summary`.
class KhoFlowPage extends ConsumerStatefulWidget {
  const KhoFlowPage({super.key});

  @override
  ConsumerState<KhoFlowPage> createState() => _KhoFlowPageState();
}

class _KhoFlowPageState extends ConsumerState<KhoFlowPage> {
  KhoReportFilter? _filter;
  bool _pieces = false;

  KhoReportFilter get filter => _filter ??= KhoReportFilter(
    period: KhoPeriod.thisMonth(ref.read(khoTodayProvider)),
  );

  Future<void> _pickFilter(KhoMeta meta) async {
    final r = await showKhoReportFilter(
      context,
      initial: filter,
      today: ref.read(khoTodayProvider),
      meta: meta,
      kinds: khoKindsNow(ref, meta),
    );
    if (r != null && mounted) setState(() => _filter = r);
  }

  void _go(String name) => GoRouter.maybeOf(context)?.pushNamed(name);

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoMoiPermsProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final appBar = khoReportAppBar(
      context,
      title: 'Luồng hàng',
      routeName: InventoryRoutes.khoFlow,
    );
    if (!perms.read) {
      return Scaffold(
        appBar: appBar,
        body: const OmniEmptyState(
          key: ValueKey('kho-flow-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final f = filter;
    final res = ref.watch(khoFlowProvider(f));
    final d = res.valueOrNull;

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when d == null => [
        SliverToBoxAdapter(
          child: OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(khoFlowProvider(f)),
          ),
        ),
      ],
      _ when d == null => [
        const SliverToBoxAdapter(child: InvSkeleton(count: 5, height: 64)),
      ],
      _ => _content(d, perms.cost, meta),
    };

    return Scaffold(
      appBar: appBar,
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(khoWorkSummaryProvider);
          ref.invalidate(khoFlowProvider(f));
          await ref.read(khoFlowProvider(f).future);
        },
        child: CustomScrollView(
          key: const ValueKey('kho-flow-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                ShellBarInset.coveredBottom(context) + 24,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: OmniPillFilter(
                      key: const ValueKey('kho-flow-pills'),
                      padding: EdgeInsets.zero,
                      semanticsLabel: 'Kỳ, kho, phía',
                      leading: KhoReportLead(
                        filter: f,
                        today: ref.watch(khoTodayProvider),
                        onTap: () => _pickFilter(meta),
                      ),
                      items: [
                        OmniPillFilterItem(
                          Vocab.unitCap,
                          key: const ValueKey('kho-flow-units'),
                        ),
                        const OmniPillFilterItem(
                          'Hàng mới',
                          key: ValueKey('kho-flow-pieces'),
                        ),
                      ],
                      index: _pieces ? 1 : 0,
                      onChanged: (i) => setState(() => _pieces = i == 1),
                    ),
                  ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: OmniGroupSection.gap),
                  ),
                  ...body,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(KhoFlow d, bool cost, KhoMeta meta) {
    final side = _pieces ? d.pieces : d.units;
    final word = _pieces ? 'chiếc' : Vocab.unit;
    final money = cost && side.closing.value != null;
    final work = _pieces ? null : ref.watch(khoWorkSummaryProvider).valueOrNull;
    final stock = ref
        .watch(
          khoStockSummaryProvider(const KhoStockQuery(tab: KhoStockTab.all)),
        )
        .valueOrNull;
    String n(int x) => '${InventoryFormat.number(x)} $word';
    String label(String t, String l) => meta.docTypes[t] ?? l;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    Widget step(
      String key,
      String title,
      String amount,
      String sub, {
      String? link,
      VoidCallback? onTap,
    }) => OmniMoneyRow(
      key: ValueKey('kho-flow-step-$key'),
      title: title,
      amount: amount,
      subtitle: Text(sub),
      subtitleMaxLines: 2,
      semanticsLabel: link == null ? null : '$title, $amount, $sub, mở $link',
      onTap: onTap,
    );

    Widget box(KhoFlowBox b, String prefix) => OmniMoneyRow(
      key: ValueKey('kho-flow-box-$prefix-${b.type}'),
      title: label(b.type, b.label),
      amount: n(b.qty),
      subtitle: money && b.value != null ? Text(KhoUi.vnd(b.value)) : null,
    );

    final steps = <Widget>[
      if (_pieces)
        step(
          'buy',
          'Mua hàng',
          n(d.incomingNews),
          '${d.incomingNewsLots} lô đang về',
          link: 'Lô hàng',
          onTap: () => _go(InventoryRoutes.khoLots),
        )
      else
        step(
          'buy',
          'Mua hàng',
          n(d.incomingUnits),
          '${d.incomingLots} lô đang về · '
              '${d.incomingPre} ${Vocab.unit} đã có khách đặt',
          link: 'Lô hàng',
          onTap: () => _go(InventoryRoutes.khoLots),
        ),
      step(
        'in',
        'Nhập kho',
        n(side.sumIn),
        side.sumIn == 0
            ? 'Không có'
            : khoFlowBreakdown(side.inbound, docLabel: label),
        link: 'Tồn kho',
        onTap: () => _go(InventoryRoutes.khoStock),
      ),
      if (!_pieces)
        step(
          'refurb',
          Vocab.refurbCap,
          work == null ? '—' : n(work.doing + work.issue),
          work == null
              ? 'đang làm'
              : [
                  '${work.todo} chờ làm',
                  '${work.doing} đang làm',
                  if (work.issue > 0) '${work.issue} lỗi',
                  '${work.done + work.none} xong, sẵn sàng bán',
                ].join(' · '),
        ),
      step(
        'sell',
        'Bán',
        stock == null
            ? '—'
            : n(_pieces ? stock.itemAvailable : stock.available),
        stock == null
            ? 'còn bán'
            : 'còn bán · ${_pieces ? stock.itemHeld : stock.reserved} '
                  'đã giữ cho đơn',
        link: 'Đơn hàng',
        onTap: () => _go(OrdersRoutes.list),
      ),
      step(
        'out',
        'Giao hàng',
        n(side.qtyOf(side.outbound, 'XK')),
        [
          'giao trong kỳ',
          if (side.qtyOf(side.inbound, 'TH') > 0)
            '${side.qtyOf(side.inbound, 'TH')} khách trả',
        ].join(' · '),
        link: 'Hàng đã giao',
        onTap: () => _go(InventoryRoutes.khoOut),
      ),
    ];

    return [
      SliverToBoxAdapter(
        child: OmniGroupSection(
          key: const ValueKey('kho-flow-steps'),
          children: steps,
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      SliverToBoxAdapter(
        child: OmniTotalCard(
          key: const ValueKey('kho-flow-period'),
          label: 'Tồn cuối kỳ',
          trailingLabel: 'đầu kỳ ${InventoryFormat.number(side.opening.qty)}',
          amount: n(side.closing.qty),
          stats: [
            OmniTotalStat(
              value: '+${InventoryFormat.number(side.sumIn)}',
              label: 'Nguồn vào',
              positive: true,
            ),
            OmniTotalStat(
              value: '−${InventoryFormat.number(side.sumOut)}',
              label: 'Đi ra',
              warning: true,
            ),
            if (money)
              OmniTotalStat(
                value: KhoUi.vnd(side.closing.value),
                label: 'Giá trị cuối kỳ',
              ),
          ],
        ),
      ),
      if (side.empty)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: OmniGroupSection.gap),
            child: OmniEmptyState(
              key: ValueKey('kho-flow-empty'),
              compact: true,
              icon: LucideIcons.workflow,
              tone: OmniEmptyTone.neutral,
              title: 'Kỳ này không có hàng vào / ra.',
            ),
          ),
        )
      else ...[
        if (side.inbound.isNotEmpty) ...[
          const SliverToBoxAdapter(
            child: SizedBox(height: OmniGroupSection.gap),
          ),
          OmniSliverGroup(
            key: const ValueKey('kho-flow-in'),
            title: 'Nguồn vào',
            dividerIndent: 16,
            itemCount: side.inbound.length,
            itemBuilder: (_, i) => box(side.inbound[i], 'in'),
          ),
        ],
        if (side.outbound.isNotEmpty) ...[
          const SliverToBoxAdapter(
            child: SizedBox(height: OmniGroupSection.gap),
          ),
          OmniSliverGroup(
            key: const ValueKey('kho-flow-out'),
            title: 'Đi ra',
            dividerIndent: 16,
            itemCount: side.outbound.length,
            itemBuilder: (_, i) => box(side.outbound[i], 'out'),
          ),
        ],
      ],
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      if (d.lots.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Không có lô nào đang về hoặc còn ${Vocab.unit} trong kho.',
              style: OmniType.caption.copyWith(color: muted),
            ),
          ),
        )
      else
        OmniSliverGroup(
          key: const ValueKey('kho-flow-lots'),
          title: 'Theo lô',
          dividerIndent: 16,
          itemCount: d.lots.length,
          itemBuilder: (_, i) {
            final l = d.lots[i];
            return OmniMoneyRow(
              key: ValueKey('kho-flow-lot-${l.id}'),
              title: l.code,
              amount: '${InventoryFormat.number(l.units)} ${Vocab.unit}',
              subtitle: Text(l.line),
              subtitleMaxLines: 2,
              onTap: () => GoRouter.maybeOf(context)?.pushNamed(
                InventoryRoutes.khoLot,
                pathParameters: {'lotId': l.id},
              ),
            );
          },
        ),
      if (d.transfersNetted)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              'Xem tất cả kho: chuyển kho giữa các kho tự triệt tiêu, '
              'không tính vào nhập / xuất.',
              style: OmniType.caption.copyWith(color: muted),
            ),
          ),
        ),
    ];
  }
}
