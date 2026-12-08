import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../../security/session/sales_policy.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_lines.dart';
import '../../domain/order_units.dart';
import 'order_ui.dart';

/// Khay Tách đơn (treo D #44–#46, artifact "Việc treo Kho D" › App › Tách
/// đơn): chọn dòng sang đơn mới — cây và cây đặt trước theo lô nguyên chiếc,
/// hàng mới chọn số lượng nguyên; tóm tắt Đơn mới / Đơn này còn / Đã thu ở
/// lại đơn này; đơn mới giữ hàng (chưa cọc) hỏi "Giữ đến". Đơn này còn ít hơn
/// số đã thu → chữ đỏ, nút tắt (máy chủ cũng chặn). Không quyền giá: chỉ số
/// dòng. Trả id đơn mới khi tách xong.
Future<String?> openSplitOrderSheet(
  BuildContext context, {
  required String orderId,
  required OrderUnits order,
}) => showOmniSheet<String>(
  context: context,
  builder: (_) => SplitOrderSheet(orderId: orderId, order: order),
);

class SplitOrderSheet extends ConsumerStatefulWidget {
  const SplitOrderSheet({
    super.key,
    required this.orderId,
    required this.order,
  });

  final String orderId;
  final OrderUnits order;

  @override
  ConsumerState<SplitOrderSheet> createState() => _SplitOrderSheetState();
}

