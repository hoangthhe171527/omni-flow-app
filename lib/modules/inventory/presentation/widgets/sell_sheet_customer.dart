part of 'sell_sheet.dart';

extension _SellSheetCustomer on _SellSheetState {
  /// Chọn / bỏ khách. Đợt 5 (câu 39): giá điền theo loại khách —
  /// Đại lý → giá sỉ (thiếu sỉ thì lẻ), còn lại → giá lẻ; vẫn sửa tay được.
  /// App luôn gửi giá đã điền nên phải tự chọn bậc ở đây (API chỉ tự lấy
  /// giá sỉ khi giá bỏ trống).
  void _setCustomer(InventoryCustomer? c) {
    _customer = c;
    if (c == null) return;
    _setTier(c.isDealer ? PriceTierKey.wholesale : PriceTierKey.retail);
  }

  void _startCreate() {
    final q = _query.trim();
    final phone = InventoryFormat.looksLikePhone(q);
    _name.text = phone ? '' : q;
    _phone.text = phone ? q : '';
    _setState(() {
      _creating = true;
      _dup = null;
    });
  }

  Future<void> _createCustomer({bool force = false}) async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      InvUi.toast(context, 'Nhập tên khách.');
      return;
    }
    _setState(() => _saving = true);
    try {
      if (!force && _phone.text.trim().isNotEmpty) {
        final dup = await _api.customerByPhone(_phone.text);
        if (dup != null) {
          _setState(() => _dup = dup);
          return;
        }
      }
      final c = await _api.createCustomer(name: name, phone: _phone.text);
      _setState(() {
        _setCustomer(c);
        _creating = false;
        _dup = null;
      });
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) _setState(() => _saving = false);
    }
  }

  List<Widget> _customerSection() {
    final c = _customer;
    if (c != null) {
      return [
        OmniGroupSection(
          title: 'Khách',
          children: [
            OmniGroupRow(
              key: const ValueKey('inv-sell-customer'),
              icon: LucideIcons.user,
              title: c.name,
              subtitle: [
                c.phone.isEmpty ? 'chưa có SĐT' : c.phone,
                // Giá đã điền theo loại khách (câu 39).
                if (c.isDealer) 'Đại lý · giá sỉ',
              ].join(' · '),
              value: 'Đổi',
              chevron: false,
              onTap: () => _setState(() {
                _customer = null;
                _query = '';
              }),
            ),
          ],
        ),
      ];
    }
    if (_creating) {
      final dup = _dup;
      return [
        OmniGroupSection(
          title: 'Khách mới',
          children: [
            InvInputRow(
              label: 'Tên khách',
              controller: _name,
              fieldKey: const ValueKey('inv-new-name'),
              hint: 'Anh Bình',
            ),
            InvInputRow(
              label: 'Số điện thoại',
              controller: _phone,
              fieldKey: const ValueKey('inv-new-phone'),
              hint: '0909 …',
              phone: true,
              onChanged: (_) {
                if (_dup != null) _setState(() => _dup = null);
              },
            ),
            if (dup != null) ...[
              OmniGroupRow(
                title: 'SĐT đã thuộc ${dup.name}',
                destructive: true,
                chevron: false,
              ),
              OmniGroupRow(
                icon: LucideIcons.user,
                title: 'Chọn khách này',
                onTap: () => _setState(() {
                  _setCustomer(dup);
                  _creating = false;
                  _dup = null;
                }),
              ),
              OmniGroupRow.add(
                title: 'Vẫn tạo mới',
                onTap: _saving ? () {} : () => _createCustomer(force: true),
              ),
            ] else
              OmniGroupRow.add(
                key: const ValueKey('inv-new-save'),
                title: 'Tạo khách',
                onTap: _saving ? () {} : _createCustomer,
              ),
          ],
        ),
      ];
    }
    final results = ref.watch(customerSearchProvider(_query.trim()));
    final q = _query.trim();
    return [
      // Ô tìm nền xám đặc bo 10, không kính (spec §3.4).
      DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.onSurface.withValues(
            alpha: Theme.of(context).brightness == Brightness.dark ? .12 : .06,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: OmniSearchField(
            key: const ValueKey('inv-sell-customer-search'),
            hint: 'Tên hoặc SĐT khách',
            flat: true,
            dense: true,
            onChanged: (v) => _setState(() => _query = v),
          ),
        ),
      ),
      OmniGroupSection(
        children: [
          ...switch (results) {
            AsyncData(:final value) => [
              for (final c in value.take(4))
                OmniGroupRow(
                  key: ValueKey('inv-cust-${c.id}'),
                  icon: LucideIcons.user,
                  title: c.name,
                  subtitle: c.phone.isEmpty ? null : c.phone,
                  chevron: false,
                  onTap: () => _setState(() => _setCustomer(c)),
                ),
              if (value.isEmpty && q.isEmpty)
                const OmniGroupRow(title: 'Không có khách khớp'),
            ],
            AsyncError() => [const OmniGroupRow(title: 'Không tải được khách')],
            _ => [const OmniGroupRow(title: 'Đang tìm…')],
          },
          OmniGroupRow.add(
            key: const ValueKey('inv-sell-new-customer'),
            title: q.isEmpty ? 'Tạo khách' : 'Tạo khách: $q',
            onTap: _startCreate,
          ),
        ],
      ),
    ];
  }
}
