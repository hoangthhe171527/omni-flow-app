import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/application/kho_moi_providers.dart';
import '../../inventory/domain/inventory_models.dart';
import '../../inventory/inventory.dart' show showMoneyKeypad;
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_forwarders.dart';
import '../domain/nk_models.dart';
import 'widgets/nk_fields.dart';

/// Mở "Nhập bảng kê phí" của [forwarder] — màn đẩy toàn màn. Trả true khi
/// đã ghi.
Future<bool?> openNkBillForm(
  BuildContext context, {
  required NkForwarder forwarder,
}) => Navigator.of(context, rootNavigator: true).push<bool>(
  omniPageRoute(
    context: context,
    fullscreenDialog: true,
    builder: (_) => NkBillFormPage(forwarder: forwarder),
  ),
);

/// Nhập bảng kê phí (artifact nk-bill, duyệt 07/12/2026; web `BillDialog`):
/// tổng phí đại lý báo là số chính (chạm để sửa), ngày báo phí, ghi chú
/// (`no`: số bảng kê, hoá đơn…); cách chia Chia đều mỗi lô · Theo số cây ·
/// Theo tiền yên · Theo số container · Tự nhập; CHỈ lô gán đại lý này (API
/// chặn lô khác), lô đã có bảng kê bị khoá; bảng kê thay khoản "dịch vụ hải
/// quan" dự kiến của lô. "Ghi công nợ · X" = `PUT /nk/forwarders/{id}/bills`
/// (Idempotency-Key), 422 `split` dưới mục lô.
class NkBillFormPage extends ConsumerStatefulWidget {
  const NkBillFormPage({super.key, required this.forwarder});

  final NkForwarder forwarder;

  @override
  ConsumerState<NkBillFormPage> createState() => _NkBillFormPageState();
}

class _NkBillFormPageState extends ConsumerState<NkBillFormPage> {
  int _amount = 0;
  late String _date = ref.read(nkTodayProvider);
  String? _no;
  NkBillSplitBy _by = NkBillSplitBy.equal;
  Set<String>? _chosen;
  Map<String, int> _manual = const {};

  bool _touched = false;
  bool _busy = false;
  bool _done = false;
  bool _tried = false;
  Map<String, String> _errors = const {};
  String? _formError;

  NkForwarder get _f => widget.forwarder;

  void _edit(VoidCallback f) => setState(() {
    f();
    _touched = true;
  });

