import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../application/inventory_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/kho_lot_models.dart' show KhoSupplier;
import '../domain/kho_moi_adapters.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/sell_sheet.dart';

/// Tồn kho trên Kho mới (artifact `kho.html` › App › Tồn kho, duyệt
/// 01/12/2026): ô tìm + lọc, khối tổng (Giá lẻ · Vốn · Còn bán · Tồn lâu),
/// phân đoạn Còn bán · Đã giữ · Hàng mới, cây gom theo loại (dòng: model ·
/// giá lẻ / serial · lô · ngày tồn · tân trang). Hàng mới chỉ xem + Bán (câu
/// 24). Đọc `/kho/units`, `/kho/units/summary`, `/kho/items`.
class KhoStockPage extends ConsumerStatefulWidget {
  const KhoStockPage({super.key});

  @override
  ConsumerState<KhoStockPage> createState() => _KhoStockPageState();
}

/// Mã chưa từng có hàng (tồn 0, không sắp về) không chiếm chỗ trên app.
bool _shownItem(KhoItem i) => i.qty > 0 || i.incoming > 0;

class _KhoStockPageState extends ConsumerState<KhoStockPage> {
  KhoStockTab _tab = KhoStockTab.available;
  bool _multi = false;
  final _picked = <String>{};

  StateController<KhoStockFilter> get _filter =>
      ref.read(khoStockFilterProvider.notifier);

  void _setTab(KhoStockTab t) => setState(() {
    _tab = t;
    _multi = false;
    _picked.clear();
  });

  /// Sheet Lọc dùng chung (viên chọn trong sheet, duyệt 04/12/2026 artifact
  /// app-0412 › Sheet Lọc): Loại + Nhà cung cấp (Đợt 4, chỉ cây) + Tân
  /// trang. Áp khi bấm nút đáy.
  Future<void> _openFilters(KhoMeta meta) async {
    final f = ref.read(khoStockFilterProvider);
    final units = _tab != KhoStockTab.items;
    final suppliers = units && ref.read(khoDot4Provider)
        ? await ref
              .read(khoSuppliersProvider.future)
              .catchError((Object _) => const <KhoSupplier>[])
        : const <KhoSupplier>[];
    if (!mounted) return;
    final sel = await showOmniFilterSheet(
      context: context,
      groups: [
        OmniFilterGroup(
          id: 'kind',
          title: 'Loại',
          options: [
            for (final k in meta.kinds)
              if (k.byQty == (_tab == KhoStockTab.items))
                OmniFilterOption(k.id, k.name),
          ],
        ),
        if (suppliers.isNotEmpty)
          OmniFilterGroup(
            id: 'supplier',
            title: 'Nhà cung cấp',
            options: [
              for (final s in suppliers)
                if (!s.off || s.id == f.supplierId)
                  OmniFilterOption(s.id, s.name.isEmpty ? s.code : s.name),
            ],
          ),
        if (_tab != KhoStockTab.items)
          OmniFilterGroup(
            id: 'work',
            title: 'Tân trang',
            options: [
              for (final w in KhoWork.values) OmniFilterOption(w.name, w.label),
            ],
          ),
      ],
      initial: {
        if (f.kindId case final k?) 'kind': {k},
        if (f.work case final w?) 'work': {w.name},
        if (f.supplierId case final s?) 'supplier': {s},
      },
    );
    if (sel == null || !mounted) return;
    final kind = sel['kind']?.firstOrNull;
    final work = sel['work']?.firstOrNull;
    final supplier = sel['supplier']?.firstOrNull;
    _filter.update(
      (f) => (
        q: f.q,
        kindId: kind,
        work: work == null ? null : KhoWork.values.byName(work),
        // Nhóm NCC chỉ có ở phân đoạn cây: mở sheet ở Hàng mới giữ NCC cũ.
        supplierId: units ? supplier : f.supplierId,
      ),
    );
  }

  /// Tên NCC cho viên "NCC: …" (danh sách NCC đã có trong bộ nhớ).
  String _supplierName(String id) {
    final s = ref
        .watch(khoSuppliersProvider)
        .valueOrNull
        ?.where((s) => s.id == id)
        .firstOrNull;
    if (s == null) return 'đã chọn';
    return s.name.isEmpty ? s.code : s.name;
  }

