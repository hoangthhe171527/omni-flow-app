import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/item_specs.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../../security/session/sales_policy.dart';
import '../../../customers/customers.dart';
import '../../application/inventory_providers.dart';
import '../../application/order_draft_sync.dart';
import '../../domain/inventory_format.dart';
import '../../domain/inventory_models.dart';
import '../widgets/inventory_ui.dart';
import '../widgets/kho_ui.dart';
import '../widgets/money_keypad_sheet.dart';
import 'draft_ui.dart';

/// Số tiền ở đầu nhóm; mờ đi khi máy chủ chưa tính lại.
class DraftSum extends StatelessWidget {
  const DraftSum(this.text, {super.key, required this.dirty});

  final String text;
  final bool dirty;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: dirty ? .6 : 1,
    child: Text(
      text,
      style: OmniType.caption.copyWith(
        fontWeight: FontWeight.w600,
        fontFeatures: OmniType.tabular,
      ),
    ),
  );
}

/// Khách, công nợ và bảng giá.
class DraftCustomerSection extends StatelessWidget {
  const DraftCustomerSection({
    super.key,
    required this.state,
    required this.customer,
    required this.onPick,
    required this.onPriceMode,
  });

  final OrderDraftState state;
  final Customer? customer;
  final VoidCallback onPick;
  final ValueChanged<DraftPrice> onPriceMode;

  @override
  Widget build(BuildContext context) {
    final id = state.fields.customerId;
    final server = state.server;
    // Vừa đổi khách mà máy chủ chưa trả lời: số của khách cũ không hiện.
    final known = server?.customer?.id == id ? server?.customer : null;
    final debt = known == null ? null : server?.creditDebt;
    final limit = server?.creditLimit ?? 0;
    final after = server?.creditAfter;
    final phone = customer?.phone ?? '';
    final mode = Buyer.ofDraft(server, state.fields).level;
    return OmniGroupSection(
      key: const ValueKey('create-order-customer'),
      dividerIndent: id == null ? 54 : 14,
      children: [
        if (id == null)
          OmniGroupRow.add(
            key: const ValueKey('create-order-pick-customer'),
            title: 'Chọn khách hàng',
            icon: LucideIcons.userPlus,
            onTap: onPick,
          )
        else
          OmniGroupRow(
            key: const ValueKey('create-order-pick-customer'),
            leading: OmniAvatar(
              name: known?.name ?? customer?.name ?? '',
              size: 36,
            ),
            title: known?.name ?? customer?.name ?? '',
            subtitle: [
              DraftUi.tier(known?.priceTier),
              if (phone.isNotEmpty) phone,
              if (known case final k? when k.discountPct > 0)
                DraftUi.discount(k.discountPct),
            ].join(' · '),
            onTap: onPick,
          ),
        if (debt != null && (debt > 0 || limit > 0))
          OmniGroupRow(
            key: const ValueKey('create-order-debt'),
            title: 'Đang nợ',
            subtitle: limit > 0 ? 'Hạn mức ${KhoUi.vnd(limit)}' : null,
            value: KhoUi.vnd(debt),
          ),
        if (known != null &&
            limit > 0 &&
            after != null &&
            state.rows.isNotEmpty)
          _MoneyRow(
            'Nợ sau đơn này',
            after,
            key: const ValueKey('create-order-debt-after'),
            bad: (server?.overCredit ?? 0) > 0,
          ),
        OmniGroupRow(
          key: const ValueKey('create-order-price-mode'),
          title: 'Bảng giá',
          value: state.fields.priceMode == DraftPrice.custom
              ? DraftPrice.custom.label
              : mode.label,
          onTap: () async {
            final r = await showInvOptions<DraftPrice>(
              context: context,
              title: 'Bảng giá',
              options: [
                for (final m in [DraftPrice.wholesale, DraftPrice.retail])
                  (m, m.label),
              ],
              selected: state.fields.priceMode == DraftPrice.custom
                  ? null
                  : mode,
            );
            if (r?.value case final m?) onPriceMode(m);
          },
        ),
      ],
    );
  }
}

/// Một món: tên, thành tiền, serial, cảnh báo. Món không bán được có sẵn nút
/// đổi cây và bỏ.
class DraftLineRow extends StatelessWidget {
  const DraftLineRow({
    super.key,
    required this.row,
    required this.changed,
    required this.onTap,
    required this.onSwap,
    required this.onRemove,
  });

  final DraftRow row;

