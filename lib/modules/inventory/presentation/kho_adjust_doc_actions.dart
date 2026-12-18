part of 'kho_adjust_page.dart';

extension _KhoAdjustDocActions on _KhoAdjustDocPageState {
  void _back() {
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
    } else if (router != null) {
      router.goNamed(InventoryRoutes.khoAdjust);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  /// Một lượt ghi có hỏi lại trước; xong báo [done] (null = ở lại phiếu).
  Future<void> _act(
    Future<void> Function() job,
    String done, {
    bool leave = true,
  }) async {
    if (_busy) return;
    _setState(() => _busy = true);
    try {
      await job();
      if (!mounted) return;
      InvUi.toast(context, done);
      if (leave) {
        _back();
      } else {
        ref.invalidate(khoAdjustDocProvider(widget.docId));
        _setState(() => _busy = false);
      }
    } catch (e) {
      if (!mounted) return;
      InvUi.toast(context, InvUi.error(e));
      ref.invalidate(khoAdjustDocProvider(widget.docId));
      _setState(() => _busy = false);
    }
  }

  String _pieces(KhoAdjustDoc d) => '${InventoryFormat.number(d.pieces)} món';

  Future<void> _approve(KhoAdjustDoc d) async {
    if (_busy) return;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Duyệt phiếu ${d.code} · ${d.reasonLabel}?',
      message: d.amount > 0
          ? '${_pieces(d)} rời khỏi tồn kho, thu về ${KhoUi.vnd(d.amount)}.'
          : '${_pieces(d)} rời khỏi tồn kho.',
      confirmLabel: 'Duyệt',
    );
    if (!ok || !mounted) return;
    await _act(
      () => ref.read(khoAdjustActionsProvider).approve(d.id),
      'Đã duyệt · ${d.code}',
    );
  }

  Future<void> _reject(KhoAdjustDoc d) async {
    if (_busy) return;
    final done = await showKhoNoteSheet(
      context,
      title: 'Từ chối đề xuất ${d.code}?',
      subtitle: [
        d.reasonLabel,
        if (d.lines.isNotEmpty) d.lines.first.name,
      ].join(' · '),
      message: 'Hàng giữ nguyên trong tồn kho.',
      hint: 'Lý do từ chối, ít nhất 3 ký tự',
      confirmLabel: 'Từ chối',
      required: true,
      minLength: 3,
      destructive: true,
      fieldKey: const ValueKey('kho-adjust-reject-reason'),
      confirmKey: const ValueKey('kho-adjust-reject-save'),
      onSubmit: (note) =>
          ref.read(khoAdjustActionsProvider).reject(d.id, reason: note),
    );
    if (done != true || !mounted) return;
    InvUi.toast(context, 'Đã từ chối · ${d.code}');
    _back();
  }

