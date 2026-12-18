part of 'kho_returns_page.dart';

extension _KhoReturnNewActions on _KhoReturnNewPageState {
  void _clear(Iterable<String> keys) {
    if (keys.any(_errors.containsKey)) {
      _setState(
        () => _errors = {..._errors}..removeWhere((k, _) => keys.contains(k)),
      );
    }
  }

  String? _wh(KhoMeta meta) {
    if (_warehouse != null) return _warehouse;
    final active = [
      for (final w in meta.warehouses)
        if (!w.off) w,
    ];
    return (active.where((w) => w.isDefault).firstOrNull ?? active.firstOrNull)
        ?.id;
  }

  Future<void> _pickDelivery() async {
    final d = await showOmniSheet<KhoDelivery>(
      context: context,
      expand: true,
      builder: (_) => const _DeliveryPickSheet(),
    );
    if (d == null || !mounted) return;
    _setState(() {
      _delivery = d;
      _units.clear();
      _items.clear();
      _refund = null;
      _errors = const {};
    });
  }

  Future<void> _pickDate() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(_today.year - 2, _today.month, _today.day),
      // Không sau hôm nay (API `KhoRules::pastDate`).
      lastDate: _today,
      helpText: 'Ngày nhận lại',
    );
    if (d == null || !mounted) return;
    _setState(() => _date = DateTime(d.year, d.month, d.day));
    _clear(const ['date']);
  }

  Future<void> _pickWarehouse(KhoMeta meta) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Nhập về kho',
      options: [
        for (final w in meta.warehouses)
          if (!w.off) (w.id, w.name),
      ],
      selected: _wh(meta),
    );
    if (r?.value == null || !mounted) return;
    _setState(() => _warehouse = r!.value);
    _clear(const ['warehouse_id']);
  }

  Future<void> _pickRefund(int current) async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Hoàn tiền',
      initial: current,
    );
    if (v == null || !mounted) return;
    _setState(() => _refund = v);
    _clear(const ['refund']);
  }

  Future<void> _pickAccount() async {
    final list = _accounts ?? const <MoneyAccount>[];
    if (list.isEmpty) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản hoàn',
      selected: _account?.id,
      options: [for (final a in list) (a.id, a.name)],
    );
    final id = r?.value;
    if (id == null || !mounted) return;
    _setState(() => _account = list.firstWhere((a) => a.id == id));
    _clear(const ['account_id']);
  }

  Future<void> _scan() async {
    final d = _delivery;
    if (d == null) return;
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    final s = code?.trim().toLowerCase() ?? '';
    if (s.isEmpty || !mounted) return;
    final u = d.openUnits.where((l) => l.serial.toLowerCase() == s).firstOrNull;
    if (u == null) {
      InvUi.toast(
        context,
        'Không có serial ${code!.trim()} trong lần giao này.',
      );
      return;
    }
    _setState(() => _units.add(u.unitId));
    _clear(const ['unit_ids']);
  }

  Future<void> _save(KhoMeta meta, int refund) async {
    final d = _delivery;
    if (d == null || d.orderId == null || _saving) return;
    final pick = _pick;
    final unitIds = pick.unitIds(d);
    final body = khoReturnBody(
      orderId: d.orderId!,
      date: _ymd,
      warehouseId: _wh(meta),
      unitIds: unitIds,
      items: pick.itemBody(d),
      refund: refund,
      accountId: _account?.id,
      reason: _reason.text,
      refurbUnitIds: [
        for (final u in unitIds)
          if (!_noRefurb.contains(u)) u,
      ],
    );
    _setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      final doc = await ref.read(khoOutActionsProvider).createReturn(body);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(doc);
      showOmniToast(
        null,
        ['Đã nhận hàng trả · ${doc.code}', ?doc.refurbNote].join('. '),
        messenger: messenger,
      );
    } on ValidationException catch (e) {
      if (!mounted) return;
      final fields = khoFieldErrors(e);
      _setState(() {
        _saving = false;
        _errors = fields.isEmpty ? {'form': e.message} : fields;
      });
    } on Object catch (e) {
      if (!mounted) return;
      _setState(() {
        _saving = false;
        _errors = {'form': InvUi.error(e)};
      });
    }
  }
}