class _SplitOrderSheetState extends ConsumerState<SplitOrderSheet> {
  late OrderSplitPlan _plan;
  late DateTime _holdUntil;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _plan = OrderSplitPlan(
      lines: widget.order.lines,
      picked: const {},
      paid: widget.order.paid,
    );
    // Đơn mới chưa cọc mà giữ hàng: điền sẵn hôm nay + N theo cài đặt công
    // ty (08-GOP-Y §1.2). Không giới hạn: không hỏi, không gửi hạn.
    final today = ref.read(inventoryTodayProvider);
    _holdUntil =
        ref.read(salesPolicyProvider).defaultHoldUntil(today) ??
        today.add(const Duration(days: SalesPolicy.defaultHoldDays));
  }

  Future<void> _pickHold() async {
    final today = ref.read(inventoryTodayProvider);
    final policy = ref.read(salesPolicyProvider);
    final picked = await pickOmniDate(
      context: context,
      initialDate: policy.clampHold(_holdUntil, today),
      firstDate: today,
      lastDate: policy.holdLastDate(today),
      helpText: 'Giữ đến',
    );
    if (picked != null && mounted) setState(() => _holdUntil = picked);
  }

  Future<void> _submit() async {
    if (!_plan.ready || _saving) return;
    setState(() => _saving = true);
    try {
      final id = await splitOrder(
        ref,
        widget.orderId,
        lines: _plan.body,
        holdUntil: _plan.newHolds && !ref.read(salesPolicyProvider).unlimited
            ? _holdUntil
            : null,
      );
      if (mounted) Navigator.of(context).pop(id);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  /// Dòng phụ: cây "serial · nhóm"; chờ hàng nói loại; hàng mới có số lượng
  /// và đơn giá khi có quyền giá.
  String _sub(OrderLine l) {
    final unit = widget.order.units.where((u) => u.id == l.unitId).firstOrNull;
    final each = l.partial && l.unitPrice != null
        ? '${OrderUi.vnd(l.unitPrice)}/chiếc'
        : l.partial
        ? '×${l.wholeQty}'
        : null;
    return switch (l.kind) {
      OrderLineKind.unit => [?l.serial, ?unit?.bucket.label].join(' · '),
      OrderLineKind.lot => 'Đặt trước theo lô · nguyên chiếc',
      OrderLineKind.lotItem => ['Hàng mới chờ lô', ?each].join(' · '),
      OrderLineKind.sku => ['Hàng mới', ?each].join(' · '),
      OrderLineKind.pick => 'Chưa chọn ${Vocab.unit}',
      OrderLineKind.free => [?each].join(),
    };
  }

  Widget _row(OrderLine l) {
    final on = _plan.isPicked(l);
    final qty = on ? _plan.movedQty(l) : l.quantity;
    final amount = l.amountOf(qty);
    final sub = _sub(l);
    final row = OmniMoneyRow(
      key: ValueKey('split-line-${l.id}'),
      leading: _PickMark(on: on),
      title: l.name.isEmpty ? '—' : l.name,
      amount: amount == null ? null : OrderUi.vnd(amount),
      subtitle: sub.isEmpty ? null : Text(sub),
      subtitleMaxLines: 2,
      selected: false,
      semanticsLabel: '${l.name}${on ? ', đã chọn' : ''}',
      onTap: _saving ? null : () => setState(() => _plan = _plan.toggle(l)),
    );
    if (!on || !l.partial) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Padding(
          // Thẳng hàng chữ của dòng (16 + dấu chọn 24 + 12).
          padding: const EdgeInsets.fromLTRB(52, 0, 16, 10),
          child: Row(
            children: [
              InvStepper(
                key: ValueKey('split-qty-${l.id}'),
                value: _plan.qtyOf(l),
                min: 1,
                max: l.wholeQty,
                onChanged: (v) => setState(() => _plan = _plan.withQty(l, v)),
              ),
              const SizedBox(width: 8),
              Text(
                '/ ${l.wholeQty} chiếc',
                style: OmniType.caption.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _plan;
    final d = widget.order;
    final policy = ref.watch(salesPolicyProvider);
    final danger = OmniColors.dangerTextOf(context);
    final groups = <(String, List<OrderLine>)>[
      (Vocab.unitCap, [...p.lines.where((l) => l.kind == OrderLineKind.unit)]),
      ('Hàng mới', [...p.lines.where((l) => l.kind == OrderLineKind.sku)]),
      ('Chờ hàng', [...p.lines.where((l) => l.kind.waiting)]),
      ('Khác', [...p.lines.where((l) => l.kind == OrderLineKind.free)]),
    ];
    String count(int n, double? v) =>
        v == null ? '$n dòng' : '$n dòng · ${OrderUi.vnd(v)}';
    final stayValue = p.stayValue;

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Tách đơn',
        subtitle: '${d.code} · chọn dòng sang đơn mới',
      ),
      footer: FilledButton(
        key: const ValueKey('split-submit'),
        onPressed: p.ready && !_saving ? _submit : null,
        child: Text(_saving ? 'Đang tách…' : 'Tách thành đơn mới'),
      ),
      children: [
        for (final (title, lines) in groups)
          if (lines.isNotEmpty)
            OmniGroupSection(
              key: ValueKey('split-group-$title'),
              title: title,
              dividerIndent: 52,
              children: [for (final l in lines) _row(l)],
            ),
        OmniGroupSection(
          key: const ValueKey('split-summary'),
          children: [
            OmniGroupRow(
              key: const ValueKey('split-new'),
              title: 'Đơn mới',
              value: count(p.newCount, p.newValue),
            ),
            OmniGroupRow(
              key: const ValueKey('split-stay'),
              title: 'Đơn này còn',
              trailing: Flexible(
                child: Text(
                  count(p.stayCount, stayValue),
                  textAlign: TextAlign.right,
                  maxLines: 2,
                  style: OmniType.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.belowPaid
                        ? danger
                        : Theme.of(context).colorScheme.onSurface,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
              ),
            ),
            if (d.paid > 0 && p.priced)
              OmniGroupRow(
                key: const ValueKey('split-paid'),
                title: 'Đã thu, ở lại đơn này',
                value: OrderUi.vnd(d.paid),
              ),
          ],
        ),
        if (p.newHolds && !p.belowPaid && !policy.unlimited)
          OmniGroupSection(
            key: const ValueKey('split-hold'),
            footer: policy.capHint,
            children: [
              OmniGroupRow(
                key: const ValueKey('split-hold-until'),
                title: 'Giữ đến',
                subtitle: 'Đơn mới chưa cọc',
                value: OrderUi.dmy(_holdUntil),
                onTap: _saving ? null : _pickHold,
              ),
            ],
          ),
        if (p.belowPaid && stayValue != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              key: const ValueKey('split-below-paid'),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      LucideIcons.circleAlert,
                      size: OmniIconSize.sm,
                      color: danger,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Đơn này còn ${OrderUi.vnd(stayValue)}, ít hơn số đã '
                      'thu ${OrderUi.vnd(d.paid)}. Bỏ bớt dòng.',
                      style: OmniType.body.copyWith(color: danger),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Dấu chọn đầu dòng: vòng viền khi chưa chọn, tròn đặc + ✓ khi chọn.
class _PickMark extends StatelessWidget {
  const _PickMark({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = OmniColors.primaryFillOf(context);
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? fill : null,
        border: on ? null : Border.all(color: scheme.outline, width: 1.5),
      ),
      child: on
          ? const Icon(
              LucideIcons.check,
              size: 16,
              color: OmniColors.primaryForeground,
            )
          : null,
    );
  }
}
