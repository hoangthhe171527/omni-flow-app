import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_list.dart';
import '../../domain/payment_plan.dart';
import 'order_ui.dart';

/// Tấm "Ghi thu" (bản mẫu NWUQNP): số tiền to (mặc định = còn phải thu, chạm
/// để sửa bằng bàn phím số), số hay thu ([suggestions]: đợt thu, đợt giao, thu
/// đủ; số đầu điền sẵn), hình thức, ngày, tài khoản nhận (Sổ
/// quỹ), ghi chú → `POST /orders/{id}/payments`. Trả `true` khi đã ghi.
Future<bool> openRecordPaymentSheet(
  BuildContext context, {
  required String orderId,
  required String orderCode,
  required double remaining,
  List<PaySuggestion> suggestions = const [],
}) async {
  final ok = await showOmniSheet<bool>(
    context: context,
    guardInput: true,
    builder: (_) => RecordPaymentSheet(
      orderId: orderId,
      orderCode: orderCode,
      remaining: remaining,
      suggestions: suggestions,
    ),
  );
  return ok == true;
}

class RecordPaymentSheet extends ConsumerStatefulWidget {
  const RecordPaymentSheet({
    super.key,
    required this.orderId,
    required this.orderCode,
    required this.remaining,
    this.suggestions = const [],
  });

  final String orderId;
  final String orderCode;
  final double remaining;
  final List<PaySuggestion> suggestions;

