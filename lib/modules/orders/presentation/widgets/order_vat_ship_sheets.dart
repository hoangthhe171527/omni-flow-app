import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../../security/session/sales_policy.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_units.dart';
import 'order_ui.dart';

/// Tấm chỉnh thuế VAT của đơn: đọc `salesPolicyProvider.vatRates` + `defaultVat`,
/// hỗ trợ Không xuất / theo % / Đã gồm VAT (tách ngược) / Tự nhập.
Future<String?> openEditOrderVatSheet(
  BuildContext context, {
  required String orderId,
  required OrderUnits order,
}) => showOmniSheet<String>(
  context: context,
  builder: (_) => _EditOrderVatSheet(orderId: orderId, order: order),
);

/// Tấm sửa địa chỉ giao hàng riêng (`ship_to`) của đơn.
Future<String?> openEditOrderShipToSheet(
  BuildContext context, {
  required String orderId,
  required OrderUnits order,
}) => showOmniSheet<String>(
  context: context,
  builder: (_) => _EditOrderShipToSheet(orderId: orderId, order: order),
);

class _EditOrderVatSheet extends ConsumerStatefulWidget {
  const _EditOrderVatSheet({required this.orderId, required this.order});

  final String orderId;
  final OrderUnits order;

  @override
  ConsumerState<_EditOrderVatSheet> createState() => _EditOrderVatSheetState();
}

class _EditOrderVatSheetState extends ConsumerState<_EditOrderVatSheet> {
  late String _mode;
  late final TextEditingController _customCtrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _mode = widget.order.vatMode;
    _customCtrl = TextEditingController(
      text: widget.order.vat > 0 ? '${widget.order.vat.round()}' : '',
    );
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  ({int goods, int vat, int total}) _compute(int defaultVat) {
    final o = widget.order;
    final baseGoods = o.vatMode == 'incl'
        ? o.grandTotal.round()
        : o.value.round();
    if (_mode == 'none') {
      return (goods: baseGoods, vat: 0, total: baseGoods);
    }
    if (_mode == 'incl') {
      final rate = defaultVat > 0 ? defaultVat : 8;
      final net = (baseGoods * 100 / (100 + rate)).round();
      final vat = baseGoods - net;
      return (goods: net, vat: vat, total: baseGoods);
    }
    if (_mode == 'custom') {
      final raw = _customCtrl.text.replaceAll(RegExp(r'\D'), '');
      final vat = int.tryParse(raw) ?? 0;
      return (goods: baseGoods, vat: vat, total: baseGoods + vat);
    }
    final pct = int.tryParse(_mode) ?? 0;
    final vat = (baseGoods * pct / 100).round();
    return (goods: baseGoods, vat: vat, total: baseGoods + vat);
  }

