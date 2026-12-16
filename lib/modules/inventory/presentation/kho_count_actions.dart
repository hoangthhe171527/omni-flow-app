part of 'kho_counts_page.dart';

extension _KhoCountActions on _KhoCountPageState {
  void _back() {
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
    } else if (router != null) {
      router.goNamed(InventoryRoutes.khoCounts);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _run(Future<KhoCount?> Function() job, [String? done]) async {
    if (_busy) return;
    _setState(() => _busy = true);
    try {
      final doc = await job();
      if (!mounted) return;
      _setState(() => _doc = doc ?? _doc);
      if (doc == null) ref.invalidate(khoCountProvider(widget.countId));
      if (done != null) InvUi.toast(context, done);
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) _setState(() => _busy = false);
    }
  }

  Future<void> _scan(String raw, KhoMeta meta) async {
    final serial = raw.trim();
    if (serial.isEmpty) return;
    _setState(() => _field++);
    try {
      final r = await _api.scan(widget.countId, serial);
      if (!mounted) return;
      final where = meta.warehouseName(r.warehouseId);
      final msg = switch (r.result) {
        KhoScanResult.found => 'Có: ${r.name ?? serial}',
        KhoScanResult.notInList =>
          where == null
              ? '$serial không thuộc kho này hoặc đã rời tồn.'
              : '$serial không thuộc kho này (đang ở $where).',
        KhoScanResult.unknown =>
          'Không tìm thấy serial $serial. Sai serial? Chạm ${Vocab.unit} để sửa.',
      };
      InvUi.toast(context, msg);
      if (r.result == KhoScanResult.found) {
        _setState(() => _doc = null);
        ref.invalidate(khoCountProvider(widget.countId));
      }
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _camera(KhoMeta meta) async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    if (code == null || !mounted) return;
    await _scan(code, meta);
  }

  Future<void> _mark(KhoCountLine l, KhoCountMark m) =>
      _run(() => _api.mark(widget.countId, l.unitId, m));

  Future<void> _markAll(KhoCount c) => _run(
    () => _api.markAll(widget.countId, [
      for (final l in c.lines)
        if (l.mark == KhoCountMark.pending) l.unitId,
    ]),
  );

  Future<void> _saveCounted() async {
    if (_draft.isEmpty) return;
    final draft = Map<String, int?>.of(_draft);
    await _run(() async {
      final c = await _api.saveCounted(widget.countId, draft);
      _draft.clear();
      return c;
    }, 'Đã lưu số đếm.');
  }

  Future<void> _complete(KhoCount c) async {
    final pending = c.count(KhoCountMark.pending);
    final ok = await showOmniConfirm(
      context: context,
      title: 'Hoàn tất ${c.code}?',
      message: pending == 0
          ? 'Hoàn tất chỉ chỉnh số hàng mới.'
          : 'Còn $pending ${Vocab.unit} chưa kiểm, giữ nguyên là chưa kiểm. '
                'Hoàn tất chỉ chỉnh số hàng mới.',
      confirmLabel: 'Hoàn tất',
      cancelLabel: 'Kiểm tiếp',
    );
    if (!ok || !mounted) return;
    await _run(() => _api.complete(widget.countId), 'Đã hoàn tất · ${c.code}');
  }

  Future<void> _discard(KhoCount c) async {
    final scanned = c.lines.length - c.count(KhoCountMark.pending);
    final ok = await showOmniConfirm(
      context: context,
      title: 'Bỏ phiếu kiểm kê ${c.code}?',
      message: scanned == 0
          ? 'Kết quả đã quét sẽ mất.'
          : 'Kết quả đã quét $scanned ${Vocab.unit} sẽ mất.',
      confirmLabel: 'Bỏ phiếu',
      cancelLabel: 'Giữ phiếu',
      destructive: true,
    );
    if (!ok || !mounted || _busy) return;
    _setState(() => _busy = true);
    try {
      await _api.discard(widget.countId);
      if (!mounted) return;
      InvUi.toast(context, 'Đã bỏ phiếu ${c.code}');
      _back();
    } catch (e) {
      if (!mounted) return;
      InvUi.toast(context, InvUi.error(e));
      _setState(() => _busy = false);
    }
  }

  Future<void> _more(BuildContext btn, KhoCount c) async {
    final box = btn.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pick = await showOmniAnchoredMenu<String>(
      context: context,
      anchor: box.localToGlobal(Offset.zero) & box.size,
      menuKey: const ValueKey('kho-count-more-menu'),
      semanticsLabel: 'Thêm',
      builder: (menu) => OmniAnchoredMenuItem(
        key: const ValueKey('kho-count-discard'),
        icon: LucideIcons.trash2,
        label: 'Bỏ phiếu',
        destructive: true,
        onTap: () => Navigator.of(menu).pop('discard'),
      ),
    );
    if (pick == 'discard' && mounted) await _discard(c);
  }

  Future<void> _fixSerial(KhoCount c, KhoCountLine l) async {
    final next = await showOmniSheet<KhoCount>(
      context: context,
      guardInput: true,
      builder: (_) => _SerialSheet(count: c, line: l),
    );
    if (next == null || !mounted) return;
    _setState(() => _doc = next);
    InvUi.toast(
      context,
      'Đã sửa serial thành ${next.lines.where((x) => x.unitId == l.unitId).firstOrNull?.serial ?? ''}.',
    );
  }

  void _toAdjust(KhoCount c) {
    final missing = [
      for (final l in c.lines)
        if (l.mark == KhoCountMark.missing)
          (id: l.unitId, name: l.name, serial: l.serial),
    ];
    openKhoAdjustNew(
      context,
      reason: 'lost',
      units: missing,
      warehouseId: c.warehouseId,
    );
  }
}
