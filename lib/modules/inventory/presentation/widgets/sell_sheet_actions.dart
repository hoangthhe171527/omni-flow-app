part of 'sell_sheet.dart';

extension _SellSheetActions on _SellSheetState {
  Map<String, Object?> _draft() => {
    'prices': {..._prices},
    'customer': _customer == null
        ? null
        : {
            'id': _customer!.id,
            'name': _customer!.name,
            'phone': _customer!.phone,
            'tier': _customer!.priceTier,
          },
    'creating': _creating,
    'name': _name.text,
    'phone': _phone.text,
    'kind': _kind.name,
    'deposit': _deposit,
    'tier': _tier?.wire,
    'items': [
      for (final i in _items)
        {
          'product': _SellSheetState._productJson(i.product),
          'qty': i.qty,
          'price': i.price,
        },
    ],
    'paidAt': _paidAt?.toIso8601String(),
    'account': _account,
    'method': _method,
    'deliverOn': _deliverOn?.toIso8601String(),
    'note': _note,
    'holdUntil': _holdUntil?.toIso8601String(),
    'vatMode': _vatMode,
    'vatAmount': _vatAmount,
    'lotQty': {for (final e in _lotQty.entries) '${e.key}': e.value},
    'lotPrice': {for (final e in _lotPrice.entries) '${e.key}': e.value},
  };

  void _restore(Map<String, Object?> d) {
    final prices = d['prices'];
    final customer = d['customer'];
    final items = d['items'];
    _name.text = d['name'] as String? ?? '';
    _phone.text = d['phone'] as String? ?? '';
    _setState(() {
      if (prices is Map) {
        for (final e in prices.entries) {
          if (_prices.containsKey(e.key) && e.value is num) {
            _prices[e.key as String] = (e.value as num).round();
          }
        }
      }
      _customer = customer is Map
          ? InventoryCustomer(
              id: '${customer['id']}',
              name: '${customer['name']}',
              phone: customer['phone'] as String? ?? '',
              priceTier: customer['tier'] as String?,
            )
          : null;
      _creating = d['creating'] == true;
      _kind =
          SellKind.values.where((k) => k.name == d['kind']).firstOrNull ??
          _kind;
      _deposit = (d['deposit'] as num?)?.round() ?? 0;
      _tier = PriceTierKey.parse(d['tier'] as String?);
      if (items is List) {
        _items
          ..clear()
          ..addAll([
            for (final i in items.whereType<Map<String, dynamic>>())
              if (i['product'] case final Map<String, dynamic> p)
                _Item(InvProduct.fromJson(p), (i['price'] as num?)?.round())
                  ..qty = (i['qty'] as num?)?.toInt() ?? 1,
          ]);
      }
      _paidAt = DateTime.tryParse('${d['paidAt']}');
      _account = d['account'] as String?;
      _method = d['method'] as String? ?? _method;
      _deliverOn = DateTime.tryParse('${d['deliverOn']}');
      _note = d['note'] as String? ?? '';
      _holdUntil = DateTime.tryParse('${d['holdUntil']}');
      _vatMode = d['vatMode'] as String?;
      _vatAmount = (d['vatAmount'] as num?)?.round();
      if (d['lotQty'] case final Map<String, dynamic> q) {
        for (final e in q.entries) {
          final i = int.tryParse(e.key);
          if (i != null && _lotQty.containsKey(i) && e.value is num) {
            _lotQty[i] = (e.value as num).toInt();
          }
        }
      }
      if (d['lotPrice'] case final Map<String, dynamic> q) {
        for (final e in q.entries) {
          final i = int.tryParse(e.key);
          if (i != null && _lotPrice.containsKey(i)) {
            _lotPrice[i] = (e.value as num?)?.round();
          }
        }
      }
    });
  }

  /// "Giá theo · Giá lẻ / Giá sỉ" (web `setTier`): điền lại giá mọi dòng theo
  /// bậc; dòng thiếu giá bậc đó giữ giá đang có.
  void _setTier(PriceTierKey k) {
    _tier = k;
    final dealer = k == PriceTierKey.wholesale;
    for (final u in widget.units) {
      final p = u.tierPrice(k) ?? (dealer ? null : u.listPrice);
      if (p != null) _prices[u.id] = p.round();
    }
    for (final i in _items) {
      final p = i.product.priceOf(k) ?? i.product.priceOf(PriceTierKey.retail);
      if (p != null) i.price = p.round();
    }
    _setLotPrices(dealer: dealer);
  }

