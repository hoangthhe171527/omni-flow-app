part of 'kho_purchase_forms.dart';

/// Sửa / thêm một cây của phiếu mua: Loại hàng (theo từng cây) · Hãng ·
/// Model · Serial (quét được) · Giá mua. Trả dòng mới, `delete` = xoá dòng,
/// null = đóng.
Future<({KhoPurchaseDraftLine? line, bool delete})?> showKhoPurchaseLineSheet(
  BuildContext context, {
  required List<KhoKind> kinds,
  KhoPurchaseDraftLine? line,
  bool canDelete = false,
  bool priced = true,
}) => showOmniSheet<({KhoPurchaseDraftLine? line, bool delete})>(
  context: context,
  builder: (_) => _PurchaseLineSheet(
    kinds: kinds,
    line: line,
    canDelete: canDelete,
    priced: priced,
  ),
);

class _PurchaseLineSheet extends StatefulWidget {
  const _PurchaseLineSheet({
    required this.kinds,
    this.line,
    this.canDelete = false,
    this.priced = true,
  });

  final List<KhoKind> kinds;
  final KhoPurchaseDraftLine? line;
  final bool canDelete;

  /// false: người lập không có `kho.cost` — không ô Giá mua (Bản Chính 5B-3).
  final bool priced;

  @override
  State<_PurchaseLineSheet> createState() => _PurchaseLineSheetState();
}

class _PurchaseLineSheetState extends State<_PurchaseLineSheet> {
  late String? _kindId = widget.line?.kindId ?? widget.kinds.firstOrNull?.id;
  late final _brand = TextEditingController(text: widget.line?.brand ?? '');
  late final _model = TextEditingController(text: widget.line?.model ?? '');
  late final _serial = TextEditingController(text: widget.line?.serial ?? '');
  late final _price = TextEditingController(
    text: khoMoneyText(
      (widget.line?.price ?? 0) > 0 ? widget.line!.price : null,
    ),
  );

  @override
  void initState() {
    super.initState();
    for (final c in [_model, _price]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_brand, _model, _serial, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickKind() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại hàng',
      options: [for (final k in widget.kinds) (k.id, k.name)],
      selected: _kindId,
    );
    if (r?.value != null && mounted) setState(() => _kindId = r!.value);
  }

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    if (code != null && code.trim().isNotEmpty && mounted) {
      _serial.text = code.trim();
    }
  }

  @override
  Widget build(BuildContext context) {
    final price = khoParseInt(_price.text) ?? 0;
    final priced = widget.priced;
    final ok =
        _model.text.trim().isNotEmpty &&
        (!priced || price >= 1) &&
        _kindId != null;
    final kind = widget.kinds.where((k) => k.id == _kindId).firstOrNull;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.line == null ? 'Thêm ${Vocab.unit}' : 'Sửa ${Vocab.unit}',
      ),
      footer: Row(
        children: [
          if (widget.canDelete) ...[
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('kho-pf-line-delete'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: OmniColors.dangerTextOf(context),
                ),
                onPressed: () =>
                    Navigator.of(context).pop((line: null, delete: true)),
                child: const Text('Xoá dòng', maxLines: 1),
              ),
            ),
            const SizedBox(width: OmniSpacing.sm),
          ],
          Expanded(
            child: FilledButton(
              key: const ValueKey('kho-pf-line-save'),
              onPressed: ok
                  ? () => Navigator.of(context).pop((
                      line: KhoPurchaseDraftLine(
                        kindId: _kindId,
                        brand: _brand.text.trim(),
                        model: _model.text.trim(),
                        serial: _serial.text.trim(),
                        price: priced ? price : 0,
                      ),
                      delete: false,
                    ))
                  : null,
              child: const Text('Xong', maxLines: 1),
            ),
          ),
        ],
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-pf-line-kind'),
              title: 'Loại hàng',
              value: kind?.name ?? 'Chọn loại',
              onTap: widget.kinds.isEmpty ? null : _pickKind,
            ),
            KhoTextField(
              label: 'Hãng',
              controller: _brand,
              fieldKey: const ValueKey('kho-pf-line-brand'),
              maxLength: 60,
            ),
            KhoTextField(
              label: 'Model',
              controller: _model,
              fieldKey: const ValueKey('kho-pf-line-model'),
              required: true,
              maxLength: 120,
            ),
            KhoTextField(
              label: 'Serial',
              controller: _serial,
              fieldKey: const ValueKey('kho-pf-line-serial'),
              maxLength: 60,
              trailing: IconButton(
                key: const ValueKey('kho-pf-line-scan'),
                tooltip: 'Quét serial',
                onPressed: _scan,
                icon: const Icon(
                  LucideIcons.scanBarcode,
                  size: OmniIconSize.sm,
                ),
              ),
            ),
            if (priced)
              KhoTextField(
                label: 'Giá mua',
                controller: _price,
                fieldKey: const ValueKey('kho-pf-line-price'),
                required: true,
                money: true,
                placeholder: '0',
                suffix: 'đ',
                hint: price >= 1 ? null : 'Từ 1đ',
              ),
          ],
        ),
      ],
    );
  }
}

