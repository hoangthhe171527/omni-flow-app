import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/files/file_io.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../plans/plans.dart';
import '../../tasks/application/tasks_providers.dart';
import '../application/inventory_providers.dart';
import '../application/kho_inbound_providers.dart';
import '../application/kho_providers.dart';
import '../domain/kho_lot_models.dart' show KhoLot, KhoSupplier;
import '../domain/kho_models.dart';
import '../routes.dart';
import 'create_order/open_create_order.dart';
import 'kho_purchase_forms.dart' show showKhoInboundMenu;
import 'widgets/inventory_ui.dart';
import 'widgets/kho_ui.dart';
import 'widgets/kho_stock_sheets.dart';

part 'kho_stock_actions.dart';
part 'kho_stock_slivers.dart';

/// Tồn kho (KHO-1, artifact `kho.src.html` › kho-stock, kho-stock-filter,
/// kho-stock-values, kho-stock-select, kho-stock-more, kho-stock-view,
/// kho-stock-group, kho-transfer, kho-states — duyệt 07/12/2026; web
/// `omni-flow/src/modules/kho/ui/app/stock-page.tsx`):
///
/// - Ô tìm "Model, serial, hãng" + nút Quét serial; viên Lọc · N rồi năm phân
///   đoạn Còn bán · Đã giữ cho đơn · Dành bán lẻ · Tồn lâu · Tất cả (số từ
///   `/kho/units/summary`); điều kiện đang lọc thành viên có ✕.
/// - Khối tổng: Giá lẻ (cộng khi đã tải hết) · Vốn (`kho.cost`) · Đã giữ cho
///   đơn · Tồn lâu (chạm mở báo cáo).
/// - Cây gom theo loại; dòng phụ theo "Cột hiển thị". Chạm giữ (hoặc "Chọn")
///   → chọn nhiều, khay "N cây · Thao tác": Dành bán lẻ / Bỏ (`kho.write`),
///   Chuyển kho (`kho.write` + nhiều kho), Thêm vào đơn (`orders.write` +
///   `inventory.reserve`), Sửa nhanh (`kho.adjust`, một cây), Xuất Excel.
/// - ⋯: Gom theo mã · Cột hiển thị · Xuất Excel · Danh mục hàng · Hàng mới.
///
/// [lotId]: mở sẵn lọc theo lô (lối "Xem cây của lô trong Tồn kho").
///
/// [q]: tìm sẵn (lối "Xem N cây" của Danh mục hàng, KHO-3); [allTabs]: mở ở
/// phân đoạn Tất cả.
class KhoStockPage extends ConsumerStatefulWidget {
  const KhoStockPage({
    super.key,
    this.lotId,
    this.q,
    this.allTabs = false,
    this.readOnlySales = false,
  });

  final String? lotId;
  final String? q;
  final bool allTabs;

  /// Mở từ Bán hàng › Tồn kho (Artifact L6775-6789): chỉ xem để bán, ẩn giá vốn
  /// và thao tác sửa/nhập Kho, ưu tiên 1 chạm Thêm vào đơn.
  final bool readOnlySales;

  @override
  ConsumerState<KhoStockPage> createState() => _KhoStockPageState();
}

String _vnd(num? n) => n == null ? '—' : Formatters.vnd(n.round());

/// Một mục menu: khoá, icon, nhãn, chữ phụ bên phải, bật, vạch kẻ trên.
typedef _MenuItem = ({
  String key,
  IconData icon,
  String label,
  String? note,
  bool enabled,
  bool divider,
});

_MenuItem _item(
  String key,
  IconData icon,
  String label, {
  String? note,
  bool enabled = true,
  bool divider = false,
}) => (
  key: key,
  icon: icon,
  label: label,
  note: note,
  enabled: enabled,
  divider: divider,
);

/// 6 phân đoạn khi mở từ Bán hàng (`readOnlySales: true`, đồng bộ Web Đợt 2).
enum _SalesStockPill {
  available('available', 'Còn bán'),
  ready('ready', 'Sẵn sàng giao'),
  reserved('reserved', 'Đã giữ cho đơn'),
  retail('retail', 'Chỉ bán lẻ'),
  items('items', 'Hàng mới'),
  all('all', 'Trong kho');

  const _SalesStockPill(this.wire, this.label);
  final String wire;
  final String label;
}

