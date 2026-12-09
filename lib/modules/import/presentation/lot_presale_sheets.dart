part of 'lot_ops_sheets.dart';

// ===================================================================== mở bán trước

/// Mở bán trước khi hàng về (web `LotPresaleCard`, artifact nk-presale): ba
/// mức; mức "Admin và sale" có danh sách sale (tích hết = mọi sale, cần ít
/// nhất một). Lưu ngay khi chạm (`PUT /kho/lots/{id}`).
Future<void> showNkPresaleSheet(BuildContext context, {required KhoLot lot}) =>
    showOmniSheet<void>(
      context: context,
      builder: (_) => _PresaleSheet(lot: lot),
    );

class _PresaleSheet extends ConsumerStatefulWidget {
  const _PresaleSheet({required this.lot});
  final KhoLot lot;

  @override
  ConsumerState<_PresaleSheet> createState() => _PresaleSheetState();
}

class _PresaleSheetState extends ConsumerState<_PresaleSheet> {
  static const _modes = ['none', 'admin', 'sales'];
  static const _labels = ['Không mở', 'Chỉ admin', 'Admin và sale'];
  static Map<String, String> get _help => {
    'none': '${Vocab.unitCap} chưa về không hiện cho người bán.',
    'admin': 'Chỉ admin thấy lô ở Hàng sắp về và lên đơn đặt trước.',
    'sales': 'Admin và các sale được tích thấy lô ở Hàng sắp về.',
  };

  late String _mode = _modes.contains(widget.lot.presaleMode)
      ? widget.lot.presaleMode!
      : 'none';
  late List<String> _picked = widget.lot.presaleSales;
  bool _busy = false;

  Future<void> _save(Map<String, Object?> body, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(nkActionsProvider).setPresale(widget.lot.id, body);
      if (mounted) showOmniToast(context, done);
    } on Object catch (e) {
      if (mounted) showOmniToast(context, nkErrorText(e));
      rethrow;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setMode(int i) async {
    final m = _modes[i];
    if (m == _mode) return;
    final before = _mode;
    setState(() => _mode = m);
    try {
      await _save({
        'presale_mode': m,
      }, 'Lô ${widget.lot.code} · mở bán trước: ${_labels[i]}.');
    } on Object {
      if (mounted) setState(() => _mode = before);
    }
  }

  Future<void> _setSale(List<String> all, String id, bool on) async {
    final before = _picked;
    final next = nkTogglePresaleSale(_picked, all, id, on);
    setState(() => _picked = next);
    try {
      await _save({
        'presale_sales': next,
      }, 'Đã cập nhật sale được bán lô ${widget.lot.code}.');
    } on Object {
      if (mounted) setState(() => _picked = before);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    final open = l.items
        .where((i) => !i.hasPre && i.status != KhoLotItemStatus.received)
        .length;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final sales = ref.watch(nkPresaleSalesProvider);
    final all = [
      for (final s in sales.valueOrNull ?? const <({String id, String name})>[])
        s.id,
    ];
    final nChecked = all.where((id) => nkPresaleChecked(_picked, id)).length;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Mở bán trước khi hàng về',
        subtitle:
            '${l.code} · ${NkFormat.number(open)} ${Vocab.unit} chưa có khách',
      ),
      children: [
        OmniSegmented(
          key: const ValueKey('nk-presale-mode'),
          labels: _labels,
          index: _modes.indexOf(_mode),
          onChanged: _busy ? (_) {} : _setMode,
        ),
        _hint(context, _help[_mode]!),
        if (_mode == 'sales') ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('nk-presale-sales'),
            title: 'Sale được bán lô này',
            children: switch (sales) {
              AsyncValue(:final error?) when sales.valueOrNull == null => [
                OmniGroupRow(
                  title: 'Không tải được danh sách sale',
                  subtitle: nkErrorText(error),
                  value: 'Thử lại',
                  onTap: () => ref.invalidate(nkPresaleSalesProvider),
                ),
              ],
              _ when sales.valueOrNull == null => [
                const OmniGroupRow(title: 'Đang tải…', chevron: false),
              ],
              _ when all.isEmpty => [
                const OmniGroupRow(title: 'Chưa có sale nào.', chevron: false),
              ],
              _ => [
                for (final s in sales.valueOrNull!)
                  _SaleRow(
                    key: ValueKey('nk-presale-sale-${s.id}'),
                    name: s.name,
                    checked: nkPresaleChecked(_picked, s.id),
                    // Cần ít nhất một sale: người cuối không bỏ tích được.
                    last: nkPresaleChecked(_picked, s.id) && nChecked == 1,
                    onTap: _busy
                        ? null
                        : () => _setSale(
                            all,
                            s.id,
                            !nkPresaleChecked(_picked, s.id),
                          ),
                  ),
              ],
            },
          ),
          Padding(
            padding: const EdgeInsets.only(top: OmniSpacing.sm),
            child: Text(
              nChecked == 1
                  ? 'Cần ít nhất một sale. Muốn đóng thì chọn “Chỉ admin”.'
                  : 'Tích hết = mọi sale, kể cả người vào sau. Lưu ngay khi '
                        'chạm.',
              style: OmniType.caption.copyWith(color: muted),
            ),
          ),
        ],
      ],
    );
  }
}