  Future<void> _cancel(KhoAdjustDoc d, bool close) async {
    if (_busy) return;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Huỷ phiếu ${d.code}?',
      message: close
          ? '${_pieces(d)} quay lại tồn.'
          : '${_pieces(d)} quay lại tồn khi quản trị duyệt huỷ. Phiếu gửi yêu '
                'cầu huỷ, chờ duyệt.',
      confirmLabel: close ? 'Huỷ phiếu' : 'Gửi yêu cầu huỷ',
      cancelLabel: 'Giữ phiếu',
      destructive: true,
    );
    if (!ok || !mounted || _busy) return;
    _setState(() => _busy = true);
    try {
      final requested = await ref.read(khoAdjustActionsProvider).cancel(d.id);
      if (!mounted) return;
      InvUi.toast(
        context,
        requested
            ? 'Đã gửi yêu cầu huỷ, chờ quản trị duyệt.'
            : 'Đã huỷ · ${d.code}',
      );
      ref.invalidate(khoAdjustDocProvider(widget.docId));
      _setState(() => _busy = false);
    } catch (e) {
      if (!mounted) return;
      InvUi.toast(context, InvUi.error(e));
      _setState(() => _busy = false);
    }
  }

  Future<void> _approveCancel(KhoAdjustDoc d) async {
    if (_busy) return;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Duyệt huỷ phiếu ${d.code}?',
      message: '${_pieces(d)} quay lại tồn.',
      confirmLabel: 'Duyệt huỷ',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _act(
      () => ref.read(khoAdjustActionsProvider).approveCancel(d.id),
      'Đã huỷ · ${d.code}',
      leave: false,
    );
  }

  Future<void> _rejectCancel(KhoAdjustDoc d) async {
    if (_busy) return;
    final done = await showKhoNoteSheet(
      context,
      title: 'Bác yêu cầu huỷ phiếu ${d.code}?',
      message: 'Phiếu giữ nguyên Đã ghi, hàng vẫn rời tồn.',
      hint: 'Lý do (không bắt buộc)',
      confirmLabel: 'Bác huỷ',
      destructive: true,
      fieldKey: const ValueKey('kho-adjust-cancel-reject-reason'),
      confirmKey: const ValueKey('kho-adjust-cancel-reject-save'),
      onSubmit: (note) =>
          ref.read(khoAdjustActionsProvider).rejectCancel(d.id, reason: note),
    );
    if (done != true || !mounted) return;
    InvUi.toast(context, 'Đã bác yêu cầu huỷ · ${d.code}');
    ref.invalidate(khoAdjustDocProvider(widget.docId));
  }

  Future<void> _edit(KhoAdjustDoc d) async {
    if (_busy) return;
    final saved = await showOmniSheet<bool>(
      context: context,
      guardInput: true,
      builder: (_) => _EditSheet(doc: d),
    );
    if (saved == true && mounted) {
      InvUi.toast(context, 'Đã lưu phiếu ${d.code}.');
    }
  }

  /// Lập lại từ phiếu bị từ chối: API không sửa phiếu Từ chối (chỉ thêm /
  /// bớt tệp) — mở form mới chép lý do, hàng, người mua, tiền, ghi chú, tệp.
  Future<void> _redo(KhoAdjustDoc d) => openKhoAdjustNew(
    context,
    reason: d.reason,
    units: [
      for (final l in d.lines)
        if (l.unitId case final id?) (id: id, name: l.name, serial: l.serial),
    ],
    items: [
      for (final l in d.lines)
        if (l.itemId case final id?) (id: id, name: l.name, qty: l.qty),
    ],
    warehouseId: d.warehouseId,
    buyer: d.buyer,
    amount: d.amount.round(),
    note: d.note,
    files: d.files,
  );

  Future<void> _addFile(KhoAdjustDoc d) async {
    if (_busy) return;
    final source = await showKhoFileSource(context);
    if (source == null || !mounted) return;
    _setState(() => _busy = true);
    try {
      final f = await pickAndUploadKhoFile(context, ref, source);
      if (f == null || !mounted) return;
      await ref.read(khoDot4ActionsProvider).saveAdjustmentFiles(d.id, [
        ...d.files,
        f,
      ]);
      if (mounted) InvUi.toast(context, 'Đã thêm ${f.name}.');
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) _setState(() => _busy = false);
    }
  }

  /// Chạm tệp: người sửa được chọn Mở / Xoá (lối một chạm thay cho vuốt);
  /// người khác mở luôn.
  Future<void> _fileTap(KhoAdjustDoc d, KhoFile f, bool canFiles) async {
    if (!canFiles) return openKhoFile(context, f);
    final r = await showInvOptions<String>(
      context: context,
      title: f.name,
      options: const [('open', 'Mở tệp'), ('remove', 'Xoá tệp')],
    );
    if (!mounted) return;
    switch (r?.value) {
      case 'open':
        await openKhoFile(context, f);
      case 'remove':
        final ok = await showOmniConfirm(
          context: context,
          title: 'Xoá tệp “${f.name}”?',
          message: 'Tệp bị gỡ khỏi phiếu ${d.code}.',
          confirmLabel: 'Xoá tệp',
          destructive: true,
        );
        if (!ok || !mounted || _busy) return;
        _setState(() => _busy = true);
        try {
          await ref.read(khoDot4ActionsProvider).saveAdjustmentFiles(d.id, [
            for (final x in d.files)
              if (x.id != f.id) x,
          ]);
          if (mounted) InvUi.toast(context, 'Đã xoá tệp.');
        } catch (e) {
          if (mounted) InvUi.toast(context, InvUi.error(e));
        } finally {
          if (mounted) _setState(() => _busy = false);
        }
    }
  }

  /// In phiếu (Đợt 4 KH-33, như web `AdjustPrintDialog`): phiếu A4 dựng từ
  /// phiếu đang xem — tên loại, kho lấy từ `/kho/meta`.
  Future<void> _print(KhoAdjustDoc d, KhoMeta? meta) {
    final kinds = {for (final k in meta?.kinds ?? const <KhoKind>[]) k.id: k};
    String? warehouse;
    if (meta?.multiWarehouse == true) {
      for (final w in meta!.warehouses) {
        if (w.id == d.warehouseId) warehouse = w.name;
      }
    }
    return openKhoAdjustPrint(
      context,
      KhoAdjustSlip.of(
        d,
        company: ref.read(sessionProvider).tenant?.name ?? '',
        kindName: (id) => kinds[id]?.name ?? '',
        warehouse: warehouse,
      ),
    );
  }

  Future<void> _more(
    BuildContext btn,
    KhoAdjustDoc d, {
    required bool canEdit,
    required bool canCancel,
    required bool close,
    required bool canRedo,
    required bool canPrint,
    KhoMeta? meta,
  }) async {
    final box = btn.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pick = await showOmniAnchoredMenu<String>(
      context: context,
      anchor: box.localToGlobal(Offset.zero) & box.size,
      menuKey: const ValueKey('kho-adjust-more-menu'),
      semanticsLabel: 'Thêm',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // In phiếu: phiếu Đã ghi, API có `kho.dot4` (như web). Header sạch
          // (duyệt 09/12/2026): một ⋮ ở thẻ đầu phiếu, In phiếu nằm trong.
          if (canPrint)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-adjust-print'),
              icon: LucideIcons.printer,
              label: 'In phiếu',
              onTap: () => Navigator.of(menu).pop('print'),
            ),
          if (canEdit)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-adjust-edit'),
              icon: LucideIcons.pencil,
              label: 'Sửa phiếu',
              onTap: () => Navigator.of(menu).pop('edit'),
            ),
          if (canRedo)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-adjust-redo'),
              icon: LucideIcons.copy,
              label: 'Lập lại phiếu',
              onTap: () => Navigator.of(menu).pop('redo'),
            ),
          if (canCancel)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-adjust-cancel'),
              icon: LucideIcons.ban,
              label: close ? 'Huỷ phiếu' : 'Yêu cầu huỷ',
              destructive: true,
              divider: canEdit || canRedo || canPrint,
              onTap: () => Navigator.of(menu).pop('cancel'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'print':
        await _print(d, meta);
      case 'edit':
        await _edit(d);
      case 'redo':
        await _redo(d);
      case 'cancel':
        await _cancel(d, close);
    }
  }
}
