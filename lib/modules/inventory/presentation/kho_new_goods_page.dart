import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/search/omni_fold.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/inventory_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/kho_moi_adapters.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/sell_sheet.dart';

/// Hàng mới (web `/kho/new-goods`) — KHO-1 tách khỏi phân đoạn của Tồn kho
/// (web câu 22: Hàng mới là màn riêng). Giữ nguyên nội dung phân đoạn cũ:
/// khối tổng (Giá trị tồn · Tồn · Đã giữ · Sắp về), mã gom theo loại, chạm
/// mã còn bán → Bán / Đặt trước. Màn đủ như web (nhập, dành bán lẻ, sửa
/// model) là KHO-3.
class KhoNewGoodsPage extends ConsumerStatefulWidget {
  const KhoNewGoodsPage({super.key});

  @override
  ConsumerState<KhoNewGoodsPage> createState() => _KhoNewGoodsPageState();
}

/// Mã chưa từng có hàng (tồn 0, không sắp về) không chiếm chỗ trên app.
bool _shownItem(KhoItem i) => i.qty > 0 || i.incoming > 0;

class _KhoNewGoodsPageState extends ConsumerState<KhoNewGoodsPage> {
  String _q = '';

  Future<void> _sell(KhoItem item) => openSellSheet(
    context,
    units: const [],
    products: [khoItemAsProduct(item)],
  );

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoMoiPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Hàng mới'),
        body: OmniEmptyState(
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final canSell = ref.watch(inventoryPermsProvider).sell;
    final s = ref
        .watch(khoStockSummaryProvider(const KhoStockQuery()))
        .valueOrNull;
    final res = ref.watch(khoItemsProvider);
    final items = res.valueOrNull;
    final incoming = items?.fold<int>(0, (a, i) => a + i.incoming);
    final value = s?.itemValue;

    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: OmniTotalCard(
          key: const ValueKey('kho-ng-hero'),
          label: value != null ? 'Giá trị tồn' : 'Còn bán',
          amount: value != null
              ? Formatters.vnd(value.round())
              : (s == null ? '—' : KhoUi.pieces(s.itemAvailable)),
          stats: [
            OmniTotalStat(
              value: s == null ? '—' : KhoUi.pieces(s.itemQty),
              label: 'Tồn',
            ),
            OmniTotalStat(
              value: s == null ? '—' : KhoUi.pieces(s.itemHeld),
              label: 'Đã giữ cho đơn',
            ),
            OmniTotalStat(
              value: incoming == null ? '—' : KhoUi.pieces(incoming),
              label: 'Sắp về',
            ),
          ],
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      ..._list(res, meta, canSell),
    ];

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: OmniAppBar(
        title: 'Hàng mới',
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('kho-ng-search'),
          hint: 'Tìm mã, model',
          debounce: Duration.zero,
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: OmniTopBarOverlap.wrap(
        child: Builder(
          builder: (context) {
            final top = OmniTopBarOverlap.of(context);
            return RefreshIndicator(
              edgeOffset: top,
              onRefresh: () async => bumpInventory(ref),
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      OmniSpacing.lg,
                      top + OmniSpacing.xs,
                      OmniSpacing.lg,
                      OmniFabLayer.listBottom(context, hasFab: false),
                    ),
                    sliver: SliverMainAxisGroup(slivers: slivers),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _list(
    AsyncValue<List<KhoItem>> res,
    KhoMeta meta,
    bool canSell,
  ) {
    final items = res.valueOrNull;
    if (items == null) {
      return [
        SliverToBoxAdapter(
          child: res.hasError
              ? OmniErrorView(
                  error: res.error!,
                  onRetry: () => ref.invalidate(khoItemsProvider),
                )
              : const InvSkeleton(count: 4, height: 64),
        ),
      ];
    }
    final shown = [
      for (final i in items)
        if (_shownItem(i) && omniMatchesAny([i.code, i.model, i.brand], _q)) i,
    ];
    if (shown.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: _q.trim().isNotEmpty
              ? OmniEmptyState.filtered(
                  title: 'Không có mã khớp',
                  actionLabel: 'Bỏ tìm',
                  onAction: () => setState(() => _q = ''),
                )
              : const OmniEmptyState(
                  compact: true,
                  icon: LucideIcons.box,
                  title: 'Chưa có hàng mới trong kho',
                ),
        ),
      ];
    }
    final order = {for (final (i, k) in meta.kinds.indexed) k.id: i};
    final groups = <String, List<KhoItem>>{};
    for (final i in shown) {
      (groups[i.kindId] ??= []).add(i);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => (order[a] ?? 999).compareTo(order[b] ?? 999));
    return [
      for (final (gi, key) in keys.indexed) ...[
        if (gi > 0)
          const SliverToBoxAdapter(
            child: SizedBox(height: OmniGroupSection.gap),
          ),
        OmniSliverGroup(
          key: ValueKey('kho-item-group-$key'),
          title: '${meta.kindName(key) ?? 'Khác'} · ${groups[key]!.length}',
          dividerIndent: 16,
          itemCount: groups[key]!.length,
          itemBuilder: (context, n) {
            final i = groups[key]![n];
            final sub = [
              if (i.brand.isNotEmpty) i.brand,
              if (i.color.isNotEmpty) i.color,
              'tồn ${i.qty}',
              if (i.held > 0) 'giữ ${i.held}',
              if (i.incoming > 0) 'về ${i.incoming}',
            ].join(' · ');
            return OmniMoneyRow(
              key: ValueKey('kho-item-${i.id}'),
              title: i.name,
              amount: i.rt == null ? '—' : Formatters.vnd(i.rt!.round()),
              subtitle: Text(sub),
              status: i.soldOut
                  ? const OmniStatusLabel(label: 'Hết', tone: OmniTone.danger)
                  : OmniStatusLabel(
                      label: 'Còn bán ${i.available}',
                      tone: OmniTone.info,
                    ),
              // Hết còn bán thì không chọn được (câu 3).
              onTap: canSell && !i.soldOut ? () => _sell(i) : null,
            );
          },
        ),
      ],
    ];
  }
}