  NkBillPlan _plan(List<NkLot> lots) => NkBillPlan(
    forwarder: _f,
    lots: lots,
    chosen: _chosen ??= NkBillPlan.defaults(_f, lots),
    by: _by,
    manual: _manual,
    amount: _amount,
  );

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Tổng phí đại lý báo (đ)',
      initial: _amount,
    );
    if (v != null && mounted) {
      _edit(() {
        _amount = v;
        _errors = {..._errors}..remove('amount');
      });
    }
  }

  Future<void> _pickPart(NkLot l, int current) async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Phần chia cho lô ${l.code}',
      subtitle: 'Tổng phí ${NkFormat.vnd(_amount)}',
      initial: current,
    );
    if (v != null && mounted) _edit(() => _manual = {..._manual, l.id: v});
  }

  Future<void> _save(NkBillPlan plan) async {
    if (_busy) return;
    if (plan.problem != null) {
      setState(() => _tried = true);
      return;
    }
    final closed = plan.on.where((l) => l.closed).isNotEmpty;
    setState(() {
      _busy = true;
      _errors = const {};
      _formError = null;
    });
    try {
      await ref
          .read(nkActionsProvider)
          .saveBill(_f.id, plan.body(date: _date, no: _no));
      if (!mounted) return;
      setState(() => _done = true);
      showOmniToast(
        context,
        'Đã ghi công nợ ${NkFormat.vnd(plan.amount)} cho ${plan.parts.length} '
        'lô.${closed ? ' Lô cần chốt lại giá vốn.' : ''}',
      );
      Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      setState(() {
        _busy = false;
        _errors = {
          for (final x in errs.entries)
            x.key.startsWith('split') ? 'split' : x.key: x.value,
        };
        _formError = errs.isEmpty
            ? nkErrorText(e)
            : errs.keys.any(
                (k) => k.startsWith('split') || k == 'amount' || k == 'date',
              )
            ? null
            : errs.values.first;
      });
    }
  }

  Future<void> _confirmLeave() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Rời trang?',
      message: 'Các thay đổi chưa lưu sẽ mất.',
      confirmLabel: 'Rời trang',
      destructive: true,
    );
    if (ok && mounted) {
      setState(() => _done = true);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final lots = ref.watch(nkLotsProvider);
    final title = 'Nhập bảng kê phí';
    if (!lots.hasValue) {
      return Scaffold(
        appBar: OmniAppBar(title: title, subtitle: _f.name, close: true),
        body: lots.hasError
            ? OmniErrorView(
                error: lots.error!,
                onRetry: () => ref.invalidate(nkLotsProvider),
              )
            : const OmniSkeletonList(count: 5, height: 56),
      );
    }
    final plan = _plan(lots.value!);
    return PopScope(
      canPop: _done || _busy || !_touched,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(
          title: title,
          subtitle: _f.name,
          showAccount: false,
          close: true,
        ),
        body: _form(context, plan),
      ),
    );
  }

  Widget _form(BuildContext context, NkBillPlan plan) {
    final today = ref.watch(nkTodayProvider);
    final scheme = Theme.of(context).colorScheme;
    final danger = OmniColors.dangerTextOf(context);
    final ok = plan.problem == null;
    final dock = OmniBottomDock(
      key: const ValueKey('nk-bill-dock'),
      action: OmniTintedButtons(
        child: FilledButton(
          key: const ValueKey('nk-bill-save'),
          onPressed: ok && !_busy ? () => _save(plan) : null,
          child: Text(
            _busy
                ? 'Đang ghi…'
                : _amount > 0
                ? 'Ghi công nợ · ${NkFormat.vnd(_amount)}'
                : 'Ghi công nợ',
            maxLines: 1,
            softWrap: false,
          ),
        ),
      ),
    );
    final manual = _by == NkBillSplitBy.manual;
    String? billDate(NkLot l) => _f.bills
        .where((b) => b.split.any((s) => s.lotId == l.id))
        .firstOrNull
        ?.date;
    return OmniDockLayer(
      dock: dock,
      body: ListView(
        key: const ValueKey('nk-bill-form'),
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          OmniDockLayer.listBottom(context),
        ),
        children: [
          if (_formError case final e?) ...[
            OmniBanner(
              key: const ValueKey('nk-bill-error'),
              tone: OmniBannerTone.danger,
              title: 'Chưa lưu được',
              message: e,
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          NkAmountHero(
            key: const ValueKey('nk-bill-amount'),
            text: _amount == 0 ? 'Nhập tổng phí' : NkFormat.vnd(_amount),
            empty: _amount == 0,
            caption: 'Tổng phí đại lý báo · chạm để sửa',
            semanticsLabel: 'Tổng phí ${NkFormat.vnd(_amount)}',
            error:
                _errors['amount'] ??
                (_tried && _amount <= 0 ? 'Nhập tổng phí.' : null),
            onTap: _busy ? null : _pickAmount,
          ),
          OmniGroupSection(
            children: [
              NkDateRow(
                keyName: 'nk-bill-date',
                title: 'Ngày báo phí',
                value: _date,
                today: today,
                enabled: !_busy,
                error: _errors['date'],
                onPicked: (v) => _edit(() => _date = v),
              ),
              NkTextRow(
                keyName: 'nk-bill-no',
                title: 'Ghi chú',
                value: _no,
                maxLength: NkFwdLimits.billNo,
                enabled: !_busy,
                error: _errors['no'],
                onChanged: (v) => _edit(() => _no = v),
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          const OmniGroupHeader(title: 'Cách chia'),
          Wrap(
            key: const ValueKey('nk-bill-by'),
            spacing: OmniSpacing.sm,
            runSpacing: OmniSpacing.sm,
            children: [
              for (final b in NkBillSplitBy.values)
                OmniChoicePill(
                  key: ValueKey('nk-bill-by-${b.wire}'),
                  label: b.label,
                  selected: b == _by,
                  onTap: _busy
                      ? null
                      : () => _edit(() {
                          // Sang Tự nhập: điền sẵn phần đang chia để sửa tiếp.
                          if (b == NkBillSplitBy.manual && _by != b) {
                            _manual = {
                              ..._manual,
                              for (final l in plan.on) l.id: plan.partOf(l),
                            };
                          }
                          _by = b;
                        }),
                ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('nk-bill-lots'),
            title: 'Lô gán ${_f.name}',
            trailingTitle: Text(
              '${plan.on.length}/${plan.rows.length} chọn',
              style: OmniType.caption.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: OmniType.tabular,
              ),
            ),
            children: [
              for (final l in plan.rows)
                () {
                  final locked = plan.locked(l);
                  final on = !locked && plan.chosen.contains(l.id);
                  final part = plan.partOf(l);
                  final fee = _f.feeByLot[l.id];
                  final date = locked ? billDate(l) : null;
                  return OmniGroupRow(
                    key: ValueKey('nk-bill-lot-${l.id}'),
                    leading: OmniCheckMark(checked: on, enabled: !locked),
                    title: l.code,
                    subtitle: locked
                        ? [
                            'Đã có bảng kê',
                            if (date != null) NkFormat.dayMonth(date),
                          ].join(' ')
                        : [
                            '${NkFormat.number(nkLotAllUnits(l))} ${Vocab.unit}',
                            if (l.goodsYen != null)
                              NkFormat.fx(l.goodsYen!, l.fxCurrency),
                            if (_by == NkBillSplitBy.container)
                              '${nkContainerCount(l.container)} container',
                            if ((fee?.estimate ?? 0) > 0)
                              'thay dự kiến ${NkFormat.vnd(fee!.estimate)}',
                          ].join(' · '),
                    chevron: false,
                    trailing: locked
                        ? Icon(
                            LucideIcons.lock,
                            size: OmniIconSize.sm,
                            color: scheme.onSurfaceVariant,
                          )
                        : on && manual
                        ? TextButton(
                            key: ValueKey('nk-bill-part-${l.id}'),
                            onPressed: _busy ? null : () => _pickPart(l, part),
                            child: Text(
                              NkFormat.vnd(part),
                              style: TextStyle(fontFeatures: OmniType.tabular),
                            ),
                          )
                        : Text(
                            on ? NkFormat.vnd(part) : '—',
                            style: OmniType.body.copyWith(
                              fontWeight: FontWeight.w600,
                              fontFeatures: OmniType.tabular,
                            ),
                          ),
                    semanticsLabel: [
                      l.code,
                      if (locked) 'đã có bảng kê, không chọn được',
                      if (on) 'đã chọn, ${NkFormat.vnd(part)}',
                    ].join(', '),
                    onTap: locked || _busy
                        ? null
                        : () => _edit(() {
                            final next = {...plan.chosen};
                            on ? next.remove(l.id) : next.add(l.id);
                            _chosen = next;
                          }),
                  );
                }(),
              if (plan.rows.isEmpty)
                OmniGroupRow(
                  title: 'Chưa có lô nào gán ${_f.name}.',
                  chevron: false,
                ),
            ],
          ),
          Padding(
            key: const ValueKey('nk-bill-sum'),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Text(
              plan.totalLine,
              style: OmniType.caption.copyWith(
                color: plan.diff == 0 && plan.parts.isNotEmpty
                    ? OmniColors.successTextOf(context)
                    : danger,
                fontWeight: FontWeight.w600,
                fontFeatures: OmniType.tabular,
              ),
            ),
          ),
          if ((_errors['split'] ??
                  (_tried && _amount > 0 ? plan.problem : null))
              case final e?) ...[
            const SizedBox(height: OmniSpacing.md),
            OmniBanner(
              key: const ValueKey('nk-bill-split-error'),
              tone: OmniBannerTone.danger,
              message: e,
            ),
          ],
        ],
      ),
    );
  }
}

/// Mở "Ghi đã trả" / "Sửa thanh toán" bảng kê [bill] (artifact nk-bill-pay;
/// web `BillPayDialog`). Trả true khi đã ghi.
Future<bool?> showNkBillPaySheet(
  BuildContext context, {
  required NkForwarder forwarder,
  required NkBill bill,
}) => showOmniSheet<bool>(
  context: context,
  builder: (_) => _BillPaySheet(forwarder: forwarder, bill: bill),
);

/// Ngày trả (không sau hôm nay, không tháng khoá sổ) + 1–10 dòng "Trả từ
/// tài khoản" có tổng bằng bảng kê ("Đủ" / "Còn thiếu" / "Thừa"). `POST
/// /nk/forwarders/{id}/bills/{bill}/pay` (Idempotency-Key); 422 dưới ô.
class _BillPaySheet extends ConsumerStatefulWidget {
  const _BillPaySheet({required this.forwarder, required this.bill});

  final NkForwarder forwarder;
  final NkBill bill;

  @override
  ConsumerState<_BillPaySheet> createState() => _BillPaySheetState();
}

class _BillPaySheetState extends ConsumerState<_BillPaySheet> {
  late String _paidAt = widget.bill.paidAt ?? ref.read(nkTodayProvider);
  late List<NkPayRow> _rows = widget.bill.paid && widget.bill.pays.isNotEmpty
      ? [
          for (final p in widget.bill.pays)
            (accountId: p.accountId, amount: p.amount),
        ]
      : [(accountId: widget.bill.accountId, amount: widget.bill.amount)];
  List<MoneyAccount> _accounts = const [];
  bool _busy = false;
  Map<String, String> _errors = const {};
  String? _formError;

  NkBill get _b => widget.bill;

  @override
  void initState() {
    super.initState();
    khoMoneyAccounts(ref).then((all) {
      if (mounted) setState(() => _accounts = all);
    });
  }

  MoneyAccount? _account(String? id) =>
      _accounts.where((a) => a.id == id).firstOrNull ??
      (id == null ? null : MoneyAccount(id: id, name: 'Tài khoản đã chọn'));

  int get _sum => _rows.fold(0, (a, r) => a + (r.amount > 0 ? r.amount : 0));

  Map<String, String> get _problems => nkBillPayProblems(
    amount: _b.amount,
    paidAt: _paidAt,
    today: ref.read(nkTodayProvider),
    lockedThrough: ref.read(nkLockedThroughProvider),
    rows: _rows,
  );

  void _set(int i, NkPayRow r) => setState(() {
    _rows = [..._rows]..[i] = r;
    _errors = {..._errors}..remove('pays');
  });

  Future<void> _pickAmount(int i) async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số tiền',
      subtitle: 'Bảng kê ${NkFormat.vnd(_b.amount)}',
      initial: _rows[i].amount,
    );
    if (v != null && mounted) {
      _set(i, (accountId: _rows[i].accountId, amount: v));
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_problems.isNotEmpty) return;
    setState(() {
      _busy = true;
      _errors = const {};
      _formError = null;
    });
    try {
      await ref
          .read(nkActionsProvider)
          .payBill(
            widget.forwarder.id,
            _b.id,
            paidAt: _paidAt,
            pays: [
              for (final r in _rows)
                if (r.amount > 0)
                  NkBillPay(accountId: r.accountId, amount: r.amount),
            ],
          );
      if (!mounted) return;
      showOmniToast(context, 'Đã ghi trả bảng kê.');
      Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      setState(() {
        _busy = false;
        _errors = {
          for (final x in errs.entries)
            x.key.startsWith('pays')
                    ? 'pays'
                    : x.key == 'date'
                    ? 'paid_at'
                    : x.key:
                x.value,
        };
        _formError = errs.isEmpty ? nkErrorText(e) : null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(nkTodayProvider);
    final edit = _b.paid;
    final sum = _sum;
    final enough = sum == _b.amount;
    final probs = _problems;
    // Thiếu / thừa đã nói ở dòng dưới số tiền; dưới các dòng chỉ nêu lỗi còn
    // lại (thiếu tài khoản) hoặc lỗi máy chủ.
    final rowsError = _errors['pays'] ?? (enough ? probs['pays'] : null);
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: edit ? 'Sửa thanh toán' : 'Ghi đã trả',
        subtitle: [
          _b.no.isEmpty ? NkFormat.date(_b.date) : _b.no,
          widget.forwarder.name,
        ].join(' · '),
      ),
      footer: OmniTintedButtons(
        child: FilledButton(
          key: const ValueKey('nk-pay-save'),
          onPressed: _busy || probs.isNotEmpty ? null : _submit,
          child: Text(
            _busy
                ? 'Đang ghi…'
                : '${edit ? 'Lưu thanh toán' : 'Ghi đã trả'} · '
                      '${NkFormat.vnd(_b.amount)}',
            maxLines: 1,
            softWrap: false,
          ),
        ),
      ),
      children: [
        if (_formError case final e?) ...[
          OmniBanner(
            key: const ValueKey('nk-pay-error'),
            tone: OmniBannerTone.danger,
            title: 'Chưa lưu được',
            message: e,
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
        ],
        NkAmountHero(
          key: const ValueKey('nk-pay-amount'),
          text: NkFormat.vnd(_b.amount),
          caption: nkPaySumLine(_b.amount, sum),
          semanticsLabel:
              'Bảng kê ${NkFormat.vnd(_b.amount)}, '
              '${nkPaySumLine(_b.amount, sum)}',
        ),
        OmniGroupSection(
          children: [
            NkDateRow(
              keyName: 'nk-pay-date',
              title: 'Ngày trả',
              value: _paidAt,
              today: today,
              notAfterToday: true,
              enabled: !_busy,
              error: _errors['paid_at'] ?? probs['paid_at'],
              onPicked: (v) => setState(() {
                _paidAt = v;
                _errors = {..._errors}..remove('paid_at');
              }),
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          key: const ValueKey('nk-pay-rows'),
          title: 'Trả từ tài khoản',
          children: [
            for (var i = 0; i < _rows.length; i++) ...[
              NkAccountRow(
                keyName: 'nk-pay-acc-$i',
                title: _rows.length > 1 ? 'Tài khoản ${i + 1}' : 'Tài khoản',
                account: _account(_rows[i].accountId),
                enabled: !_busy,
                onPicked: (a) =>
                    _set(i, (accountId: a?.id, amount: _rows[i].amount)),
              ),
              OmniGroupRow(
                key: ValueKey('nk-pay-amt-$i'),
                title: 'Số tiền',
                value: NkFormat.vnd(_rows[i].amount),
                onTap: _busy ? null : () => _pickAmount(i),
              ),
              if (_rows.length > 1)
                OmniGroupRow(
                  key: ValueKey('nk-pay-del-$i'),
                  title: 'Bỏ dòng ${i + 1}',
                  destructive: true,
                  chevron: false,
                  onTap: _busy
                      ? null
                      : () => setState(() => _rows = [..._rows]..removeAt(i)),
                ),
            ],
            if (_rows.length < NkFwdLimits.pays && !_busy)
              OmniGroupRow.add(
                key: const ValueKey('nk-pay-add'),
                title: 'Thêm tài khoản',
                onTap: () => setState(
                  () => _rows = [
                    ..._rows,
                    (
                      accountId: null,
                      amount: _b.amount - sum > 0 ? _b.amount - sum : 0,
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (rowsError case final e?)
          Padding(
            key: const ValueKey('nk-pay-rows-error'),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Text(
              e,
              style: OmniType.caption.copyWith(
                color: OmniColors.dangerTextOf(context),
              ),
            ),
          ),
      ],
    );
  }
}
