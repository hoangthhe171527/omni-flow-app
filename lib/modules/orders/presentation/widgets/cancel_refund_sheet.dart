import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_units.dart';
import 'order_ui.dart';

/// Tấm "Hoàn tiền khách" của đơn đã huỷ còn nợ khách (Bản Chính đợt 3, artifact
/// `hoan-tien`): trả nốt, trả nhiều lần được. Trả số đã hoàn.
Future<int?> openCancelRefundSheet(
  BuildContext context, {
  required String orderId,
  required OrderUnits order,
}) => showOmniSheet<int>(
  context: context,
  guardInput: true,
  builder: (_) => CancelRefundSheet(orderId: orderId, order: order),
);

class CancelRefundSheet extends ConsumerStatefulWidget {
  const CancelRefundSheet({
    super.key,
    required this.orderId,
    required this.order,
  });

  final String orderId;
  final OrderUnits order;

  @override
  ConsumerState<CancelRefundSheet> createState() => _CancelRefundSheetState();
}

class _CancelRefundSheetState extends ConsumerState<CancelRefundSheet> {
  late final int _owed = widget.order.settlement?.owed ?? 0;
  late int _amount = _owed;
  late DateTime _on = ref.read(inventoryTodayProvider);
  String? _account;
  bool _dirty = false;
  bool _saving = false;

  Future<void> _editAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số tiền hoàn',
      subtitle: 'còn phải trả ${OrderUi.vnd(_owed)}',
      initial: _amount,
    );
    if (v == null || !mounted) return;
    setState(() {
      _amount = v;
      _dirty = true;
    });
  }

  Future<void> _pickAccount(List<MoneyAccount> accounts, String? now) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Từ tài khoản',
      options: [for (final a in accounts) (a.id, a.name)],
      selected: now,
    );
    if (r?.value case final id? when mounted) setState(() => _account = id);
  }

  Future<void> _pickDate() async {
    final today = ref.read(inventoryTodayProvider);
    final v = await pickOmniDate(
      context: context,
      initialDate: _on,
      firstDate: DateTime(today.year - 1),
      lastDate: today,
      helpText: 'Ngày hoàn',
    );
    if (v != null && mounted) setState(() => _on = v);
  }

  Future<void> _save(String? accountId) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await refundCancelledOrder(
        ref,
        widget.orderId,
        amount: _amount,
        on: _on,
        accountId: accountId,
      );
      if (mounted) Navigator.of(context).pop(_amount);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(orderMoneyAccountsProvider);
    final accounts = res.valueOrNull ?? const <MoneyAccount>[];
    final account =
        accounts.where((a) => a.id == _account).firstOrNull ??
        (accounts.length == 1 ? accounts.single : null);
    final over = _amount > _owed;
    final ready =
        _amount > 0 &&
        !over &&
        !res.isLoading &&
        (accounts.isEmpty || account != null);
    final d = widget.order;

    return OmniSheetGuard(
      draftKind: 'orders.cancel_refund',
      draftScope: widget.orderId,
      keepDraft: false,
      length: OmniSheetLength.short,
      isDirty: () => _dirty,
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Hoàn tiền khách',
          subtitle: [
            d.code,
            if (d.customerName.isNotEmpty) d.customerName,
          ].join(' · '),
          closeButton: const OmniSheetCloseButton(
            key: ValueKey('refund-close'),
          ),
        ),
        footer: FilledButton(
          key: const ValueKey('refund-save'),
          onPressed: ready && !_saving ? () => _save(account?.id) : null,
          child: Text(
            _saving
                ? 'Đang ghi…'
                : _amount > 0
                ? 'Hoàn ${OrderUi.vnd(_amount)}'
                : 'Nhập số tiền hoàn',
          ),
        ),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              OmniGroupRow(
                key: const ValueKey('refund-amount'),
                title: 'Số tiền hoàn',
                value: OrderUi.vnd(_amount),
                error: over ? 'Tối đa ${OrderUi.vnd(_owed)}' : null,
                onTap: _editAmount,
              ),
              if (accounts.isNotEmpty)
                OmniGroupRow(
                  key: const ValueKey('refund-account'),
                  title: 'Từ tài khoản',
                  value: account?.name ?? 'Chọn',
                  onTap: () => _pickAccount(accounts, account?.id),
                ),
              OmniGroupRow(
                key: const ValueKey('refund-date'),
                title: 'Ngày hoàn',
                value: OrderUi.dmy(_on),
                onTap: _pickDate,
              ),
            ],
          ),
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              OmniGroupRow(
                title: 'Phải trả lại khách',
                value: OrderUi.vnd(_owed),
              ),
              OmniGroupRow(
                title: 'Còn lại sau lần này',
                value: OrderUi.vnd(over ? 0 : _owed - _amount),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
