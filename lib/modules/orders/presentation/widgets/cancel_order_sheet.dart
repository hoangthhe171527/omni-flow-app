import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/cancel_settlement.dart';
import '../../domain/order_lines.dart';
import '../../domain/order_units.dart';
import 'order_ui.dart';

/// Tấm "Huỷ đơn" (Bản Chính đợt 3, artifact `huy-don`): lý do bắt buộc; đơn đã
/// thu thì chia tiền thành hoàn ngay, giữ lại và phần còn phải trả khách. Đàn
/// thu cũ chọn giữ hay trả khách. Đơn đã giao một phần chỉ có hướng dẫn.
///
/// [rejectReason] = đang từ chối duyệt đơn đã cọc (lý do đã hỏi ở bước trước).
/// Trả câu báo khi đã huỷ.
Future<String?> openCancelOrderSheet(
  BuildContext context, {
  required String orderId,
  String? rejectReason,
}) => showOmniSheet<String>(
  context: context,
  guardInput: true,
  builder: (_) =>
      CancelOrderSheet(orderId: orderId, rejectReason: rejectReason),
);

class CancelOrderSheet extends ConsumerWidget {
  const CancelOrderSheet({super.key, required this.orderId, this.rejectReason});

  final String orderId;
  final String? rejectReason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(orderUnitsProvider(orderId));
    final order = res.valueOrNull;
    if (order != null) {
      return _CancelForm(
        orderId: orderId,
        order: order,
        rejectReason: rejectReason,
      );
    }
    return OmniSheetBody(
      header: const OmniSheetHeader(
        title: 'Huỷ đơn',
        closeButton: OmniSheetCloseButton(key: ValueKey('cancel-close')),
      ),
      children: [
        if (res.error case final e?)
          OmniErrorView(
            error: InvUi.error(e),
            onRetry: () => ref.invalidate(orderUnitsProvider(orderId)),
          )
        else
          const InvSkeleton(count: 3, height: 56),
      ],
    );
  }
}

class _CancelForm extends ConsumerStatefulWidget {
  const _CancelForm({
    required this.orderId,
    required this.order,
    this.rejectReason,
  });

  final String orderId;
  final OrderUnits order;
  final String? rejectReason;

  @override
  ConsumerState<_CancelForm> createState() => _CancelFormState();
}

class _CancelFormState extends ConsumerState<_CancelForm> {
  late CancelSplit _split = CancelSplit(
    paid: widget.order.paid.round(),
    tradeIns: cancelTradeIns(widget.order.payments),
  );
  final _reason = TextEditingController();
  Map<String, String> _errors = const {};
  bool _dirty = false;
  bool _saving = false;

  bool get _rejecting => widget.rejectReason != null;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _set(CancelSplit next) => setState(() {
    _split = next;
    _dirty = true;
    _errors = {
      for (final e in _errors.entries)
        if (e.key == 'reason') e.key: e.value,
    };
  });

