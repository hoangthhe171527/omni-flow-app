part of 'kho_adjust_page.dart';

/// Sheet "Sửa phiếu điều chỉnh" (artifact kho-adjust-edit; web `EditDialog`;
/// `PUT /kho/adjustments/{id}`, `kho.adjust.approve`, chỉ phiếu Đã ghi): Ngày ·
/// Người mua · Thu về · Tài khoản nhận (thanh lý) · Ghi chú. Chỉ gửi ô đổi;
/// tháng khoá sổ chặn như API; 422 dưới đúng ô.
class _EditSheet extends ConsumerStatefulWidget {
  const _EditSheet({required this.doc});

  final KhoAdjustDoc doc;

  @override
  ConsumerState<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends ConsumerState<_EditSheet> {
  late final _buyer = TextEditingController(text: widget.doc.buyer ?? '');
  late final _note = TextEditingController(text: widget.doc.note ?? '');
  late String _date = widget.doc.date;
  late int _amount = widget.doc.amount.round();
  late String? _accountId = widget.doc.accountId;
  List<MoneyAccount> _accounts = const [];
  bool _busy = false;
  Map<String, String> _errors = const {};

  @override
  void initState() {
    super.initState();
    khoMoneyAccounts(ref).then((list) {
      if (!mounted) return;
      setState(() {
        _accounts = list;
        if (_accountId == null && list.length == 1) _accountId = list.single.id;
      });
    });
  }

  @override
  void dispose() {
    _buyer.dispose();
    _note.dispose();
    super.dispose();
  }

  Map<String, Object?> get _changes {
    final d = widget.doc;
    final buyer = _buyer.text.trim();
    final note = _note.text.trim();
    return {
      if (_date != d.date) 'date': _date,
      if (d.liquidated && buyer != (d.buyer ?? ''))
        'buyer': buyer.isEmpty ? null : buyer,
      if (d.liquidated && _amount != d.amount.round()) 'amount': _amount,
      if (d.liquidated &&
          _amount > 0 &&
          _accountId != d.accountId &&
          _accountId != null)
        'account_id': _accountId,
      if (note != (d.note ?? '').trim()) 'note': note.isEmpty ? null : note,
    };
  }

  Future<void> _pickDate() async {
    final t = DateTime.tryParse(ref.read(khoTodayProvider)) ?? DateTime.now();
    final today = DateTime(t.year, t.month, t.day);
    final was = DateTime.tryParse(_date) ?? today;
    final picked = await pickOmniDate(
      context: context,
      initialDate: was.isAfter(today) ? today : was,
      firstDate: DateTime(today.year - 2, today.month, today.day),
      lastDate: today,
      helpText: 'Ngày phiếu',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = InventoryFormat.isoDay(picked);
      _errors = {..._errors}..remove('date');
    });
  }

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Thu về',
      subtitle: widget.doc.code,
      initial: _amount,
    );
    if (v == null || !mounted) return;
    setState(() {
      _amount = v;
      _errors = {..._errors}..remove('amount');
    });
  }

  Future<void> _pickAccount() async {
    if (_accounts.isEmpty) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản nhận',
      selected: _accountId,
      options: [for (final a in _accounts) (a.id, a.name)],
    );
    if (r?.value == null || !mounted) return;
    setState(() {
      _accountId = r!.value;
      _errors = {..._errors}..remove('account_id');
    });
  }

  Future<void> _save() async {
    final changes = _changes;
    if (changes.isEmpty) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() {
      _busy = true;
      _errors = const {};
    });
    try {
      await ref
          .read(khoDot4ActionsProvider)
          .updateAdjustment(widget.doc.id, changes);
      ref.invalidate(khoAdjustDocProvider(widget.doc.id));
      if (mounted) Navigator.of(context).pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final f = khoFieldErrors(e);
      setState(() {
        _busy = false;
        _errors = f.isEmpty ? {'_': e.message} : f;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errors = {'_': InvUi.error(e)};
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.doc;
    final meta = ref.watch(khoMetaProvider).valueOrNull;
    final locked = meta?.lockedThrough;
    final lockedError = khoMonthLocked(_date, locked)
        ? khoPeriodLockedText(locked!)
        : null;
    final needAccount = d.liquidated && _amount > 0 && _accounts.isNotEmpty;
    final account = _accounts.where((a) => a.id == _accountId).firstOrNull;
    final known = {'date', 'buyer', 'amount', 'account_id', 'note'};
    final other = [
      for (final e in _errors.entries)
        if (!known.contains(e.key)) e.value,
    ].firstOrNull;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Sửa phiếu điều chỉnh',
        subtitle: '${d.code} · ${d.reasonLabel} · ${d.statusLabel}',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-adjust-edit-save'),
        onPressed:
            _busy || lockedError != null || (needAccount && _accountId == null)
            ? null
            : _save,
        child: Text(_busy ? 'Đang lưu…' : 'Lưu', maxLines: 1),
      ),
      children: [
        if (other != null)
          OmniBanner(
            key: const ValueKey('kho-adjust-edit-error'),
            tone: OmniBannerTone.danger,
            message: other,
          ),
        OmniGroupSection(
          dividerIndent: 14,
          footer: 'Muốn đổi hàng trên phiếu thì huỷ phiếu rồi lập lại.',
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-adjust-edit-date'),
              title: 'Ngày',
              value: InventoryFormat.dmy(_date),
              error: lockedError ?? _errors['date'],
              onTap: _busy ? null : _pickDate,
            ),
            if (d.liquidated)
              KhoTextField(
                label: 'Người mua',
                controller: _buyer,
                fieldKey: const ValueKey('kho-adjust-buyer-input'),
                placeholder: 'Không bắt buộc',
                error: _errors['buyer'],
                maxLength: 160,
                enabled: !_busy,
              ),
            if (d.liquidated)
              OmniGroupRow(
                key: const ValueKey('kho-adjust-edit-amount'),
                title: 'Thu về',
                value: KhoUi.vnd(_amount),
                error: _errors['amount'],
                onTap: _busy ? null : _pickAmount,
              ),
            if (needAccount)
              OmniGroupRow(
                key: const ValueKey('kho-adjust-edit-account'),
                title: 'Tài khoản nhận',
                value: account?.name ?? 'Chọn tài khoản',
                error: _errors['account_id'],
                onTap: _busy ? null : _pickAccount,
              ),
            KhoTextField(
              label: 'Ghi chú',
              controller: _note,
              fieldKey: const ValueKey('kho-adjust-note-input'),
              placeholder: 'Không bắt buộc',
              error: _errors['note'],
              maxLength: 2000,
              maxLines: 3,
              enabled: !_busy,
            ),
          ],
        ),
      ],
    );
  }
}
