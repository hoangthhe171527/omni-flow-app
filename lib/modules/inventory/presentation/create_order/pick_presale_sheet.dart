import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../application/order_draft_sync.dart';
import '../widgets/inventory_ui.dart';
import '../widgets/kho_ui.dart';

/// "Đặt trước hàng sắp về": chọn số lượng từng dòng của các lô còn mở bán, giá
/// theo khách. [lotId]: chỉ một lô. [taken] = `DraftLine.source` đã có.
Future<List<DraftPick>?> showPickPresaleSheet(
  BuildContext context, {
  required Buyer buyer,
  Set<String> taken = const {},
  String? lotId,
}) => showOmniSheet<List<DraftPick>>(
  context: context,
  expand: true,
  builder: (_) => _PickPresaleSheet(buyer: buyer, taken: taken, lotId: lotId),
);

class _PickPresaleSheet extends ConsumerStatefulWidget {
  const _PickPresaleSheet({
    required this.buyer,
    required this.taken,
    this.lotId,
  });

  final Buyer buyer;
  final Set<String> taken;
  final String? lotId;

  @override
  ConsumerState<_PickPresaleSheet> createState() => _PickPresaleSheetState();
}

class _PickPresaleSheetState extends ConsumerState<_PickPresaleSheet> {
  /// Lô · dòng thứ mấy → số lượng.
  final _qty = <(String, int), int>{};

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(presaleLotsProvider);
    final lots = [
      for (final l in res.valueOrNull ?? const <PresaleLot>[])
        if (widget.lotId == null || l.lotId == widget.lotId) l,
    ];
    final n = _qty.values.fold(0, (a, b) => a + b);
    return OmniSheetBody(
      fill: true,
      header: const OmniSheetHeader(title: 'Đặt trước hàng sắp về'),
      footer: FilledButton(
        key: const ValueKey('pick-presale-done'),
        onPressed: n == 0
            ? null
            : () => Navigator.of(context).pop([
                for (final l in lots)
                  for (final (i, e) in l.entries.indexed)
                    if (_qty[(l.lotId, i)] case final q? when q > 0)
                      ...l.picks(e, q, widget.buyer, taken: widget.taken),
              ]),
        child: Text(n == 0 ? 'Chọn hàng' : 'Thêm $n món'),
      ),
      children: [
        if (res.hasError && !res.hasValue)
          OmniErrorView(
            error: res.error!,
            onRetry: () => ref.invalidate(presaleLotsProvider),
          )
        else if (!res.hasValue)
          const InvSkeleton(count: 4)
        else if (lots.isEmpty)
          const OmniEmptyState(
            compact: true,
            icon: LucideIcons.ship,
            title: 'Chưa có lô nào mở bán trước',
          )
        else
          for (final l in lots)
            OmniGroupSection(
              key: ValueKey('pick-presale-lot-${l.lotId}'),
              title: [
                'Lô ${l.lotCode}',
                if (l.eta != null) 'dự kiến ${KhoUi.dayMonth(l.eta)}',
              ].join(', '),
              dividerIndent: 14,
              children: [for (final (i, e) in l.entries.indexed) _row(l, i, e)],
            ),
      ],
    );
  }

  Widget _row(PresaleLot l, int index, PresaleEntry e) {
    final open = l.openFor(e, widget.taken);
    final price = sellPrice(e.ws?.round(), e.rt?.round(), widget.buyer);
    return OmniGroupRow(
      key: ValueKey('pick-presale-${l.lotId}-$index'),
      title: e.label,
      subtitle: [
        price == null ? 'Chưa có giá' : KhoUi.vnd(price),
        open == 0 ? 'Đã có trong đơn' : 'Còn $open',
      ].join(' · '),
      chevron: false,
      trailing: open == 0
          ? null
          : InvStepper(
              value: _qty[(l.lotId, index)] ?? 0,
              min: 0,
              max: open,
              onChanged: (q) => setState(() => _qty[(l.lotId, index)] = q),
            ),
    );
  }
}