  /// Giá trị đang lọc → viên mực có ✕ (hàng dưới hàng viên).
  List<OmniActiveFilter> _active(KhoStockFilter f, KhoMeta meta) => [
    if (f.supplierId case final s?)
      (
        label: 'NCC: ${_supplierName(s)}',
        key: const ValueKey('kho-active-supplier'),
        onRemove: () => _filter.update(
          (f) => (q: f.q, kindId: f.kindId, work: f.work, supplierId: null),
        ),
      ),
    if (f.kindId case final k?)
      (
        label: meta.kindName(k) ?? 'Loại',
        key: const ValueKey('kho-active-kind'),
        onRemove: () => _filter.update(
          (f) => (q: f.q, kindId: null, work: f.work, supplierId: f.supplierId),
        ),
      ),
    if (f.work case final w?)
      (
        label: w.label,
        key: const ValueKey('kho-active-work'),
        onRemove: () => _filter.update(
          (f) =>
              (q: f.q, kindId: f.kindId, work: null, supplierId: f.supplierId),
        ),
      ),
  ];

  Future<void> _sell(List<KhoUnit> units, KhoMeta meta) async {
    final ok = await openSellSheet(
      context,
      units: [
        for (final u in units)
          khoUnitAsInventory(u, kindName: meta.kindName(u.kindId)),
      ],
    );
    if (ok && mounted) setState(_picked.clear);
  }

