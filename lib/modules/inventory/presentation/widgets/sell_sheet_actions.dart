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
    'extras': [for (final x in _extras) x.toJson()],
    'intact': [..._intact],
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
      if (d['extras'] case final List<dynamic> xs) {
        _extras
          ..clear()
          ..addAll([
            for (final x in xs.whereType<Map<String, dynamic>>())
              SellExtra.fromJson(x),
          ]);
      }
      if (d['intact'] case final List<dynamic> ids) {
        _intact
          ..clear()
          ..addAll([
            for (final id in ids.whereType<String>())
              if (_units.any((u) => u.id == id)) id,
          ]);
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
    for (final u in _units) {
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
    final grand = _totals(full: true, seeCost: false).grand;
    return [
      ?_customer?.name,
      if (grand > 0) _vnd(grand),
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

  /// Sheet "Sửa cây" (mục 1, 6): giá chốt, Nguyên kiện, gỡ khỏi tấm.
  Future<void> _editUnit(
    InventoryUnit u, {
    required bool seeCost,
    required bool canIntact,
  }) async {
    final r = await showSellUnitSheet(
      context,
      unit: u,
      price: _prices[u.id],
      intact: _intact.contains(u.id),
      showCost: seeCost,
      canIntact: canIntact,
    );
    if (r == null || !mounted) return;
    _setState(() {
      if (r.remove) {
        _units.remove(u);
        _prices.remove(u.id);
        _intact.remove(u.id);
        _errors = _without('units');
        return;
      }
      if (r.price != null) _prices[u.id] = r.price!;
      if (r.intact) {
        _intact.add(u.id);
      } else {
        _intact.remove(u.id);
      }
    });
  }

  /// "Thêm nhiều cây bằng serial" (mục 7): cây thêm được vào cuối, giá theo
  /// bậc giá đang chọn.
  Future<void> _pasteUnits() async {
    final found = await showSellPasteSheet(
      context,
      inCart: {for (final u in _units) u.id},
    );
    if (found == null || found.isEmpty || !mounted) return;
    final meta = ref.read(khoMetaProvider).valueOrNull;
    final tier = _tier ?? PriceTierKey.retail;
    final dealer = tier == PriceTierKey.wholesale;
    _setState(() {
      for (final k in found) {
        final u = khoUnitAsInventory(k, kindName: meta?.kindName(k.kindId));
        _units.add(u);
        final p = u.tierPrice(tier) ?? (dealer ? null : u.listPrice);
        _prices[u.id] = (p ?? u.suggestedPrice).round();
      }
    });
  }

  Future<void> _addExtra({required bool seeCost}) async {
    final x = await showExtraLineSheet(context, showCost: seeCost);
    if (x == null || x is SellExtraRemoved || !mounted) return;
    _setState(() => _extras.add(x));
  }

  Future<void> _editExtra(int i, {required bool seeCost}) async {
    final x = await showExtraLineSheet(
      context,
      showCost: seeCost,
      initial: _extras[i],
    );
    if (x == null || !mounted || i >= _extras.length) return;
    _setState(() {
      if (x is SellExtraRemoved) {
        _extras.removeAt(i);
      } else {
        _extras[i] = x;
      }
    });
  }

  /// "Lưu thành báo giá" (mục 5) / soạn báo giá: cùng dòng và giá của tấm, giữ
  /// đúng món để chuyển thành đơn sau này; không giữ hàng, không tạo đơn.
  Future<void> _saveQuote() async {
    final customer = _customer;
    if (customer == null) return;
    final money = _totals(full: true, seeCost: false);
    final lines = _lines(money);
    _setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      final quote = await _api.createQuote(
        QuoteDraft(
          customerId: customer.id,
          title: _summary(),
          lines: lines,
          terms: _terms(money),
        ),
      );
      if (mounted) {
        Navigator.of(
          context,
        ).pop(SellDone('Đã lưu báo giá ${quote.no}.', quoteId: quote.id));
      }
    } catch (e) {
      _failed(e, (errors) => sellFieldErrors(errors, {'line_items': lines}));
    }
  }

  /// Lượt gửi hỏng: lỗi 422 về đúng dòng của tấm, lỗi khác báo toast.
  void _failed(
    Object e,
    Map<String, String> Function(ValidationException errors) byField,
  ) {
    if (!mounted) return;
    final mapped = e is ValidationException
        ? byField(e)
        : const <String, String>{};
    _setState(() {
      _saving = false;
      _errors = mapped;
    });
    // Lỗi chung của cây mà tấm không có dòng cây nào để gắn: vẫn phải báo.
    final loose = _units.isEmpty ? mapped['units'] : null;
    if (mapped.isEmpty || loose != null) {
      InvUi.toast(context, loose ?? InvUi.error(e));
    }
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
    String label = 'Tạo đơn',
  }) async {
    // Chưa cọc mà chưa có "Giữ đến": mở chọn ngày ngay, chọn xong thì tạo.
    if (needHold && _holdUntil == null) {
      _setState(() => _tried = true);
      await _pickHoldUntil();
      if (_holdUntil == null || !mounted) return;
    }
    final full = kind == SellKind.order;
    final kho = ref.read(khoPermsProvider);
    final money = _totals(full: full, seeCost: kho.cost);
    // Dưới sàn / dưới vốn / vượt hạn mức nợ (mục 3): hỏi lại một lần.
    if (!await _confirmRisks(
          money: money,
          seeCost: kho.cost,
          label: label,
          full: full,
        ) ||
        !mounted) {
      return;
    }
    final lines = _lines(money);
    final customer = _customer!;
    final appendTo = kind == SellKind.append ? open.first : null;
    _setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      final SellDone done;
      if (appendTo != null) {
        final warnings = await _api.addToOrder(
          AppendOrderDraft(
            customerId: customer.id,
            orderId: appendTo.id,
            lines: lines,
          ),
        );
        done = SellDone(
          'Đã thêm hàng vào đơn ${appendTo.code}.',
          warning: priceWarningText(warnings, _vnd),
        );
      } else {
        // Đơn mới: cọc thành đợt thu đầu (ngày, hình thức, tài khoản).
        final paid = _deposit > 0;
        final made = await _api.placeOrder(
          PlaceOrderDraft(
            customerId: customer.id,
            lines: lines,
            terms: _terms(money),
            paid: _deposit,
            paidAt: paid ? InventoryFormat.isoDay(_paidAt ?? _today) : null,
            method: paid ? _method : null,
            accountId: paid ? _account : null,
            deliverOn: _deliverOn == null
                ? null
                : InventoryFormat.isoDay(_deliverOn!),
            holdUntil: needHold && _holdUntil != null
                ? InventoryFormat.isoDay(_holdUntil!)
                : null,
          ),
        );
        final orders = made.orders;
        final codes = [for (final o in orders) o.code].join(', ');
        final verb = orders.any((o) => o.waiting) ? 'Đã gửi duyệt' : 'Đã tạo';
        done = SellDone(
          orders.length > 1
              ? '$verb ${orders.length} đơn: $codes.'
              : '$verb đơn $codes.',
          warning: priceWarningText(made.warnings, _vnd),
        );
      }
      bumpInventory(ref);
      if (mounted) Navigator.of(context).pop(done);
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
      _failed(
        e,
        (errors) => sellFieldErrors(
          errors,
          appendTo == null
              ? {'lines': lines}
              : AppendOrderDraft(
                  customerId: customer.id,
                  orderId: appendTo.id,
                  lines: lines,
                ).groups,
        ),
      );
    }
  }
}
