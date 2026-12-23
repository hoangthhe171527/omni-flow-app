import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_batches.dart';
import '../../domain/order_list.dart';
import '../../domain/order_units.dart';
import 'order_ui.dart';

/// Giao xong: đã giao, và đợt thu đi kèm (nếu bật "Thu khi giao").
/// [payError] khác null = hàng đã giao nhưng chưa ghi được tiền.
typedef OrderDelivered = ({double collected, String? payError});

/// Sheet "Giao hàng · xuất kho" (rà soát Kho 03/12/2026 KH-17; Bản Chính đợt 3
/// artifact A1): cả đơn, hoặc một đợt khi có [batch]. Cảnh báo "N cây chưa tân
/// trang xong" khi hàng sắp giao còn ở xưởng (nút thành "Vẫn giao hàng"), hàng
/// sắp giao, ô Ngày giao (mặc định hôm nay, không sau hôm nay), công tắc "Thu …
/// khi giao" khi [canPay] và còn phải thu.
///
/// Giao và thu là hai lệnh: giao xong mới ghi một đợt thu riêng, thu hỏng thì
/// hàng vẫn đã giao và báo rõ. 422 `delivered_at` (tháng đã khoá sổ) hiện câu
/// của máy chủ dưới ô ngày, sheet ở lại; lỗi khác hiện toast.
Future<OrderDelivered?> openDeliverOrderSheet(
  BuildContext context, {
  required String orderId,
  required OrderUnits order,
  OrderBatch? batch,
  bool canPay = false,
}) => showOmniSheet<OrderDelivered>(
  context: context,
  builder: (_) => DeliverOrderSheet(
    orderId: orderId,
    order: order,
    batch: batch,
    canPay: canPay,
  ),
);

class DeliverOrderSheet extends ConsumerStatefulWidget {
  const DeliverOrderSheet({
    super.key,
    required this.orderId,
    required this.order,
    this.batch,
    this.canPay = false,
  });

  final String orderId;
  final OrderUnits order;

  /// null = giao cả đơn.
  final OrderBatch? batch;

  /// Ghi được đợt thu: có công tắc "Thu … khi giao".
  final bool canPay;

  @override
  ConsumerState<DeliverOrderSheet> createState() => _DeliverOrderSheetState();
}

class _DeliverOrderSheetState extends ConsumerState<DeliverOrderSheet> {
  late DateTime _date = _day(ref.read(inventoryTodayProvider));
  String? _dateError;
  bool _saving = false;
  bool _collect = true;
  String? _account;
  bool _accountMissing = false;

