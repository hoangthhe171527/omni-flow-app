part of 'kho_purchase_forms.dart';

extension _KhoPurchaseFormActions on _KhoPurchaseFormPageState {
  Future<void> _save(String? defaultKind, String? locked) async {
    _setState(() => _tried = true);
    if (_busy || _needAccount || !_valid(defaultKind, locked)) return;
    final o = widget.order;
    final noPrice = _noPrice;
    final body = khoPurchaseBody(
      buyback: _buyback,
      date: _ymd,
      lines: _lines,
      defaultKind: defaultKind,
      supplierId: _supplierId,
      seller: _seller,
      invoiceNo: _invoice.text,
      fee: noPrice ? 0 : _fee,
      note: _note.text,
      payNow: _tradeIn || noPrice ? 0 : _payNow,
      method: _method,
      accountId: _account?.id,
      orderId: o?.id,
    );
    _setState(() {
      _busy = true;
      _errors = const {};
      _formError = null;
    });
    try {
      final doc = await ref
          .read(khoInboundActionsProvider)
          .createPurchase(body);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(doc);
      showOmniToast(
        null,
        o != null
            ? 'Đã nhập kho phiếu ${doc.code} · trừ vào đơn ${o.code}'
            : noPrice
            ? 'Đã lập ${doc.code}, chờ kế toán điền giá'
            : 'Đã lập ${doc.code}',
        messenger: messenger,
      );
    } on ValidationException catch (e) {
      if (!mounted) return;
      final fields = {
        for (final MapEntry(:key, :value) in khoFieldErrors(e).entries)
          _KhoPurchaseFormPageState._field(key): value,
      };
      final rest = fields.entries.where(
        (f) =>
            !_KhoPurchaseFormPageState._known.contains(f.key) &&
            !f.key.startsWith('lines.'),
      );
      _setState(() {
        _busy = false;
        _errors = fields;
        _formError = fields.isEmpty ? e.message : rest.firstOrNull?.value;
      });
    } on Object catch (e) {
      if (!mounted) return;
      _setState(() {
        _busy = false;
        _formError = InvUi.error(e);
      });
    }
  }

  Future<void> _pickSupplier(List<({String id, String name})> list) async {
    if (list.isEmpty) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Nhà cung cấp trong nước',
      options: [for (final s in list) (s.id, s.name)],
      selected: _supplierId,
    );
    if (r?.value == null || !mounted) return;
    _setState(() => _supplierId = r!.value);
    _clear('supplier_id');
  }

  Future<void> _pickDate() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      // Ngày phiếu không sau hôm nay (API `KhoRules::pastDate`).
      lastDate: _today,
      helpText: 'Ngày',
    );
    if (d == null || !mounted) return;
    _setState(() => _date = DateTime(d.year, d.month, d.day));
    _clear('date');
  }

  Future<void> _pickFee() async {
    final v = await showMoneyKeypad(
      context: context,
      title: _tradeIn ? 'Phí vận chuyển' : 'Phí vận chuyển, bốc xếp',
      subtitle: 'Chia đều vào giá vốn từng ${Vocab.unit}',
      initial: _fee,
    );
    if (v != null && mounted) _setState(() => _fee = v);
  }

  Future<void> _pickPayNow() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Trả ngay',
      subtitle: 'Tổng phiếu ${KhoUi.vnd(_total)}',
      initial: _payNow,
    );
    if (v == null || !mounted) return;
    _setState(() => _payNow = v);
    _clear('pay');
  }

  Future<void> _pickMethod() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Hình thức',
      options: const [('bank', 'Chuyển khoản'), ('cash', 'Tiền mặt')],
      selected: _method,
    );
    if (r?.value != null && mounted) _setState(() => _method = r!.value!);
  }

  Future<void> _pickAccount() async {
    final list = _accounts ?? const <MoneyAccount>[];
    if (list.isEmpty) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản trả',
      options: [for (final a in list) (a.id, a.name)],
      selected: _account?.id,
    );
    final id = r?.value;
    if (id == null || !mounted) return;
    _setState(() => _account = list.firstWhere((a) => a.id == id));
    _clear('pay');
  }

  Future<void> _editId() async {
    final r = await showKhoSellerIdSheet(context, _seller);
    if (r == null || !mounted) return;
    _setState(() {
      _id = r;
      if (r.name.trim().isNotEmpty && _name.text.trim().isEmpty) {
        _name.text = r.name;
      }
      if (r.addr.trim().isNotEmpty && _addr.text.trim().isEmpty) {
        _addr.text = r.addr;
      }
    });
    _clear('id');
  }

  Future<void> _editLine(List<KhoKind> kinds, int? index) async {
    final r = await showKhoPurchaseLineSheet(
      context,
      kinds: kinds,
      line: index == null ? null : _lines[index],
      canDelete: index != null,
      priced: !_noPrice,
    );
    if (r == null || !mounted) return;
    _setState(() {
      final next = [..._lines];
      if (r.delete) {
        next.removeAt(index!);
      } else if (index == null) {
        next.add(r.line!);
      } else {
        next[index] = r.line!;
      }
      _lines = next;
      _errors = {
        for (final e in _errors.entries)
          if (!e.key.startsWith('lines.')) e.key: e.value,
      };
    });
  }
}
