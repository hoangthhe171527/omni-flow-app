part of 'kho_stock_page.dart';

extension _KhoStockSlivers on _KhoStockPageState {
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
            onPressed: () => _setState(() {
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
      if (_hasPriceFilter && widget.readOnlySales)
        (
          label: 'Giá: $_priceFilterLabel',
          key: const ValueKey('kho-active-price'),
          onRemove: () => _setState(() {
            _priceMin = null;
            _priceMax = null;
          }),
        ),
      if (_grouped)
        (
          label: 'Gom theo mã',
          key: const ValueKey('kho-active-group'),
          onRemove: () => _setState(() => _grouped = false),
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
  Widget _hero(KhoUnitSummary? s, KhoPerms perms) {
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

  List<Widget> _listSlivers(KhoMeta meta, KhoPerms perms, KhoUnitSummary? s) {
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

  List<Widget> _salesItemsSlivers(KhoMeta meta) {
    final res = ref.watch(khoItemsProvider);
    final raw = res.valueOrNull;
    if (raw == null) {
      return [
        SliverToBoxAdapter(
          child: res.hasError
              ? OmniErrorView(
                  error: res.error!,
                  onRetry: () => ref.invalidate(khoItemsProvider),
                )
              : const InvSkeleton(count: 5, height: 64),
        ),
      ];
    }
    final q = _q.q.trim().toLowerCase();
    final items = [
      for (final i in raw)
        if ((i.qty > 0 || i.available > 0) &&
            (_q.kindId == null || i.kindId == _q.kindId) &&
            (_q.warehouseId == null ||
                i.stock.any(
                  (s) => s.warehouseId == _q.warehouseId && s.qty > 0,
                )) &&
            (q.isEmpty ||
                '${i.brand} ${i.model} ${i.code}'.toLowerCase().contains(q)) &&
            _matchesPrice(i.rt, i.ws))
          i,
    ];
    if (items.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: OmniEmptyState.filtered(
            key: const ValueKey('sales-items-empty'),
            title: 'Không có hàng mới khớp bộ lọc.',
            onAction: () => _setState(() {
              _priceMin = null;
              _priceMax = null;
              _q = _q.clearFilters().copyWith(q: '');
            }),
          ),
        ),
      ];
    }
    return [
      OmniSliverGroup(
        key: const ValueKey('sales-items-group'),
        title: 'Hàng mới · ${items.length}',
        dividerIndent: 16,
        itemCount: items.length,
        itemBuilder: (context, idx) {
          final i = items[idx];
          final title = [
            i.brand,
            i.model,
          ].where((s) => s.trim().isNotEmpty).join(' ');
          return OmniMoneyRow(
            key: ValueKey('sales-item-${i.id}'),
            title: title.isEmpty ? i.code : title,
            amount: _vnd(i.rt ?? i.ws),
            subtitle: Text(
              [
                if (i.code.isNotEmpty) i.code,
                'Còn bán ${i.available}',
              ].join(' · '),
            ),
            status: const OmniStatusLabel(
              label: 'Hàng mới',
              tone: OmniTone.success,
            ),
            onTap: () => GoRouter.maybeOf(context)?.pushNamed(
              InventoryRoutes.khoNewGoodsItem,
              pathParameters: {'itemId': i.id},
            ),
          );
        },
      ),
    ];
  }

  List<Widget> _unitSlivers(KhoUnitsState state, KhoMeta meta, KhoPerms perms) {
    final cols = ref
        .watch(khoStockViewProvider)
        .visible(cost: perms.cost, multi: meta.multiWarehouse);
    final items = widget.readOnlySales && _hasPriceFilter
        ? [
            for (final u in state.items)
              if (_matchesPrice(u.rt, u.ws)) u,
          ]
        : state.items;
    if (items.isEmpty && widget.readOnlySales && _hasPriceFilter) {
      return [
        SliverToBoxAdapter(
          child: OmniEmptyState.filtered(
            key: const ValueKey('sales-stock-price-empty'),
            title: 'Không có ${Vocab.unit} trong khoảng giá này.',
            onAction: () => _setState(() {
              _priceMin = null;
              _priceMax = null;
            }),
          ),
        ),
      ];
    }
    // Gom theo loại, theo thứ tự loại của `/kho/meta`; loại lạ cuối cùng.
    final order = {for (final (i, k) in meta.kinds.indexed) k.id: i};
    final groups = <String, List<KhoUnit>>{};
    for (final u in items) {
      (groups[u.kindId] ??= []).add(u);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => (order[a] ?? 999).compareTo(order[b] ?? 999));
    // Sắp theo cột của server: giữ thứ tự server, không gom theo loại.
    final sorted = _q.sort != null;
    final List<(String?, List<KhoUnit>)> sections = sorted
        ? [(null, items)]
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
    final canSell = widget.readOnlySales && !_selecting
        ? ref.watch(inventoryPermsProvider).sell
        : false;
    final Widget? leading = _selecting
        ? OmniCheckMark(checked: on)
        : widget.readOnlySales
        ? u.sale == KhoSale.reserved
              ? SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Icon(
                      LucideIcons.lock,
                      size: OmniIconSize.sm,
                      color: OmniColors.warningTextOf(context),
                    ),
                  ),
                )
              : canSell
              ? IconButton(
                  key: ValueKey('sales-stock-add-${u.id}'),
                  tooltip: 'Thêm vào đơn',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  icon: Icon(
                    LucideIcons.plus,
                    size: OmniIconSize.md,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  onPressed: () => openCreateOrderWithUnits(context, ref, [u]),
                )
              : null
        : null;
    return OmniMoneyRow(
      key: ValueKey('kho-unit-${u.id}'),
      leading: leading,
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
          _setState(() {
            if (!_picked.remove(u.id)) _picked.add(u.id);
          });
          return;
        }
        GoRouter.maybeOf(context)?.pushNamed(
          InventoryRoutes.khoUnit,
          pathParameters: {'unitId': u.id},
          queryParameters: widget.readOnlySales ? const {'ro': '1'} : const {},
        );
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
    if (u.faultNote != null) add('có lỗi');
    if (u.transitDocId != null) add('đang chuyển kho');
    if (u.priceDocId != null) add('chờ giá nhập');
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
    KhoPerms perms,
  ) {
    final serverGrouped = ref.watch(khoGroupedUnitsProvider(_q)).valueOrNull;
    final groups = serverGrouped?.items ?? khoGroupUnits(state.items);
    final order = {for (final (i, k) in meta.kinds.indexed) k.id: i};
    final byKind = <String, List<KhoStockGroup>>{};
    for (final g in groups) {
      (byKind[g.kindId] ??= []).add(g);
    }
    final keys = byKind.keys.toList()
      ..sort((a, b) => (order[a] ?? 999).compareTo(order[b] ?? 999));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final caption = serverGrouped != null
        ? 'Đang gom theo máy chủ: ${serverGrouped.total} mã khớp lọc.'
        : [
            'Đang gom ${state.items.length} ${Vocab.unit} thành ${groups.length} mã.',
            if (state.total > state.items.length)
              'Tính trên các ${Vocab.unit} đã tải (${state.total} ${Vocab.unit} khớp lọc).',
          ].join(' ');
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: OmniSpacing.sm),
          child: Text(
            caption,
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
                _setState(() => _grouped = false);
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