  @override
  ConsumerState<RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends ConsumerState<RecordPaymentSheet> {
  late final List<PaySuggestion> _suggestions = widget.suggestions.isEmpty
      ? paySuggestions(plan: const [], batch: null, remaining: _full)
      : widget.suggestions;
  late int _amount = _suggestions.firstOrNull?.amount ?? _full;
  PaymentMethod _method = PaymentMethod.transfer;
  late DateTime _paidAt = ref.read(inventoryTodayProvider);
  String? _account;
  late String _note = _suggestions.firstOrNull?.note ?? '';
  bool _saving = false;

  int get _full => widget.remaining.round();

  /// Tài khoản nhận (Sổ quỹ, như web `record-payment-dialog`): danh sách
  /// `GET /orders/money-accounts`; thiếu quyền / API cũ → rỗng, ẩn dòng.
  List<MoneyAccount> get _accounts =>
      ref.watch(orderMoneyAccountsProvider).valueOrNull ??
      const <MoneyAccount>[];

  /// Chỉ một tài khoản → chọn sẵn; chọn tay thì theo lựa chọn (còn tồn tại).
  MoneyAccount? _picked(List<MoneyAccount> accounts) =>
      accounts.where((a) => a.id == _account).firstOrNull ??
      (accounts.length == 1 ? accounts.single : null);

  // ---- Nháp (D16): sheet dài — tiền ----
  late final String _initial;

  @override
  void initState() {
    super.initState();
    _initial = jsonEncode(_draft());
  }

  bool _dirty() => jsonEncode(_draft()) != _initial;

  Map<String, Object?> _draft() => {
    'amount': _amount,
    'method': _method.wire,
    'paidAt': _paidAt.toIso8601String(),
    'account': _account,
    'note': _note,
  };

  void _restore(Map<String, Object?> d) => setState(() {
    _amount = (d['amount'] as num?)?.round() ?? _amount;
    _method =
        PaymentMethod.recordable
            .where((m) => m.wire == d['method'])
            .firstOrNull ??
        _method;
    _paidAt = DateTime.tryParse('${d['paidAt']}') ?? _paidAt;
    _account = d['account'] as String? ?? _account;
    _note = d['note'] as String? ?? '';
  });

  Future<void> _editAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số tiền thu',
      subtitle: 'còn phải thu ${OrderUi.vnd(_full)}',
      initial: _amount,
    );
    if (v != null && mounted) setState(() => _amount = v);
  }

  /// Chọn một số hay thu; ghi chú người dùng tự gõ thì giữ nguyên.
  void _suggest(PaySuggestion s) => setState(() {
    if (_note.isEmpty || _suggestions.any((x) => x.note == _note)) {
      _note = s.note;
    }
    _amount = s.amount;
  });

  Future<void> _pickDate() async {
    final today = ref.read(inventoryTodayProvider);
    final d = await pickOmniDate(
      context: context,
      initialDate: _paidAt,
      firstDate: DateTime(today.year - 1),
      // Không thu ở tương lai (như web `paidAtFuture`).
      lastDate: today,
    );
    if (d != null && mounted) setState(() => _paidAt = d);
  }

  Future<void> _pickAccount(List<MoneyAccount> accounts) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản nhận',
      options: [for (final a in accounts) (a.id, a.name)],
      selected: _picked(accounts)?.id,
    );
    if (r?.value case final id? when mounted) setState(() => _account = id);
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

  Future<void> _save(MoneyAccount? account) async {
    // Bấm hai lần trong cùng một khung hình: chỉ một đợt thu.
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await recordOrderPayment(
        ref,
        widget.orderId,
        amount: _amount,
        paidAt: _paidAt,
        method: _method,
        accountId: account?.id,
        note: _note,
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
    final today = ref.watch(inventoryTodayProvider);
    final isToday =
        _paidAt.year == today.year &&
        _paidAt.month == today.month &&
        _paidAt.day == today.day;
    final over = _amount > _full && _full > 0;
    final accounts = _accounts;
    final account = _picked(accounts);
    // Quyết định 8 (Sổ quỹ): có tài khoản để chọn thì bắt buộc chọn; còn
    // đang tải danh sách thì chưa cho ghi (khỏi lọt đợt thu thiếu tài khoản).
    final needAccount =
        ref.watch(orderMoneyAccountsProvider).isLoading ||
        (accounts.isNotEmpty && account == null);

    return OmniSheetGuard(
      draftKind: 'inventory.record_payment',
      draftScope: widget.orderId,
      isDirty: _dirty,
      toDraft: _draft,
      onRestore: _restore,
      summary: () => [
        OrderUi.vnd(_amount),
        _method.label,
        ?account?.name,
        if (_note.isNotEmpty) _note,
      ].join(' · '),
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Ghi thu',
          subtitle: widget.orderCode,
          closeButton: const OmniSheetCloseButton(key: ValueKey('pay-close')),
        ),
        footer: FilledButton(
          key: const ValueKey('pay-save'),
          onPressed: _amount <= 0 || over || needAccount || _saving
              ? null
              : () => _save(account),
          // Nút mang số tiền ("<Việc> · <số tiền>").
          child: Text(
            _amount > 0 ? 'Ghi thu · ${OrderUi.vnd(_amount)}' : 'Ghi thu',
          ),
        ),
        children: [
          Semantics(
            button: true,
            label: 'Số tiền thu ${OrderUi.vnd(_amount)}, chạm để sửa',
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey('pay-amount'),
              borderRadius: BorderRadius.circular(16),
              onTap: _editAmount,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  children: [
                    Text(
                      OrderUi.vnd(_amount),
                      textAlign: TextAlign.center,
                      style: OmniType.moneyHero.copyWith(
                        color: over
                            ? OmniColors.dangerTextOf(context)
                            : scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      over
                          ? 'Nhiều hơn số còn phải thu'
                          : 'còn phải thu ${OrderUi.vnd(_full)}',
                      textAlign: TextAlign.center,
                      style: OmniType.caption.copyWith(
                        color: over
                            ? OmniColors.dangerTextOf(context)
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_suggestions.length > 1 ||
              _suggestions.any((s) => s.amount != _amount))
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final s in _suggestions)
                  OmniChoicePill(
                    key: ValueKey('pay-${s.key}'),
                    label: s.label,
                    selected: s.amount == _amount,
                    onTap: () => _suggest(s),
                  ),
              ],
            ),
          // Bốn hình thức: "Chuyển khoản" không vừa một ô của thanh chia 4 —
          // hàng nút chọn tự xuống dòng, không cắt chữ.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final m in PaymentMethod.recordable)
                OmniChoicePill(
                  key: ValueKey('pay-method-${m.wire}'),
                  label: m.label,
                  selected: m == _method,
                  onTap: () => setState(() => _method = m),
                ),
            ],
          ),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('pay-date'),
                title: 'Ngày thu',
                value: isToday
                    ? 'Hôm nay, ${Formatters.dayMonth(_paidAt)}'
                    : Formatters.date(_paidAt),
                onTap: _pickDate,
              ),
              if (accounts.isNotEmpty)
                OmniGroupRow(
                  key: const ValueKey('pay-account'),
                  title: 'Tài khoản nhận',
                  value: account?.name ?? 'Chọn',
                  onTap: () => _pickAccount(accounts),
                ),
              OmniGroupRow(
                key: const ValueKey('pay-note'),
                title: 'Ghi chú',
                subtitle: _note.isEmpty ? null : _note,
                value: _note.isEmpty ? 'Thêm' : null,
                onTap: _editNote,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