  Future<void> _pickVat() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Xuất hóa đơn VAT',
      options: _SellSheetState._vatModes,
      selected: _vatMode ?? 'none',
    );
    final v = r?.value;
    if (v == null || !mounted) return;
    if (v == 'custom') {
      final amt = await showMoneyKeypad(
        context: context,
        title: 'Số tiền VAT (đ)',
        initial: _vatAmount,
      );
      if (amt == null || !mounted) return;
      _setState(() {
        _vatMode = 'custom';
        _vatAmount = amt;
        _errors = _without('vat');
      });
      return;
    }
    _setState(() {
      _vatMode = v == 'none' ? null : v;
      _errors = _without('vat');
    });
  }

  /// Đơn giá dòng đặt trước theo loại khách (như web: đổi lẻ ↔ sỉ thì giá
  /// đổi theo).
  void _setLotPrices({required bool dealer}) {
    for (var i = 0; i < widget.presale.length; i++) {
      final p = widget.presale[i].priceFor(dealer: dealer);
      if (p != null) _lotPrice[i] = p.round();
    }
  }

  String _summary() {
    final total =
        _chosen.fold<int>(0, (s, u) => s + (_prices[u.id] ?? 0)) +
        _items.fold<int>(0, (s, i) => s + i.qty * (i.price ?? 0)) +
        _lotTotal;
    return [
      ?_customer?.name,
      if (total > 0) _vnd(total + _vat(total)),
      if (_deposit > 0) 'cọc ${_vnd(_deposit)}',
    ].join(' · ');
  }

  Future<void> _editLotPrice(int i) async {
    final l = widget.presale[i];
    final v = await showMoneyKeypad(
      context: context,
      title: 'Đơn giá',
      subtitle: l.label,
      initial: _lotPrice[i],
    );
    if (v != null && mounted) _setState(() => _lotPrice[i] = v);
  }

  Future<void> _addItem() async {
    // Mã còn bán của `/kho/items` (hết còn bán thì không chọn được). Giữ
    // provider tự huỷ sống trong lúc chờ.
    final sub = ref.listenManual(khoItemsProvider, (_, _) {});
    final items = await ref
        .read(khoItemsProvider.future)
        .catchError((_) => <KhoItem>[]);
    sub.close();
    final list = [
      for (final i in items)
        if (!i.soldOut) khoItemAsProduct(i),
    ];
    if (!mounted) return;
    final taken = {for (final i in _items) i.product.id};
    final r = await showInvOptions<String>(
      context: context,
      title: 'Thêm hàng mới',
      options: [
        for (final p in list)
          if (!taken.contains(p.id))
            (p.id, '${p.code} · ${p.name} · ${p.onHand} ${p.unitLabel}'),
      ],
    );
    final p = list.where((x) => x.id == r?.value).firstOrNull;
    if (p == null || !mounted) return;
    final price = p.priceOf(_tier ?? PriceTierKey.retail);
    _setState(() => _items.add(_Item(p, price?.round())));
  }

  Future<void> _editItemPrice(_Item i) async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giá bán',
      subtitle: i.product.name,
      initial: i.price,
    );
    if (v != null && mounted) _setState(() => i.price = v);
  }

  Future<void> _editPrice(InventoryUnit u) async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giá chốt',
      subtitle: u.name,
      initial: _prices[u.id],
    );
    if (v != null) _setState(() => _prices[u.id] = v);
  }

  Future<void> _editDeposit() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Cọc',
      initial: _deposit,
    );
    if (v != null) _setState(() => _deposit = v);
  }

  Future<void> _pickPaidAt() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _paidAt ?? _today,
      firstDate: DateTime(2020),
      lastDate: _today,
      helpText: 'Ngày nhận cọc',
    );
    if (d != null && mounted) _setState(() => _paidAt = d);
  }

  Future<void> _pickDeliverOn() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _deliverOn ?? _today,
      firstDate: _today,
      lastDate: _today.add(const Duration(days: 365)),
      helpText: 'Hẹn giao',
    );
    if (d != null && mounted) _setState(() => _deliverOn = d);
  }

  Future<void> _pickHoldUntil() async {
    final policy = _policy;
    // Chế độ N ngày: lịch dừng ở hôm nay + N (máy chủ chặn ngày xa hơn).
    final d = await pickOmniDate(
      context: context,
      initialDate: policy.clampHold(
        _holdUntil ??
            policy.defaultHoldUntil(_today) ??
            _today.add(const Duration(days: SalesPolicy.defaultHoldDays)),
        _today,
      ),
      firstDate: _today,
      lastDate: policy.holdLastDate(_today),
      helpText: 'Giữ đến',
    );
    if (d != null && mounted) _setState(() => _holdUntil = d);
  }

  Future<void> _editNote() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Ghi chú',
      confirmLabel: 'Xong',
      initialValue: _note,
      maxLength: 1000,
    );
    if (v != null && mounted) _setState(() => _note = v.trim());
  }

  Future<void> _pickAccount(List<MoneyAccount> accounts) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản',
      options: [for (final a in accounts) (a.id, a.name)],
      selected: _account,
      allLabel: 'Chưa ghi nguồn',
    );
    if (r != null && mounted) _setState(() => _account = r.value);
  }

  Future<void> _save(
    SellKind kind,
    List<OpenOrder> open, {
    bool needHold = false,
  }) async {
    // Chưa cọc mà chưa có "Giữ đến": mở chọn ngày ngay, chọn xong thì tạo.
    if (needHold && _holdUntil == null) {
      _setState(() => _tried = true);
      await _pickHoldUntil();
      if (_holdUntil == null || !mounted) return;
    }
    final units = _chosen;
    final ids = [for (final u in units) u.id];
    final prices = {for (final u in units) u.id: _prices[u.id] ?? 0};
    final n = units.length;
    final items = _canItems
        ? [
            for (final i in _items)
              if (i.qty > 0)
                SellItem(productId: i.product.id, qty: i.qty, price: i.price),
          ]
        : const <SellItem>[];
    // `lotIndex[N]` = dòng hộp của `lot_lines.N` (gắn lỗi 422 về đúng dòng).
    final lotIndex = <int>[];
    final lotLines = <Map<String, Object?>>[];
    for (final e in _lotQty.entries) {
      if (e.value <= 0) continue;
      final rows = widget.presale[e.key].toPayload(
        e.value,
        price: _lotPrice[e.key],
      );
      lotLines.addAll(rows);
      lotIndex.addAll(List.filled(rows.length, e.key));
    }
    _setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      final appendTo = kind == SellKind.append ? open.first : null;
      // Đơn mới: cọc thành đợt thu "Cọc" (ngày, hình thức, tài khoản) + hẹn
      // giao + ghi chú, như web `SellUnitsDialog`.
      final full = appendTo == null;
      final paid = full && _deposit > 0;
      final order = await _api.sell(
        customerId: _customer!.id,
        unitIds: ids,
        prices: prices,
        orderId: appendTo?.id,
        items: items,
        // Cọc đi kèm đơn mới (Đặt trước = đơn có cọc, như web).
        deposit: full ? _deposit : null,
        depositPaidAt: paid ? InventoryFormat.isoDay(_paidAt ?? _today) : null,
        depositMethod: paid ? _method : null,
        depositAccountId: paid ? _account : null,
        deliverOn: full && _deliverOn != null
            ? InventoryFormat.isoDay(_deliverOn!)
            : null,
        note: full ? _note : null,
        holdUntil: needHold && _holdUntil != null
            ? InventoryFormat.isoDay(_holdUntil!)
            : null,
        lotLines: lotLines,
        vatMode: full ? _vatMode : null,
        vatAmount: full && _vatMode == 'custom' ? _vatAmount : null,
      );
      final warning = priceWarningText(order.warnings, _vnd);
      final what = n > 0
          ? '$n ${Vocab.unit}'
          : lotLines.isNotEmpty
          ? '$_lotCount ${_lotCount == 1 ? 'dòng' : 'món'} đặt trước'
          : '${items.length} dòng';
      final msg = appendTo != null
          ? 'Đã thêm $what vào đơn ${appendTo.code}.'
          : 'Đã tạo đơn ${order.code} cho ${_customer!.name}.';
      bumpInventory(ref);
      if (mounted) Navigator.of(context).pop(SellDone(msg, warning: warning));
    } catch (e) {
      if (!mounted) return;
      // Cây vừa bị người khác giữ (API 409): báo rõ, đóng sheet, Kho đọc lại.
      if (e is RequestRejectedException && e.code == '409') {
        bumpInventory(ref);
        Navigator.of(context).pop();
        InvUi.toast(
          context,
          'Có ${Vocab.unit} vừa được giữ cho đơn khác. Danh sách đã tải lại, chọn lại '
          '${Vocab.unit} còn bán.',
        );
        return;
      }
      final mapped = e is ValidationException
          ? sellFieldErrors(e, items: _items.length, lotIndex: lotIndex)
          : const <String, String>{};
      _setState(() {
        _saving = false;
        _errors = mapped;
      });
      if (mapped.isEmpty) InvUi.toast(context, sellErrorText(e));
    }
  }
}