/// Mức lọc khoảng giá 1 chạm (WCAG 2.5.7 — không bắt buộc kéo thanh trượt).
const _salesPricePresets = <({String label, int? min, int? max})>[
  (label: 'Tất cả', min: null, max: null),
  (label: 'Dưới 10.000.000 đ', min: null, max: 10000000),
  (label: '10.000.000 – 30.000.000 đ', min: 10000000, max: 30000000),
  (label: '30.000.000 – 60.000.000 đ', min: 30000000, max: 60000000),
  (label: 'Trên 60.000.000 đ', min: 60000000, max: null),
];

class _KhoStockPageState extends ConsumerState<KhoStockPage> {
  late KhoStockQuery _q = KhoStockQuery(
    tab: widget.lotId != null || widget.allTabs
        ? KhoStockTab.all
        : KhoStockTab.available,
    lotId: widget.lotId,
    q: widget.q?.trim() ?? '',
  );
  _SalesStockPill _salesPill = _SalesStockPill.available;
  int? _priceMin;
  int? _priceMax;
  bool _grouped = false;
  bool _selecting = false;
  final _picked = <String>{};
  bool _busy = false;

  bool get _hasPriceFilter => _priceMin != null || _priceMax != null;

  String get _priceFilterLabel {
    if (!_hasPriceFilter) return 'Giá: Tất cả';
    for (final p in _salesPricePresets) {
      if (p.min == _priceMin && p.max == _priceMax) return p.label;
    }
    if (_priceMin != null && _priceMax != null) {
      return '${_vnd(_priceMin)} – ${_vnd(_priceMax)}';
    }
    if (_priceMin != null) return 'Từ ${_vnd(_priceMin)}';
    return 'Đến ${_vnd(_priceMax)}';
  }

  void _selectSalesPill(_SalesStockPill pill) {
    setState(() {
      _salesPill = pill;
      _picked.clear();
      _q = switch (pill) {
        _SalesStockPill.available => _q.copyWith(
          tab: KhoStockTab.available,
          work: null,
          channel: null,
        ),
        _SalesStockPill.ready => _q.copyWith(
          tab: KhoStockTab.available,
          work: KhoWork.done,
          channel: null,
        ),
        _SalesStockPill.reserved => _q.copyWith(
          tab: KhoStockTab.reserved,
          work: null,
          channel: null,
        ),
        _SalesStockPill.retail => _q.copyWith(
          tab: KhoStockTab.all,
          work: null,
          channel: KhoStockChannel.retail,
        ),
        _SalesStockPill.all => _q.copyWith(
          tab: KhoStockTab.all,
          work: null,
          channel: null,
        ),
        _SalesStockPill.items => _q,
      };
    });
  }

  bool _matchesPrice(double? rt, double? ws) {
    if (!_hasPriceFilter) return true;
    final p = rt ?? ws;
    if (p == null) return false;
    if (_priceMin != null && p < _priceMin!) return false;
    if (_priceMax != null && p > _priceMax!) return false;
    return true;
  }

