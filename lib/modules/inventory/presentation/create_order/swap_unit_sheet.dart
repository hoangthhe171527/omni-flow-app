import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../design/components/components.dart';
import '../../application/kho_providers.dart';
import '../../application/order_draft_sync.dart';
import '../widgets/inventory_ui.dart';
import '../widgets/kho_ui.dart';

/// "Thay một cây" (artifact app `a1-doi-cay`): cây còn bán cùng loại trước, giá
/// gần nhất lên đầu; gõ để tìm mọi cây. Chạm một cây là đổi.
Future<DraftPick?> showSwapUnitSheet(
  BuildContext context, {
  required DraftRow row,
  required Buyer buyer,
  required Set<String> taken,
}) => showOmniSheet<DraftPick>(
  context: context,
  expand: true,
  builder: (_) => _SwapUnitSheet(row: row, buyer: buyer, taken: taken),
);

class _SwapUnitSheet extends ConsumerStatefulWidget {
  const _SwapUnitSheet({
    required this.row,
    required this.buyer,
    required this.taken,
  });

  final DraftRow row;
  final Buyer buyer;
  final Set<String> taken;

  @override
  ConsumerState<_SwapUnitSheet> createState() => _SwapUnitSheetState();
}

class _SwapUnitSheetState extends ConsumerState<_SwapUnitSheet> {
  List<SellItem>? _rows;
  Object? _error;
  String _q = '';
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load(''));
  }

  Future<void> _load(String q) async {
    final seq = ++_seq;
    _q = q;
    setState(() {
      _rows = null;
      _error = null;
    });
    try {
      final meta = await ref.read(khoMetaProvider.future);
      final category = widget.row.info.category;
      final kindId = q.trim().isEmpty && category != null
          ? meta.kinds.where((k) => k.name == category).firstOrNull?.id
          : null;
      final units = await ref
          .read(khoUnitsReaderProvider)
          .available(q: q, kindId: kindId);
      if (!mounted || seq != _seq) return;
      final price = widget.row.price;
      int gap(SellItem i) => ((i.priceFor(widget.buyer) ?? 0) - price).abs();
      setState(() {
        _rows = [
          for (final u in units)
            if (SellItem.unit(u, meta: meta) case final i
                when i.sellableTo(widget.buyer) &&
                    !widget.taken.contains(i.pick(widget.buyer).line.source))
              i,
        ]..sort((a, b) => gap(a) - gap(b));
      });
    } catch (e) {
      if (mounted && seq == _seq) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return OmniSheetBody(
      fill: true,
      header: OmniSheetHeader(
        title: 'Thay ${widget.row.label}',
        subtitle: widget.row.info.serial,
      ),
      children: [
        OmniSearchField(hint: 'Tìm serial, model', onChanged: _load),
        if (_error case final e?)
          OmniErrorView(error: e, onRetry: () => unawaited(_load(_q)))
        else if (rows == null)
          const InvSkeleton(count: 4)
        else if (rows.isEmpty)
          OmniEmptyState(
            compact: true,
            title: 'Không còn ${Vocab.unit} nào để thay',
          )
        else
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final i in rows)
                OmniMoneyRow(
                  key: ValueKey('swap-unit-${i.id}'),
                  title: i.name,
                  amount: KhoUi.vnd(i.priceFor(widget.buyer)),
                  subtitle: Text(
                    [
                      ?i.serial,
                      if (i.specs.isNotEmpty) i.specs,
                      ?i.note,
                    ].join(' · '),
                  ),
                  onTap: () => Navigator.of(context).pop(i.pick(widget.buyer)),
                ),
            ],
          ),
      ],
    );
  }
}
