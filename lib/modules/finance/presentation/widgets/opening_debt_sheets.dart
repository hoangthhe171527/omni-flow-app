import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/thousands_input_formatter.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/finance_providers.dart';
import '../../data/finance_api.dart';
import '../../domain/finance_models.dart';

String _errMsg(Object e) => e is AppException && e.message.trim().isNotEmpty
    ? e.message
    : 'Không lưu được. Thử lại sau.';

String _todayIso(WidgetRef ref) {
  final now = VnTime.now(ref.read(financeClockProvider));
  return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
}

int _parseVnd(String raw) =>
    int.tryParse(raw.replaceAll(RegExp(r'\D'), '')) ?? 0;

/// Sheet thêm khoản công nợ đầu kỳ (`POST /finance/opening-debts`).
Future<void> showAddOpeningDebtSheet(
  BuildContext context,
  WidgetRef ref, {
  required OpeningDebtKind initialKind,
}) => showOmniSheet<void>(
  context: context,
  guardInput: true,
  builder: (_) => _AddOpeningDebtSheet(initialKind: initialKind),
);

class _AddOpeningDebtSheet extends ConsumerStatefulWidget {
  const _AddOpeningDebtSheet({required this.initialKind});

  final OpeningDebtKind initialKind;

  @override
  ConsumerState<_AddOpeningDebtSheet> createState() =>
      _AddOpeningDebtSheetState();
}

