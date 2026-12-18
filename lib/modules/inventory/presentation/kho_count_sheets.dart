part of 'kho_counts_page.dart';

/// Sheet "Serial trên đàn" (Bản Chính A4-5 `a4-sai`; web `SerialDialog`;
/// `POST /kho/counts/{id}/serial`): Sổ ghi · Serial trên đàn (gõ, máy quét
/// cầm tay, hoặc camera) → dòng thành Sai serial; sổ chỉ đổi lúc hoàn tất.
/// Giống sổ → chặn tại máy như web; 422 dưới ô. Trả phiếu mới.
class _SerialSheet extends ConsumerStatefulWidget {
  const _SerialSheet({required this.count, required this.line});

  final KhoCount count;
  final KhoCountLine line;

  @override
  ConsumerState<_SerialSheet> createState() => _SerialSheetState();
}

class _SerialSheetState extends ConsumerState<_SerialSheet> {
  final _serial = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _serial.addListener(() {
      if (mounted) setState(() => _error = null);
    });
  }

  @override
  void dispose() {
    _serial.dispose();
    super.dispose();
  }

  Future<void> _camera() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial trên ${Vocab.goods}',
      manualTitle: 'Nhập serial',
    );
    if (code != null && code.trim().isNotEmpty && mounted) {
      _serial.text = code.trim();
    }
  }

  Future<void> _submit() async {
    final s = _serial.text.trim();
    if (s.isEmpty || _busy) return;
    if (s == widget.line.serial) {
      setState(() => _error = 'Giống sổ, bấm Có.');
      return;
    }
    setState(() => _busy = true);
    try {
      final c = await ref
          .read(khoCountActionsProvider)
          .fixSerial(widget.count.id, widget.line.unitId, s);
      if (mounted) Navigator.of(context).pop(c);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.firstFor('serial') ?? e.firstFor('unit_id') ?? e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.line;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Serial trên ${Vocab.goods}',
        subtitle: 'Phiếu ${widget.count.code} · ${l.name}',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-count-serial-save'),
        onPressed: _serial.text.trim().isEmpty || _busy ? null : _submit,
        child: Text(_busy ? 'Đang ghi…' : 'Ghi sai serial', maxLines: 1),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          footer: 'Sổ đổi theo serial này khi hoàn tất.',
          children: [
            OmniGroupRow(
              title: 'Sổ ghi',
              value: l.serial.isEmpty ? 'không serial' : l.serial,
              chevron: false,
            ),
            KhoTextField(
              label: 'Serial trên ${Vocab.goods}',
              controller: _serial,
              fieldKey: const ValueKey('kho-count-serial-input'),
              error: _error,
              maxLength: 100,
              required: true,
              enabled: !_busy,
              trailing: IconButton(
                key: const ValueKey('kho-count-serial-camera'),
                tooltip: 'Quét serial',
                onPressed: _busy ? null : _camera,
                icon: const Icon(
                  LucideIcons.scanBarcode,
                  size: OmniIconSize.sm,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Sheet "Hoàn tất kiểm kê" (Bản Chính A4-5 `a4-xong`, web W4-g): số Có /
/// Sai serial / Không thấy / Chưa kiểm (giữ nguyên), mã hàng mới chưa đếm,
/// "Phiếu điều chỉnh sẽ lập" (Không thấy −1, hàng mới lệch), công tắc "Sửa N
/// serial trong sổ theo đàn" (bật sẵn). Trả `fix_serials` khi bấm hoàn tất;
/// null = đóng / kiểm tiếp.
class _CompleteSheet extends StatefulWidget {
  const _CompleteSheet({required this.count, this.where});

  final KhoCount count;
  final String? where;

  @override
  State<_CompleteSheet> createState() => _CompleteSheetState();
}

class _CompleteSheetState extends State<_CompleteSheet> {
  bool _fix = true;

  @override
  Widget build(BuildContext context) {
    final c = widget.count;
    final n = c.count;
    final missing = [
      for (final l in c.lines)
        if (l.mark == KhoCountMark.missing) l,
    ];
    final diffs = [
      for (final q in c.qtyLines)
        if (q.counted != null && q.counted != q.book) q,
    ];
    final uncounted = c.qtyLines.where((q) => q.counted == null).length;
    final wrong = n(KhoCountMark.wrong);
    final pending = n(KhoCountMark.pending);
    final any = missing.length + diffs.length;
    final danger = OmniColors.dangerTextOf(context);
    String signed(int d) => d < 0 ? '−${-d}' : '+$d';
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Hoàn tất kiểm kê',
        subtitle: [c.code, ?widget.where].join(' · '),
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            key: const ValueKey('kho-count-finish'),
            onPressed: () => Navigator.of(context).pop(wrong > 0 && _fix),
            child: Text(
              any > 0 ? 'Hoàn tất, gửi duyệt điều chỉnh' : 'Hoàn tất',
              maxLines: 1,
            ),
          ),
          if (pending > 0)
            TextButton(
              key: const ValueKey('kho-count-finish-more'),
              onPressed: () => Navigator.of(context).pop(),
              child: Text('Kiểm tiếp ${KhoUi.units(pending)}', maxLines: 1),
            ),
        ],
      ),
      children: [
        OmniGroupSection(
          key: const ValueKey('kho-count-finish-sum'),
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              title: 'Có',
              value: KhoUi.units(n(KhoCountMark.seen)),
              chevron: false,
            ),
            if (wrong > 0)
              OmniGroupRow(
                title: 'Sai serial',
                value: KhoUi.units(wrong),
                chevron: false,
              ),
            if (missing.isNotEmpty)
              OmniGroupRow(
                title: 'Không thấy',
                trailing: Text(
                  KhoUi.units(missing.length),
                  style: OmniType.bodySm.copyWith(color: danger),
                ),
                chevron: false,
              ),
            if (pending > 0)
              OmniGroupRow(
                title: 'Chưa kiểm',
                subtitle: 'Giữ nguyên là chưa kiểm',
                value: KhoUi.units(pending),
                chevron: false,
              ),
            if (uncounted > 0)
              OmniGroupRow(
                title: 'Hàng mới chưa đếm',
                value: '$uncounted mã',
                chevron: false,
              ),
          ],
        ),
        if (any > 0)
          OmniGroupSection(
            key: const ValueKey('kho-count-finish-adjust'),
            title: 'Phiếu điều chỉnh sẽ lập',
            dividerIndent: 14,
            children: [
              for (final l in missing)
                OmniMoneyRow(
                  title: l.name.isEmpty ? Vocab.unitNounCap : l.name,
                  subtitle: Text(
                    '${l.serial.isEmpty ? 'không serial' : l.serial} · '
                    'Không thấy',
                  ),
                  amount: signed(-1),
                  amountColor: danger,
                ),
              for (final q in diffs)
                OmniMoneyRow(
                  title: q.name,
                  subtitle: Text(
                    'Sổ ${InventoryFormat.number(q.book)}, đếm '
                    '${InventoryFormat.number(q.counted!)}',
                  ),
                  amount: signed(q.counted! - q.book),
                  amountColor: q.counted! < q.book ? danger : null,
                ),
            ],
          ),
        if (wrong > 0)
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                title: 'Sửa $wrong serial trong sổ theo ${Vocab.goods}',
                chevron: false,
                trailing: Switch.adaptive(
                  key: const ValueKey('kho-count-finish-fix'),
                  value: _fix,
                  onChanged: (v) => setState(() => _fix = v),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Nút nhỏ viền trong dòng ("Có" / "Không thấy" / "Đếm") — vùng chạm 48.
class _MiniButton extends StatelessWidget {
  const _MiniButton({
    super.key,
    required this.label,
    required this.semantics,
    this.onPressed,
  });

  final String label;
  final String semantics;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: semantics,
    button: true,
    excludeSemantics: true,
    child: OutlinedButton(
      style: OutlinedButton.styleFrom(
        // Nút nhỏ 32 (artifact `.tbtn`), vùng chạm vẫn ≥ 48 (`padded`).
        minimumSize: const Size(44, 32),
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      onPressed: onPressed,
      child: Text(label, maxLines: 1),
    ),
  );
}
