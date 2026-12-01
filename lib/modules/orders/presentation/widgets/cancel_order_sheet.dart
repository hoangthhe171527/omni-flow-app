import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_list.dart';
import '../../domain/order_units.dart';
import 'order_ui.dart';

/// Sheet "Huỷ đơn đã thu" (artifact Bán hàng Đợt 2 › App › Huỷ đơn; câu 14,
/// 28, 29): Hoàn tiền (phiếu chi trong Sổ chi phí, hoàn được một phần — phần
/// còn lại server tự ghi giữ lại) hoặc Giữ lại cọc; tóm tắt hệ quả ngay trên
/// nút đỏ ghi số tiền. Gửi `PUT /orders/{id}` `{status: cancelled,
/// settlement}` — đợt thu giữ nguyên. Trả `true` khi đã huỷ.
Future<bool> openCancelOrderSheet(
  BuildContext context, {
  required String orderId,
  required OrderUnits order,
}) async {
  final ok = await showOmniSheet<bool>(
    context: context,
    builder: (_) => CancelOrderSheet(orderId: orderId, order: order),
  );
  return ok == true;
}

class CancelOrderSheet extends ConsumerStatefulWidget {
  const CancelOrderSheet({
    super.key,
    required this.orderId,
    required this.order,
  });

  final String orderId;
  final OrderUnits order;

  @override
  ConsumerState<CancelOrderSheet> createState() => _CancelOrderSheetState();
}

class _CancelOrderSheetState extends ConsumerState<CancelOrderSheet> {
  SettlementAction _action = SettlementAction.refund;
  late int _amount = _paid;
  String? _account;
  late DateTime _date = ref.read(inventoryTodayProvider);
  String _note = '';
  bool _saving = false;

  int get _paid => widget.order.paid.round();
  bool get _refund => _action == SettlementAction.refund;
  int get _refunded => _refund ? _amount.clamp(0, _paid) : 0;
  int get _kept => _paid - _refunded;

