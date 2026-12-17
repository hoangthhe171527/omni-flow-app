import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../../../security/session/sales_policy.dart';
import '../../../../security/session/session_controller.dart';
import '../../application/inventory_providers.dart';
import '../../application/order_draft_sync.dart';
import '../../domain/inventory_format.dart';
import '../widgets/inventory_ui.dart';
import '../widgets/kho_ui.dart';
import 'draft_ui.dart';

/// Xem lại lần cuối rồi tạo (artifact app `a1-tao`): cảnh báo, các đơn sẽ tạo.
/// Số lấy từ bản máy chủ vừa nhận. Trả các đơn đã tạo, null khi đóng hoặc giỏ
/// vừa đổi ở máy khác.
Future<List<DraftPlacedOrder>?> showPlaceSheet(
  BuildContext context,
  OrderDraft draft,
) => showOmniSheet<List<DraftPlacedOrder>>(
  context: context,
  builder: (_) => _PlaceSheet(draft),
);

class _PlaceSheet extends ConsumerStatefulWidget {
  const _PlaceSheet(this.draft);

  final OrderDraft draft;

  @override
  ConsumerState<_PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends ConsumerState<_PlaceSheet> {
  bool _busy = false;

  Future<void> _place() async {
    if (_busy) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    try {
      final orders = await ref.read(orderDraftProvider.notifier).place();
      if (mounted) navigator.pop(orders);
    } catch (e) {
      if (!mounted) return;
      InvUi.toast(context, InvUi.error(e));
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final f = d.fields;
    final n = d.groups.length;
    final approve = ref.watch(accessProvider).can('orders.approve');
    final label = DraftUi.placeLabel(n, approve: approve);
    final warnings = DraftUi.warnings(d);
    final lines = {for (final l in f.lines) l.key: l};
    final hold = holdOf(
      ref.watch(salesPolicyProvider),
      f,
      ref.watch(inventoryTodayProvider),
    );
    final deposit = f.deposit;
    final account = deposit == null
        ? null
        : ref
              .watch(orderMoneyAccountsProvider)
              .valueOrNull
              ?.where((a) => a.id == deposit.accountId)
              .firstOrNull;
    return PopScope(
      canPop: !_busy,
      child: OmniSheetBody(
        header: OmniSheetHeader(title: label, subtitle: d.customer?.name),
        footer: FilledButton(
          key: const ValueKey('place-confirm'),
          onPressed: _busy ? null : _place,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                )
              : Text('$label · ${KhoUi.vnd(d.totals.total)}'),
        ),
        children: [
          if (warnings.isNotEmpty)
            OmniBanner(
              key: const ValueKey('place-warnings'),
              tone: OmniBannerTone.warning,
              message: warnings.join('\n'),
            ),
          for (final (i, g) in d.groups.indexed)
            OmniGroupSection(
              key: ValueKey('place-group-${g.lot?.id ?? 'stock'}'),
              title: n > 1
                  ? 'Đơn ${i + 1} · ${DraftUi.group(g.lot)}'
                  : DraftUi.group(g.lot),
              dividerIndent: 16,
              children: [
                for (final k in g.keys)
                  if ((lines[k], d.infos[k]) case (final l?, final info?))
                    OmniMoneyRow(
                      title: info.label,
                      amount: KhoUi.vnd(info.price * l.count),
                      subtitle: switch ([
                        ?info.serial,
                        if (l.count > 1)
                          '${l.count} × ${KhoUi.vnd(info.price)}',
                      ].join(' · ')) {
                        '' => null,
                        final s => Text(s),
                      },
                    ),
                if (g.vat > 0)
                  OmniGroupRow(title: 'VAT', value: KhoUi.vnd(g.vat)),
                OmniGroupRow(title: 'Tổng', value: KhoUi.vnd(g.total)),
                if (g.deposit > 0)
                  OmniGroupRow(title: 'Cọc', value: KhoUi.vnd(g.deposit)),
              ],
            ),
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                title: 'Hẹn giao',
                value: f.deliverOn == null
                    ? 'Chưa hẹn'
                    : InventoryFormat.dmy(f.deliverOn),
              ),
              if (hold.shown && hold.value != null)
                OmniGroupRow(
                  title: 'Giữ hàng đến',
                  value: InventoryFormat.dmy(
                    InventoryFormat.isoDay(hold.value!),
                  ),
                ),
              if (deposit != null)
                OmniGroupRow(
                  title: 'Cọc ${InventoryFormat.dmy(deposit.paidOn)}',
                  value: account?.name ?? 'Chưa chọn tài khoản',
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Đơn này đã tạo ở máy khác" (artifact app `d4-da-tao`). Trả các đơn để mở;
/// null = soạn đơn mới.
Future<List<DraftPlacedOrder>?> showPlacedElsewhereSheet(
  BuildContext context,
  List<DraftPlacedOrder> orders,
) => showOmniSheet<List<DraftPlacedOrder>>(
  context: context,
  builder: (sheet) => OmniSheetBody(
    header: const OmniSheetHeader(title: 'Đơn này đã tạo ở máy khác'),
    footer: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          key: const ValueKey('placed-view'),
          onPressed: () => Navigator.of(sheet).pop(orders),
          child: const Text('Xem đơn'),
        ),
        TextButton(
          key: const ValueKey('placed-new'),
          onPressed: () => Navigator.of(sheet).pop(),
          child: const Text('Soạn đơn mới'),
        ),
      ],
    ),
    children: [
      OmniGroupSection(
        dividerIndent: 16,
        children: [
          for (final o in orders)
            OmniMoneyRow(
              title: o.code,
              amount: KhoUi.vnd(o.value),
              subtitle: o.waiting ? const Text('Chờ duyệt') : null,
              onTap: () => Navigator.of(sheet).pop([o]),
            ),
        ],
      ),
    ],
  ),
);
