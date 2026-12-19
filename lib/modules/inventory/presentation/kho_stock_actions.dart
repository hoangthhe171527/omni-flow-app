part of 'kho_stock_page.dart';

extension _KhoStockActions on _KhoStockPageState {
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
    final rawPerms = ref.read(khoPermsProvider);
    final perms = widget.readOnlySales
        ? KhoPerms(read: rawPerms.read)
        : rawPerms;
    final canImport =
        !widget.readOnlySales && ref.read(khoInboundPermsProvider).import;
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
        // Danh mục hàng, Hàng mới đã ở ngăn menu ứng dụng (duyệt 09/12/2026):
        // menu ⋮ chỉ giữ việc trên chính danh sách.
        if (canImport) _item('import', LucideIcons.fileUp, 'Nhập từ Excel'),
      ],
      menuKey: const Key('kho-stock-more-menu'),
      label: 'Thêm thao tác Tồn kho',
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'group':
        _setState(() {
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
    }
  }

  /// Thao tác của các cây đã chọn (artifact kho-stock-select). Mỗi mục chỉ
  /// hiện khi đủ quyền API.
  Future<void> _actions(BuildContext anchor, KhoMeta meta) async {
    final rawPerms = ref.read(khoPermsProvider);
    final perms = widget.readOnlySales
        ? KhoPerms(read: rawPerms.read)
        : rawPerms;
    final canSell = ref.read(inventoryPermsProvider).sell;
    final picked = _pickedUnits;
    final held = khoHeldCount(picked);
    final sellable = picked.where((u) => u.sellable).length;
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
            'Thêm vào đơn',
            note: KhoUi.units(sellable),
            enabled: sellable > 0,
          ),
        if (perms.adjust && picked.length == 1)
          _item('edit', LucideIcons.pencil, 'Sửa nhanh'),
        if (!widget.readOnlySales &&
            ref.read(taskAccessProvider).canCreate) ...[
          _item(
            'workshop',
            LucideIcons.hammer,
            'Đưa vào xưởng',
            note: KhoUi.units(picked.length),
          ),
          _item(
            'batchRefurb',
            LucideIcons.wrench,
            'Tân trang hàng loạt',
            note: KhoUi.units(picked.length),
          ),
        ],
        if (!widget.readOnlySales)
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
        openCreateOrderWithUnits(context, ref, [
          for (final u in picked)
            if (u.sellable) u,
        ]);
        _exitSelect();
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
                  KhoWork.ready,
                  KhoWork.issue,
                }.contains(u.work),
              ),
          ],
        );
        if (ok && mounted) _exitSelect();
      case 'batchRefurb':
        await _batchRefurb(picked);
      case 'export':
        await _export(picked, meta);
    }
  }

  Future<void> _batchRefurb(List<KhoUnit> picked) async {
    if (_busy || picked.isEmpty) return;
    _setState(() => _busy = true);
    try {
      final res = await ref
          .read(khoStockActionsProvider)
          .batchRefurb(unitIds: [for (final u in picked) u.id]);
      if (!mounted) return;
      showOmniToast(
        context,
        res.skipped > 0
            ? 'Đã đưa ${res.created} ${Vocab.unit} vào tân trang · bỏ qua ${res.skipped}.'
            : 'Đã đưa ${res.created} ${Vocab.unit} vào tân trang.',
      );
      _exitSelect();
    } on Object catch (e) {
      if (mounted) showOmniToast(context, InvUi.error(e));
    } finally {
      if (mounted) _setState(() => _busy = false);
    }
  }

  Future<void> _retail(List<KhoUnit> picked, bool on) async {
    if (picked.length > khoRetailMax) {
      showOmniToast(context, 'Mỗi lần đổi tối đa $khoRetailMax ${Vocab.unit}.');
      return;
    }
    _setState(() => _busy = true);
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
      if (mounted) _setState(() => _busy = false);
    }
  }

  /// Xuất Excel: [units] đã chọn, hoặc mọi cây khớp phân đoạn + lọc (không
  /// chỉ phần đã tải — web `fetchAllKhoUnits`).
  Future<void> _export(List<KhoUnit>? units, KhoMeta meta) async {
    _setState(() => _busy = true);
    try {
      final perms = ref.read(khoPermsProvider);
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
      if (mounted) _setState(() => _busy = false);
    }
  }

  Future<void> _openFilters() async {
    final q = await showKhoStockFilterSheet(context, query: _q);
    if (q != null && mounted) _setQuery(q);
  }
}