  /// Phải thu khi giao: của đợt, hoặc của cả đơn.
  double get _due => widget.batch?.due ?? widget.order.remaining;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  Future<void> _pickDate() async {
    final today = _day(ref.read(inventoryTodayProvider));
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(today.year - 1),
      // Ngày giao không được sau hôm nay (D:673).
      lastDate: today,
      helpText: 'Ngày giao',
    );
    if (d == null || !mounted) return;
    setState(() {
      _date = _day(d);
      _dateError = null;
    });
  }

  Future<void> _pickAccount(List<MoneyAccount> accounts) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản nhận',
      options: [for (final a in accounts) (a.id, a.name)],
      selected: _picked(accounts)?.id,
    );
    if (r?.value case final id? when mounted) {
      setState(() {
        _account = id;
        _accountMissing = false;
      });
    }
  }

  /// Chỉ một tài khoản → chọn sẵn.
  MoneyAccount? _picked(List<MoneyAccount> accounts) =>
      accounts.where((a) => a.id == _account).firstOrNull ??
      (accounts.length == 1 ? accounts.single : null);

  Future<void> _save(double collect, List<MoneyAccount> accounts) async {
    final account = _picked(accounts);
    if (collect > 0 && accounts.isNotEmpty && account == null) {
      setState(() => _accountMissing = true);
      return;
    }
    setState(() {
      _saving = true;
      _dateError = null;
    });
    final batch = widget.batch;
    try {
      await deliverOrder(
        ref,
        widget.orderId,
        deliveredAt: _date,
        batchNo: batch?.no,
      );
      String? payError;
      if (collect > 0 && mounted) {
        try {
          await recordOrderPayment(
            ref,
            widget.orderId,
            amount: collect.round(),
            paidAt: _date,
            method: account?.cash == true
                ? PaymentMethod.cash
                : PaymentMethod.transfer,
            accountId: account?.id,
            note: batch == null
                ? 'Thu khi giao'
                : 'Thu khi giao đợt ${batch.no}',
          );
        } catch (e) {
          payError = InvUi.error(e);
        }
      }
      if (mounted) {
        Navigator.of(context).pop<OrderDelivered>((
          collected: payError == null ? collect : 0,
          payError: payError,
        ));
      }
    } on ValidationException catch (e) {
      if (!mounted) return;
      final dateError = e.firstFor('delivered_at');
      setState(() {
        _saving = false;
        _dateError = dateError;
      });
      if (dateError == null) InvUi.toast(context, InvUi.error(e));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final batch = widget.batch;
    final today = _day(ref.watch(inventoryTodayProvider));
    final shop = o.inShopOf(batch?.no);
    final inShop = batch == null ? o.inShop : shop.length;
    final shopUnits = [
      for (final u in shop) [u.label, ?u.serial].join(' · '),
    ];
    final error = _dateError;
    final lines = [
      for (final l in o.linesOf(batch?.no))
        if (l.deliveredOn == null) l,
    ];
    final canCollect = widget.canPay && _due >= 1;
    final collect = canCollect && _collect ? _due : 0.0;
    final accountsRes = canCollect
        ? ref.watch(orderMoneyAccountsProvider)
        : const AsyncData(<MoneyAccount>[]);
    final accounts = accountsRes.valueOrNull ?? const <MoneyAccount>[];
    final name = batch == null ? 'hàng' : 'đợt ${batch.no}';
    final label = inShop > 0 ? 'Vẫn giao $name' : 'Giao $name';

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: batch == null ? 'Giao hàng · xuất kho' : 'Giao đợt ${batch.no}',
        subtitle: [
          o.code,
          if (o.customerName.isNotEmpty) o.customerName,
        ].join(' · '),
        closeButton: const OmniSheetCloseButton(key: ValueKey('deliver-close')),
      ),
      footer: FilledButton(
        key: const ValueKey('deliver-save'),
        onPressed: _saving || (collect > 0 && accountsRes.isLoading)
            ? null
            : () => _save(collect, accounts),
        child: Text(
          _saving
              ? 'Đang giao…'
              : collect > 0
              ? '$label và thu ${OrderUi.vnd(collect)}'
              : label,
          textAlign: TextAlign.center,
        ),
      ),
      children: [
        if (inShop > 0)
          OmniBanner(
            key: const ValueKey('deliver-in-shop'),
            tone: OmniBannerTone.warning,
            title: '$inShop ${Vocab.unit} chưa ${Vocab.refurb} xong',
            message: [
              if (shopUnits.isNotEmpty) '${shopUnits.join(', ')}.',
              'Kiểm tra với xưởng trước khi giao.',
            ].join(' '),
          ),
        if (lines.isNotEmpty)
          OmniGroupSection(
            key: const ValueKey('deliver-lines'),
            dividerIndent: 16,
            children: [
              for (final l in lines)
                OmniGroupRow(
                  title: l.name.isEmpty ? '—' : l.name,
                  subtitle: switch ([?l.serial, ?l.specText].join(' · ')) {
                    '' => null,
                    final s => s,
                  },
                  value: l.left == 1 ? null : '× ${OrderUi.qty(l.left)}',
                ),
            ],
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('deliver-date'),
                  title: 'Ngày giao',
                  value: _date == today
                      ? 'Hôm nay, ${OrderUi.dm(_date)}'
                      : OrderUi.dmy(_date),
                  onTap: _saving ? null : _pickDate,
                ),
              ],
            ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  key: const ValueKey('deliver-date-error'),
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                  child: Text(
                    error,
                    style: OmniType.caption.copyWith(
                      color: OmniColors.dangerTextOf(context),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (canCollect)
          OmniGroupSection(
            key: const ValueKey('deliver-money'),
            dividerIndent: 16,
            children: [
              OmniGroupRow(
                title: 'Thu ${OrderUi.vnd(_due)} khi giao',
                chevron: false,
                trailing: Switch.adaptive(
                  key: const ValueKey('deliver-collect'),
                  value: _collect,
                  onChanged: _saving
                      ? null
                      : (v) => setState(() {
                          _collect = v;
                          _accountMissing = false;
                        }),
                ),
              ),
              if (_collect && accounts.isNotEmpty)
                OmniGroupRow(
                  key: const ValueKey('deliver-account'),
                  title: 'Tài khoản nhận',
                  value: _picked(accounts)?.name ?? 'Chọn',
                  error: _accountMissing ? 'Chọn tài khoản nhận tiền' : null,
                  onTap: _saving ? null : () => _pickAccount(accounts),
                ),
            ],
          ),
      ],
    );
  }
}
