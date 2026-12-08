import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../application/orders_providers.dart';
import '../domain/preorders.dart';
import '../routes.dart';
import 'widgets/order_ui.dart';

/// Bán hàng › Thêm › Đơn đặt trước (artifact Đợt 5 › App › `a-pre`, duyệt
/// 02/12/2026 — câu 36, 37, 39, 40): khối "Còn phải thu" (đơn · đã cọc · chờ
/// về), đơn gom theo lô (lô trễ lên đầu), mỗi dòng khách · giá trị · cây đã
/// về x/y · cọc, nhãn loại khách; chưa cọc sắp / quá hạn giữ → nhãn đỏ. Cuối
/// màn: lô còn mở bán trước — "Đặt trước" mở tấm Bán / Đặt trước với các
/// dòng của lô (cây theo model + hàng mới chờ lô, gửi `lot_lines` — treo C,
/// như web #190); người không giữ hàng được thì bấm lô mở cây mở bán trước.
class PreordersPage extends ConsumerWidget {
  const PreordersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(preordersProvider);
    final data = res.valueOrNull;
    final List<Widget> slivers = switch (res) {
      AsyncValue(:final error?) when data == null => [
        SliverToBoxAdapter(
          child: OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(preordersProvider),
          ),
        ),
      ],
      _ when data == null => [
        const SliverToBoxAdapter(child: InvSkeleton(count: 4, height: 64)),
      ],
      _ => _content(context, ref, data),
    };
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Đơn đặt trước',
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.goNamed(OrdersRoutes.list),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(preordersProvider.future),
        child: CustomScrollView(
          key: const ValueKey('preorders-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                ShellBarInset.coveredBottom(context) + 24,
              ),
              sliver: SliverMainAxisGroup(slivers: slivers),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, WidgetRef ref, Preorders p) {
    final router = GoRouter.maybeOf(context);
    // Đặt trước theo lô: giữ hàng + bán (from-units, như web `inventory.reserve`).
    final perms = ref.watch(inventoryPermsProvider);
    final canPre = perms.reserve && perms.sell;
    final accent = Theme.of(context).colorScheme.primary;
    final today = ref.watch(inventoryTodayProvider);
    final gap = const SliverToBoxAdapter(
      child: SizedBox(height: OmniGroupSection.gap),
    );
    return [
      if (p.lots.isEmpty)
        const SliverToBoxAdapter(
          child: OmniEmptyState(
            key: ValueKey('preorders-empty'),
            compact: true,
            icon: LucideIcons.calendarClock,
            title: 'Không có đơn chờ hàng về',
            message: 'Đơn đủ hàng chưa giao nằm ở Đơn hàng › Cần giao.',
          ),
        )
      else ...[
        SliverToBoxAdapter(
          child: OmniTotalCard(
            key: const ValueKey('preorders-hero'),
            label: 'Còn phải thu',
            trailingLabel: '${p.orders} đơn',
            amount: OrderUi.vnd(p.remaining),
            stats: [
              OmniTotalStat(value: OrderUi.vnd(p.deposited), label: 'Đã cọc'),
              OmniTotalStat(
                value: [
                  if (p.unitsWaiting > 0 || p.itemsWaiting == 0)
                    KhoUi.units(p.unitsWaiting),
                  if (p.itemsWaiting > 0) KhoUi.pieces(p.itemsWaiting),
                ].join(' · '),
                label: 'Chờ về',
              ),
            ],
          ),
        ),
        for (final lot in p.lots) ...[
          gap,
          OmniSliverGroup(
            key: ValueKey('preorders-lot-${lot.lotId}'),
            title: _lotTitle(lot, today),
            trailingTitle: lot.eta == null
                ? null
                : Text(
                    'dự kiến ${KhoUi.dayMonth(lot.eta)}',
                    style: OmniType.caption.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontFeatures: OmniType.tabular,
                    ),
                  ),
            dividerIndent: 16,
            itemCount: lot.orders.length,
            itemBuilder: (context, i) {
              final o = lot.orders[i];
              return OmniMoneyRow(
                key: ValueKey('preorders-order-${lot.lotId}-${o.id}'),
                title: o.customerName,
                amount: OrderUi.vnd(o.value),
                subtitle: _orderSubtitle(context, o),
                subtitleMaxLines: 2,
                status: _orderLabel(o, today),
                onTap: router == null
                    ? null
                    : () => router.pushNamed(
                        OrdersRoutes.detail,
                        pathParameters: {'orderId': o.id},
                      ),
              );
            },
          ),
        ],
      ],
      if (p.presale.isNotEmpty) ...[
        gap,
        OmniSliverGroup(
          key: const ValueKey('preorders-presale'),
          title: 'Còn mở bán trước',
          dividerIndent: 16,
          itemCount: p.presale.length,
          itemBuilder: (context, i) {
            final l = p.presale[i];
            return OmniMoneyRow(
              key: ValueKey('preorders-presale-${l.lotId}'),
              title: _presaleTitle(l),
              amount: canPre ? 'Đặt trước' : null,
              amountColor: accent,
              subtitle: Text(
                [
                  for (final e in l.entries)
                    '${e.label} ×${e.isItem ? e.openQty : e.iids.length}',
                ].join(' · '),
              ),
              subtitleMaxLines: 2,
              semanticsLabel: canPre ? '${_presaleTitle(l)}, đặt trước' : null,
              onTap: canPre
                  ? () => openSellSheet(
                      context,
                      title: 'Đặt trước',
                      units: const [],
                      presale: [
                        for (final e in l.entries)
                          PresaleLine(
                            lotId: l.lotId,
                            lotCode: l.lotCode,
                            eta: l.eta,
                            label: e.label,
                            iids: e.iids,
                            nid: e.nid,
                            openQty: e.openQty,
                            ws: e.ws,
                            rt: e.rt,
                          ),
                      ],
                    )
                  : router == null || l.lotId.isEmpty
                  ? null
                  : () => router.pushNamed(
                      InventoryRoutes.khoLotPart,
                      pathParameters: {'lotId': l.lotId, 'part': 'presale'},
                    ),
            );
          },
        ),
      ],
    ];
  }

  /// "EP 64 · 7 cây chưa có khách" (+ " · 6 chiếc" hàng mới chờ lô).
  static String _presaleTitle(PresaleLot l) => [
    l.lotCode,
    if (l.units > 0) '${l.units} ${Vocab.unit} chưa có khách',
    if (l.items > 0) '${l.items} chiếc chờ lô',
  ].join(' · ');

  /// "EP 62 · trễ 7 ngày" hoặc "EP 64 · đang trên tàu".
  static String _lotTitle(PreorderLot lot, DateTime today) {
    final eta = lot.eta == null ? null : DateTime.tryParse(lot.eta!);
    final late = lot.late && eta != null
        ? today.difference(DateTime(eta.year, eta.month, eta.day)).inDays
        : 0;
    final stage = KhoLotStage.parse(lot.stage)?.label.toLowerCase();
    return [
      lot.lotCode,
      if (late > 0) 'trễ $late ngày' else ?stage,
    ].join(' · ');
  }

  /// "0/4 cây · cọc 50.000.000 ₫" hoặc "chưa cọc · giữ đến 03/12".
  static Widget _orderSubtitle(BuildContext context, PreorderOrder o) {
    final head = '${o.arrived}/${o.total} ${Vocab.unit} · ';
    if (o.hasDeposit) {
      return Text('${head}cọc ${OrderUi.vnd(o.deposited)}');
    }
    final hold = o.holdUntil == null
        ? null
        : 'giữ đến ${KhoUi.dayMonth(o.holdUntil)}';
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '${head}chưa cọc'),
          if (hold != null) ...[
            const TextSpan(text: ' · '),
            TextSpan(
              text: hold,
              style: o.hold == PreorderHold.none
                  ? null
                  : TextStyle(
                      color: OmniColors.warningTextOf(context),
                      fontWeight: FontWeight.w600,
                    ),
            ),
          ],
        ],
      ),
    );
  }

  /// Chưa cọc sắp / quá hạn giữ: nhãn đỏ (câu 37); không thì loại khách.
  static Widget? _orderLabel(PreorderOrder o, DateTime today) {
    // Đơn không có hạn giữ (công ty "Không giới hạn") không bao giờ quá hạn.
    final hold = o.holdUntil == null ? PreorderHold.none : o.hold;
    switch (hold) {
      case PreorderHold.overdue:
        return const OmniStatusLabel(
          label: 'Quá hạn giữ',
          tone: OmniTone.danger,
        );
      case PreorderHold.soon:
        final d = DateTime.tryParse(o.holdUntil ?? '');
        final left = d == null
            ? null
            : DateTime(
                d.year,
                d.month,
                d.day,
              ).difference(DateTime(today.year, today.month, today.day)).inDays;
        return OmniStatusLabel(
          label: switch (left) {
            0 => 'Hết hạn hôm nay',
            1 => 'Hết hạn mai',
            _ => 'Sắp hết hạn',
          },
          tone: OmniTone.danger,
        );
      case PreorderHold.none:
        final t = o.tier;
        return t == null
            ? null
            : OmniStatusLabel(label: t.label, tone: OmniTone.neutral);
    }
  }
}
