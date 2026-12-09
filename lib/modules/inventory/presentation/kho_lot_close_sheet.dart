part of 'kho_lot_page.dart';

/// Khay "Chốt giá vốn" (web `CloseDialog`): tỉ lệ chốt (mặc định gợi ý), phép
/// tính; lô còn nợ NCC / khoản Dự kiến thì phải bật "Ghi đè" + lý do (API
/// #173 — thiếu lý do trả 422 `override_reason`).
Future<void> openKhoCloseSheet(BuildContext context, KhoLot lot) =>
    showOmniSheet<void>(
      context: context,
      guardInput: true,
      builder: (_) => _CloseSheet(lot: lot),
    );

class _CloseSheet extends ConsumerStatefulWidget {
  const _CloseSheet({required this.lot});
  final KhoLot lot;

  @override
  ConsumerState<_CloseSheet> createState() => _CloseSheetState();
}

class _CloseSheetState extends ConsumerState<_CloseSheet> {
  late final TextEditingController _rate;
  final _reason = TextEditingController();
  bool _override = false;
  bool _saving = false;
  String? _rateErr;
  String? _reasonErr;

  KhoLot get _lot => widget.lot;

  @override
  void initState() {
    super.initState();
    final s = _lot.totals.suggestedRate ?? _lot.rateInUse;
    _rate = TextEditingController(
      text: s == null ? '' : KhoUi.rate(s).replaceAll('.', ''),
    );
  }

  @override
  void dispose() {
    _rate.dispose();
    _reason.dispose();
    super.dispose();
  }

  double? get _value => parseDecimalInput(_rate.text);

  /// Hôm nay thuộc tháng đã khoá sổ: API chặn ghi phiếu GV (`assertOpen`).
  bool get _periodLocked => khoMonthLocked(
    ref.read(khoTodayProvider),
    ref.read(khoMetaProvider).valueOrNull?.lockedThrough,
  );