class _SaleRow extends StatelessWidget {
  const _SaleRow({
    super.key,
    required this.name,
    required this.checked,
    required this.last,
    required this.onTap,
  });

  final String name;
  final bool checked;
  final bool last;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => OmniGroupRow(
    leading: OmniCheckMark(checked: checked, enabled: !last),
    title: name,
    chevron: false,
    onTap: last ? null : onTap,
    semanticsLabel: '$name, ${checked ? 'được bán' : 'không được bán'}',
  );
}

// ===================================================================== đặt trước

/// Sửa đặt trước (web `LotPreEditDialog`, artifact nk-pre-edit): giá bán là
/// số chính (> 0, chạm để sửa), ghi chú; "Mở đơn"; "Bỏ đặt trước" hỏi lại
/// (đơn còn mở → gỡ dòng chờ; đơn huỷ / không còn → gỡ đặt trước mồ côi).
/// Trả `true` khi đã bỏ đặt trước.
Future<bool?> showNkPreEditSheet(
  BuildContext context, {
  required KhoLot lot,
  required KhoLotItem item,
}) => showOmniSheet<bool>(
  context: context,
  guardInput: true,
  builder: (_) => _PreEditSheet(lot: lot, item: item),
);

class _PreEditSheet extends ConsumerStatefulWidget {
  const _PreEditSheet({required this.lot, required this.item});

  final KhoLot lot;
  final KhoLotItem item;

  @override
  ConsumerState<_PreEditSheet> createState() => _PreEditSheetState();
}

class _PreEditSheetState extends ConsumerState<_PreEditSheet> {
  late int? _price = widget.item.prePrice?.round();
  final _note = TextEditingController();
  bool _busy = false;
  String? _priceErr;
  String? _noteErr;
  String? _banner;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String get _label {
    final i = widget.item;
    return '${i.name} · ${i.serial.isEmpty ? '—' : i.serial}';
  }

