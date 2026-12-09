part of 'kho_lot_page.dart';

/// Nhóm "Chứng từ · n/4" của lô: mỗi tệp tên, "PDF · 210 KB · 12/11", nhãn
/// loại; bốn loại bắt buộc (Hợp đồng · Invoice · Packing list · B/L) còn
/// thiếu hiện dòng "Thiếu". "Thêm" → chọn / chụp tệp → chọn loại → tải →
/// `PUT /kho/lots/{id}/files` (thay cả danh sách). Chạm tệp: người sửa được
/// chọn Mở / Xoá (hỏi lại khi xoá), người khác mở luôn.
class _LotFiles extends ConsumerStatefulWidget {
  const _LotFiles({required this.lot, required this.canEdit});

  final KhoLot lot;
  final bool canEdit;

  @override
  ConsumerState<_LotFiles> createState() => _LotFilesState();
}

class _LotFilesState extends ConsumerState<_LotFiles> {
  bool _busy = false;

  KhoLot get _l => widget.lot;

  Future<void> _save(List<KhoFile> files, String done) async {
    try {
      await ref.read(khoDot4ActionsProvider).saveLotFiles(_l.id, files);
      if (mounted) InvUi.toast(context, done);
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final source = await showKhoFileSource(context);
      if (source == null || !mounted) return;
      final picked = await pickKhoFile(context, ref, source);
      if (picked == null || !mounted) return;
      final have = {for (final f in _l.files) f.type};
      final missing = KhoLotFileType.required
          .where((t) => !have.contains(t))
          .firstOrNull;
      final type = (await showInvOptions<KhoLotFileType>(
        context: context,
        title: 'Loại chứng từ',
        selected: missing,
        options: [for (final t in KhoLotFileType.values) (t, t.longLabel)],
      ))?.value;
      if (type == null || !mounted) return;
      final f = await uploadKhoFile(context, ref, picked);
      if (f == null || !mounted) return;
      await _save([..._l.files, f.withType(type)], 'Đã thêm ${f.name}.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _tap(KhoFile f) async {
    if (!widget.canEdit) return openKhoFile(context, f);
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
          title: 'Xoá tệp ${f.name}?',
          message: 'Tệp bỏ khỏi chứng từ lô ${_l.code}.',
          confirmLabel: 'Xoá tệp',
          destructive: true,
        );
        if (!ok || !mounted || _busy) return;
        setState(() => _busy = true);
        try {
          await _save([
            for (final x in _l.files)
              if (x.id != f.id) x,
          ], 'Đã xoá ${f.name}.');
        } finally {
          if (mounted) setState(() => _busy = false);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final files = _l.files;
    final have = {for (final f in files) f.type ?? KhoLotFileType.other};
    final req = KhoLotFileType.required;
    final n = req.where(have.contains).length;
    return OmniGroupSection(
      key: const ValueKey('kho-lot-files'),
      title: 'Chứng từ · $n/${req.length}',
      trailingTitle: widget.canEdit
          ? KhoGroupAction(
              key: const ValueKey('kho-lot-file-add'),
              label: 'Thêm',
              onPressed: _busy || files.length >= 20 ? null : _add,
            )
          : null,
      children: [
        for (final f in files)
          KhoFileRow(
            key: ValueKey('kho-lot-file-${f.id}'),
            file: f,
            withDate: true,
            typeLabel: (f.type ?? KhoLotFileType.other).label,
            onTap: () => _tap(f),
          ),
        for (final t in req)
          if (!have.contains(t))
            KhoMissingFileRow(
              key: ValueKey('kho-lot-file-missing-${t.wire}'),
              label: t.longLabel,
            ),
      ],
    );
  }
}

/// "Còn chặn chốt": tiền hàng còn nợ NCC + khoản chưa trả, có hạn trả.
class _Blocking extends StatelessWidget {
  const _Blocking({super.key, required this.lot, required this.today});

  final KhoLot lot;
  final String today;

  @override
  Widget build(BuildContext context) {
    final open = lot.openCosts;
    final due = lot.totals.dueYen ?? 0;
    // Tiền hàng còn nợ mà chưa có khoản ¥ nào ghi hạn: một dòng riêng.
    final owesUnlisted = due > 0 && !open.any((c) => c.jpy > 0);
    final rows = <Widget>[
      if (owesUnlisted)
        OmniMoneyRow(
          key: const ValueKey('kho-lot-owe'),
          title: 'Tiền hàng còn nợ',
          amount: KhoUi.fx(due, lot.fxCurrency),
          subtitle: Text(lot.supplierName ?? 'Nhà cung cấp'),
          status: const OmniStatusLabel(
            label: 'Còn nợ',
            tone: OmniTone.warning,
          ),
        ),
      for (final c in open)
        OmniMoneyRow(
          key: ValueKey('kho-lot-block-${c.cid}'),
          title: c.name,
          amount: c.jpy > 0
              ? KhoUi.fx(c.jpy, lot.fxCurrency)
              : KhoUi.vnd(c.vnd),
          subtitle: Text(
            [
              if (c.dueDate != null)
                'Hạn ${InventoryFormat.dmy(c.dueDate)}'
              else
                c.status.label,
              if (c.perUnit) 'chia đều ${KhoUi.units(lot.totals.received)}',
            ].join(' · '),
          ),
          status: _dueLabel(c),
        ),
    ];
    return OmniGroupSection(
      title: 'Còn chặn chốt',
      trailingTitle: Text('${rows.length}', style: invMuted(context)),
      dividerIndent: 16,
      children: rows,
    );
  }

  Widget _dueLabel(KhoLotCost c) {
    final d = c.dueDate;
    final a = d == null ? null : DateTime.tryParse(d);
    final b = DateTime.tryParse(today);
    if (a == null || b == null) {
      return OmniStatusLabel(label: c.status.label);
    }
    final n = a.difference(b).inDays;
    if (n < 0) {
      return OmniStatusLabel(
        label: 'Quá hạn ${-n} ngày',
        tone: OmniTone.danger,
      );
    }
    return OmniStatusLabel(
      label: n == 0 ? 'Hạn hôm nay' : 'Còn $n ngày',
      tone: OmniTone.warning,
    );
  }
}
