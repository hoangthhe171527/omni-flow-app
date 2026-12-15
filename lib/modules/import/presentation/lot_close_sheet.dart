part of 'lot_ops_sheets.dart';

// ===================================================================== chốt

/// Chốt giá vốn (web `CloseDialog`, artifact nk-close · nk-close-override):
/// tỉ lệ là số chính (gợi ý, chạm để sửa), phép tính; còn nợ NCC / khoản chưa
/// trả / khoản ¥ chưa ghi ₫ → băng đỏ nêu số + "Ghi đè, chốt khi còn nợ" +
/// lý do bắt buộc. Chỉ lô đã về kho (API `lot_not_received`).
Future<bool?> showNkCloseSheet(BuildContext context, {required KhoLot lot}) =>
    showOmniSheet<bool>(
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
  late double? _rate = nkCloseDefaultRate(widget.lot);
  final _reason = TextEditingController();
  bool _override = false;
  bool _busy = false;
  String? _rateErr;
  String? _reasonErr;
  String? _banner;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _editRate() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Tỉ lệ chốt (${NkFormat.rateUnit(widget.lot.fxCurrency)})',
      confirmLabel: 'Xong',
      initialValue: _rate == null ? '' : NkFormat.rate(_rate!),
      hintText: '212,50',
      maxLength: 12,
      fieldKey: const ValueKey('nk-close-rate-input'),
    );
    if (v == null || !mounted) return;
    final r = nkParseRate(v);
    setState(() {
      _rate = r;
      _rateErr = r == null || r <= 0 ? 'Nhập tỉ lệ lớn hơn 0.' : null;
    });
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _rateErr = null;
      _reasonErr = null;
      _banner = null;
    });
    final blocked = nkCloseBlocked(widget.lot);
    try {
      await ref
          .read(nkActionsProvider)
          .close(
            widget.lot.id,
            rate: _rate!,
            overrideReason: blocked && _override ? _reason.text : null,
          );
      if (mounted) _doneWith(context, 'Đã chốt giá vốn');
    } on Object catch (e) {
      if (!mounted) return;
      final (errs, banner) = _split(e, const {'rate', 'override_reason'});
      setState(() {
        _busy = false;
        _rateErr = errs['rate'];
        _reasonErr = errs['override_reason'];
        // Máy chủ chặn mà màn chưa biết (số liệu vừa đổi): mở ô ghi đè.
        if (_reasonErr != null) _override = true;
        _banner = banner;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    final t = l.totals;
    final rate = _rate ?? 0;
    final calc = nkCloseCalc(l, rate);
    final blocked = nkCloseBlocked(l) || _reasonErr != null;
    final due = t.dueYen ?? 0;
    final goodsDue = l.nextGoodsDue;
    final today = ref.watch(nkTodayProvider);
    final ready =
        !_busy &&
        rate > 0 &&
        (!blocked || (_override && _reason.text.trim().isNotEmpty));
    String vnd(num v) => NkFormat.vnd(v);
    final cur = l.fxCurrency;
    final per = NkFormat.perFx(cur);
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Chốt giá vốn',
        subtitle: [
          l.code,
          '${NkFormat.number(t.received)} ${Vocab.unit}',
          if (l.newsReceived > 0) '${NkFormat.number(l.newsReceived)} hàng mới',
          NkFormat.fx(calc.recYen, cur),
        ].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-close-save'),
        onPressed: ready ? _save : null,
        child: Text(
          _busy
              ? 'Đang chốt…'
              : rate > 0
              ? 'Chốt giá vốn · ${NkFormat.rate(rate)} $per'
              : 'Chốt giá vốn',
        ),
      ),
      children: [
        ?_errorBanner(_banner),
        if (blocked) ...[
          OmniBanner(
            key: const ValueKey('nk-close-blocked'),
            tone: OmniBannerTone.danger,
            title: 'Chưa đủ điều kiện chốt',
            message: [
              if (due > 0)
                'Còn nợ ${l.supplierName ?? 'NCC'} ${NkFormat.fx(due, cur)}'
                    '${goodsDue == null ? '' : ' · hạn ${NkFormat.date(goodsDue)}'}',
              if (t.plannedCosts > 0)
                '${t.plannedCosts} khoản chưa trả · ${vnd(t.plannedVnd ?? 0)}',
              if (t.yenWithoutVnd > 0)
                '${t.yenWithoutVnd} khoản đã trả có ${NkFormat.fxSymbol(cur)} '
                    'nhưng chưa ghi số ₫',
              if (_reasonErr case final e? when !_override) e,
            ].join('\n'),
          ),
        ],
        NkAmountHero(
          key: const ValueKey('nk-close-rate'),
          text: rate > 0 ? '${NkFormat.rate(rate)} $per' : 'Nhập tỉ lệ',
          empty: rate <= 0,
          caption:
              calc.suggested != null && (calc.suggested! - rate).abs() < 0.005
              ? 'Gợi ý · chạm để sửa'
              : 'Tỉ lệ chốt · chạm để sửa',
          semanticsLabel:
              'Tỉ lệ chốt ${NkFormat.rate(rate)} đồng một '
              '${NkFormat.fxSpoken(cur)}',
          error: _rateErr,
          onTap: _busy ? null : _editRate,
        ),
        OmniGroupSection(
          key: const ValueKey('nk-close-calc'),
          children: [
            OmniGroupRow(
              title: 'Chi phí vào giá vốn',
              value: vnd(calc.basis),
              chevron: false,
            ),
            if (calc.perUnit != 0)
              OmniGroupRow(
                title: 'Trong đó chia đều theo ${Vocab.unit}',
                value: vnd(calc.perUnit),
                chevron: false,
              ),
            OmniGroupRow(
              title: '÷ Tiền hàng đã nhận',
              value: NkFormat.fx(calc.recYen, cur),
              chevron: false,
            ),
            if (calc.suggested case final s?)
              OmniGroupRow(
                title: 'Gợi ý',
                value: NkFormat.rate(s),
                chevron: false,
              ),
            OmniGroupRow(
              title: 'Giá vốn tạm (${NkFormat.rate(calc.applied)})',
              value: vnd(calc.provisional),
              chevron: false,
            ),
            OmniGroupRow(
              key: const ValueKey('nk-close-diff'),
              title: 'Chênh ghi sổ ${NkFormat.dayMonth(today)}',
              value: '${calc.diff > 0 ? '+' : ''}${vnd(calc.diff)}',
              chevron: false,
            ),
          ],
        ),
        if (blocked) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                title: 'Ghi đè, chốt khi còn nợ',
                chevron: false,
                trailing: Switch.adaptive(
                  key: const ValueKey('nk-close-override'),
                  value: _override,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _override = v),
                ),
              ),
              if (_override)
                _area(
                  key: const ValueKey('nk-close-reason'),
                  label: 'Lý do ghi đè · bắt buộc',
                  controller: _reason,
                  maxLength: 500,
                  required: true,
                  error: _reasonErr,
                  enabled: !_busy,
                  onChanged: (_) => setState(() {}),
                ),
            ],
          ),
        ],
        _hint(
          context,
          'Phần chênh giữa giá tạm và giá chốt ghi vào sổ ngày hôm nay; ${Vocab.unit} đã '
          'giao tính vào giá vốn hàng bán của kỳ này. Tháng đã khoá sổ không '
          'bị đụng.',
        ),
      ],
    );
  }
}