  Future<void> _refund() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Hoàn ngay',
      subtitle: 'đã thu ${OrderUi.vnd(_split.money)}',
      initial: _split.refundNow,
    );
    if (v != null && mounted) _set(_split.copyWith(refund: () => v));
  }

  Future<void> _keep() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giữ lại',
      subtitle: 'đã thu ${OrderUi.vnd(_split.money)}',
      initial: _split.keep,
    );
    if (v != null && mounted) _set(_split.copyWith(keep: v));
  }

  Future<void> _account(List<MoneyAccount> accounts, String? current) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Hoàn từ tài khoản',
      options: [for (final a in accounts) (a.id, a.name)],
      selected: current,
    );
    if (r?.value case final id? when mounted) {
      _set(_split.copyWith(accountId: id));
    }
  }

  Future<void> _tradeIn(CancelTradeIn d) async {
    final r = await showInvOptions<bool>(
      context: context,
      title: '${Vocab.goods} thu cũ ${d.code}',
      options: [
        (false, 'Giữ ${Vocab.goods}, tính vào tiền đã thu'),
        (true, 'Trả lại ${Vocab.goods} cho khách'),
      ],
      selected: _split.returned.contains(d.docId),
    );
    final back = r?.value;
    if (back == null || !mounted) return;
    final returned = {..._split.returned};
    back ? returned.add(d.docId) : returned.remove(d.docId);
    // Phần tiền phải chia đổi theo: số hoàn tính lại từ đầu.
    _set(_split.copyWith(returned: returned, refund: () => null));
  }

  Future<void> _save(CancelSplit split, {required bool needAccount}) async {
    if (_saving) return;
    final reason = widget.rejectReason ?? _reason.text.trim();
    final bad = {
      if (reason.isEmpty) 'reason': 'Nhập lý do huỷ.',
      if (needAccount) 'account_id': 'Chọn tài khoản chi tiền hoàn.',
    };
    if (bad.isNotEmpty) {
      setState(() => _errors = bad);
      return;
    }
    setState(() {
      _saving = true;
      _errors = const {};
    });
    final id = widget.orderId;
    final code = widget.order.code;
    try {
      final money = split.paid > 0 ? split : null;
      _rejecting
          ? await rejectOrder(ref, id, reason: reason, split: money)
          : await cancelOrder(ref, id, reason: reason, split: money);
      if (!mounted) return;
      Navigator.of(context).pop(
        [
          '${_rejecting ? 'Đã từ chối đơn' : 'Đã huỷ đơn'} $code.',
          if (split.owed > 0) 'Còn phải trả khách ${OrderUi.vnd(split.owed)}.',
        ].join(' '),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errors = _fieldErrors(e);
      });
      if (_errors.isEmpty) InvUi.toast(context, InvUi.error(e));
    }
  }

  /// Lỗi 422 theo ô. Từ chối duyệt đi qua lệnh đổi trạng thái, ở đó tiền nằm
  /// trong `settlement`.
  static Map<String, String> _fieldErrors(Object e) {
    if (e is! ValidationException) return const {};
    const fields = {
      'reason': 'reason',
      'refund': 'refund',
      'keep': 'refund',
      'account_id': 'account_id',
      'trade_ins': 'trade_ins',
      'settlement.amount': 'refund',
      'settlement.refund': 'refund',
      'settlement.keep': 'refund',
      'settlement.money_account_id': 'account_id',
      'settlement.trade_ins': 'trade_ins',
    };
    return {for (final f in fields.entries) f.value: ?e.firstFor(f.key)};
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.order;
    final verb = _rejecting ? 'Từ chối' : 'Huỷ';
    final header = OmniSheetHeader(
      title: '$verb đơn ${d.code}',
      subtitle: d.customerName.isEmpty ? null : d.customerName,
      closeButton: const OmniSheetCloseButton(key: ValueKey('cancel-close')),
    );
    if (d.batches.any((b) => b.delivered) && d.status.open) {
      return OmniSheetBody(
        header: header,
        children: const [
          OmniBanner(
            key: ValueKey('cancel-partly-delivered'),
            tone: OmniBannerTone.warning,
            message:
                'Đơn đã giao một phần nên không huỷ cả đơn được. Gỡ từng món '
                'chưa giao khỏi đơn, món đã giao thì nhận trả hàng.',
          ),
        ],
      );
    }

    final loading =
        _split.money > 0 && ref.watch(orderMoneyAccountsProvider).isLoading;
    final accounts = _split.money > 0
        ? ref.watch(orderMoneyAccountsProvider).valueOrNull ??
              const <MoneyAccount>[]
        : const <MoneyAccount>[];
    final account =
        accounts.where((a) => a.id == _split.accountId).firstOrNull ??
        (accounts.length == 1 ? accounts.single : null);
    final s = _split.copyWith(accountId: account?.id);
    final refund = s.refundNow;
    final goods = [
      for (final l in d.lines)
        if (l.kind != OrderLineKind.free && l.left > 0)
          [
            l.name,
            ?l.serial,
            if (l.left > 1) '× ${OrderUi.qty(l.left)}',
          ].join(' '),
    ];

    return OmniSheetGuard(
      draftKind: 'orders.cancel',
      draftScope: widget.orderId,
      keepDraft: false,
      length: OmniSheetLength.short,
      listenable: _reason,
      isDirty: () => _dirty || _reason.text.trim().isNotEmpty,
      child: OmniSheetBody(
        header: header,
        footer: FilledButton(
          key: const ValueKey('cancel-save'),
          style: FilledButton.styleFrom(
            backgroundColor: OmniColors.dangerSurface,
            foregroundColor: OmniColors.primaryForeground,
          ),
          onPressed: _saving || s.over || loading
              ? null
              : () => _save(
                  s,
                  needAccount:
                      refund > 0 && accounts.isNotEmpty && account == null,
                ),
          child: Text(
            _saving
                ? 'Đang ghi…'
                : refund > 0
                ? '$verb đơn, hoàn ${OrderUi.vnd(refund)}'
                : '$verb đơn',
          ),
        ),
        children: [
          if (s.tradeIns.isNotEmpty)
            OmniGroupSection(
              key: const ValueKey('cancel-trade-ins'),
              title: '${Vocab.goods} thu cũ',
              dividerIndent: 16,
              children: [
                for (final t in s.tradeIns)
                  OmniGroupRow(
                    key: ValueKey('cancel-trade-in-${t.docId}'),
                    title: t.code,
                    subtitle: 'Trừ ${OrderUi.vnd(t.amount)}',
                    value: s.returned.contains(t.docId) ? 'Trả khách' : 'Giữ',
                    error: _errors['trade_ins'],
                    onTap: _saving ? null : () => _tradeIn(t),
                  ),
              ],
            ),
          if (s.money > 0)
            OmniGroupSection(
              key: const ValueKey('cancel-money'),
              title: 'Đã thu của khách',
              trailingTitle: _MoneyTitle(OrderUi.vnd(s.money)),
              dividerIndent: 16,
              children: [
                OmniGroupRow(
                  key: const ValueKey('cancel-refund'),
                  title: 'Hoàn ngay',
                  value: OrderUi.vnd(refund),
                  error: _errors['refund'],
                  onTap: _saving ? null : _refund,
                ),
                OmniGroupRow(
                  key: const ValueKey('cancel-keep'),
                  title: 'Giữ lại',
                  value: OrderUi.vnd(s.keep),
                  onTap: _saving ? null : _keep,
                ),
                if (refund > 0 && accounts.isNotEmpty)
                  OmniGroupRow(
                    key: const ValueKey('cancel-account'),
                    title: 'Hoàn từ tài khoản',
                    value: account?.name ?? 'Chọn',
                    error: _errors['account_id'],
                    onTap: _saving
                        ? null
                        : () => _account(accounts, account?.id),
                  ),
                OmniGroupRow(
                  key: const ValueKey('cancel-owed'),
                  title: s.over ? 'Vượt số đã thu' : 'Còn phải trả khách',
                  trailing: Text(
                    OrderUi.vnd(s.owed.abs()),
                    style: OmniType.body.copyWith(
                      fontWeight: FontWeight.w600,
                      color: s.owed == 0
                          ? Theme.of(context).colorScheme.onSurface
                          : OmniColors.dangerTextOf(context),
                      fontFeatures: OmniType.tabular,
                    ),
                  ),
                ),
              ],
            ),
          if (!_rejecting)
            OmniGroupSection(
              children: [
                OmniGroupField(
                  label: 'Lý do',
                  required: true,
                  error: _errors['reason'],
                  child: TextField(
                    key: const ValueKey('cancel-reason'),
                    controller: _reason,
                    maxLength: 500,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) {
                      if (_errors.containsKey('reason')) {
                        setState(
                          () => _errors = {..._errors}..remove('reason'),
                        );
                      }
                    },
                    style: OmniType.body,
                    decoration: omniBareDecoration(
                      const InputDecoration(
                        hintText: 'Vì sao huỷ',
                        counterText: '',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          if (goods.isNotEmpty)
            OmniGroupSection(
              key: const ValueKey('cancel-goods'),
              title: 'Mở bán lại',
              dividerIndent: 16,
              children: [for (final g in goods) OmniGroupRow(title: g)],
            ),
          if (refund > 0 || s.returned.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Đã hoàn tiền hoặc trả lại ${Vocab.goods} thì không khôi phục '
                'được đơn.',
                style: OrderUi.note(context),
              ),
            ),
        ],
      ),
    );
  }
}

class _MoneyTitle extends StatelessWidget {
  const _MoneyTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: OmniType.overline.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: OmniType.tabular,
    ),
  );
}