  Future<void> _save(int defaultVat) async {
    if (_saving) return;
    final calc = _compute(defaultVat);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await updateOrder(
        ref,
        widget.orderId,
        vatMode: _mode,
        vatAmount: calc.vat,
        value: _mode == 'incl' || widget.order.vatMode == 'incl'
            ? calc.goods
            : null,
      );
      if (mounted) {
        Navigator.of(context).pop(
          calc.vat > 0
              ? 'Đã cập nhật thuế VAT (${OrderUi.vnd(calc.vat)}).'
              : 'Đã bỏ thuế VAT.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = InvUi.error(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final policy = ref.watch(salesPolicyProvider);
    final rates = policy.vatRates;
    final defaultVat = policy.defaultVat;
    final calc = _compute(defaultVat);

    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Thuế VAT'),
      footer: OmniTintedButtons(
        child: FilledButton(
          key: const ValueKey('order-vat-save'),
          onPressed: _saving ? null : () => _save(defaultVat),
          child: Text(_saving ? 'Đang lưu…' : 'Lưu thuế VAT'),
        ),
      ),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OmniChoicePill(
              key: const ValueKey('order-vat-none'),
              label: 'Không xuất',
              selected: _mode == 'none',
              onTap: () => setState(() => _mode = 'none'),
            ),
            for (final r in rates)
              OmniChoicePill(
                key: ValueKey('order-vat-$r'),
                label: 'VAT $r%',
                selected: _mode == '$r',
                onTap: () => setState(() => _mode = '$r'),
              ),
            OmniChoicePill(
              key: const ValueKey('order-vat-incl'),
              label: 'Đã gồm VAT $defaultVat%',
              selected: _mode == 'incl',
              onTap: () => setState(() => _mode = 'incl'),
            ),
            OmniChoicePill(
              key: const ValueKey('order-vat-custom'),
              label: 'Tự nhập',
              selected: _mode == 'custom',
              onTap: () => setState(() => _mode = 'custom'),
            ),
          ],
        ),
        if (_mode == 'custom')
          OmniGroupSection(
            children: [
              OmniGroupField(
                label: 'Tiền thuế VAT (₫)',
                child: TextField(
                  key: const ValueKey('order-vat-custom-input'),
                  controller: _customCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                  style: OmniType.body.copyWith(fontFeatures: OmniType.tabular),
                  decoration: omniBareDecoration(
                    const InputDecoration(hintText: 'Nhập số tiền VAT'),
                  ),
                ),
              ),
            ],
          ),
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniGroupRow(title: 'Tiền hàng', value: OrderUi.vnd(calc.goods)),
            OmniGroupRow(title: 'Thuế VAT', value: OrderUi.vnd(calc.vat)),
            OmniGroupRow(
              title: 'Tổng đơn',
              trailing: Text(
                OrderUi.vnd(calc.total),
                style: OmniType.body.copyWith(
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ),
          ],
        ),
        if (_error != null)
          OmniBanner(tone: OmniBannerTone.danger, message: _error!),
      ],
    );
  }
}

class _EditOrderShipToSheet extends ConsumerStatefulWidget {
  const _EditOrderShipToSheet({required this.orderId, required this.order});

  final String orderId;
  final OrderUnits order;

  @override
  ConsumerState<_EditOrderShipToSheet> createState() =>
      _EditOrderShipToSheetState();
}

class _EditOrderShipToSheetState extends ConsumerState<_EditOrderShipToSheet> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = widget.order.shipTo;
    _name = TextEditingController(text: s?.name ?? '');
    _phone = TextEditingController(text: s?.phone ?? '');
    _address = TextEditingController(text: s?.address ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final next = OrderShipTo(
      name: _name.text.trim(),
      phone: _phone.text.trim(),
      address: _address.text.trim(),
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await updateOrder(
        ref,
        widget.orderId,
        shipTo: next.isEmpty ? null : next,
        clearShipTo: next.isEmpty,
      );
      if (mounted) {
        Navigator.of(context).pop(
          next.isEmpty
              ? 'Đã xoá địa chỉ giao riêng.'
              : 'Đã lưu địa chỉ giao hàng.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = InvUi.error(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Địa chỉ giao hàng'),
      footer: OmniTintedButtons(
        child: FilledButton(
          key: const ValueKey('order-ship-to-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Đang lưu…' : 'Lưu địa chỉ'),
        ),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniGroupField(
              label: 'Người nhận',
              child: TextField(
                key: const ValueKey('order-ship-name'),
                controller: _name,
                textCapitalization: TextCapitalization.words,
                style: OmniType.body,
                decoration: omniBareDecoration(
                  const InputDecoration(
                    hintText: 'Để trống nếu dùng tên khách',
                  ),
                ),
              ),
            ),
            OmniGroupField(
              label: 'Số điện thoại',
              child: TextField(
                key: const ValueKey('order-ship-phone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                style: OmniType.body,
                decoration: omniBareDecoration(
                  const InputDecoration(hintText: 'SĐT người nhận hàng'),
                ),
              ),
            ),
            OmniGroupField(
              label: 'Địa chỉ giao',
              child: TextField(
                key: const ValueKey('order-ship-address'),
                controller: _address,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                style: OmniType.body,
                decoration: omniBareDecoration(
                  const InputDecoration(
                    hintText: 'Số nhà, đường, phường/xã, quận/huyện',
                  ),
                ),
              ),
            ),
          ],
        ),
        if (_error != null)
          OmniBanner(tone: OmniBannerTone.danger, message: _error!),
      ],
    );
  }
}
