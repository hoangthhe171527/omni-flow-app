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
import '../application/kho_moi_providers.dart';
import '../domain/kho_lot_models.dart' show KhoLot, KhoSupplier;
import '../domain/kho_moi_adapters.dart';
import '../routes.dart';
import 'kho_purchase_forms.dart' show showKhoInboundMenu;
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/kho_stock_sheets.dart';
import 'widgets/sell_sheet.dart';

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
///   Chuyển kho (`kho.write` + nhiều kho), Bán / Đặt trước (`orders.write` +
///   `inventory.reserve`), Sửa nhanh (`kho.adjust`, một cây), Xuất Excel.
/// - ⋯: Gom theo mã · Cột hiển thị · Xuất Excel · Danh mục hàng · Hàng mới.
///
/// [lotId]: mở sẵn lọc theo lô (lối "Xem cây của lô trong Tồn kho").
///
/// [q]: tìm sẵn (lối "Xem N cây" của Danh mục hàng, KHO-3); [allTabs]: mở ở
/// phân đoạn Tất cả.
class KhoStockPage extends ConsumerStatefulWidget {
  const KhoStockPage({super.key, this.lotId, this.q, this.allTabs = false});

  final String? lotId;
  final String? q;
  final bool allTabs;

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

class _KhoStockPageState extends ConsumerState<KhoStockPage> {
  late KhoStockQuery _q = KhoStockQuery(
    tab: widget.lotId != null || widget.allTabs
        ? KhoStockTab.all
        : KhoStockTab.available,
    lotId: widget.lotId,
    q: widget.q?.trim() ?? '',
  );
  bool _grouped = false;
  bool _selecting = false;
  final _picked = <String>{};
  bool _busy = false;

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

  // ------------------------------------------------------------ hành động

