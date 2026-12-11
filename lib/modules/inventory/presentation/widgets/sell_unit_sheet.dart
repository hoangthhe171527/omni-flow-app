import 'package:flutter/material.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../design/components/components.dart';
import '../../domain/inventory_models.dart';
import '../../domain/sell_money.dart';
import 'kho_ui.dart';
import 'money_keypad_sheet.dart';

/// Kết quả sheet "Sửa cây": giá chốt + Nguyên kiện, hoặc gỡ cây khỏi đơn.
typedef SellUnitEdit = ({int? price, bool intact, bool remove});

/// Sheet "Sửa cây" của tấm Bán (Tạo đơn 9, artifact app › cay): giá chốt
/// (chạm → bàn phím), giá sàn, vốn · lãi, công tắc Nguyên kiện (khi
/// [canIntact]), "Gỡ khỏi đơn" chữ đỏ. Trả null khi đóng không đổi.
Future<SellUnitEdit?> showSellUnitSheet(
  BuildContext context, {
  required InventoryUnit unit,
  required int? price,
  required bool intact,
  required bool showCost,
  required bool canIntact,
}) => showOmniSheet<SellUnitEdit>(
  context: context,
  builder: (_) => _SellUnitSheet(
    unit: unit,
    price: price,
    intact: intact,
    showCost: showCost,
    canIntact: canIntact,
  ),
);

class _SellUnitSheet extends StatefulWidget {
  const _SellUnitSheet({
    required this.unit,
    required this.price,
    required this.intact,
    required this.showCost,
    required this.canIntact,
  });

  final InventoryUnit unit;
  final int? price;
  final bool intact;
  final bool showCost;
  final bool canIntact;

  @override
  State<_SellUnitSheet> createState() => _SellUnitSheetState();
}

class _SellUnitSheetState extends State<_SellUnitSheet> {
  late int? _price = widget.price;
  late bool _intact = widget.intact;

  Future<void> _pickPrice() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giá chốt',
      subtitle: widget.unit.name,
      initial: _price,
    );
    if (v != null && mounted) setState(() => _price = v);
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    final cost = widget.showCost ? u.cost : null;
    final flag = SellMoney.priceFlag(_price, u.floor, cost);
    final gain = cost == null || _price == null ? null : _price! - cost.round();
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: u.name.isEmpty ? Vocab.unitCap : u.name,
        subtitle: u.serial,
      ),
      footer: FilledButton(
        key: const ValueKey('sell-unit-done'),
        onPressed: () => Navigator.of(
          context,
        ).pop<SellUnitEdit>((price: _price, intact: _intact, remove: false)),
        child: const Text('Xong'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('sell-unit-price'),
              title: 'Giá chốt',
              value: KhoUi.vnd(_price),
              error: switch (flag) {
                PriceFlag.belowCost => 'Dưới giá vốn. Tạo đơn sẽ hỏi lại.',
                PriceFlag.belowFloor => 'Dưới giá sàn. Tạo đơn sẽ hỏi lại.',
                null => null,
              },
              onTap: _pickPrice,
            ),
            if (u.floor != null && u.floor! > 0)
              OmniGroupRow(
                key: const ValueKey('sell-unit-floor'),
                title: 'Giá sàn',
                value: KhoUi.vnd(u.floor),
                chevron: false,
              ),
            if (cost != null)
              OmniGroupRow(
                key: const ValueKey('sell-unit-cost'),
                title: 'Giá vốn',
                value: KhoUi.vnd(cost),
                chevron: false,
              ),
            if (cost != null && gain != null)
              OmniGroupRow(
                key: const ValueKey('sell-unit-gain'),
                title: 'Lãi',
                value: sellSigned(gain),
                chevron: false,
              ),
          ],
        ),
        if (widget.canIntact)
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                key: const ValueKey('sell-unit-intact'),
                title: 'Nguyên kiện',
                subtitle: 'Giao ngay, không vào xưởng',
                chevron: false,
                trailing: Switch.adaptive(
                  value: _intact,
                  onChanged: (v) => setState(() => _intact = v),
                ),
                onTap: () => setState(() => _intact = !_intact),
              ),
            ],
          ),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('sell-unit-remove'),
              title: 'Gỡ khỏi đơn',
              destructive: true,
              onTap: () => Navigator.of(context).pop<SellUnitEdit>((
                price: _price,
                intact: _intact,
                remove: true,
              )),
            ),
          ],
        ),
      ],
    );
  }
}

/// Lãi có dấu: "+17.600.000 ₫" / "−2.000.000 ₫" (số đủ, dấu luôn hiện).
String sellSigned(int n) => n >= 0 ? '+${KhoUi.vnd(n)}' : '−${KhoUi.vnd(-n)}';
