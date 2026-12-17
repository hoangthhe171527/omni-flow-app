part of 'lot_ops_sheets.dart';

// ===================================================================== chốt

/// Chốt giá vốn (Bản Chính đợt 5, artifact A5-3 `a5-chot`): xem trước từ
/// API rồi chốt. Chỉ lô đã về kho (API `lot_not_received`).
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

/// Chốt giá vốn (Bản Chính đợt 5, artifact A5-3 `a5-chot`; web
/// `CloseDialog`): tỉ lệ là số chính (gợi ý theo tiền đã chi, chạm để sửa);
/// xem trước từ API — giá vốn đang dùng / sau chốt, ghi sổ hôm nay, đơn đổi
/// lãi, kỳ đã khoá giữ nguyên; lệch ≥ 5% phải tích "Đã kiểm lại"; còn điều
/// kiện chưa đủ phải ghi "Lý do vẫn chốt".
class _CloseSheetState extends ConsumerState<_CloseSheet> {
  double? _rate;
  NkClosePreview? _pv;
  Object? _pvErr;
  bool _loading = true;
  bool _sure = false;
  final _reason = TextEditingController();
  bool _busy = false;
  String? _rateErr;
  String? _reasonErr;
  String? _banner;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load(null);
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load(double? rate) async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _pvErr = null;
    });
    try {
      final pv = await ref
          .read(nkActionsProvider)
          .closePreview(widget.lot.id, rate);
      if (!mounted || seq != _seq) return;
      setState(() {
        _pv = pv;
        _rate ??= pv.rate > 0 ? pv.rate : null;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _pvErr = e;
        _loading = false;
      });
    }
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
      _rateErr = r == null || r <= 0 ? 'Nhập tỉ lệ lớn hơn 0.' : null;
      if (_rateErr == null) {
        _rate = r;
        _sure = false;
      }
    });
    if (_rateErr == null) await _load(r);
  }

  Future<void> _save() async {
    final pv = _pv!;
    setState(() {
      _busy = true;
      _rateErr = null;
      _reasonErr = null;
      _banner = null;
    });
    try {
      await ref
          .read(nkActionsProvider)
          .close(
            widget.lot.id,
            rate: _rate!,
            overrideReason: pv.missing.isEmpty ? null : _reason.text,
            confirmRateChange: pv.needsConfirm && _sure,
          );
      if (mounted) {
        _doneWith(
          context,
          'Đã chốt ${widget.lot.code}, ${NkFormat.rate(_rate!)}.',
        );
      }
    } on Object catch (e) {
      if (!mounted) return;
      final (errs, banner) = _split(e, const {'rate', 'override_reason'});
      setState(() {
        _busy = false;
        _rateErr = errs['rate'];
        _reasonErr = errs['override_reason'];
        _banner = banner;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    final pv = _pv;
    final rate = _rate ?? 0;
    final cur = l.fxCurrency;
    final per = NkFormat.perFx(cur);
    final miss = pv?.missing ?? const <NkCloseCond>[];
    final far = pv != null && pv.needsConfirm;
    final fresh = pv != null && !_loading && (pv.rate - rate).abs() < 0.005;
    final ready =
        !_busy &&
        fresh &&
        rate > 0 &&
        (!far || _sure) &&
        (miss.isEmpty || _reason.text.trim().length > 3);
    final diff = pv == null ? 0 : pv.totalAfter - pv.totalBefore;
    final changed = [
      for (final o in pv?.orders ?? const <NkCloseOrder>[])
        if (o.lockedMonths.isEmpty && (o.diff ?? 0) != 0) o,
    ];
    final locked = [
      for (final o in pv?.orders ?? const <NkCloseOrder>[])
        if (o.lockedMonths.isNotEmpty) o,
    ];
    String signed(int v) => '${v > 0 ? '+' : ''}${NkFormat.vnd(v)}';
    final sug = pv?.suggestedRate;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: l.reclose ? 'Chốt lại giá vốn' : 'Chốt giá vốn',
        subtitle: [
          l.code,
          '${NkFormat.number(l.totals.received)} ${Vocab.unit}',
        ].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-close-save'),
        onPressed: ready ? _save : null,
        child: Text(
          _busy
              ? 'Đang chốt…'
              : rate > 0
              ? 'Chốt ${NkFormat.rate(rate)} $per'
              : 'Chốt giá vốn',
        ),
      ),
      children: [
        ?_errorBanner(_banner),
        NkAmountHero(
          key: const ValueKey('nk-close-rate'),
          text: rate > 0 ? '${NkFormat.rate(rate)} $per' : 'Nhập tỉ lệ',
          empty: rate <= 0,
          caption: sug == null || (sug - rate).abs() < 0.005
              ? 'Theo tiền đã chi'
              : 'Theo tiền đã chi là ${NkFormat.rate(sug)}',
          semanticsLabel:
              'Tỉ lệ chốt ${NkFormat.rate(rate)} đồng một '
              '${NkFormat.fxSpoken(cur)}',
          error: _rateErr,
          onTap: _busy ? null : _editRate,
        ),
        if (_pvErr case final e?)
          OmniBanner(
            key: const ValueKey('nk-close-pv-error'),
            tone: OmniBannerTone.danger,
            message: nkErrorText(e),
            actionLabel: 'Thử lại',
            onAction: () => _load(_rate),
          )
        else if (pv == null)
          const OmniSkeletonList(count: 3, height: 48, inline: true)
        else ...[
          if (far) ...[
            OmniBanner(
              key: const ValueKey('nk-close-far'),
              tone: OmniBannerTone.warning,
              message:
                  'Lệch ${(pv.changePct ?? 0) > 0 ? '+' : ''}'
                  '${NkFormat.number1(pv.changePct ?? 0)}% so với tỉ lệ đang '
                  'dùng ${NkFormat.rate(pv.baseRate ?? 0)}.',
            ),
            const SizedBox(height: OmniSpacing.sm),
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('nk-close-sure'),
                  leading: OmniCheckMark(checked: _sure),
                  title: 'Đã kiểm lại tỉ lệ này',
                  chevron: false,
                  onTap: _busy ? null : () => setState(() => _sure = !_sure),
                ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.sheetGap),
          ],
          OmniGroupSection(
            key: const ValueKey('nk-close-calc'),
            children: [
              OmniGroupRow(
                title: 'Giá vốn đang dùng',
                value: NkFormat.vnd(pv.totalBefore),
                chevron: false,
              ),
              OmniGroupRow(
                title: 'Giá vốn sau chốt',
                value: NkFormat.vnd(pv.totalAfter),
                chevron: false,
              ),
              OmniGroupRow(
                key: const ValueKey('nk-close-diff'),
                title: 'Ghi sổ hôm nay',
                value: signed(diff),
                chevron: false,
              ),
            ],
          ),
          if (miss.isNotEmpty) ...[
            const SizedBox(height: OmniGroupSection.sheetGap),
            OmniGroupSection(
              key: const ValueKey('nk-close-miss'),
              title: 'Chưa đủ điều kiện · ${miss.length}',
              children: [
                for (final c in miss)
                  OmniGroupRow(
                    title: c.text,
                    chevron: false,
                    destructive: true,
                  ),
                _area(
                  key: const ValueKey('nk-close-reason'),
                  label: 'Lý do vẫn chốt',
                  hint: 'Ví dụ: ${Vocab.unit} lỗi sửa tính vào chi phí kho',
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
          if (changed.isNotEmpty) ...[
            const SizedBox(height: OmniGroupSection.sheetGap),
            OmniGroupSection(
              key: const ValueKey('nk-close-orders'),
              title: 'Đơn đổi lợi nhuận · ${changed.length} đơn',
              children: [
                for (final o in changed)
                  OmniGroupRow(
                    title: [o.code, ?o.customerName].join(' · '),
                    value: signed(o.diff!),
                    chevron: false,
                  ),
              ],
            ),
          ],
          if (locked.isNotEmpty) ...[
            const SizedBox(height: OmniGroupSection.sheetGap),
            OmniGroupSection(
              key: const ValueKey('nk-close-locked'),
              title: 'Kỳ đã khoá, giữ nguyên',
              children: [
                for (final o in locked)
                  OmniGroupRow(
                    title: [o.code, ?o.customerName].join(' · '),
                    subtitle: 'Tháng ${o.lockedMonths.join(', ')}',
                    value: o.profitBefore == null
                        ? null
                        : NkFormat.vnd(o.profitBefore!),
                    chevron: false,
                  ),
              ],
            ),
          ],
        ],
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
  final n = lot.items
      .where((i) => i.status == KhoLotItemStatus.received)
      .length;
  final code = await showNkLotCodeSheet(
    context,
    title: 'Huỷ nhập kho · ${lot.code}?',
    message:
        '${n > 0 ? '${NkFormat.number(n)} ${Vocab.unit}' : 'Các ${Vocab.unit}'} '
        'của lô rút khỏi tồn kho, phiếu nhập kho và phiếu chốt giá vốn bị '
        'huỷ, lô về lại chặng ${NkStage.clearing.label}.',
    confirmLabel: 'Huỷ nhập kho',
    lotCode: lot.code,
    keyPrefix: 'nk-unreceive',
  );
  if (code == null || !context.mounted) return false;
  try {
    await ref.read(nkActionsProvider).unreceive(lot.id, code);
    if (context.mounted) showOmniToast(context, 'Đã bỏ nhập kho ${lot.code}.');
    return true;
  } on Object catch (e) {
    // Hàng mới đang giữ cho đơn → 422 `kho.cancel_stock_held` (câu của API).
    if (context.mounted) showOmniToast(context, nkErrorText(e));
    return false;
  }
}