  Future<void> _editAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số hoàn',
      subtitle: 'tối đa ${OrderUi.vnd(_paid)}',
      initial: _amount,
    );
    if (v != null && mounted) setState(() => _amount = v);
  }

  Future<void> _pickAccount(List<MoneyAccount> accounts) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Chi từ',
      options: [for (final a in accounts) (a.id, a.name)],
      selected: _account,
    );
    if (r != null && mounted) setState(() => _account = r.value);
  }

  Future<void> _pickDate() async {
    final today = ref.read(inventoryTodayProvider);
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(today.year - 1),
      lastDate: today,
    );
    if (d != null && mounted) setState(() => _date = d);
  }

  Future<void> _editNote() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Ghi chú',
      confirmLabel: 'Xong',
      initialValue: _note,
      maxLength: 500,
    );
    if (v != null && mounted) setState(() => _note = v.trim());
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await updateOrder(
        ref,
        widget.orderId,
        status: OrderStatus.cancelled,
        settlement: OrderSettlement(
          action: _action,
          date: _date,
          amount: _refund ? _refunded : null,
          accountId: _refund ? _account : null,
          note: _note,
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final o = widget.order;
    final today = ref.watch(inventoryTodayProvider);
    final accounts =
        ref.watch(orderMoneyAccountsProvider).valueOrNull ??
        const <MoneyAccount>[];
    final accountName = accounts
        .where((a) => a.id == _account)
        .map((a) => a.name)
        .firstOrNull;
    final isToday =
        _date.year == today.year &&
        _date.month == today.month &&
        _date.day == today.day;
    final badAmount = _refund && (_amount <= 0 || _amount > _paid);
    final ready = !_saving && !badAmount && (!_refund || accountName != null);
    final danger = OmniColors.dangerTextOf(context);
    final units = [for (final u in o.units) u.label].join(', ');

    TextStyle rv({bool strong = false}) => OmniType.bodySm.copyWith(
      color: strong ? scheme.onSurface : scheme.onSurfaceVariant,
      fontWeight: strong ? FontWeight.w600 : null,
      fontFeatures: OmniType.tabular,
    );
    Widget line(String k, String v, {Key? key}) => Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(k, style: rv())),
          const SizedBox(width: 12),
          Text(v, style: rv(strong: true)),
        ],
      ),
    );

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Huỷ đơn ${o.code}',
        subtitle: [
          if (o.customerName.isNotEmpty) o.customerName,
          'đã thu ${OrderUi.vnd(_paid)}',
        ].join(' · '),
        closeButton: const OmniSheetCloseButton(key: ValueKey('cancel-close')),
      ),
      footer: FilledButton(
        key: const ValueKey('cancel-save'),
        style: FilledButton.styleFrom(
          backgroundColor: OmniColors.dangerSurface,
          foregroundColor: OmniColors.primaryForeground,
        ),
        onPressed: ready ? _save : null,
        // Nút ghi số tiền ("<Việc> · <số tiền>").
        child: Text(
          _refund
              ? 'Huỷ đơn · hoàn ${OrderUi.vnd(_refunded)}'
              : 'Huỷ đơn · giữ ${OrderUi.vnd(_kept)}',
        ),
      ),
      children: [
        OmniSegmented(
          key: const ValueKey('cancel-action'),
          labels: [for (final a in SettlementAction.values) a.label],
          index: SettlementAction.values.indexOf(_action),
          onChanged: (i) =>
              setState(() => _action = SettlementAction.values[i]),
        ),
        Semantics(
          button: _refund,
          label: _refund
              ? 'Số hoàn ${OrderUi.vnd(_amount)}, chạm để sửa'
              : 'Giữ lại ${OrderUi.vnd(_paid)}',
          excludeSemantics: true,
          child: InkWell(
            key: const ValueKey('cancel-amount'),
            borderRadius: BorderRadius.circular(16),
            onTap: _refund ? _editAmount : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  Text(
                    OrderUi.vnd(_refund ? _amount : _paid),
                    textAlign: TextAlign.center,
                    style: OmniType.moneySheet.copyWith(
                      color: badAmount ? danger : scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _refund
                        ? 'hoàn tối đa ${OrderUi.vnd(_paid)} · chạm để sửa'
                        : 'giữ trên đơn đã huỷ',
                    textAlign: TextAlign.center,
                    style: OmniType.caption.copyWith(
                      color: badAmount ? danger : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        OmniGroupSection(
          children: [
            if (_refund)
              OmniGroupRow(
                key: const ValueKey('cancel-account'),
                title: 'Chi từ',
                value: accountName ?? 'Chọn',
                onTap: () => _pickAccount(accounts),
              ),
            OmniGroupRow(
              key: const ValueKey('cancel-date'),
              title: 'Ngày',
              value: isToday
                  ? 'Hôm nay, ${OrderUi.dm(_date)}'
                  : OrderUi.dmy(_date),
              onTap: _pickDate,
            ),
            OmniGroupRow(
              key: const ValueKey('cancel-note'),
              title: 'Ghi chú',
              subtitle: _note.isEmpty ? null : _note,
              value: _note.isEmpty ? 'Thêm' : null,
              onTap: _editNote,
            ),
          ],
        ),
        // Tóm tắt hệ quả (artifact `.rv`): cây về Còn bán; phiếu chi / tiền
        // giữ lại; đơn đã hoàn không khôi phục được.
        Padding(
          key: const ValueKey('cancel-review'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              if (units.isNotEmpty) line(units, 'về Còn bán'),
              if (_refunded > 0)
                line(
                  'Phiếu chi',
                  OrderUi.vnd(_refunded),
                  key: const ValueKey('cancel-rv-refund'),
                ),
              if (_kept > 0)
                line(
                  'Tiền giữ lại',
                  OrderUi.vnd(_kept),
                  key: const ValueKey('cancel-rv-kept'),
                ),
              if (_refunded > 0) line('Khôi phục đơn', 'không được'),
            ],
          ),
        ),
      ],
    );
  }
}
