import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../application/nk_actions.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';
import '../domain/nk_pay_sources.dart';
import 'widgets/nk_fields.dart';
import 'widgets/nk_pay_sources.dart';

/// Ghi tiền cược (artifact nk-deposit-add, web `DepositDialog`): tiền cược là
/// số chính, ngày, tài khoản nộp (bắt buộc khi công ty có tài khoản; chỉ một
/// tài khoản thì chọn sẵn), nộp cho, ghi chú. Khay tự ghi
/// (`POST /nk/lots/{id}/deposits`): lỗi 422 hiện dưới đúng ô, xong trả lô mới.
Future<NkLot?> showNkDepositAddSheet(
  BuildContext context, {
  required NkLot lot,
  required String today,
  String? holder,
}) => showOmniSheet<NkLot>(
  context: context,
  guardInput: true,
  builder: (_) => _DepositAddSheet(lot: lot, today: today, holder: holder),
);

/// Ghi hoàn (artifact nk-deposit): Hoàn đủ / Bị trừ một chạm; 0 ≤ số nhận ≤
/// cược; tài khoản nhận lại bắt buộc khi số nhận > 0 và công ty có tài khoản;
/// phần bị trừ thành khoản "Phí trừ cược vỏ container". "Xoá cược" (chỉ khi
/// Chờ hoàn) hỏi lại trước.
Future<NkLot?> showNkDepositReturnSheet(
  BuildContext context, {
  required NkLot lot,
  required NkDeposit deposit,
  required String today,
}) => showOmniSheet<NkLot>(
  context: context,
  guardInput: true,
  builder: (_) => _DepositReturnSheet(lot: lot, deposit: deposit, today: today),
);

/// Lỗi 422 có ô trên khay → dưới ô; lỗi khác (`id`: cược đã hoàn…) hoặc lỗi
/// mạng → băng đầu khay.
(Map<String, String>, String?) _split(Object e, Set<String> shown) {
  final errs = nkFieldErrors(e);
  if (errs.isEmpty) return (const {}, nkErrorText(e));
  final other = errs.entries.where((x) => !shown.contains(x.key));
  return (errs, other.isEmpty ? null : other.first.value);
}

/// Tải tài khoản tiền một lần cho khay; một tài khoản → chọn sẵn (web
/// `soleAccount`).
mixin _Accounts<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  List<MoneyAccount>? accounts;
  MoneyAccount? account;

  /// Id chọn sẵn (cược đã nộp từ tài khoản nào).
  String? get preferredAccount => null;

  @override
  void initState() {
    super.initState();
    khoMoneyAccounts(ref).then((all) {
      if (!mounted) return;
      setState(() {
        accounts = all;
        account =
            all.where((a) => a.id == preferredAccount).firstOrNull ??
            (all.length == 1 ? all.single : null);
      });
    });
  }

  /// Công ty có tài khoản mà chưa chọn.
  bool get accountMissing => (accounts?.isNotEmpty ?? false) && account == null;
}

class _DepositAddSheet extends ConsumerStatefulWidget {
  const _DepositAddSheet({
    required this.lot,
    required this.today,
    required this.holder,
  });

  final NkLot lot;
  final String today;
  final String? holder;

  @override
  ConsumerState<_DepositAddSheet> createState() => _DepositAddSheetState();
}

