import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/inventory_providers.dart';
import '../application/kho_catalog_providers.dart';
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import '../routes.dart';
import 'kho_new_goods_forms.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_ui.dart';

/// Hàng mới (KHO-3, artifact kho-new-goods; web `new-goods-page.tsx`): mã
/// hàng theo số lượng.
///
/// - Tìm mã, hãng, model; Lọc Loại hàng + Kho (gửi `GET /kho/items` như
///   web); phân đoạn Tất cả · Còn bán · Đã giữ cho đơn · Hết · Sắp về.
/// - Khối tổng: Giá trị tồn (chỉ `kho.cost`) · Còn bán · Đã giữ · Sắp về —
///   cộng trên các mã đang lọc như web.
/// - Mã gom theo loại; dòng: "Còn bán n" / "Hết", mã · tồn · đơn đang giữ ·
///   sắp về, nhãn "Bán lẻ n" (Đợt 3a) / "Sắp về". Chạm mở Một model.
/// - Lịch sử nhập xuất hàng mới (10 dòng, K-15) cuối màn.
/// - Khay "Nhập hàng mới" (`kho.write`).
class KhoNewGoodsPage extends ConsumerStatefulWidget {
  const KhoNewGoodsPage({super.key});

  @override
  ConsumerState<KhoNewGoodsPage> createState() => _KhoNewGoodsPageState();
}

class _KhoNewGoodsPageState extends ConsumerState<KhoNewGoodsPage> {
  String _q = '';
  KhoItemTab _tab = KhoItemTab.all;
  KhoItemsFilter _filter = (kindId: null, warehouseId: null);

  int get _filterCount =>
      (_filter.kindId == null ? 0 : 1) + (_filter.warehouseId == null ? 0 : 1);

  Future<void> _openFilters(KhoMeta meta) async {
    final f = await showOmniSheet<KhoItemsFilter>(
      context: context,
      builder: (_) => _FilterSheet(meta: meta, initial: _filter),
    );
    if (f != null && mounted) setState(() => _filter = f);
  }

  Future<void> _more(BuildContext anchor) async {
    final pick = await showKhoMenu(
      anchor,
      [
        khoMenuEntry('catalog', LucideIcons.listTree, 'Danh mục hàng'),
        khoMenuEntry('stock', LucideIcons.package, 'Tồn kho hàng cũ'),
      ],
      menuKey: const Key('kho-ng-more-menu'),
      label: 'Thêm thao tác Hàng mới',
    );
    if (pick == null || !mounted) return;
    final router = GoRouter.maybeOf(context);
    switch (pick) {
      case 'catalog':
        await router?.pushNamed(InventoryRoutes.khoCatalog);
      case 'stock':
        router?.goNamed(InventoryRoutes.khoStock);
    }
  }