  /// Máy khác vừa đổi dòng này.
  final bool changed;
  final VoidCallback onTap;
  final VoidCallback? onSwap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l = row.line;
    final i = row.info;
    final bad = DraftUi.state(i);
    final specs = itemOrderSpec(i.specs);
    final facts = [
      ?i.serial,
      if (specs.isNotEmpty) specs,
      if (l.count > 1) '${l.count} × ${KhoUi.vnd(row.price)}',
      if (i.kind == DraftKind.free && l.count == 1) 'Dòng khác',
      if (l.request case final r?) DraftUi.request(r),
      if (l.intact) 'Nguyên kiện',
    ].join(' · ');
    final lines = [
      if (facts.isNotEmpty) (facts, null),
      if (bad != null)
        (bad, OmniColors.dangerTextOf(context))
      else if (i.belowFloor)
        (
          [
            'Dưới giá sàn',
            if (i.floorPrice != null) KhoUi.vnd(i.floorPrice),
          ].join(' '),
          OmniColors.warningTextOf(context),
        )
      else if (i.kind != DraftKind.free && row.price <= 0)
        ('Chưa có giá bán', OmniColors.warningTextOf(context)),
    ];
    final main = OmniMoneyRow(
      title: row.label,
      amount: KhoUi.vnd(row.amount),
      subtitle: lines.isEmpty ? null : draftSubtitle(lines),
      subtitleMaxLines: 3,
      status: changed
          ? const OmniStatusLabel(label: 'Vừa đổi', tone: OmniTone.info)
          : null,
      onTap: onTap,
    );
    if (bad == null) return main;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        main,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(
            children: [
              if (onSwap != null) ...[
                Expanded(
                  child: OutlinedButton(
                    onPressed: onSwap,
                    child: const Text('Chọn cây khác', maxLines: 1),
                  ),
                ),
                const SizedBox(width: OmniSpacing.sm),
              ],
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: OmniColors.dangerTextOf(context),
                  ),
                  onPressed: onRemove,
                  child: const Text('Bỏ món này', maxLines: 1),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Giao và giữ hàng, hoá đơn VAT, tiền cọc, tổng cộng.
class DraftTerms extends ConsumerWidget {
  const DraftTerms({super.key, required this.state});

  final OrderDraftState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.read(orderDraftProvider.notifier);
    final f = state.fields;
    final today = ref.watch(inventoryTodayProvider);
    final policy = ref.watch(salesPolicyProvider);
    final hold = holdOf(policy, f, today);
    final totals = state.server?.totals ?? const DraftTotals();
    final deposit = f.deposit;
    final accounts = deposit == null
        ? const <MoneyAccount>[]
        : ref.watch(orderMoneyAccountsProvider).valueOrNull ?? const [];

    Future<void> date(
      String title,
      DateTime? value, {
      DateTime? first,
      required DateTime last,
      required DraftOp Function(String iso) op,
    }) async {
      final from = first ?? today;
      final initial = value ?? today;
      final day = await pickOmniDate(
        context: context,
        initialDate: initial.isBefore(from)
            ? from
            : initial.isAfter(last)
            ? last
            : initial,
        firstDate: from,
        lastDate: last,
        helpText: title,
      );
      if (day != null) draft.apply(op(InventoryFormat.isoDay(day)));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OmniGroupSection(
          title: 'Giao và giữ hàng',
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('create-order-deliver'),
              title: 'Hẹn giao',
              value: f.deliverOn == null
                  ? 'Chưa hẹn'
                  : InventoryFormat.dmy(f.deliverOn),
              trailing: f.deliverOn == null
                  ? null
                  : IconButton(
                      tooltip: 'Bỏ hẹn giao',
                      icon: const Icon(LucideIcons.x, size: 18),
                      onPressed: () =>
                          draft.apply((f) => f.copyWith(deliverOn: () => null)),
                    ),
              onTap: () => date(
                'Hẹn giao',
                DateTime.tryParse(f.deliverOn ?? ''),
                last: today.add(const Duration(days: 730)),
                op: (iso) =>
                    (f) => f.copyWith(deliverOn: () => iso),
              ),
            ),
            if (hold.shown)
              OmniGroupRow(
                key: const ValueKey('create-order-hold'),
                title: 'Giữ hàng đến',
                subtitle: policy.capHint,
                value: hold.value == null
                    ? 'Chọn'
                    : InventoryFormat.dmy(InventoryFormat.isoDay(hold.value!)),
                onTap: () => date(
                  'Giữ hàng đến',
                  hold.value,
                  last: policy.holdLastDate(today),
                  op: (iso) =>
                      (f) => f.copyWith(holdUntil: () => iso),
                ),
              ),
            OmniGroupField(
              label: 'Ghi chú giao hàng',
              child: _NoteInput(
                value: f.note ?? '',
                onChanged: (v) => draft.apply(
                  (f) => f.copyWith(note: () => v.trim().isEmpty ? null : v),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          title: 'Hoá đơn VAT',
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('create-order-vat'),
              title: 'Xuất hoá đơn',
              value: f.vat.label,
              onTap: () async {
                final vatOptions = DraftVat.optionsFor(
                  policy.vatRates,
                  current: f.vat,
                );
                final r = await showInvOptions<DraftVat>(
                  context: context,
                  title: 'Xuất hoá đơn',
                  options: [for (final v in vatOptions) (v, v.label)],
                  selected: f.vat,
                );
                if (r?.value case final v?) {
                  draft.apply(
                    (f) => f.copyWith(
                      vat: v,
                      vatAmount: v == DraftVat.custom ? null : () => null,
                    ),
                  );
                }
              },
            ),
            if (f.vat == DraftVat.custom)
              OmniGroupRow(
                key: const ValueKey('create-order-vat-amount'),
                title: 'Tiền VAT',
                value: f.vatAmount == null ? 'Nhập' : KhoUi.vnd(f.vatAmount),
                onTap: () async {
                  final v = await showMoneyKeypad(
                    context: context,
                    title: 'Tiền VAT',
                    initial: f.vatAmount,
                  );
                  if (v != null) {
                    draft.apply((f) => f.copyWith(vatAmount: () => v));
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          title: 'Tiền cọc',
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('create-order-deposit'),
              title: 'Khách cọc',
              error: totals.depositOver && !state.dirty
                  ? 'Cọc lớn hơn tổng đơn.'
                  : null,
              value: deposit == null ? 'Chưa cọc' : KhoUi.vnd(deposit.amount),
              onTap: () async {
                final v = await showMoneyKeypad(
                  context: context,
                  title: 'Khách cọc',
                  subtitle: 'Tổng đơn ${KhoUi.vnd(totals.total)}',
                  initial: deposit?.amount,
                );
                if (v == null) return;
                draft.apply(
                  (f) => f.copyWith(
                    deposit: () => v <= 0
                        ? null
                        : f.deposit?.copyWith(amount: v) ??
                              DraftDeposit(
                                amount: v,
                                paidOn: InventoryFormat.isoDay(today),
                              ),
                  ),
                );
              },
            ),
            if (deposit != null) ...[
              OmniGroupRow(
                key: const ValueKey('create-order-deposit-account'),
                title: 'Vào tài khoản',
                value:
                    accounts
                        .where((a) => a.id == deposit.accountId)
                        .firstOrNull
                        ?.name ??
                    'Chọn',
                onTap: accounts.isEmpty
                    ? null
                    : () async {
                        final r = await showInvOptions<String>(
                          context: context,
                          title: 'Vào tài khoản',
                          options: [for (final a in accounts) (a.id, a.name)],
                          selected: deposit.accountId,
                        );
                        if (r?.value case final id?) {
                          draft.apply(
                            (f) => f.copyWith(
                              deposit: () => f.deposit?.copyWith(accountId: id),
                            ),
                          );
                        }
                      },
              ),
              OmniGroupRow(
                key: const ValueKey('create-order-deposit-day'),
                title: 'Ngày nhận',
                value: InventoryFormat.dmy(
                  deposit.paidOn ?? InventoryFormat.isoDay(today),
                ),
                onTap: () => date(
                  'Ngày nhận',
                  DateTime.tryParse(deposit.paidOn ?? ''),
                  first: today.subtract(const Duration(days: 365)),
                  last: today,
                  op: (iso) =>
                      (f) => f.copyWith(
                        deposit: () => f.deposit?.copyWith(paidOn: iso),
                      ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        Opacity(
          opacity: state.dirty ? .6 : 1,
          child: OmniGroupSection(
            key: const ValueKey('create-order-totals'),
            title: 'Tổng cộng',
            dividerIndent: 14,
            children: [
              _MoneyRow('Tiền hàng', totals.goods),
              if (f.vat != DraftVat.none) _MoneyRow('VAT', totals.vat),
              _MoneyRow('Tổng thanh toán', totals.total, strong: true),
              if (deposit != null) _MoneyRow('Còn phải thu', totals.due),
              if (totals.profit case final p?)
                _MoneyRow('Lợi nhuận dự kiến', p, bad: p < 0),
            ],
          ),
        ),
      ],
    );
  }
}

class _MoneyRow extends StatelessWidget {
  const _MoneyRow(
    this.title,
    this.amount, {
    super.key,
    this.strong = false,
    this.bad = false,
  });

  final String title;
  final int amount;
  final bool strong;
  final bool bad;

  @override
  Widget build(BuildContext context) => OmniGroupRow(
    title: title,
    trailing: Text(
      KhoUi.vnd(amount),
      style: OmniType.body.copyWith(
        fontWeight: strong || bad ? FontWeight.w600 : null,
        color: bad ? OmniColors.dangerTextOf(context) : null,
        fontFeatures: OmniType.tabular,
      ),
    ),
  );
}

class _NoteInput extends StatefulWidget {
  const _NoteInput({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<_NoteInput> createState() => _NoteInputState();
}

class _NoteInputState extends State<_NoteInput> {
  late final _text = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void didUpdateWidget(_NoteInput old) {
    super.didUpdateWidget(old);
    // Ghi chú đổi ở máy khác; đang gõ thì giữ chữ của người gõ.
    if (!_focus.hasFocus && widget.value != _text.text) {
      _text.text = widget.value;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: const ValueKey('create-order-note'),
    controller: _text,
    focusNode: _focus,
    minLines: 1,
    maxLines: 4,
    maxLength: 1000,
    textCapitalization: TextCapitalization.sentences,
    style: OmniType.body,
    onChanged: widget.onChanged,
    decoration: omniBareDecoration(
      const InputDecoration(hintText: 'Thêm ghi chú', counterText: ''),
    ),
  );
}