  Future<void> _openPriceFilterSheet() async {
    final picked = await showOmniSheet<({int? min, int? max})>(
      context: context,
      radius: OmniFilterHeader.sheetRadius,
      builder: (sheetCtx) => _PriceFilterSheet(min: _priceMin, max: _priceMax),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _priceMin = picked.min;
      _priceMax = picked.max;
    });
  }

  /// Truy vấn của danh sách: gom theo mã cần cây cùng mã đứng liền nhau →
  /// mặc định sắp theo tên hàng (như web).
  KhoStockQuery get _listQuery =>
      _grouped && _q.sort == null ? _q.copyWith(sort: KhoStockSort.name) : _q;

  void _setQuery(KhoStockQuery q) => setState(() {
    _q = q;
    _picked.clear();
  });

  void _startSelect([String? id]) => setState(() {
    _selecting = true;
    if (id != null) _picked.add(id);
  });

  void _exitSelect() => setState(() {
    _selecting = false;
    _picked.clear();
  });

  List<KhoUnit> get _loaded =>
      ref.read(khoUnitsProvider(_listQuery)).valueOrNull?.items ??
      const <KhoUnit>[];

  List<KhoUnit> get _pickedUnits => [
    for (final u in _loaded)
      if (_picked.contains(u.id)) u,
  ];

  // ------------------------------------------------------------ dựng màn

  @override
  Widget build(BuildContext context) {
    final rawPerms = ref.watch(khoPermsProvider);
    final perms = widget.readOnlySales
        ? KhoPerms(read: rawPerms.read)
        : rawPerms;
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Tồn kho'),
        body: OmniEmptyState(
          key: ValueKey('kho-stock-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final summary = ref.watch(khoStockSummaryProvider(_q.summaryKey));
    final s = summary.valueOrNull;
    final pending = widget.readOnlySales
        ? 0
        : ref.watch(khoAdjustPendingCountProvider);
    final urgent = widget.readOnlySales || _selecting
        ? const <KhoUrgentUnit>[]
        : (ref.watch(khoUrgentUnitsProvider).valueOrNull ?? const []);
    final held = _selecting ? khoHeldCount(_pickedUnits) : 0;

    final slivers = <Widget>[
      if (urgent.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: OmniBanner(
            key: const ValueKey('kho-stock-urgent'),
            tone: OmniBannerTone.warning,
            title: '${urgent.length} ${Vocab.unit} cần tân trang gấp',
            message: [
              urgent.first.name,
              if (urgent.first.orderCode != null) urgent.first.orderCode!,
              if (urgent.length > 1)
                'và ${urgent.length - 1} ${Vocab.unit} khác',
            ].join(' · '),
            actionLabel: 'Xem',
            onAction: () => GoRouter.maybeOf(context)?.pushNamed(
              InventoryRoutes.khoUnit,
              pathParameters: {'unitId': urgent.first.id},
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      ],
      if (pending > 0 && !_selecting) ...[
        SliverToBoxAdapter(child: _pendingBanner(pending)),
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      ],
      if (_selecting && held > 0 && perms.write) ...[
        SliverToBoxAdapter(
          child: OmniBanner(
            key: const ValueKey('kho-stock-held'),
            message: '$held ${Vocab.unit} đang giữ cho đơn sẽ được bỏ qua.',
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      ],
      SliverToBoxAdapter(
        child: widget.readOnlySales
            ? OmniPillFilter(
                key: const ValueKey('sales-stock-tabs'),
                padding: EdgeInsets.zero,
                semanticsLabel: 'Phân đoạn Tồn kho bán hàng',
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OmniFilterLeadPill(
                      key: const ValueKey('kho-stock-filter'),
                      count: _q.filterCount + (_hasPriceFilter ? 1 : 0),
                      onTap: _openFilters,
                    ),
                    const SizedBox(width: OmniSpacing.xs),
                    OmniFilterPill(
                      key: const ValueKey('sales-stock-price-btn'),
                      label: _hasPriceFilter ? 'Giá · 1' : 'Giá: Tất cả',
                      selected: _hasPriceFilter,
                      onTap: _openPriceFilterSheet,
                    ),
                  ],
                ),
                items: [
                  for (final t in _SalesStockPill.values)
                    OmniPillFilterItem(
                      t.label,
                      tally: switch (t) {
                        _SalesStockPill.available => s?.tabs['available'],
                        _SalesStockPill.reserved => s?.tabs['reserved'],
                        _SalesStockPill.all => s?.tabs['all'],
                        _SalesStockPill.retail => s?.tabs['retail'],
                        _SalesStockPill.items =>
                          ref
                              .watch(khoItemsProvider)
                              .valueOrNull
                              ?.where((i) => i.qty > 0 || i.available > 0)
                              .length,
                        _SalesStockPill.ready => null,
                      },
                      key: ValueKey('sales-stock-tab-${t.wire}'),
                    ),
                ],
                index: _salesPill.index,
                onChanged: (i) => _selectSalesPill(_SalesStockPill.values[i]),
              )
            : OmniPillFilter(
                key: const ValueKey('kho-stock-tabs'),
                padding: EdgeInsets.zero,
                semanticsLabel: 'Phân đoạn Tồn kho',
                leading: OmniFilterLeadPill(
                  key: const ValueKey('kho-stock-filter'),
                  count: _q.filterCount,
                  onTap: _openFilters,
                ),
                items: [
                  for (final t in KhoStockTab.values)
                    OmniPillFilterItem(
                      t.label,
                      tally: s?.tabs[t.wire],
                      key: ValueKey('kho-tab-${t.wire}'),
                    ),
                ],
                index: _q.tab.index,
                onChanged: (i) =>
                    _setQuery(_q.copyWith(tab: KhoStockTab.values[i])),
              ),
      ),
      SliverToBoxAdapter(
        child: OmniActiveFilterRow(
          filters: _active(meta),
          padding: EdgeInsets.zero,
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      if (!_grouped && !widget.readOnlySales) ...[
        SliverToBoxAdapter(child: _hero(s, perms)),
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      ],
      if (widget.readOnlySales && _salesPill == _SalesStockPill.items)
        ..._salesItemsSlivers(meta)
      else
        ..._listSlivers(meta, perms, s),
    ];

    final dock = _selecting
        ? OmniBottomDock(
            key: const ValueKey('kho-stock-dock'),
            title: KhoUi.units(_picked.length),
            action: Builder(
              builder: (anchor) => FilledButton(
                key: const ValueKey('kho-stock-actions'),
                onPressed: _picked.isEmpty || _busy
                    ? null
                    : () => _actions(anchor, meta),
                child: const Text('Thao tác', maxLines: 1),
              ),
            ),
          )
        : null;

    // Nút + "Nhập hàng" (artifact kho-stock, KHO-4): menu năm cách nhập như
    // khay Nhập kho; ẩn khi đang chọn nhiều hoặc không có quyền nhập nào.
    final inbound = ref.watch(khoInboundPermsProvider);
    final fab = !_selecting && !widget.readOnlySales && inbound.canInbound
        ? OmniLiquidFab(
            key: const ValueKey('kho-stock-inbound'),
            tooltip: 'Nhập hàng',
            onPressed: (anchor) => showKhoInboundMenu(anchor, context, inbound),
          )
        : null;

    final PreferredSizeWidget appBar = _selecting
        ? _selectBar()
        : OmniAppBar(
            title: 'Tồn kho',
            tabs: OmniPageTabs.of(context, InventoryRoutes.khoStock),
            actions: [
              Builder(
                builder: (anchor) => IconButton(
                  key: const ValueKey('kho-stock-more'),
                  tooltip: 'Thêm',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: () => _more(anchor, meta),
                  icon: OmniMoreIcon(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
            bottom: OmniSearchBottom(
              fieldKey: const ValueKey('kho-stock-search'),
              hint: 'Model, serial, hãng',
              initialValue: _q.q,
              onChanged: (v) => _setQuery(_q.copyWith(q: v)),
              trailing: IconButton(
                key: const ValueKey('kho-stock-scan'),
                tooltip: 'Quét serial',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: () => GoRouter.maybeOf(
                  context,
                )?.pushNamed(InventoryRoutes.khoStockScan),
                icon: const Icon(
                  LucideIcons.scanBarcode,
                  size: OmniIconSize.md,
                ),
              ),
            ),
          );

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _exitSelect();
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: appBar,
        body: OmniFabLayer(
          fab: fab,
          body: OmniDockLayer(
            dock: dock,
            body: OmniTopBarOverlap.wrap(
              child: Builder(
                builder: (context) {
                  final top = OmniTopBarOverlap.of(context);
                  return NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n.metrics.extentAfter < 400) {
                        ref
                            .read(khoUnitsProvider(_listQuery).notifier)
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
                              OmniSpacing.lg,
                              top + OmniSpacing.xs,
                              OmniSpacing.lg,
                              dock == null
                                  ? OmniFabLayer.listBottom(
                                      context,
                                      hasFab: fab != null,
                                    )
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
        ),
      ),
    );
  }

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}

class _PriceFilterSheet extends StatefulWidget {
  const _PriceFilterSheet({required this.min, required this.max});

  final int? min;
  final int? max;

  @override
  State<_PriceFilterSheet> createState() => _PriceFilterSheetState();
}

class _PriceFilterSheetState extends State<_PriceFilterSheet> {
  late int? _min = widget.min;
  late int? _max = widget.max;

  @override
  Widget build(BuildContext context) {
    final any = _min != null || _max != null;
    return OmniSheetBody(
      header: OmniFilterHeader(
        title: 'Lọc khoảng giá',
        resetKey: const ValueKey('sales-price-reset'),
        padding: const EdgeInsets.fromLTRB(22, 4, 12, 4),
        onReset: any
            ? () => setState(() {
                _min = null;
                _max = null;
              })
            : null,
      ),
      footer: FilledButton(
        key: const ValueKey('sales-price-apply'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: () => Navigator.of(context).pop((min: _min, max: _max)),
        child: const Text('Áp dụng bộ lọc'),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
          child: Text(
            'Chọn nhanh (1 chạm)',
            style: OmniType.caption.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          child: Wrap(
            spacing: OmniSpacing.sm,
            runSpacing: OmniSpacing.xs,
            children: [
              for (final p in _salesPricePresets)
                OmniFilterPill(
                  key: ValueKey('sales-price-preset-${p.label}'),
                  label: p.label,
                  selected: p.min == _min && p.max == _max,
                  onTap: () => setState(() {
                    _min = p.min;
                    _max = p.max;
                  }),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
