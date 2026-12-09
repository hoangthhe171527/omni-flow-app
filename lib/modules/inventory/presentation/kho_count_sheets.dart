part of 'kho_counts_page.dart';

/// Sheet "Sửa serial theo thực tế" (artifact kho-count-serial; web
/// `SerialDialog`; `POST /kho/counts/{id}/serial`): Trên sổ đang ghi · Serial
/// thực tế (gõ, máy quét cầm tay, hoặc camera). Giống serial trên sổ → chặn
/// tại máy như web; 422 dưới ô. Trả phiếu mới.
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
      title: 'Quét serial thực tế',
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
      setState(() => _error = 'Serial mới giống serial trên sổ.');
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
        title: 'Sửa serial theo thực tế',
        subtitle: 'Phiếu ${widget.count.code} · ${l.name}',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-count-serial-save'),
        onPressed: _serial.text.trim().isEmpty || _busy ? null : _submit,
        child: Text(_busy ? 'Đang sửa…' : 'Sửa serial', maxLines: 1),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          footer:
              'Dòng ${Vocab.unit} ghi “sổ cũ ghi '
              '${l.serial.isEmpty ? 'không serial' : l.serial}”.',
          children: [
            OmniGroupRow(
              title: 'Trên sổ đang ghi',
              value: l.serial.isEmpty ? 'không serial' : l.serial,
              chevron: false,
            ),
            KhoTextField(
              label: 'Serial thực tế',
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