  Future<void> _add() => openKhoNewGoodsForm(context);

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Hàng mới'),
        body: OmniEmptyState(
          key: ValueKey('kho-ng-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final res = ref.watch(khoItemsFilteredProvider(_filter));
    final items = res.valueOrNull;
    final searched = items == null
        ? null
        : [
            for (final i in items)
              if (omniMatchesAny([i.code, i.brand, i.model, i.color], _q)) i,
          ];
    final shown = searched == null
        ? null
        : [
            for (final i in searched)
              if (_tab.matches(i)) i,
          ];

    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: OmniPillFilter(
          key: const ValueKey('kho-ng-tabs'),
          padding: EdgeInsets.zero,
          semanticsLabel: 'Phân đoạn Hàng mới',
          leading: OmniFilterLeadPill(
            key: const ValueKey('kho-ng-filter'),
            count: _filterCount,
            onTap: () => _openFilters(meta),
          ),
          items: [
            for (final t in KhoItemTab.values)
              OmniPillFilterItem(
                t.label,
                tally: t == KhoItemTab.all || searched == null
                    ? null
                    : searched.where(t.matches).length,
                key: ValueKey('kho-ng-tab-${t.name}'),
              ),
          ],
          index: _tab.index,
          onChanged: (i) => setState(() => _tab = KhoItemTab.values[i]),
        ),
      ),
      SliverToBoxAdapter(
        child: OmniActiveFilterRow(
          padding: EdgeInsets.zero,
          filters: [
            if (_filter.kindId case final k?)
              (
                label: meta.kindName(k) ?? 'Loại hàng',
                key: const ValueKey('kho-ng-active-kind'),
                onRemove: () => setState(
                  () => _filter = (
                    kindId: null,
                    warehouseId: _filter.warehouseId,
                  ),
                ),
              ),
            if (_filter.warehouseId case final w?)
              (
                label: meta.warehouseName(w) ?? 'Kho',
                key: const ValueKey('kho-ng-active-wh'),
                onRemove: () => setState(
                  () => _filter = (kindId: _filter.kindId, warehouseId: null),
                ),
              ),
          ],
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      SliverToBoxAdapter(child: _hero(searched, perms.cost)),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      ..._list(res, shown, meta),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      const SliverToBoxAdapter(child: _History()),
    ];

    final dock = perms.write
        ? OmniBottomDock(
            key: const ValueKey('kho-ng-dock'),
            action: FilledButton(
              key: const ValueKey('kho-ng-add'),
              onPressed: _add,
              child: const Text('Nhập hàng mới', maxLines: 1),
            ),
          )
        : null;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: OmniAppBar(
        title: 'Hàng mới',
        actions: [
          KhoMoreButton(key: const ValueKey('kho-ng-more'), onOpen: _more),
        ],
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('kho-ng-search'),
          hint: 'Mã, hãng, model',
          debounce: Duration.zero,
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: OmniTopBarOverlap.wrap(
          child: Builder(
            builder: (context) {
              final top = OmniTopBarOverlap.of(context);
              return RefreshIndicator(
                edgeOffset: top,
                onRefresh: () async => bumpInventory(ref),
                child: CustomScrollView(
                  key: const ValueKey('kho-ng-scroll'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        OmniSpacing.lg,
                        top + OmniSpacing.xs,
                        OmniSpacing.lg,
                        dock == null
                            ? OmniFabLayer.listBottom(context, hasFab: false)
                            : OmniDockLayer.listBottom(context),
                      ),
                      sliver: SliverMainAxisGroup(slivers: slivers),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Khối tổng (artifact kho-new-goods): Giá trị tồn khi có `kho.cost`,
  /// không thì Còn bán là số lớn.
  Widget _hero(List<KhoItem>? items, bool cost) {
    final t = items == null ? null : khoItemTotals(items);
    String n(int? v) => v == null ? '—' : KhoUi.pieces(v);
    final value = cost ? t?.value : null;
    return OmniTotalCard(
      key: const ValueKey('kho-ng-hero'),
      label: cost ? 'Giá trị tồn' : 'Còn bán',
      trailingLabel: t == null
          ? null
          : '${t.models} model · ${KhoUi.pieces(t.qty)}',
      amount: cost
          ? (t == null ? '—' : KhoUi.vnd(value ?? 0))
          : n(t?.available),
      stats: [
        if (cost) OmniTotalStat(value: n(t?.available), label: 'Còn bán'),
        if (!cost) OmniTotalStat(value: n(t?.qty), label: 'Tồn'),
        OmniTotalStat(value: n(t?.held), label: 'Đã giữ cho đơn'),
        OmniTotalStat(value: n(t?.incoming), label: 'Sắp về'),
      ],
    );
  }

  List<Widget> _list(
    AsyncValue<List<KhoItem>> res,
    List<KhoItem>? shown,
    KhoMeta meta,
  ) {
    if (shown == null) {
      return [
        SliverToBoxAdapter(
          child: res.hasError
              ? OmniErrorView(
                  error: res.error!,
                  onRetry: () =>
                      ref.invalidate(khoItemsFilteredProvider(_filter)),
                )
              : const InvSkeleton(count: 4, height: 64),
        ),
      ];
    }
    if (shown.isEmpty) {
      final filtered =
          _q.trim().isNotEmpty || _tab != KhoItemTab.all || _filterCount > 0;
      return [
        SliverToBoxAdapter(
          child: filtered
              ? OmniEmptyState.filtered(
                  key: const ValueKey('kho-ng-empty-filtered'),
                  title: 'Không có mã khớp',
                  onAction: () => setState(() {
                    _tab = KhoItemTab.all;
                    _filter = (kindId: null, warehouseId: null);
                  }),
                )
              : const OmniEmptyState(
                  key: ValueKey('kho-ng-empty'),
                  compact: true,
                  icon: LucideIcons.packagePlus,
                  title: 'Chưa có hàng mới',
                  message:
                      'Hàng theo số lượng vào đây khi nhận lô có hàng mới '
                      'hoặc nhập từ nhà phân phối trong nước.',
                ),
        ),
      ];
    }
    final order = {
      for (final (i, n) in khoKindTree(meta.kinds).indexed) n.kind.id: i,
    };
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
          itemBuilder: (context, n) => _ItemRow(
            item: groups[key]![n],
            onTap: () => khoPushSub<void>(context, groups[key]![n].id),
          ),
        ),
      ],
    ];
  }
}

/// Một dòng mã hàng mới.
class _ItemRow extends ConsumerWidget {
  const _ItemRow({required this.item, required this.onTap});

  final KhoItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final i = item;
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final specs = meta.attrLine(
      i.kindId,
      KhoAttrOn.item,
      KhoAttrPlace.table,
      i.attr,
      skip: const {'color'},
    );
    final retail = ref.watch(khoDot3aProvider) && i.retailQty > 0;
    final firstHold = i.held > 0 ? i.heldOrders.firstOrNull : null;
    final holdCode = firstHold == null
        ? null
        : ref.watch(khoHoldOrderProvider(firstHold)).valueOrNull?.code;
    final more = i.heldOrders.length > 1
        ? ' +${i.heldOrders.length - 1} đơn'
        : '';
    final sub = [
      if (i.code.isNotEmpty) i.code,
      if (specs.isNotEmpty) specs,
      'tồn ${InventoryFormat.number(i.qty)}',
      if (i.held > 0)
        holdCode == null
            ? 'giữ ${InventoryFormat.number(i.held)}'
            : 'giữ $holdCode$more',
      if (i.incoming > 0) 'về ${InventoryFormat.number(i.incoming)}',
      if (i.incoming > 0 && i.incomingLots.isNotEmpty)
        'lô ${i.incomingLots.join(', ')}',
    ].join(' · ');
    return OmniMoneyRow(
      key: ValueKey('kho-item-${i.id}'),
      title: i.fullName,
      amount: i.soldOut
          ? 'Hết'
          : 'Còn bán ${InventoryFormat.number(i.available)}',
      amountColor: i.soldOut ? OmniColors.dangerTextOf(context) : null,
      subtitle: Text(sub),
      subtitleMaxLines: 2,
      status: i.lowStock
          ? const OmniStatusLabel(label: 'Sắp hết', tone: OmniTone.danger)
          : retail
          ? OmniStatusLabel(
              label: 'Bán lẻ ${InventoryFormat.number(i.retailQty)}',
            )
          : i.incoming > 0
          ? const OmniStatusLabel(label: 'Sắp về', tone: OmniTone.warning)
          : null,
      onTap: onTap,
    );
  }
}

/// Lịch sử nhập xuất hàng mới (K-15, web `NewGoodsHistory`): 10 dòng mới
/// nhất, mọi model. Lỗi / đang tải → không chiếm chỗ (như web).
class _History extends ConsumerWidget {
  const _History();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(khoItemsLedgerProvider).valueOrNull;
    if (rows == null) return const SizedBox.shrink();
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final danger = OmniColors.dangerTextOf(context);
    final ok = OmniColors.successTextOf(context);
    return OmniGroupSection(
      key: const ValueKey('kho-ng-history'),
      title: 'Lịch sử nhập xuất hàng mới',
      dividerIndent: 16,
      children: rows.isEmpty
          ? [
              const OmniGroupRow(
                title: 'Chưa có lần nhập xuất nào.',
                chevron: false,
              ),
            ]
          : [
              for (final r in rows)
                OmniMoneyRow(
                  key: ValueKey('kho-ng-hist-${r.id}'),
                  title: [
                    meta.docTypes[r.docType] ?? r.docType,
                    if (r.reversal) 'huỷ',
                    r.name ?? 'Model đã xoá',
                  ].join(' · '),
                  amount: khoSignedQty(r.net),
                  amountColor: r.net < 0 ? danger : ok,
                  subtitle: Text(
                    [
                      InventoryFormat.dmy(r.date),
                      if (r.docCode.isNotEmpty) r.docCode,
                    ].join(' · '),
                  ),
                ),
            ],
    );
  }
}

/// Lọc Loại hàng (theo số lượng) + Kho (khi có nhiều kho).
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.meta, required this.initial});

