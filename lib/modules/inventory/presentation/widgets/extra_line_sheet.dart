import 'package:flutter/material.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/sell_money.dart';
import 'inventory_ui.dart';
import 'kho_ui.dart';
import 'money_keypad_sheet.dart';

/// Sheet "Dòng khác" (Tạo đơn 9, artifact app UtmaPq5rFSWZqMFMMxcipk › dong):
/// tên dòng, số lượng, đơn giá, giá vốn (tuỳ chọn, chỉ khi [showCost]). Dùng
/// ở tấm Bán và trang đơn. Trả dòng đã nhập, hoặc null khi đóng. Có
/// [initial] thì là sửa: thêm nút "Gỡ dòng" — trả [SellExtraRemoved].
Future<SellExtra?> showExtraLineSheet(
  BuildContext context, {
  required bool showCost,
  SellExtra? initial,
}) => showOmniSheet<SellExtra>(
  context: context,
  guardInput: true,
  builder: (_) => _ExtraLineSheet(showCost: showCost, initial: initial),
);

/// Kết quả "Gỡ dòng" của sheet sửa dòng khác.
class SellExtraRemoved extends SellExtra {
  const SellExtraRemoved() : super(name: '', qty: 0, unitPrice: 0);
}

class _ExtraLineSheet extends StatefulWidget {
  const _ExtraLineSheet({required this.showCost, this.initial});

  final bool showCost;
  final SellExtra? initial;

  @override
  State<_ExtraLineSheet> createState() => _ExtraLineSheetState();
}

class _ExtraLineSheetState extends State<_ExtraLineSheet> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late int _qty = widget.initial?.qty ?? 1;
  late int? _price = widget.initial?.unitPrice;
  late int? _cost = widget.initial?.unitCost;
  bool _tried = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickPrice() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Đơn giá',
      subtitle: _name.text.trim().isEmpty ? null : _name.text.trim(),
      initial: _price,
    );
    if (v != null && mounted) setState(() => _price = v);
  }

  Future<void> _pickCost() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giá vốn',
      subtitle: _name.text.trim().isEmpty ? null : _name.text.trim(),
      initial: _cost,
    );
    if (v != null && mounted) setState(() => _cost = v);
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isEmpty || _price == null) {
      setState(() => _tried = true);
      return;
    }
    Navigator.of(context).pop(
      SellExtra(
        name: name,
        qty: _qty,
        unitPrice: _price!,
        unitCost: widget.showCost ? _cost : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = (_price ?? 0) * _qty;
    final editing = widget.initial != null;
    final label = editing ? 'Lưu' : 'Thêm';
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: editing ? 'Sửa dòng khác' : 'Dòng khác',
        subtitle: 'Không trừ tồn kho',
      ),
      footer: FilledButton(
        key: const ValueKey('extra-line-save'),
        onPressed: _done,
        child: Text(total > 0 ? '$label · ${KhoUi.vnd(total)}' : label),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupField(
              key: const ValueKey('extra-line-name'),
              label: 'Tên dòng',
              required: true,
              error: _tried && _name.text.trim().isEmpty
                  ? 'Nhập tên dòng.'
                  : null,
              child: TextField(
                key: const ValueKey('extra-line-name-input'),
                controller: _name,
                maxLength: 300,
                autofocus: !editing,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) {
                  if (_tried) setState(() {});
                },
                style: OmniType.body,
                decoration: omniBareDecoration(
                  const InputDecoration(
                    hintText: 'Phí vận chuyển',
                    counterText: '',
                  ),
                ),
              ),
            ),
            OmniGroupRow(
              key: const ValueKey('extra-line-qty'),
              title: 'Số lượng',
              chevron: false,
              trailing: InvStepper(
                value: _qty,
                min: 1,
                max: 100000,
                onChanged: (v) => setState(() => _qty = v),
              ),
            ),
            OmniGroupRow(
              key: const ValueKey('extra-line-price'),
              title: 'Đơn giá',
              error: _tried && _price == null ? 'Nhập đơn giá.' : null,
              value: _price == null ? 'Nhập' : KhoUi.vnd(_price),
              onTap: _pickPrice,
            ),
            if (widget.showCost)
              OmniGroupRow(
                key: const ValueKey('extra-line-cost'),
                title: 'Giá vốn',
                subtitle: 'Tuỳ chọn, để tính lãi',
                value: _cost == null ? 'Thêm' : KhoUi.vnd(_cost),
                onTap: _pickCost,
              ),
          ],
        ),
        if (editing)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('extra-line-remove'),
                title: 'Gỡ dòng',
                destructive: true,
                onTap: () =>
                    Navigator.of(context).pop(const SellExtraRemoved()),
              ),
            ],
          ),
      ],
    );
  }
}

/// Dòng gọn của một dòng khác: "SL × đơn giá" ở dòng phụ, thành tiền bên phải.
String extraLineSubtitle(SellExtra x) => '${x.qty} × ${KhoUi.vnd(x.unitPrice)}';