class _AddOpeningDebtSheetState extends ConsumerState<_AddOpeningDebtSheet> {
  late OpeningDebtKind _kind = widget.initialKind;
  final _partyCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late final _dateCtrl = TextEditingController(text: _todayIso(ref));
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _partyCtrl.dispose();
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final party = _partyCtrl.text.trim();
    final amount = _parseVnd(_amountCtrl.text);
    final date = _dateCtrl.text.trim();
    if (party.isEmpty) {
      setState(() => _error = 'Nhập tên đối tượng.');
      return;
    }
    if (amount <= 0) {
      setState(() => _error = 'Nhập số tiền đầu kỳ lớn hơn 0.');
      return;
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      setState(() => _error = 'Ngày chốt theo định dạng YYYY-MM-DD.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(financeApiProvider)
          .createOpeningDebt(
            kind: _kind,
            partyName: party,
            amount: amount,
            asOfDate: date,
            partyType: _kind == OpeningDebtKind.receivable
                ? 'customer'
                : 'supplier',
            note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
          );
      ref.read(openingDebtsRevisionProvider.notifier).state++;
      if (mounted) {
        Navigator.of(context).pop();
        showOmniToast(context, 'Đã thêm công nợ đầu kỳ.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = _errMsg(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Thêm công nợ đầu kỳ'),
      footer: FilledButton(
        key: const ValueKey('opening-debt-save'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: _saving ? null : _submit,
        child: Text(_saving ? 'Đang lưu...' : 'Lưu công nợ đầu kỳ'),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: OmniSpacing.sm,
                children: [
                  for (final k in OpeningDebtKind.values)
                    OmniFilterPill(
                      key: ValueKey('opening-debt-add-kind-${k.wire}'),
                      label: k.label,
                      selected: _kind == k,
                      onTap: () => setState(() => _kind = k),
                    ),
                ],
              ),
              const SizedBox(height: OmniSpacing.md),
              TextField(
                key: const ValueKey('opening-debt-party'),
                controller: _partyCtrl,
                decoration: InputDecoration(
                  labelText: _kind == OpeningDebtKind.receivable
                      ? 'Tên khách hàng'
                      : 'Tên nhà cung cấp',
                ),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: OmniSpacing.md),
              TextField(
                key: const ValueKey('opening-debt-amount'),
                controller: _amountCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  ThousandsInputFormatter(),
                ],
                decoration: const InputDecoration(
                  labelText: 'Số tiền đầu kỳ (VND)',
                ),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: OmniSpacing.md),
              TextField(
                key: const ValueKey('opening-debt-date'),
                controller: _dateCtrl,
                decoration: const InputDecoration(
                  labelText: 'Ngày chốt đầu kỳ (YYYY-MM-DD)',
                ),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: OmniSpacing.md),
              TextField(
                key: const ValueKey('opening-debt-note'),
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú (tuỳ chọn)',
                ),
                maxLines: 2,
              ),
              if (error != null) ...[
                const SizedBox(height: OmniSpacing.sm),
                Text(
                  error,
                  style: OmniType.caption.copyWith(
                    color: OmniColors.dangerTextOf(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Sheet ghi thu / ghi trả NCC (hoặc xoá khi chưa phát sinh thanh toán).
Future<void> showOpeningDebtActionSheet(
  BuildContext context,
  WidgetRef ref, {
  required OpeningDebt debt,
  required List<MoneyAccount> accounts,
}) => showOmniSheet<void>(
  context: context,
  guardInput: true,
  builder: (_) => _OpeningDebtActionSheet(debt: debt, accounts: accounts),
);

class _OpeningDebtActionSheet extends ConsumerStatefulWidget {
  const _OpeningDebtActionSheet({required this.debt, required this.accounts});

  final OpeningDebt debt;
  final List<MoneyAccount> accounts;

  @override
  ConsumerState<_OpeningDebtActionSheet> createState() =>
      _OpeningDebtActionSheetState();
}

class _OpeningDebtActionSheetState
    extends ConsumerState<_OpeningDebtActionSheet> {
  late final _amountCtrl = TextEditingController(
    text: widget.debt.remaining > 0 ? '${widget.debt.remaining}' : '',
  );
  late final _dateCtrl = TextEditingController(text: _todayIso(ref));
  final _noteCtrl = TextEditingController();
  late String? _accountId = widget.accounts
      .where((a) => !a.archived)
      .firstOrNull
      ?.id;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _dateCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _recordPayment() async {
    final amount = _parseVnd(_amountCtrl.text);
    final accId = _accountId;
    final date = _dateCtrl.text.trim();
    if (amount <= 0) {
      setState(() => _error = 'Nhập số tiền thanh toán lớn hơn 0.');
      return;
    }
    if (amount > widget.debt.remaining) {
      setState(() => _error = 'Số tiền vượt quá phần còn lại.');
      return;
    }
    if (accId == null || accId.isEmpty) {
      setState(() => _error = 'Chọn nguồn tiền.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(financeApiProvider)
          .recordOpeningDebtPayment(
            debtId: widget.debt.id,
            amount: amount,
            date: date,
            accountId: accId,
            note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
          );
      ref.read(openingDebtsRevisionProvider.notifier).state++;
      if (mounted) {
        Navigator.of(context).pop();
        showOmniToast(context, 'Đã ghi sổ thanh toán.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = _errMsg(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá công nợ đầu kỳ?',
      message: 'Khoản của ${widget.debt.partyName} sẽ bị xoá vĩnh viễn.',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(financeApiProvider).deleteOpeningDebt(widget.debt.id);
      ref.read(openingDebtsRevisionProvider.notifier).state++;
      if (mounted) {
        Navigator.of(context).pop();
        showOmniToast(context, 'Đã xoá khoản công nợ đầu kỳ.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = _errMsg(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.debt;
    final activeAccounts = [
      for (final a in widget.accounts)
        if (!a.archived) a,
    ];
    final error = _error;
    return OmniSheetBody(
      header: OmniSheetHeader(title: d.kind.payActionLabel),
      footer: d.settled
          ? null
          : FilledButton(
              key: const ValueKey('opening-debt-pay-submit'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _busy ? null : _recordPayment,
              child: Text(_busy ? 'Đang lưu...' : 'Xác nhận ghi sổ'),
            ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OmniGroupSection(
                children: [
                  OmniMoneyRow(
                    title: d.partyName,
                    amount: d.settled
                        ? 'Đã xong'
                        : Formatters.money(d.remaining),
                    subtitle: Text(
                      'Chốt ${d.displayDate} · Ban đầu ${Formatters.money(d.amount)}',
                    ),
                  ),
                ],
              ),
              if (!d.settled) ...[
                const SizedBox(height: OmniSpacing.md),
                TextField(
                  key: const ValueKey('opening-debt-pay-amount'),
                  controller: _amountCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    ThousandsInputFormatter(),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Số tiền ghi nhận (VND)',
                  ),
                ),
                const SizedBox(height: OmniSpacing.md),
                TextField(
                  key: const ValueKey('opening-debt-pay-date'),
                  controller: _dateCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Ngày ghi nhận (YYYY-MM-DD)',
                  ),
                ),
                const SizedBox(height: OmniSpacing.md),
                if (activeAccounts.isNotEmpty) ...[
                  Text(
                    'Nguồn tiền',
                    style: OmniType.caption.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: OmniSpacing.xs),
                  Wrap(
                    spacing: OmniSpacing.sm,
                    runSpacing: OmniSpacing.xs,
                    children: [
                      for (final a in activeAccounts)
                        OmniFilterPill(
                          label: a.name,
                          selected: _accountId == a.id,
                          onTap: () => setState(() => _accountId = a.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: OmniSpacing.md),
                ],
                TextField(
                  controller: _noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú (tuỳ chọn)',
                  ),
                ),
              ],
              if (d.paidAmount == 0) ...[
                const SizedBox(height: OmniSpacing.md),
                OmniGroupSection(
                  children: [
                    OmniGroupRow(
                      key: const ValueKey('opening-debt-delete'),
                      icon: LucideIcons.trash2,
                      title: 'Xoá khoản đầu kỳ',
                      destructive: true,
                      onTap: _busy ? null : _delete,
                    ),
                  ],
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: OmniSpacing.sm),
                Text(
                  error,
                  style: OmniType.caption.copyWith(
                    color: OmniColors.dangerTextOf(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