  final KhoMeta meta;
  final KhoItemsFilter initial;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late String? _kind = widget.initial.kindId;
  late String? _wh = widget.initial.warehouseId;

  Future<void> _pickKind() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại hàng',
      allLabel: 'Tất cả loại',
      options: [
        for (final n in khoKindTree(widget.meta.kinds, byQty: true))
          (n.kind.id, n.kind.name),
      ],
      selected: _kind,
    );
    if (r != null && mounted) setState(() => _kind = r.value);
  }

  Future<void> _pickWh() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Kho',
      allLabel: 'Tất cả kho',
      options: [
        for (final w in widget.meta.warehouses)
          if (!w.off) (w.id, w.name),
      ],
      selected: _wh,
    );
    if (r != null && mounted) setState(() => _wh = r.value);
  }

  @override
  Widget build(BuildContext context) {
    final meta = widget.meta;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Lọc hàng mới',
        trailing: OmniSheetTextAction(
          label: 'Xoá lọc',
          onPressed: _kind == null && _wh == null
              ? null
              : () => setState(() {
                  _kind = null;
                  _wh = null;
                }),
        ),
      ),
      footer: FilledButton(
        key: const ValueKey('kho-ng-filter-apply'),
        onPressed: () =>
            Navigator.of(context).pop((kindId: _kind, warehouseId: _wh)),
        child: const Text('Áp dụng'),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-ng-filter-kind'),
              title: 'Loại hàng',
              value: _kind == null ? 'Tất cả' : meta.kindName(_kind),
              onTap: _pickKind,
            ),
            if (meta.multiWarehouse)
              OmniGroupRow(
                key: const ValueKey('kho-ng-filter-wh'),
                title: 'Kho',
                value: _wh == null ? 'Tất cả' : meta.warehouseName(_wh),
                onTap: _pickWh,
              ),
          ],
        ),
      ],
    );
  }
}