  Future<void> _editPrice() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giá bán (đ)',
      initial: _price,
    );
    if (v != null && mounted) {
      setState(() {
        _price = v;
        _priceErr = null;
      });
    }
  }

  Future<void> _save(NkPreOrder? o, NkPendingLine? line) async {
    if ((_price ?? 0) <= 0) {
      setState(() => _priceErr = 'Nhập giá bán lớn hơn 0.');
      return;
    }
    if (o == null || line == null) {
      setState(
        () => _banner =
            'Không tìm thấy dòng của ${Vocab.unit} trong đơn. Mở đơn để sửa.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _priceErr = null;
      _noteErr = null;
      _banner = null;
    });
    try {
      final t = _note.text.trim();
      await ref
          .read(nkActionsProvider)
          .repricePre(
            o.id,
            line.lineId,
            price: _price!,
            note: t.isEmpty ? null : t,
          );
      if (mounted) {
        _doneWith(context, 'Đã lưu giá đặt trước mới.', result: false);
      }
    } on Object catch (e) {
      if (!mounted) return;
      final (errs, banner) = _split(e, const {'unit_price', 'note'});
      setState(() {
        _busy = false;
        _priceErr = errs['unit_price'];
        _noteErr = errs['note'];
        _banner = banner;
      });
    }
  }

  Future<void> _release(NkPreOrder? o, NkPendingLine? line) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Bỏ đặt trước ${Vocab.unit} này?',
      message: '$_label rời khỏi đơn ${o?.code ?? '—'} và mở bán lại trong lô.',
      confirmLabel: 'Bỏ đặt trước',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _banner = null;
    });
    try {
      await ref
          .read(nkActionsProvider)
          .releasePre(
            lotId: widget.lot.id,
            iid: widget.item.iid,
            order: o,
            line: line,
          );
      if (mounted) {
        _doneWith(context, 'Đã bỏ đặt trước. ${Vocab.unitCap} mở bán lại.');
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _banner = nkErrorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    final i = widget.item;
    final orderId = i.preOrderId;
    final async = orderId == null
        ? const AsyncValue<NkPreOrder?>.data(null)
        : ref.watch(nkPreOrderProvider(orderId));
    final o = async.valueOrNull;
    final line = o?.lineOf(l.id, i.iid);
    final live = o != null && !o.cancelled;
    final perms = ref.watch(nkPermsProvider);
    final cost = perms.cost;
    // Quyền theo API: sửa giá / gỡ dòng của đơn cần `orders.write` +
    // `inventory.reserve`; gỡ đặt trước mồ côi cần `kho.write`.
    final canRelease = live && line != null ? perms.preEdit : perms.lotWrite;
    final est = nkEstimateCost(l, i.yen);
    String money(num? v) => v == null ? '—' : NkFormat.vnd(v);
    return OmniSheetBody(
      header: OmniSheetHeader(title: 'Sửa đặt trước', subtitle: _label),
      footer: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('nk-pre-release'),
              style: OutlinedButton.styleFrom(
                foregroundColor: OmniColors.dangerTextOf(context),
              ),
              onPressed: _busy || !canRelease ? null : () => _release(o, line),
              child: const Text('Bỏ đặt trước'),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: FilledButton(
              key: const ValueKey('nk-pre-save'),
              onPressed: _busy || !live || line == null || !perms.preEdit
                  ? null
                  : () => _save(o, line),
              child: Text(_busy ? 'Đang lưu…' : 'Lưu thay đổi'),
            ),
          ),
        ],
      ),
      children: [
        ?_errorBanner(_banner),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-pre-order'),
              title: switch (async) {
                _ when o != null => [
                  o.code,
                  if (o.customerName.isNotEmpty) o.customerName,
                ].join(' · '),
                AsyncValue(:final error?) => nkErrorText(error),
                _ => 'Đang tải đơn…',
              },
              subtitle: [
                if (o?.ownerName case final s? when s.isNotEmpty) 'sale $s',
                if (o != null && o.cancelled) 'Đơn đã huỷ',
              ].join(' · ').ifEmpty,
              trailing: o == null
                  ? null
                  : Text(
                      'Mở đơn',
                      style: OmniType.body.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
              chevron: false,
              onTap: o == null
                  ? null
                  : () {
                      final router = GoRouter.of(context);
                      Navigator.of(context).pop();
                      router.pushNamed(
                        OrdersRoutes.detail,
                        pathParameters: {'orderId': o.id},
                      );
                    },
            ),
          ],
        ),
        NkAmountHero(
          key: const ValueKey('nk-pre-price'),
          text: (_price ?? 0) > 0 ? NkFormat.vnd(_price!) : 'Nhập giá bán',
          empty: (_price ?? 0) <= 0,
          caption: cost
              ? 'Vốn tạm ${money(est)} · sỉ ${money(i.ws)} · lẻ ${money(i.rt)}'
              : 'Giá bán (đ)',
          semanticsLabel: 'Giá bán ${money(_price)}',
          error: _priceErr,
          onTap: _busy || !live ? null : _editPrice,
        ),
        OmniGroupSection(
          children: [
            _area(
              key: const ValueKey('nk-pre-note'),
              label: 'Ghi chú',
              hint: 'Lý do sửa, lưu ý cho sale',
              controller: _note,
              maxLength: 200,
              error: _noteErr,
              enabled: !_busy && live,
            ),
          ],
        ),
        _hint(
          context,
          'Sale và khách thấy thay đổi ngay sau khi lưu. Đổi khách hoặc người '
          'bán thì làm ở đơn hàng.',
        ),
      ],
    );
  }
}