  bool get _ready {
    final v = _value;
    if (v == null || v <= 0 || _saving || _periodLocked) return false;
    return !_lot.closeBlocked || (_override && _reason.text.trim().isNotEmpty);
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _rateErr = null;
      _reasonErr = null;
    });
    try {
      await ref
          .read(khoLotActionsProvider)
          .close(
            _lot.id,
            rate: _value!,
            reason: _lot.closeBlocked && _override ? _reason.text : null,
          );
      bumpInventory(ref);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showOmniToast(null, 'Đã chốt giá vốn ${_lot.code}', messenger: messenger);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (e is ValidationException) {
          _rateErr = e.firstFor('rate');
          _reasonErr = e.firstFor('override_reason');
          // Server chặn mà màn chưa biết (số liệu đổi): mở ô ghi đè.
          if (_reasonErr != null) _override = true;
        }
      });
      if (_rateErr == null && _reasonErr == null) {
        showOmniToast(context, InvUi.error(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _lot;
    final t = l.totals;
    final due = t.dueYen ?? 0;
    final blocked = l.closeBlocked || _reasonErr != null;
    final goodsDue = l.nextGoodsDue;
    final locked = ref.watch(khoMetaProvider).valueOrNull?.lockedThrough;
    final periodLocked = khoMonthLocked(ref.watch(khoTodayProvider), locked);
    final recYen = [
      for (final i in l.items)
        if (i.status == KhoLotItemStatus.received) i.yen ?? 0,
      for (final n in l.news) n.receivedQty * (n.yen ?? 0),
    ].fold<double>(0, (s, v) => s + v);
    final perUnit = t.perUnitVnd ?? 0;
    final applied = l.appliedRate ?? l.rate ?? 0;
    // Đa ngành Đợt 4: ₫ = round(fx × tỉ lệ ÷ 10^exponent) (JPY như cũ).
    final exp = l.fxExponent;
    final prov = FxMoney.vndRaw(recYen, applied, exp).round() + perUnit;
    final v = _value ?? 0;
    final atSuggested =
        t.suggestedRate != null && (v - t.suggestedRate!).abs() < 0.005;
    final next = atSuggested
        ? (t.costBasisVnd ?? 0)
        : FxMoney.vndRaw(recYen, v, exp).round() + perUnit;
    final diff = next - prov;

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Chốt giá vốn · ${l.code}',
        subtitle:
            '${KhoUi.units(t.received)} + ${l.newsReceived} hàng mới · '
            '${KhoUi.fx(recYen, l.fxCurrency)}',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-close-save'),
        onPressed: _ready ? _save : null,
        child: Text(_saving ? 'Đang chốt…' : 'Chốt giá vốn'),
      ),
      children: [
        // Hôm nay thuộc tháng đã khoá sổ: API không ghi phiếu GV (khoá nút).
        if (periodLocked && locked != null)
          OmniBanner(
            key: const ValueKey('kho-close-locked'),
            tone: OmniBannerTone.warning,
            message: khoPeriodLockedText(locked),
          ),
        if (blocked)
          OmniBanner(
            key: const ValueKey('kho-close-blocked'),
            tone: OmniBannerTone.danger,
            title: 'Chưa đủ điều kiện chốt',
            message: [
              if (due > 0)
                'Còn nợ ${l.supplierName ?? 'NCC'} ${KhoUi.fx(due, l.fxCurrency)}'
                    '${goodsDue == null ? '' : ' · hạn ${InventoryFormat.dmy(goodsDue)}'}',
              if (t.plannedCosts > 0)
                '${t.plannedCosts} khoản dự kiến · ${KhoUi.vnd(t.plannedVnd)}',
              // Web `lots.closeBlock.yenNoVnd`.
              if (t.yenWithoutVnd > 0)
                '${t.yenWithoutVnd} khoản đã trả có '
                    '${FxMoney.symbol(l.fxCurrency)} nhưng chưa ghi số ₫',
            ].join('\n'),
          ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupField(
              label: 'Tỉ lệ chốt (${FxMoney.rateUnit(l.fxCurrency)})',
              required: true,
              error: _rateErr,
              child: TextField(
                key: const ValueKey('kho-close-rate'),
                controller: _rate,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                textAlign: TextAlign.right,
                style: OmniType.body.copyWith(fontFeatures: OmniType.tabular),
                decoration: omniBareDecoration(),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        OmniGroupSection(
          key: const ValueKey('kho-close-calc'),
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              title: 'Chi phí vào giá vốn',
              value: KhoUi.vnd(t.costBasisVnd),
              chevron: false,
            ),
            if (perUnit != 0)
              OmniGroupRow(
                title: 'Trong đó chia đều theo ${Vocab.unit}',
                value: KhoUi.vnd(perUnit),
                chevron: false,
              ),
            OmniGroupRow(
              title: '÷ Tiền hàng đã nhận',
              value: KhoUi.fx(recYen, l.fxCurrency),
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Gợi ý',
              value: KhoUi.rate(t.suggestedRate),
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Giá vốn tạm (${KhoUi.rate(applied)})',
              value: KhoUi.vnd(prov),
              chevron: false,
            ),
            OmniGroupRow(
              key: const ValueKey('kho-close-diff'),
              title: 'Chênh ghi sổ hôm nay',
              value: '${diff > 0 ? '+' : ''}${KhoUi.vnd(diff)}',
              chevron: false,
            ),
          ],
        ),
        if (blocked)
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                title: 'Ghi đè, chốt khi còn nợ',
                chevron: false,
                trailing: Switch.adaptive(
                  key: const ValueKey('kho-close-override'),
                  value: _override,
                  onChanged: (v) => setState(() => _override = v),
                ),
              ),
              if (_override)
                OmniGroupField(
                  label: 'Lý do ghi đè',
                  required: true,
                  error: _reasonErr,
                  hint: _reasonErr == null
                      ? 'Lưu trên lô cùng số nợ lúc chốt.'
                      : null,
                  child: TextField(
                    key: const ValueKey('kho-close-reason'),
                    controller: _reason,
                    maxLength: 500,
                    minLines: 2,
                    maxLines: 4,
                    decoration: omniBareDecoration(
                      const InputDecoration(counterText: ''),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
