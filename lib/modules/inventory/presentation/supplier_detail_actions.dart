part of 'suppliers_page.dart';

extension _SupplierDetailActions on _SupplierDetailPageState {
  void _openLot(KhoLot lot) {
    final open = widget.onOpenLot;
    if (open != null) {
      open(context, lot);
    } else {
      context.pushNamed(
        InventoryRoutes.khoLot,
        pathParameters: {'lotId': lot.id},
      );
    }
  }

  /// "Tạo đơn mua từ …": form Lô hàng mới của Nhập khẩu điền sẵn NCC.
  Future<void> _newLot() async {
    final made = await GoRouter.of(context).pushNamed<Object?>(
      ImportRoutes.lotNew,
      queryParameters: {ImportRoutes.lotNewSupplier: _id},
    );
    if (made is KhoLot && mounted) _openLot(made);
  }

  Future<void> _run(Future<void> Function(KhoSupplierActions a) run) async {
    if (_busy) return;
    _setState(() => _busy = true);
    try {
      await run(ref.read(khoSupplierActionsProvider));
    } on Object catch (e) {
      if (mounted) showOmniToast(context, InvUi.error(e));
    } finally {
      if (mounted) _setState(() => _busy = false);
    }
  }

  Future<void> _setOff(KhoSupplier s, bool off) => _run((a) async {
    await a.setOff(s.id, off);
    if (mounted) showOmniToast(context, 'Đã lưu');
  });

  Future<void> _stop(KhoSupplier s) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Ngừng giao dịch với ${s.name}?',
      message:
          'Ngừng giao dịch thì không tạo đơn mua mới được; lô cũ và công nợ '
          'vẫn giữ nguyên.',
      confirmLabel: 'Ngừng giao dịch',
      destructive: true,
    );
    if (ok && mounted) await _setOff(s, true);
  }

  Future<void> _delete(KhoSupplier s, KhoSupplierPerms perms) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá nhà cung cấp ${s.name}?',
      message: 'Nhà cung cấp chưa có lô nào. Xoá rồi không khôi phục được.',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!ok || !mounted || _busy) return;
    _setState(() => _busy = true);
    try {
      await ref.read(khoSupplierActionsProvider).delete(s.id);
      if (!mounted) return;
      showOmniToast(context, 'Đã xoá nhà cung cấp');
      if (!await Navigator.of(context).maybePop() && mounted) {
        _goParent(context);
      }
    } on ValidationException catch (e) {
      if (!mounted) return;
      _setState(() => _busy = false);
      final msg = e.firstFor('id');
      if (msg == null) {
        showOmniToast(context, InvUi.error(e));
        return;
      }
      await _blocked(s, perms, msg);
    } on Object catch (e) {
      if (!mounted) return;
      _setState(() => _busy = false);
      showOmniToast(context, InvUi.error(e));
    }
  }

  /// API chặn xoá (NCC còn lô, `supplier_has_lots`): gợi ý Ngừng giao dịch.
  Future<void> _blocked(
    KhoSupplier s,
    KhoSupplierPerms perms,
    String message,
  ) async {
    final stop = await showOmniGlassDialog<bool>(
      context: context,
      builder: (dialog) => OmniGlassAlert(
        key: const ValueKey('kho-sup-del-blocked'),
        title: 'Không xoá được ${s.name}',
        message: message,
        actions: [
          OmniAlertAction(
            key: const ValueKey('kho-sup-del-ok'),
            label: 'Đã hiểu',
            strong: s.off || !perms.write,
            onPressed: () => Navigator.of(dialog).pop(false),
          ),
          if (!s.off && perms.write)
            OmniAlertAction(
              key: const ValueKey('kho-sup-del-stop'),
              label: 'Ngừng',
              strong: true,
              onPressed: () => Navigator.of(dialog).pop(true),
            ),
        ],
      ),
    );
    if (stop == true && mounted) await _setOff(s, true);
  }

  Future<void> _edit(KhoSupplier s) async {
    await openKhoSupplierForm(context, supplier: s);
  }

  void _history(KhoSupplier s) {
    Navigator.of(context).push<void>(
      omniPageRoute(
        context: context,
        builder: (_) => SupplierHistoryPage(supplier: s),
      ),
    );
  }

  List<(String, IconData, String, bool)> _moreItems(
    KhoSupplier s,
    KhoSupplierPerms perms,
    List<KhoLot>? lots,
  ) => [
    if (perms.write) ('edit', LucideIcons.pencil, 'Sửa', false),
    if (perms.audit) ('history', LucideIcons.history, 'Lịch sử', false),
    if (perms.write)
      s.off
          ? ('resume', LucideIcons.rotateCcw, 'Giao dịch lại', false)
          : ('stop', LucideIcons.ban, 'Ngừng giao dịch', false),
    if (perms.settings && lots != null && lots.isEmpty)
      ('delete', LucideIcons.trash2, 'Xoá nhà cung cấp', true),
  ];

  Future<void> _more(
    KhoSupplier s,
    KhoSupplierPerms perms,
    List<KhoLot>? lots,
  ) async {
    final items = _moreItems(s, perms, lots);
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(title: s.name),
        children: [
          OmniGroupSection(
            children: [
              for (final (key, icon, title, red) in items)
                OmniGroupRow(
                  key: ValueKey('kho-sup-more-$key'),
                  icon: icon,
                  title: title,
                  destructive: red,
                  chevron: !red,
                  onTap: () => Navigator.of(sheet).pop(key),
                ),
            ],
          ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'edit':
        await _edit(s);
      case 'history':
        _history(s);
      case 'stop':
        await _stop(s);
      case 'resume':
        await _setOff(s, false);
      case 'delete':
        await _delete(s, perms);
    }
  }
}
