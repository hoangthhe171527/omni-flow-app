import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_units.dart';
import '../../domain/payment_plan.dart';
import 'order_ui.dart';

/// Tấm "Lịch thu tiền" (Bản Chính đợt 3, artifact `lich-thu`): ba mẫu, từng đợt
/// có tên, số tiền, hạn thu; tổng đơn và phần chưa xếp tính ngay. Trả câu báo
/// khi đã lưu.
Future<String?> openPaymentPlanSheet(
  BuildContext context, {
  required String orderId,
  required OrderUnits order,
}) => showOmniSheet<String>(
  context: context,
  guardInput: true,
  builder: (_) => PaymentPlanSheet(orderId: orderId, order: order),
);

class PaymentPlanSheet extends ConsumerStatefulWidget {
  const PaymentPlanSheet({
    super.key,
    required this.orderId,
    required this.order,
  });

  final String orderId;
  final OrderUnits order;

  @override
  ConsumerState<PaymentPlanSheet> createState() => _PaymentPlanSheetState();
}

class _PaymentPlanSheetState extends ConsumerState<PaymentPlanSheet> {
  late PlanDraft _plan = PlanDraft.of(
    widget.order.plan,
    total: widget.order.grandTotal.round(),
    today: ref.read(inventoryTodayProvider),
  );
  bool _dirty = false;
  bool _saving = false;

  void _set(PlanDraft next) => setState(() {
    _plan = next;
    _dirty = true;
  });

  Future<void> _name(PlanRow r, int no) async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Tên đợt $no',
      confirmLabel: 'Xong',
      initialValue: r.name,
      maxLength: PlanDraft.nameMax,
    );
    if (v != null && mounted) _set(_plan.edit(r.key, name: v.trim()));
  }

  Future<void> _amount(PlanRow r, int no) async {
    final rest = _plan.left + r.amount;
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số tiền đợt $no',
      subtitle: rest > 0 ? 'chưa xếp ${OrderUi.vnd(rest)}' : null,
      initial: r.amount,
    );
    if (v != null && mounted) _set(_plan.edit(r.key, amount: v));
  }

  Future<void> _due(PlanRow r, int no) async {
    final today = _plan.today;
    final due = r.dueOn ?? today;
    final v = await pickOmniDate(
      context: context,
      initialDate: due,
      // Đợt cọc có thể đã tới hạn trước hôm nay.
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 3, today.month, today.day),
      helpText: 'Hạn thu đợt $no',
    );
    if (v != null && mounted) _set(_plan.edit(r.key, dueOn: v));
  }

  Future<void> _save(List<Map<String, Object?>> body, String done) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await saveOrderPaymentPlan(ref, widget.orderId, body);
      if (mounted) Navigator.of(context).pop(done);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _plan;
    final d = widget.order;
    final error = p.error;
    return OmniSheetGuard(
      draftKind: 'orders.payment_plan',
      draftScope: widget.orderId,
      keepDraft: false,
      length: OmniSheetLength.short,
      isDirty: () => _dirty,
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Lịch thu tiền',
          subtitle: [
            d.code,
            if (d.customerName.isNotEmpty) d.customerName,
          ].join(' · '),
          closeButton: const OmniSheetCloseButton(key: ValueKey('plan-close')),
        ),
        footer: FilledButton(
          key: const ValueKey('plan-save'),
          onPressed: error != null || _saving
              ? null
              : () => _save(p.body, 'Đã lưu lịch thu ${p.rows.length} đợt.'),
          child: Text(
            _saving
                ? 'Đang lưu…'
                : p.rows.isEmpty
                ? 'Lưu lịch thu'
                : 'Lưu ${p.rows.length} đợt',
          ),
        ),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in PlanTemplate.values)
                OmniChoicePill(
                  key: ValueKey('plan-template-${t.name}'),
                  label: t.label,
                  selected: false,
                  onTap: _saving
                      ? null
                      : () => _set(p.apply(t, deliverOn: d.deliverOn)),
                ),
            ],
          ),
          for (final (i, r) in p.rows.indexed)
            OmniGroupSection(
              key: ValueKey('plan-row-${i + 1}'),
              title: 'Đợt ${i + 1}',
              dividerIndent: 16,
              children: [
                OmniGroupRow(
                  key: ValueKey('plan-name-${i + 1}'),
                  title: r.name.isEmpty ? 'Đặt tên đợt' : r.name,
                  onTap: () => _name(r, i + 1),
                ),
                OmniGroupRow(
                  key: ValueKey('plan-amount-${i + 1}'),
                  title: 'Số tiền',
                  value: r.amount > 0 ? OrderUi.vnd(r.amount) : 'Nhập',
                  onTap: () => _amount(r, i + 1),
                ),
                OmniGroupRow(
                  key: ValueKey('plan-due-${i + 1}'),
                  title: 'Hạn thu',
                  value: r.dueOn == null ? 'Chọn' : OrderUi.dmy(r.dueOn!),
                  onTap: () => _due(r, i + 1),
                ),
                if (p.rows.length > 1)
                  OmniGroupRow(
                    key: ValueKey('plan-remove-${i + 1}'),
                    title: 'Bỏ đợt ${i + 1}',
                    destructive: true,
                    onTap: () => _set(p.remove(r.key)),
                  ),
              ],
            ),
          if (p.canAdd)
            OmniGroupSection(
              children: [
                OmniGroupRow.add(
                  key: const ValueKey('plan-add'),
                  title: 'Thêm đợt',
                  onTap: () => _set(p.add()),
                ),
              ],
            ),
          OmniGroupSection(
            key: const ValueKey('plan-sum'),
            dividerIndent: 16,
            children: [
              OmniGroupRow(title: 'Tổng đơn', value: OrderUi.vnd(p.total)),
              OmniGroupRow(title: 'Đã xếp lịch', value: OrderUi.vnd(p.planned)),
              OmniGroupRow(
                title: p.left < 0 ? 'Vượt tổng đơn' : 'Chưa xếp lịch',
                value: OrderUi.vnd(p.left.abs()),
              ),
            ],
          ),
          if (error != null && (p.rows.isNotEmpty || _dirty))
            Semantics(
              liveRegion: true,
              child: OmniBanner(
                key: const ValueKey('plan-error'),
                tone: OmniBannerTone.warning,
                message: error,
              ),
            ),
          if (d.plan.isNotEmpty)
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('plan-clear'),
                  title: 'Bỏ lịch thu',
                  destructive: true,
                  onTap: _saving
                      ? null
                      : () => _save(const [], 'Đã bỏ lịch thu.'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
