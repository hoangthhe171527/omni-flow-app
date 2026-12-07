import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../tasks/domain/ymd.dart';
import '../../application/work_services_providers.dart';
import '../../domain/work_services.dart';
import 'work_pickers.dart';

/// Sheet "Thu tiền" của phiếu dịch vụ (artifact viec-dv-thu; web phần "Thu
/// tiền vào tài khoản + Ngày thu" của hộp phiếu và `ServiceCollectDialog`):
/// số tiền đủ phí (một lần), tài khoản nhận (chỉ có một thì chọn sẵn), ngày
/// thu. `POST /kho/services/{id}/collect` kèm `Idempotency-Key`. Tháng đã khoá
/// sổ → câu khoá sổ dưới ô Ngày thu, nút khoá; 422 hiện dưới đúng ô. Trả true
/// khi đã thu.
Future<bool> showServiceCollectSheet(
  BuildContext context,
  ServiceTicket ticket,
) async =>
    await showOmniSheet<bool>(
      context: context,
      builder: (_) => _CollectSheet(ticket: ticket),
    ) ??
    false;

class _CollectSheet extends ConsumerStatefulWidget {
  const _CollectSheet({required this.ticket});

  final ServiceTicket ticket;

  @override
  ConsumerState<_CollectSheet> createState() => _CollectSheetState();
}

class _CollectSheetState extends ConsumerState<_CollectSheet> {
  String? _account;
  late String _date = ref.read(workTodayProvider);
  bool _busy = false;
  Map<String, String> _errors = const {};
  String? _general;

  Future<void> _pickAccount(List<WorkMoneyAccount> accounts) async {
    final picked = await showWorkPicker<String>(
      context,
      title: 'Thu tiền vào tài khoản',
      options: [for (final a in accounts) WorkOption(a.id, a.name)],
      selected: _account,
    );
    final v = picked?.value;
    if (v != null && mounted) {
      setState(() {
        _account = v;
        _errors = {..._errors}..remove('account_id');
      });
    }
  }

  Future<void> _pickDate() async {
    final today = VnTime.today();
    final cur = DateTime.tryParse(_date) ?? today;
    final d = await pickOmniDate(
      context: context,
      initialDate: DateTime(cur.year, cur.month, cur.day),
      firstDate: today.subtract(const Duration(days: 730)),
      lastDate: today.add(const Duration(days: 30)),
      helpText: 'Ngày thu',
    );
    if (d != null && mounted) {
      setState(() {
        _date = ymd(d);
        _errors = {..._errors}..remove('date');
      });
    }
  }

  Future<void> _submit(String? account) async {
    if (account == null) {
      setState(() => _errors = {'account_id': 'Chọn tài khoản nhận tiền.'});
      return;
    }
    if (_busy) return;
    setState(() {
      _busy = true;
      _errors = const {};
      _general = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(workServicesActionsProvider)
          .collect(widget.ticket.id, accountId: account, date: _date);
      showOmniToast(null, 'Đã ghi tiền thu vào Sổ quỹ.', messenger: messenger);
      navigator.pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final byField = {
        for (final f in e.errors.keys)
          if (f == 'account_id' || f == 'date')
            f: e.errors[f]!.firstOrNull ?? '',
      };
      setState(() {
        _busy = false;
        _errors = byField;
        _general = byField.isEmpty ? humanError(e) : null;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _general = humanError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.ticket;
    final scheme = Theme.of(context).colorScheme;
    final accountsAsync = ref.watch(workMoneyAccountsProvider);
    final accounts = accountsAsync.valueOrNull ?? const <WorkMoneyAccount>[];
    final picked =
        _account ?? (accounts.length == 1 ? accounts.first.id : null);
    final accountName = accounts
        .where((a) => a.id == picked)
        .map((a) => a.name)
        .firstOrNull;
    final locked = ref.watch(workLockedThroughProvider).valueOrNull;
    final lockError = workMonthLocked(_date, locked)
        ? workPeriodLockedText(locked!)
        : null;
    final today = ref.watch(workTodayProvider);

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Thu tiền',
        subtitle: [t.code, t.customer].where((s) => s.isNotEmpty).join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('svc-collect-submit'),
        onPressed: _busy || lockError != null ? null : () => _submit(picked),
        child: Text('Thu ${Formatters.vnd(t.fee)}', maxLines: 1),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: OmniSpacing.sm),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  Formatters.vnd(t.fee),
                  key: const ValueKey('svc-collect-amount'),
                  maxLines: 1,
                  style: OmniType.moneyHero.copyWith(color: scheme.onSurface),
                ),
              ),
              Text(
                'thu đủ một lần',
                style: OmniType.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('svc-collect-account'),
              title: 'Thu tiền vào tài khoản',
              value: switch (accountsAsync) {
                AsyncError() => 'Chưa tải được',
                AsyncData() => accountName ?? 'Chọn',
                _ => 'Đang tải…',
              },
              error:
                  _errors['account_id'] ??
                  (accountsAsync is AsyncError
                      ? humanError(accountsAsync.error!)
                      : null),
              onTap: _busy || accounts.isEmpty
                  ? null
                  : () => _pickAccount(accounts),
            ),
            OmniGroupRow(
              key: const ValueKey('svc-collect-date'),
              title: 'Ngày thu',
              value: _date == today
                  ? 'Hôm nay, ${workDm(_date)}'
                  : workDmy(_date),
              error: _errors['date'] ?? lockError,
              onTap: _busy ? null : _pickDate,
            ),
          ],
        ),
        const WorkNoteLine(
          icon: LucideIcons.lock,
          text: 'Thu xong thì không đổi tình trạng, số tiền',
        ),
        if (_general != null) WorkErrorLine(text: _general!),
      ],
    );
  }
}