// ===================================================================== bỏ nhập kho

/// Hỏi lại rồi bỏ nhập kho (`POST …/unreceive`, artifact nk-lot-undo). Trả
/// `true` khi đã bỏ.
Future<bool> confirmNkUnreceive(
  BuildContext context,
  WidgetRef ref, {
  required KhoLot lot,
}) async {
  // Bản Chính (như web #317): phá huỷ mức cao → gõ lại mã lô để xác nhận.
  final ok =
      await showOmniSheet<bool>(
        context: context,
        builder: (_) => _UnreceiveSheet(lot: lot),
      ) ??
      false;
  if (!ok || !context.mounted) return false;
  try {
    await ref.read(nkActionsProvider).unreceive(lot.id);
    if (context.mounted) showOmniToast(context, 'Đã bỏ nhập kho ${lot.code}.');
    return true;
  } on Object catch (e) {
    // Hàng mới đang giữ cho đơn → 422 `kho.cancel_stock_held` (câu của API).
    if (context.mounted) showOmniToast(context, nkErrorText(e));
    return false;
  }
}

/// Huỷ nhập kho: nêu hệ quả, gõ lại mã lô mới bật nút (phá huỷ mức cao).
class _UnreceiveSheet extends StatefulWidget {
  const _UnreceiveSheet({required this.lot});
  final KhoLot lot;

  @override
  State<_UnreceiveSheet> createState() => _UnreceiveSheetState();
}

class _UnreceiveSheetState extends State<_UnreceiveSheet> {
  String _typed = '';

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    final n = l.items
        .where((i) => i.status == KhoLotItemStatus.received)
        .length;
    final ok = _typed.trim().toLowerCase() == l.code.trim().toLowerCase();
    return OmniSheetBody(
      header: OmniSheetHeader(title: 'Huỷ nhập kho · ${l.code}?'),
      footer: FilledButton(
        key: const ValueKey('nk-unreceive-confirm'),
        style: FilledButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.error,
          foregroundColor: Theme.of(context).colorScheme.onError,
        ),
        onPressed: ok ? () => Navigator.of(context).pop(true) : null,
        child: const Text('Huỷ nhập kho'),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: OmniSpacing.md),
          child: Text(
            '${n > 0 ? '${NkFormat.number(n)} ${Vocab.unit}' : 'Các ${Vocab.unit}'} '
            'của lô rút khỏi tồn kho, phiếu nhập kho và phiếu chốt giá vốn bị '
            'huỷ, lô về lại chặng ${NkStage.clearing.label}.',
            style: OmniType.body,
          ),
        ),
        OmniGroupField(
          label: 'Gõ lại mã lô “${l.code}” để xác nhận',
          child: TextField(
            key: const ValueKey('nk-unreceive-code'),
            autofocus: true,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            onChanged: (v) => setState(() => _typed = v),
          ),
        ),
      ],
    );
  }
}