class _DepositAddSheetState extends ConsumerState<_DepositAddSheet>
    with _Accounts {
  int _amount = 0;
  late String _date = widget.today;
  late String? _holder = widget.holder;
  String? _note;
  bool _busy = false;
  Map<String, String> _errors = const {};
  String? _error;

  /// Bản Chính đợt 5: cược trả từ nhiều tài khoản; `null` = một tài khoản
  /// ([account]).
  List<NkPaySrc>? _multi;

  List<NkPaySrc> get _rows => _multi ?? [NkPaySrc(accountId: account?.id)];

  void _setRows(List<NkPaySrc> v) => setState(() {
    _errors = {..._errors}..remove('pays');
    if (v.length > 1) {
      _multi = v;
      return;
    }
    _multi = null;
    final id = v.single.accountId;
    account = id == null
        ? null
        : (accounts ?? const <MoneyAccount>[])
                  .where((a) => a.id == id)
                  .firstOrNull ??
              account;
  });

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Tiền cược (₫)',
      initial: _amount,
    );
    if (v != null && mounted) setState(() => _amount = v);
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _errors = const {};
      _error = null;
    });
    try {
      final lot = await ref
          .read(nkActionsProvider)
          .addDeposit(
            widget.lot.id,
            amount: _amount,
            date: _date,
            holder: _holder,
            accountId: _multi?.first.accountId ?? account?.id,
            note: _note,
            pays: _multi == null ? null : nkPaySourcesList(_multi!, _date),
          );
      if (mounted) Navigator.of(context).pop(lot);
    } on Object catch (e) {
      if (!mounted) return;
      final (errs, banner) = _split(e, const {
        'amount',
        'date',
        'account_id',
        'holder',
        'note',
        'pays',
      });
      setState(() {
        _busy = false;
        _errors = errs;
        _error = banner;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final payErr =
        _errors['pays'] ??
        (_multi == null ? null : nkPaySourcesProblem(_multi!, _amount));
    final ok =
        _amount > 0 &&
        (_multi == null ? !accountMissing : payErr == null) &&
        !_busy;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Ghi tiền cược',
        subtitle: [widget.lot.code, ?widget.lot.container].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-deposit-save'),
        onPressed: ok ? _save : null,
        child: Text(
          _amount > 0
              ? 'Ghi tiền cược · ${NkFormat.vnd(_amount)}'
              : 'Ghi tiền cược',
        ),
      ),
      children: [
        if (_error case final e?) ...[
          OmniBanner(tone: OmniBannerTone.danger, message: e),
          const SizedBox(height: OmniSpacing.md),
        ],
        NkAmountHero(
          key: const ValueKey('nk-deposit-amount'),
          text: _amount > 0 ? NkFormat.vnd(_amount) : 'Nhập số tiền',
          empty: _amount == 0,
          caption: 'Tiền cược (₫) · được hoàn, không vào giá vốn',
          semanticsLabel: 'Tiền cược ${NkFormat.vnd(_amount)}',
          error: _errors['amount'],
          onTap: _busy ? null : _pickAmount,
        ),
        OmniGroupSection(
          children: [
            NkDateRow(
              keyName: 'nk-deposit-date',
              title: 'Ngày',
              value: _date,
              today: widget.today,
              error: _errors['date'],
              enabled: !_busy,
              onPicked: (v) => setState(() => _date = v),
            ),
            ...nkPaySourceRows(
              context,
              keyPrefix: 'nk-deposit-pay',
              singleKey: 'nk-deposit-account',
              title: 'Tài khoản nộp',
              rows: _rows,
              total: _amount,
              accounts: accounts ?? const [],
              enabled: !_busy,
              error: _multi == null ? _errors['account_id'] : payErr,
              onChanged: _setRows,
            ),
            NkTextRow(
              keyName: 'nk-deposit-holder',
              title: 'Nộp cho',
              value: _holder,
              maxLength: 120,
              enabled: !_busy,
              error: _errors['holder'],
              onChanged: (v) => setState(() => _holder = v),
            ),
            NkTextRow(
              keyName: 'nk-deposit-note',
              title: 'Ghi chú',
              value: _note,
              enabled: !_busy,
              error: _errors['note'],
              onChanged: (v) => setState(() => _note = v),
            ),
          ],
        ),
      ],
    );
  }
}

class _DepositReturnSheet extends ConsumerStatefulWidget {
  const _DepositReturnSheet({
    required this.lot,
    required this.deposit,
    required this.today,
  });

  final NkLot lot;
  final NkDeposit deposit;
  final String today;

  @override
  ConsumerState<_DepositReturnSheet> createState() =>
      _DepositReturnSheetState();
}