  Future<String?> _menu(
    BuildContext anchor,
    List<_MenuItem> items, {
    required Key menuKey,
    required String label,
  }) {
    final box = anchor.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return Future.value();
    return showOmniAnchoredMenu<String>(
      context: anchor,
      anchor: box.localToGlobal(Offset.zero) & box.size,
      width: 260,
      menuKey: menuKey,
      semanticsLabel: label,
      builder: (menu) {
        final muted = Theme.of(menu).colorScheme.onSurfaceVariant;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final i in items)
              OmniAnchoredMenuItem(
                key: ValueKey('kho-menu-${i.key}'),
                icon: i.icon,
                label: i.label,
                divider: i.divider,
                trailing: i.note == null
                    ? null
                    : Text(
                        i.note!,
                        style: OmniType.caption.copyWith(color: muted),
                      ),
                onTap: i.enabled ? () => Navigator.of(menu).pop(i.key) : null,
              ),
          ],
        );
      },
    );
  }

  /// ⋯ của Tồn kho (artifact kho-stock-more; web `stock-page.tsx:371-406`).
  /// Danh mục hàng mở màn KHO-3; Nhập từ Excel (KHO-4) chỉ khi API có
  /// `kho.nhap-ton` và người dùng có `kho.adjust` (như web).
  Future<void> _more(BuildContext anchor, KhoMeta meta) async {
    final perms = ref.read(khoMoiPermsProvider);
    final canImport = ref.read(khoInboundPermsProvider).import;
    final total = ref.read(khoUnitsProvider(_listQuery)).valueOrNull?.total;
    final pick = await _menu(
      anchor,
      [
        _item(
          'group',
          LucideIcons.layoutGrid,
          _grouped ? 'Bỏ gom theo mã' : 'Gom theo mã',
        ),
        _item('cols', LucideIcons.columns3, 'Cột hiển thị'),
        _item(
          'export',
          LucideIcons.fileDown,
          'Xuất Excel',
          note: total == null ? null : KhoUi.units(total),
          enabled: (total ?? 0) > 0 && !_busy,
        ),
        if (canImport)
          _item('import', LucideIcons.fileUp, 'Nhập từ Excel', divider: true),
        _item(
          'catalog',
          LucideIcons.listTree,
          'Danh mục hàng',
          divider: !canImport,
        ),
        _item('newGoods', LucideIcons.packagePlus, 'Hàng mới'),
      ],
      menuKey: const Key('kho-stock-more-menu'),
      label: 'Thêm thao tác Tồn kho',
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'group':
        setState(() {
          _grouped = !_grouped;
          _picked.clear();
        });
      case 'cols':
        await showKhoStockViewSheet(
          context,
          cost: perms.cost,
          multi: meta.multiWarehouse,
        );
      case 'export':
        await _export(null, meta);
      case 'import':
        await GoRouter.maybeOf(
          context,
        )?.pushNamed(InventoryRoutes.khoStockImport);
      case 'catalog':
        await GoRouter.maybeOf(context)?.pushNamed(InventoryRoutes.khoCatalog);
      case 'newGoods':
        await GoRouter.maybeOf(context)?.pushNamed(InventoryRoutes.khoNewGoods);
    }
  }

  /// Thao tác của các cây đã chọn (artifact kho-stock-select). Mỗi mục chỉ
  /// hiện khi đủ quyền API.
  Future<void> _actions(BuildContext anchor, KhoMeta meta) async {
    final perms = ref.read(khoMoiPermsProvider);
    final canSell = ref.read(inventoryPermsProvider).sell;
    final picked = _pickedUnits;
    final held = khoHeldCount(picked);
    final sellable = picked.where((u) => u.sale == KhoSale.available).length;
    final pick = await _menu(
      anchor,
      [
        if (perms.write) ...[
          _item(
            'retailOn',
            LucideIcons.check,
            'Dành bán lẻ',
            note: KhoUi.units(picked.length - held),
            enabled: picked.length > held,
          ),
          _item(
            'retailOff',
            LucideIcons.x,
            'Bỏ dành bán lẻ',
            enabled: picked.length > held,
          ),
          if (meta.multiWarehouse)
            _item('transfer', LucideIcons.arrowUpDown, 'Chuyển kho'),
        ],
        if (canSell)
          _item(
            'sell',
            LucideIcons.shoppingCart,
            'Bán / Đặt trước',
            note: KhoUi.units(sellable),
            enabled: sellable > 0,
          ),
        if (perms.adjust && picked.length == 1)
          _item('edit', LucideIcons.pencil, 'Sửa nhanh'),
        // Đưa vào xưởng (artifact viec-dua-xuong, VIEC-1): mỗi cây một việc
        // trong kế hoạch + nhóm việc đã chọn (`POST /tasks/from-units`).
        if (ref.read(taskAccessProvider).canCreate)
          _item(
            'workshop',
            LucideIcons.hammer,
            'Đưa vào xưởng',
            note: KhoUi.units(picked.length),
          ),
        _item('export', LucideIcons.fileDown, 'Xuất Excel', enabled: !_busy),
      ],
      menuKey: const Key('kho-stock-actions-menu'),
      label: 'Thao tác với ${Vocab.unit} đã chọn',
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'retailOn' || 'retailOff':
        await _retail(picked, pick == 'retailOn');
      case 'transfer':
        if (await showKhoTransferSheet(context, units: picked) && mounted) {
          _exitSelect();
        }
      case 'sell':
        final ok = await openSellSheet(
          context,
          units: [
            for (final u in picked)
              if (u.sale == KhoSale.available)
                khoUnitAsInventory(u, kindName: meta.kindName(u.kindId)),
          ],
        );
        if (ok && mounted) _exitSelect();
      case 'edit':
        if (await showKhoQuickEditSheet(context, unit: picked.single) &&
            mounted) {
          _exitSelect();
        }
      case 'workshop':
        final ok = await showSendToWorkshopSheet(
          context,
          units: [
            for (final u in picked)
              (
                id: u.id,
                label: [
                  u.name,
                  u.serial,
                ].where((s) => s.isNotEmpty).join(' · '),
                note: u.lotText,
                busy: const {
                  KhoWork.todo,
                  KhoWork.doing,
                  KhoWork.issue,
                }.contains(u.work),
              ),
          ],
        );
        if (ok && mounted) _exitSelect();
      case 'export':
        await _export(picked, meta);
    }
  }

  Future<void> _retail(List<KhoUnit> picked, bool on) async {
    if (picked.length > khoRetailMax) {
      showOmniToast(context, 'Mỗi lần đổi tối đa $khoRetailMax ${Vocab.unit}.');
      return;
    }
    setState(() => _busy = true);
    try {
      final n = await ref.read(khoStockActionsProvider).setRetail([
        for (final u in picked) u.id,
      ], on);
      if (!mounted) return;
      showOmniToast(context, khoRetailDoneText(n, khoHeldCount(picked)));
      _exitSelect();
    } on Object catch (e) {
      if (mounted) showOmniToast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Xuất Excel: [units] đã chọn, hoặc mọi cây khớp phân đoạn + lọc (không
  /// chỉ phần đã tải — web `fetchAllKhoUnits`).
  Future<void> _export(List<KhoUnit>? units, KhoMeta meta) async {
    setState(() => _busy = true);
    try {
      final perms = ref.read(khoMoiPermsProvider);
      final all =
          units ?? await ref.read(khoStockActionsProvider).fetchAll(_listQuery);
      final rows = khoStockExcelRows(
        all,
        kindName: meta.kindName,
        warehouseName: meta.multiWarehouse ? meta.warehouseName : null,
        cost: perms.cost,
        kinds: [
          for (final k in meta.kinds)
            if (!k.byQty) k,
        ],
      );
      final file = khoStockExcelFile(ref.read(khoTodayProvider));
      final done = await ref.read(bytesFileSaverProvider)(
        fileName: file,
        bytes: buildXlsx('Tồn kho', rows),
      );
      if (done && mounted) {
        showOmniToast(context, 'Đã lưu $file · ${KhoUi.units(rows.length)}');
      }
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } on Object catch (e) {
      if (mounted) showOmniToast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openFilters() async {
    final q = await showKhoStockFilterSheet(context, query: _q);
    if (q != null && mounted) _setQuery(q);
  }

  // ------------------------------------------------------------ dựng màn

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoMoiPermsProvider);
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
    final pending = ref.watch(khoAdjustPendingCountProvider);
    final held = _selecting ? khoHeldCount(_pickedUnits) : 0;

    final slivers = <Widget>[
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
        child: OmniPillFilter(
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
          onChanged: (i) => _setQuery(_q.copyWith(tab: KhoStockTab.values[i])),
        ),
      ),
      SliverToBoxAdapter(
        child: OmniActiveFilterRow(
          filters: _active(meta),
          padding: EdgeInsets.zero,
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      if (!_grouped) ...[
        SliverToBoxAdapter(child: _hero(s, perms)),
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      ],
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
    final fab = !_selecting && inbound.canInbound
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
                  icon: Icon(
                    LucideIcons.ellipsis,
                    size: OmniIconSize.md,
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

  /// Thanh trên khi chọn nhiều: ✕ (Huỷ) · "N đã chọn" · Cả trang / Bỏ chọn.
  PreferredSizeWidget _selectBar() {
    final loaded = _loaded;
    final all =
        loaded.isNotEmpty && loaded.every((u) => _picked.contains(u.id));
    return OmniTopBar(
      key: const ValueKey('kho-stock-selectbar'),
      semanticsTitle: '${_picked.length} đã chọn',
      onBack: _exitSelect,
      backIcon: LucideIcons.x,
      showBell: false,
      showAccount: false,
      actions: [
        OmniGlassAction(
          child: TextButton(
            key: const ValueKey('kho-stock-pick-all'),
            onPressed: () => setState(() {
              if (all) {
                _picked.clear();
              } else {
                _picked.addAll([for (final u in loaded) u.id]);
              }
            }),
            child: Text(all ? 'Bỏ chọn' : 'Cả trang'),
          ),
        ),
      ],
    );
  }

  /// Điều kiện đang lọc → viên mực có ✕.
  List<OmniActiveFilter> _active(KhoMeta meta) {
    final q = _q;
    OmniActiveFilter chip(String id, String label, KhoStockQuery next) => (
      label: label,
      key: ValueKey('kho-active-$id'),
      onRemove: () => _setQuery(next),
    );
    final lots = q.lotId == null
        ? const <KhoLot>[]
        : ref.watch(khoLotsProvider).valueOrNull ?? const <KhoLot>[];
    final sups = q.supplierId == null || q.supplierId == khoNoSupplier
        ? const <KhoSupplier>[]
        : ref.watch(khoSuppliersProvider).valueOrNull ?? const <KhoSupplier>[];
    return [
      if (_grouped)
        (
          label: 'Gom theo mã',
          key: const ValueKey('kho-active-group'),
          onRemove: () => setState(() => _grouped = false),
        ),
      if (q.kindId case final k?)
        chip('kind', meta.kindName(k) ?? 'Loại', q.copyWith(kindId: null)),
      if (q.work case final w?) chip('work', w.label, q.copyWith(work: null)),
      if (q.warehouseId case final w?)
        chip(
          'wh',
          meta.warehouseName(w) ?? 'Kho',
          q.copyWith(warehouseId: null),
        ),
      if (q.lotId case final id?)
        chip(
          'lot',
          'Lô: ${lots.where((l) => l.id == id).firstOrNull?.code ?? 'đã chọn'}',
          q.copyWith(lotId: null),
        ),
      if (q.source case final src?)
        chip('source', src.label, q.copyWith(source: null)),
      if (q.supplierId case final sid?)
        chip(
          'supplier',
          sid == khoNoSupplier
              ? 'Chưa có nhà cung cấp'
              : 'NCC: ${switch (sups.where((x) => x.id == sid).firstOrNull) {
                  null => 'đã chọn',
                  final x => x.name.isEmpty ? x.code : x.name,
                }}',
          q.copyWith(supplierId: null),
        ),
      if (q.channel case final c?)
        chip('channel', c.label, q.copyWith(channel: null)),
      for (final f in q.valueFields)
        if (q.values[f] case final v?)
          chip(
            'value-${f.wire}',
            '${f.label}: ${v.map((x) => x == khoValueNone ? khoValueNoneLabel : x).join(', ')}',
            q.withValues(f, const []),
          ),
      if (q.sort case final srt?)
        chip(
          'sort',
          '${srt.label} · ${srt.dirLabel(desc: q.desc)}',
          q.copyWith(sort: null, desc: false),
        ),
    ];
  }

  Widget _pendingBanner(int n) {
    final (fg, bg) = OmniTone.warning.of(context);
    final codes = [
      for (final d
          in ref
                  .watch(
                    khoAdjustListProvider((status: 'pending', reason: null)),
                  )
                  .valueOrNull
                  ?.items ??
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

  /// Khối tổng (artifact kho-stock): Giá lẻ của phân đoạn (cộng trên danh
  /// sách khi đã tải hết — cộng một trang là số sai) · số cây · Vốn của phân
  /// đoạn (`kho.cost`) · Đã giữ cho đơn (đứng ở Đã giữ thì Còn bán) · Tồn lâu.
  Widget _hero(KhoUnitSummary? s, KhoMoiPerms perms) {
    final list = ref.watch(khoUnitsProvider(_listQuery)).valueOrNull;
    final retail = list != null && list.complete
        ? list.items.fold<double>(0, (a, u) => a + (u.rt ?? 0))
        : null;
    final tab = _q.tab;
    final count = s?.tabs[tab.wire];
    final costs = perms.cost ? s?.costs : null;
    final cost = costs == null ? null : costs[tab.wire];
    final other = tab == KhoStockTab.reserved
        ? KhoStockTab.available
        : KhoStockTab.reserved;
    final aged = s?.tabs['aged'];
    return OmniTotalCard(
      key: const ValueKey('kho-stock-hero'),
      label: 'Giá lẻ',
      trailingLabel: count == null ? null : KhoUi.units(count),
      amount: _vnd(retail),
      stats: [
        if (cost != null)
          OmniTotalStat(value: _vnd(cost), label: 'Vốn', flex: 14),
        OmniTotalStat(
          key: ValueKey('kho-stock-stat-${other.wire}'),
          value: s == null ? '—' : KhoUi.units(s.tabs[other.wire] ?? 0),
          label: other.label,
          flex: 10,
          onTap: () => _setQuery(_q.copyWith(tab: other)),
        ),
        OmniTotalStat(
          key: const ValueKey('kho-stock-aged'),
          value: aged == null ? '—' : KhoUi.units(aged),
          label: 'Tồn lâu',
          warning: (aged ?? 0) > 0,
          flex: 10,
          onTap: () =>
              GoRouter.maybeOf(context)?.pushNamed(InventoryRoutes.khoAged),
        ),
      ],
    );
  }

  List<Widget> _listSlivers(
    KhoMeta meta,
    KhoMoiPerms perms,
    KhoUnitSummary? s,
  ) {
    final res = ref.watch(khoUnitsProvider(_listQuery));
    final state = res.valueOrNull;
    if (state == null) {
      return [
        SliverToBoxAdapter(
          child: res.hasError
              ? OmniErrorView(
                  key: const ValueKey('kho-stock-error'),
                  error: res.error!,
                  onRetry: () => ref.invalidate(khoUnitsProvider(_listQuery)),
                )
              : const InvSkeleton(count: 5, height: 64),
        ),
      ];
    }
    if (state.items.isEmpty) {
      return [SliverToBoxAdapter(child: _empty(s))];
    }
    return [
      ...(_grouped
          ? _groupSlivers(state, meta, perms)
          : _unitSlivers(state, meta, perms)),
      if (state.loadingMore)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: Center(child: CircularProgressIndicator.adaptive()),
          ),
        ),
    ];
  }

  /// Trống: vì lọc / tìm → "Bỏ lọc"; kho không có cây nào → câu web + Lô hàng;
  /// phân đoạn rỗng → một câu.
  Widget _empty(KhoUnitSummary? s) {
    if (_q.filterCount > 0 || _q.q.trim().isNotEmpty) {
      return OmniEmptyState.filtered(
        key: const ValueKey('kho-stock-nomatch'),
        title: 'Không có ${Vocab.unit} nào khớp bộ lọc.',
        onAction: () => _setQuery(_q.clearFilters().copyWith(q: '')),
      );
    }
    if ((s?.tabs['all'] ?? 0) == 0) {
      return OmniEmptyState(
        key: const ValueKey('kho-stock-empty'),
        icon: LucideIcons.box,
        title: 'Tồn kho đang trống',
        message:
            '${Vocab.unitCap} vào đây khi nhận một lô, lập phiếu mua hoặc nhập lẻ.',
        actionLabel: 'Xem lô hàng',
        onAction: () =>
            GoRouter.maybeOf(context)?.pushNamed(InventoryRoutes.khoLots),
      );
    }
    return OmniEmptyState(
      key: const ValueKey('kho-stock-tab-empty'),
      compact: true,
      icon: LucideIcons.box,
      title: 'Không có ${Vocab.unit} ở mục ${_q.tab.label}',
    );
  }

  List<Widget> _unitSlivers(
    KhoUnitsState state,
    KhoMeta meta,
    KhoMoiPerms perms,
  ) {
    final cols = ref
        .watch(khoStockViewProvider)
        .visible(cost: perms.cost, multi: meta.multiWarehouse);
    // Gom theo loại, theo thứ tự loại của `/kho/meta`; loại lạ cuối cùng.
    final order = {for (final (i, k) in meta.kinds.indexed) k.id: i};
    final groups = <String, List<KhoUnit>>{};
    for (final u in state.items) {
      (groups[u.kindId] ??= []).add(u);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => (order[a] ?? 999).compareTo(order[b] ?? 999));
    // Sắp theo cột của server: giữ thứ tự server, không gom theo loại.
    final sorted = _q.sort != null;
    final List<(String?, List<KhoUnit>)> sections = sorted
        ? [(null, state.items)]
        : [for (final k in keys) (k, groups[k]!)];

    return [
      for (final (gi, (key, units)) in sections.indexed) ...[
        if (gi > 0)
          const SliverToBoxAdapter(
            child: SizedBox(height: OmniGroupSection.gap),
          ),
        OmniSliverGroup(
          key: ValueKey('kho-group-${key ?? 'sorted'}'),
          title: key == null
              ? KhoUi.units(state.total)
              : '${meta.kindName(key) ?? 'Khác'} · ${units.length}',
          dividerIndent: _selecting ? 54 : 16,
          trailingTitle: gi == 0 && !_selecting
              ? TextButton(
                  key: const ValueKey('kho-stock-multi'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: OmniSpacing.sm,
                    ),
                  ),
                  onPressed: _startSelect,
                  child: const Text('Chọn'),
                )
              : null,
          itemCount: units.length,
          itemBuilder: (context, i) => _row(units[i], meta, cols),
        ),
      ],
    ];
  }

  Widget _row(KhoUnit u, KhoMeta meta, List<KhoStockCol> cols) {
    final on = _picked.contains(u.id);
    return OmniMoneyRow(
      key: ValueKey('kho-unit-${u.id}'),
      leading: _selecting ? OmniCheckMark(checked: on) : null,
      title: u.name,
      amount: _vnd(u.rt),
      subtitle: _subtitle(u, meta, cols),
      // Nhiều cột bật: ba dòng — không cắt mất số ngày / tiền.
      subtitleMaxLines: cols.length > 4 ? 3 : 2,
      status: u.sale == KhoSale.reserved
          ? _HoldLabel(u.orderId)
          : OmniStatusLabel(label: u.work.label, tone: KhoUi.workTone(u.work)),
      semanticsLabel: _selecting
          ? '${on ? 'Bỏ chọn' : 'Chọn'} ${u.name} ${u.serial}'
          : null,
      onTap: () {
        if (_selecting) {
          setState(() {
            if (!_picked.remove(u.id)) _picked.add(u.id);
          });
          return;
        }
        GoRouter.maybeOf(
          context,
        )?.pushNamed(InventoryRoutes.khoUnit, pathParameters: {'unitId': u.id});
      },
      onLongPress: _selecting ? null : () => _startSelect(u.id),
    );
  }

  /// Dòng phụ theo "Cột hiển thị": serial · lô / nguồn (cây khách trả ghi
  /// "khách trả dd/mm") · N ngày (quá ngưỡng của loại tô cảnh báo) · kho ·
  /// giá vốn · màu · size · pedal · giá Yên + Invoice; cây Dành bán lẻ ghi
  /// "bán lẻ".
  Widget _subtitle(KhoUnit u, KhoMeta meta, List<KhoStockCol> cols) {
    final spans = <InlineSpan>[];
    void add(String text, [TextStyle? style]) {
      if (text.isEmpty) return;
      if (spans.isNotEmpty) spans.add(const TextSpan(text: ' · '));
      spans.add(TextSpan(text: text, style: style));
    }

    for (final c in cols) {
      switch (c) {
        case KhoStockCol.serial:
          add(u.serial.isEmpty ? 'Chưa có serial' : u.serial);
        case KhoStockCol.lot:
          add(
            u.returned
                ? 'khách trả ${KhoUi.dayMonth(u.returnedAt)}'
                : u.lotText ?? khoSourceLabel(u.source),
          );
        case KhoStockCol.days:
          add(
            u.days == null ? 'chưa có ngày' : '${u.days} ngày',
            u.aged
                ? TextStyle(
                    color: OmniColors.warningTextOf(context),
                    fontWeight: FontWeight.w600,
                  )
                : null,
          );
        case KhoStockCol.warehouse:
          add(meta.warehouseName(u.warehouseId) ?? '');
        case KhoStockCol.cost:
          if (u.cost != null) {
            add('vốn ${_vnd(u.cost)}${u.costFinal ? '' : ' tạm'}');
          }
        case KhoStockCol.spec:
          // Thuộc tính cây của loại (Đợt 3c); piano: màu · size · pedal.
          add(khoAttrSpec(meta.attrsOf(u.kindId, KhoAttrOn.unit), u.attr));
        case KhoStockCol.yen:
          add(
            [
              if (u.yen != null) KhoUi.fx(u.yen, u.fxCurrency),
              if (u.invoiceYen != null)
                'Invoice ${KhoUi.fx(u.invoiceYen, u.fxCurrency)}',
            ].join(' · '),
          );
      }
    }
    if (u.retailOnly) add('bán lẻ');
    return Text.rich(
      TextSpan(children: spans),
      style: TextStyle(fontFeatures: OmniType.tabular),
      maxLines: cols.length > 4 ? 3 : 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// "Gom theo mã" (artifact kho-stock-group, web `StockGroupTable`): mỗi
  /// loại một nhóm "Loại · N mã · M cây"; dòng mã: số cây, còn · giữ · xong ·
  /// lâu nhất, vốn trung bình (`kho.cost`). Chạm mã → danh sách cây của mã.
  List<Widget> _groupSlivers(
    KhoUnitsState state,
    KhoMeta meta,
    KhoMoiPerms perms,
  ) {
    final groups = khoGroupUnits(state.items);
    final order = {for (final (i, k) in meta.kinds.indexed) k.id: i};
    final byKind = <String, List<KhoStockGroup>>{};
    for (final g in groups) {
      (byKind[g.kindId] ??= []).add(g);
    }
    final keys = byKind.keys.toList()
      ..sort((a, b) => (order[a] ?? 999).compareTo(order[b] ?? 999));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: OmniSpacing.sm),
          child: Text(
            [
              'Đang gom ${state.items.length} ${Vocab.unit} thành ${groups.length} mã.',
              if (state.total > state.items.length)
                'Tính trên các ${Vocab.unit} đã tải (${state.total} ${Vocab.unit} khớp lọc).',
            ].join(' '),
            key: const ValueKey('kho-group-caption'),
            style: OmniType.caption.copyWith(color: muted),
          ),
        ),
      ),
      for (final (gi, k) in keys.indexed) ...[
        if (gi > 0)
          const SliverToBoxAdapter(
            child: SizedBox(height: OmniGroupSection.gap),
          ),
        OmniSliverGroup(
          key: ValueKey('kho-code-group-$k'),
          title: '${meta.kindName(k) ?? 'Khác'} · ${byKind[k]!.length} mã',
          trailingTitle: Text(
            KhoUi.units(byKind[k]!.fold<int>(0, (a, g) => a + g.units)),
            style: OmniType.caption.copyWith(color: muted),
          ),
          dividerIndent: 16,
          itemCount: byKind[k]!.length,
          itemBuilder: (context, i) {
            final g = byKind[k]![i];
            final old = (g.oldest ?? 0) > 90;
            return OmniMoneyRow(
              key: ValueKey('kho-code-${g.key}'),
              title: g.name.isEmpty ? '—' : g.name,
              amount: KhoUi.units(g.units),
              subtitle: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: [
                        'còn ${g.available}',
                        if (g.reserved > 0) 'giữ ${g.reserved}',
                        'xong ${g.ready}',
                        '',
                      ].join(' · '),
                    ),
                    TextSpan(
                      text: g.oldest == null
                          ? 'chưa có ngày'
                          : 'lâu nhất ${g.oldest} ngày',
                      style: old
                          ? TextStyle(
                              color: OmniColors.warningTextOf(context),
                              fontWeight: FontWeight.w600,
                            )
                          : null,
                    ),
                  ],
                ),
              ),
              subtitleMaxLines: 2,
              status: perms.cost && g.avgCost != null
                  ? OmniStatusLabel(label: 'vốn TB ${_vnd(g.avgCost)}')
                  : null,
              onTap: () {
                setState(() => _grouped = false);
                _setQuery(_q.copyWith(q: g.model));
              },
            );
          },
        ),
      ],
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: OmniSpacing.sm),
          child: Text(
            'Chạm một mã để xem từng ${Vocab.unit}',
            style: OmniType.caption.copyWith(color: muted),
          ),
        ),
      ),
    ];
  }
}

/// Nhãn cây đang giữ: "Giữ DH-…" (mã đơn đọc từ `/orders/{id}`; không đọc
/// được thì "Đã giữ").
class _HoldLabel extends ConsumerWidget {
  const _HoldLabel(this.orderId);
  final String? orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = orderId;
    final code = id == null
        ? null
        : ref.watch(khoHoldOrderProvider(id)).valueOrNull?.code;
    return OmniStatusLabel(
      label: code == null || code.isEmpty ? 'Đã giữ' : 'Giữ $code',
      tone: OmniTone.info,
    );
  }
}