  Future<void> _sellItem(KhoItem item) async {
    await openSellSheet(
      context,
      units: const [],
      products: [khoItemAsProduct(item)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoMoiPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Tồn kho'),
        body: OmniEmptyState(
          icon: LucideIcons.lock,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final f = ref.watch(khoStockFilterProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final summary = ref.watch(khoUnitSummaryProvider).valueOrNull;
    // Bán / Đặt trước qua đơn: `orders.write` + `inventory.reserve` (API
    // `POST /orders/from-units`), như tấm bán của Kho cũ.
    final canSell = ref.watch(inventoryPermsProvider).sell;
    final filters =
        (f.kindId != null ? 1 : 0) +
        (f.work != null ? 1 : 0) +
        (f.supplierId != null ? 1 : 0);

    final pending = ref.watch(khoAdjustPendingCountProvider);
    final slivers = <Widget>[
      // Đợt 3a (artifact `artifact-app-3ab`): người duyệt được thấy dải phiếu
      // điều chỉnh chờ duyệt; chạm mở danh sách (mặc định Chờ duyệt).
      if (pending > 0) ...[
        SliverToBoxAdapter(child: _pendingBanner(pending)),
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      ],
      // Lọc viên thuốc (duyệt 04/12/2026, artifact app-0412 › Tồn kho): viên
      // đầu "Lọc · N" mở sheet, rồi phân đoạn; giá trị đang lọc ở hàng dưới.
      SliverToBoxAdapter(
        child: OmniPillFilter(
          key: const ValueKey('kho-stock-tabs'),
          padding: EdgeInsets.zero,
          leading: OmniFilterLeadPill(
            key: const ValueKey('kho-stock-filter'),
            count: filters,
            onTap: () => _openFilters(meta),
          ),
          items: [
            OmniPillFilterItem(
              KhoStockTab.available.label,
              tally: summary?.available,
            ),
            OmniPillFilterItem(
              KhoStockTab.reserved.label,
              tally: summary?.reserved,
            ),
            OmniPillFilterItem(
              KhoStockTab.items.label,
              // Số mã đang hiện (có tồn hoặc sắp về), khớp danh sách dưới.
              tally:
                  ref
                      .watch(khoItemsProvider)
                      .valueOrNull
                      ?.where(_shownItem)
                      .length ??
                  summary?.itemModels,
            ),
          ],
          index: _tab.index,
          onChanged: (i) => _setTab(KhoStockTab.values[i]),
        ),
      ),
      SliverToBoxAdapter(
        child: OmniActiveFilterRow(
          filters: _active(f, meta),
          padding: EdgeInsets.zero,
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      SliverToBoxAdapter(child: _hero(summary, perms)),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      ...(_tab == KhoStockTab.items
          ? _itemSlivers(meta, canSell, filters)
          : _unitSlivers(meta, canSell, filters)),
    ];

    final units = _tab == KhoStockTab.items
        ? const <KhoUnit>[]
        : ref.watch(khoUnitsProvider(_tab)).valueOrNull?.items ??
              const <KhoUnit>[];
    final picked = [
      for (final u in units)
        if (_picked.contains(u.id)) u,
    ];
    final dock = _multi && picked.isNotEmpty
        ? OmniBottomDock(
            key: const ValueKey('kho-stock-dock'),
            action: OmniTintedButtons(
              child: FilledButton(
                key: const ValueKey('kho-stock-sell-picked'),
                onPressed: () => _sell(picked, meta),
                child: Text('Bán / Đặt trước · ${picked.length} cây'),
              ),
            ),
          )
        : null;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: OmniAppBar(
        title: 'Tồn kho',
        bottom: OmniSearchBottom(
          key: ValueKey('kho-stock-search-${_tab == KhoStockTab.items}'),
          hint: _tab == KhoStockTab.items
              ? 'Tìm mã, model'
              : 'Tìm serial, model',
          initialValue: f.q,
          onChanged: (v) => _filter.update(
            (f) => (
              q: v,
              kindId: f.kindId,
              work: f.work,
              supplierId: f.supplierId,
            ),
          ),
        ),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: OmniTopBarOverlap.wrap(
          child: Builder(
            builder: (context) {
              final top = OmniTopBarOverlap.of(context);
              return NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (_tab != KhoStockTab.items &&
                      n.metrics.extentAfter < 400) {
                    ref
                        .read(khoUnitsProvider(_tab).notifier)
                        .loadMore()
                        .ignore();
                  }
                  return false;
                },
                child: RefreshIndicator(
                  edgeOffset: top,
                  onRefresh: () async => bumpInventory(ref),
                  child: CustomScrollView(
                    key: const ValueKey('kho-stock-scroll'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          top + 4,
                          16,
                          dock == null
                              ? OmniFabLayer.listBottom(context, hasFab: false)
                              : OmniDockLayer.listBottom(context),
                        ),
                        sliver: SliverMainAxisGroup(slivers: slivers),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _pendingBanner(int n) {
    final (fg, bg) = OmniTone.warning.of(context);
    final codes = [
      for (final d
          in ref.watch(khoAdjustListProvider(true)).valueOrNull ??
              const <KhoAdjustDoc>[])
        d.code,
    ];
    return OmniGroupSection(
      key: const ValueKey('kho-adjust-banner'),
      children: [
        OmniGroupRow(
          leading: OmniIconTile(
            LucideIcons.clipboardList,
            color: fg,
            background: bg,
          ),
          title: '$n phiếu điều chỉnh chờ duyệt',
          subtitle: codes.take(3).join(' · '),
          onTap: () => context.pushNamed(InventoryRoutes.khoAdjust),
        ),
      ],
    );
  }

  /// Khối tổng theo phân đoạn. Giá lẻ cộng trên danh sách nên chỉ hiện khi đã
  /// tải hết (cộng một trang là số sai); vốn và số cây lấy từ server.
  Widget _hero(KhoUnitSummary? s, KhoMoiPerms perms) {
    if (_tab == KhoStockTab.items) {
      final items = ref.watch(khoItemsProvider).valueOrNull;
      final incoming = items?.fold<int>(0, (a, i) => a + i.incoming);
      final value = s?.itemValue;
      return OmniTotalCard(
        key: const ValueKey('kho-stock-hero'),
        label: value != null ? 'Giá trị tồn' : 'Còn bán',
        amount: value != null
            ? KhoUi.vnd(value)
            : (s == null ? '—' : KhoUi.pieces(s.itemAvailable)),
        stats: [
          OmniTotalStat(
            value: s == null ? '—' : KhoUi.pieces(s.itemQty),
            label: 'Tồn',
          ),
          OmniTotalStat(
            value: s == null ? '—' : KhoUi.pieces(s.itemHeld),
            label: 'Đã giữ',
          ),
          OmniTotalStat(
            value: incoming == null ? '—' : KhoUi.pieces(incoming),
            label: 'Sắp về',
          ),
        ],
      );
    }
    final list = ref.watch(khoUnitsProvider(_tab)).valueOrNull;
    final retail = list != null && list.complete
        ? list.items.fold<double>(0, (a, u) => a + (u.rt ?? 0))
        : null;
    final cost = _tab == KhoStockTab.available
        ? s?.costAvailable
        : s?.costReserved;
    final count = _tab == KhoStockTab.available ? s?.available : s?.reserved;
    return OmniTotalCard(
      key: const ValueKey('kho-stock-hero'),
      label: 'Giá lẻ',
      amount: retail == null ? '—' : KhoUi.vnd(retail),
      stats: [
        if (perms.cost && cost != null)
          OmniTotalStat(value: KhoUi.vnd(cost), label: 'Vốn', flex: 14),
        OmniTotalStat(
          value: count == null ? '—' : KhoUi.units(count),
          label: _tab.label,
          flex: 10,
        ),
        OmniTotalStat(
          key: const ValueKey('kho-stock-aged'),
          value: s == null ? '—' : KhoUi.units(s.aged),
          label: 'Tồn lâu',
          warning: (s?.aged ?? 0) > 0,
          flex: 10,
          // Đợt 5 (câu 40, artifact `a-aged`): ô Tồn lâu mở màn Tồn lâu.
          onTap: () =>
              GoRouter.maybeOf(context)?.pushNamed(InventoryRoutes.khoAged),
        ),
      ],
    );
  }

  List<Widget> _unitSlivers(KhoMeta meta, bool canSell, int filters) {
    final res = ref.watch(khoUnitsProvider(_tab));
    final state = res.valueOrNull;
    if (state == null) {
      return [
        SliverToBoxAdapter(
          child: res.hasError
              ? OmniErrorView(
                  error: res.error!,
                  onRetry: () => ref.invalidate(khoUnitsProvider(_tab)),
                )
              : const InvSkeleton(count: 5, height: 64),
        ),
      ];
    }
    final f = ref.read(khoStockFilterProvider);
    if (state.items.isEmpty) {
      if (filters > 0 || f.q.trim().isNotEmpty) {
        return [
          SliverToBoxAdapter(
            child: OmniEmptyState.filtered(
              title: 'Không có cây khớp',
              onAction: () => _filter.update(
                (_) => (q: f.q, kindId: null, work: null, supplierId: null),
              ),
            ),
          ),
        ];
      }
      return [
        SliverToBoxAdapter(
          child: _tab == KhoStockTab.available
              ? OmniEmptyState(
                  key: const ValueKey('kho-stock-empty'),
                  icon: LucideIcons.box,
                  title: 'Kho chưa có cây',
                  message: 'Cây vào khi nhận lô hoặc nhập kho trên web.',
                  actionLabel: 'Xem lô hàng',
                  onAction: () => GoRouter.maybeOf(
                    context,
                  )?.goNamed(InventoryRoutes.khoLots),
                )
              : const OmniEmptyState(
                  compact: true,
                  icon: LucideIcons.bookmark,
                  title: 'Không có cây đang giữ',
                ),
        ),
      ];
    }

    // Gom theo loại, theo thứ tự loại của `/kho/meta`; loại lạ cuối cùng.
    final order = {for (final (i, k) in meta.kinds.indexed) k.id: i};
    final groups = <String, List<KhoUnit>>{};
    for (final u in state.items) {
      (groups[u.kindId] ??= []).add(u);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => (order[a] ?? 999).compareTo(order[b] ?? 999));
    final canPick = canSell && _tab == KhoStockTab.available;

    return [
      for (final (gi, key) in keys.indexed) ...[
        if (gi > 0)
          const SliverToBoxAdapter(
            child: SizedBox(height: OmniGroupSection.gap),
          ),
        OmniSliverGroup(
          key: ValueKey('kho-group-$key'),
          title: '${meta.kindName(key) ?? 'Khác'} · ${groups[key]!.length}',
          dividerIndent: 16,
          trailingTitle: gi == 0 && canPick
              ? TextButton(
                  key: const ValueKey('kho-stock-multi'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () => setState(() {
                    _multi = !_multi;
                    _picked.clear();
                  }),
                  child: Text(_multi ? 'Xong' : 'Chọn'),
                )
              : null,
          itemCount: groups[key]!.length,
          itemBuilder: (context, i) {
            final u = groups[key]![i];
            return OmniMoneyRow(
              key: ValueKey('kho-unit-${u.id}'),
              title: u.name,
              amount: KhoUi.vnd(u.rt),
              subtitle: KhoUi.unitSubtitle(context, u),
              status: OmniStatusLabel(
                label: u.work.label,
                tone: KhoUi.workTone(u.work),
              ),
              selected: _multi && _picked.contains(u.id),
              onTap: () {
                if (_multi) {
                  setState(() {
                    if (!_picked.remove(u.id)) _picked.add(u.id);
                  });
                  return;
                }
                GoRouter.maybeOf(context)?.pushNamed(
                  InventoryRoutes.khoUnit,
                  pathParameters: {'unitId': u.id},
                );
              },
            );
          },
        ),
      ],
      if (state.loadingMore)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator.adaptive()),
          ),
        ),
    ];
  }

  List<Widget> _itemSlivers(KhoMeta meta, bool canSell, int filters) {
    final res = ref.watch(khoItemsProvider);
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
    final shown = items.where(_shownItem).toList();
    if (shown.isEmpty) {
      final f = ref.read(khoStockFilterProvider);
      return [
        SliverToBoxAdapter(
          child: filters > 0 || f.q.trim().isNotEmpty
              ? OmniEmptyState.filtered(
                  title: 'Không có mã khớp',
                  onAction: () => _filter.update(
                    (_) => (q: f.q, kindId: null, work: null, supplierId: null),
                  ),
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
              amount: KhoUi.vnd(i.rt),
              subtitle: Text(sub),
              status: i.soldOut
                  ? const OmniStatusLabel(label: 'Hết', tone: OmniTone.danger)
                  : OmniStatusLabel(
                      label: 'Còn ${i.available}',
                      tone: OmniTone.info,
                    ),
              // Chỉ xem + Bán (câu 24); hết còn bán thì không chọn được (câu 3).
              onTap: canSell && !i.soldOut ? () => _sellItem(i) : null,
            );
          },
        ),
      ],
    ];
  }
}