class _DepositReturnSheetState extends ConsumerState<_DepositReturnSheet>
    with _Accounts {
  late int _returned = widget.deposit.amount;
  late String _date = widget.today;
  String? _reason;
  List<NkPaySrc>? _multi;
  bool _busy = false;
  Map<String, String> _errors = const {};
  String? _error;

  List<NkPaySrc> get _rows => _multi ?? [NkPaySrc(accountId: account?.id)];

  void _setRows(List<NkPaySrc> v) => setState(() {
    _errors = {..._errors}..remove('pays');
    if (v.length > 1) {
      _multi = v;
      return;
    }
    _multi = null;
    final id = v.single.accountId;
    account = id == null
        ? null
        : (accounts ?? const <MoneyAccount>[])
                  .where((a) => a.id == id)
                  .firstOrNull ??
              account;
  });

  @override
  String? get preferredAccount => widget.deposit.accountId;

  int get _cut => widget.deposit.amount - _returned;

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số tiền nhận lại (₫)',
      subtitle: 'Cược ${NkFormat.vnd(widget.deposit.amount)}',
      initial: _returned,
    );
    if (v == null || !mounted) return;
    setState(() {
      if (v > widget.deposit.amount) {
        _errors = {'returned': 'Số nhận lại không quá số cược.'};
      } else {
        _returned = v;
        _errors = const {};
      }
    });
  }

  Future<void> _run(
    Future<NkLot> Function(NkActions a) run, {
    Set<String> shown = const {'returned', 'date', 'account_id', 'reason'},
  }) async {
    setState(() {
      _busy = true;
      _errors = const {};
      _error = null;
    });
    try {
      final lot = await run(ref.read(nkActionsProvider));
      if (mounted) Navigator.of(context).pop(lot);
    } on Object catch (e) {
      if (!mounted) return;
      final (errs, banner) = _split(e, shown);
      setState(() {
        _busy = false;
        _errors = shown.isEmpty ? const {} : errs;
        _error = banner;
      });
    }
  }

  Future<void> _save() => _run(
    (a) => a.returnDeposit(
      widget.lot.id,
      widget.deposit.id,
      returned: _returned,
      date: _date,
      accountId: _returned > 0
          ? (_multi == null ? account?.id : _multi!.first.accountId)
          : null,
      reason: _cut > 0 ? _reason : null,
      pays: _returned > 0 && _multi != null
          ? nkPaySourcesList(_multi!, _date)
          : null,
    ),
    shown: const {'returned', 'date', 'account_id', 'reason', 'pays'},
  );

  Future<void> _delete() async {
    final d = widget.deposit;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá khoản cược ${NkFormat.vnd(d.amount)}?',
      message: [?d.holder, widget.lot.code, 'chờ hoàn'].join(' · '),
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (ok && mounted) {
      await _run((a) => a.deleteDeposit(widget.lot.id, d.id), shown: const {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.deposit;
    final paysErr = _returned > 0
        ? (_errors['pays'] ??
              (_multi == null ? null : nkPaySourcesProblem(_multi!, _returned)))
        : null;
    final needAccount = _returned > 0 && _multi == null && accountMissing;
    final ok =
        !_busy &&
        _returned >= 0 &&
        _returned <= d.amount &&
        !needAccount &&
        paysErr == null;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Ghi hoàn',
        subtitle: [?d.holder, NkFormat.vnd(d.amount)].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-return-save'),
        onPressed: ok ? _save : null,
        child: Text('Ghi hoàn · ${NkFormat.vnd(_returned)}'),
      ),
      children: [
        if (_error case final e?) ...[
          OmniBanner(tone: OmniBannerTone.danger, message: e),
          const SizedBox(height: OmniSpacing.md),
        ],
        OmniSegmented(
          key: const ValueKey('nk-return-mode'),
          labels: const ['Hoàn đủ', 'Bị trừ'],
          index: _cut > 0 ? 1 : 0,
          onChanged: (i) {
            if (_busy) return;
            if (i == 0) {
              setState(() {
                _returned = d.amount;
                _errors = const {};
              });
            } else {
              _pickAmount();
            }
          },
        ),
        NkAmountHero(
          key: const ValueKey('nk-return-amount'),
          text: NkFormat.vnd(_returned),
          caption: _cut > 0
              ? 'Bị trừ ${NkFormat.vnd(_cut)} thành Phí trừ cược vỏ container'
              : 'Số tiền nhận lại (₫)',
          semanticsLabel: 'Số tiền nhận lại ${NkFormat.vnd(_returned)}',
          error: _errors['returned'],
          onTap: _busy ? null : _pickAmount,
        ),
        OmniGroupSection(
          children: [
            NkDateRow(
              keyName: 'nk-return-date',
              title: 'Ngày',
              value: _date,
              today: widget.today,
              error: _errors['date'],
              enabled: !_busy,
              onPicked: (v) => setState(() => _date = v),
            ),
            if (_returned > 0)
              ...nkPaySourceRows(
                context,
                keyPrefix: 'nk-return-pay',
                singleKey: 'nk-return-account',
                title: 'Tài khoản nhận lại',
                rows: _rows,
                total: _returned,
                accounts: accounts ?? const [],
                enabled: !_busy,
                error: _multi == null ? _errors['account_id'] : paysErr,
                onChanged: _setRows,
              ),
            if (_cut > 0)
              NkTextRow(
                keyName: 'nk-return-reason',
                title: 'Lý do bị trừ',
                value: _reason,
                enabled: !_busy,
                error: _errors['reason'],
                onChanged: (v) => setState(() => _reason = v),
              ),
          ],
        ),
        const SizedBox(height: OmniSpacing.sm),
        Center(
          child: TextButton(
            key: const ValueKey('nk-deposit-delete'),
            onPressed: _busy ? null : _delete,
            style: TextButton.styleFrom(
              foregroundColor: OmniColors.dangerTextOf(context),
            ),
            child: const Text('Xoá cược'),
          ),
        ),
      ],
    );
  }
}