/// Số CCCD · ngày cấp · nơi cấp của người bán; "Quét CCCD" đọc mã QR trên
/// căn cước gắn chip (số, họ tên, địa chỉ, ngày cấp). Trả người bán đã sửa.
Future<KhoSeller?> showKhoSellerIdSheet(
  BuildContext context,
  KhoSeller seller,
) => showOmniSheet<KhoSeller>(
  context: context,
  builder: (_) => _SellerIdSheet(seller: seller),
);

class _SellerIdSheet extends ConsumerStatefulWidget {
  const _SellerIdSheet({required this.seller});
  final KhoSeller seller;

  @override
  ConsumerState<_SellerIdSheet> createState() => _SellerIdSheetState();
}

class _SellerIdSheetState extends ConsumerState<_SellerIdSheet> {
  late KhoSeller _s = widget.seller;
  late final _no = TextEditingController(text: widget.seller.idNo);
  late final _place = TextEditingController(text: widget.seller.idPlace);
  String? _scanError;

  @override
  void dispose() {
    _no.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét mã QR trên CCCD',
      manualTitle: 'Nhập số CCCD',
      manualHint: 'Số CCCD',
    );
    if (code == null || !mounted) return;
    final parsed = khoParseCccdQr(code, base: _s);
    setState(() {
      if (parsed != null) {
        _s = parsed;
        _no.text = parsed.idNo;
        _scanError = null;
      } else if (RegExp(r'^\d{9,12}$').hasMatch(code.trim())) {
        _no.text = code.trim();
        _scanError = null;
      } else {
        _scanError = 'Mã vừa quét không phải mã QR của căn cước.';
      }
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.tryParse(ref.read(khoTodayProvider)) ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = await pickOmniDate(
      context: context,
      initialDate: DateTime.tryParse(_s.idDate ?? '') ?? today,
      firstDate: DateTime(1970),
      lastDate: today,
      helpText: 'Ngày cấp',
    );
    if (d != null && mounted) {
      setState(() => _s = _s.copyWith(idDate: InventoryFormat.isoDay(d)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final date = _s.idDate;
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'CCCD người bán'),
      footer: FilledButton(
        key: const ValueKey('kho-pf-id-save'),
        onPressed: () => Navigator.of(
          context,
        ).pop(_s.copyWith(idNo: _no.text.trim(), idPlace: _place.text.trim())),
        child: const Text('Xong', maxLines: 1),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-pf-id-scan'),
              icon: LucideIcons.camera,
              title: 'Quét CCCD',
              subtitle: 'Đọc mã QR: số, họ tên, địa chỉ, ngày cấp',
              accent: true,
              chevron: false,
              error: _scanError,
              onTap: _scan,
            ),
          ],
        ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            KhoTextField(
              label: 'Số CCCD',
              controller: _no,
              fieldKey: const ValueKey('kho-pf-id-no'),
              digits: true,
              maxLength: 20,
            ),
            OmniGroupRow(
              key: const ValueKey('kho-pf-id-date'),
              title: 'Ngày cấp',
              value: date == null ? 'Chọn' : InventoryFormat.dmy(date),
              onTap: _pickDate,
            ),
            KhoTextField(
              label: 'Nơi cấp',
              controller: _place,
              fieldKey: const ValueKey('kho-pf-id-place'),
              maxLength: 160,
            ),
          ],
        ),
      ],
    );
  }
}
