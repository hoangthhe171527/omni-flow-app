import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/search/omni_fold.dart';
import '../../../../design/components/components.dart';
import '../../application/kho_providers.dart';
import '../../application/order_draft_sync.dart';
import '../widgets/inventory_ui.dart';
import '../widgets/kho_ui.dart';

/// "Thêm hàng trong kho": cây còn bán và hàng mới, chọn nhiều, giá theo khách.
/// Dùng ở Tạo đơn, trang đơn và báo giá. [taken] = `DraftLine.source` đã có.
Future<List<DraftPick>?> showPickStockSheet(
  BuildContext context, {
  required Buyer buyer,
  Set<String> taken = const {},
}) => showOmniSheet<List<DraftPick>>(
  context: context,
  expand: true,
  builder: (_) => _PickStockSheet(buyer: buyer, taken: taken),
);

class _PickStockSheet extends ConsumerStatefulWidget {
  const _PickStockSheet({required this.buyer, required this.taken});

  final Buyer buyer;
  final Set<String> taken;

  @override
  ConsumerState<_PickStockSheet> createState() => _PickStockSheetState();
}

class _PickStockSheetState extends ConsumerState<_PickStockSheet> {
  final _picked = <String, ({SellItem item, int qty})>{};
  List<SellItem>? _units;
  Object? _error;
  int _tab = 0;
  int _seq = 0;
  String _q = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final seq = ++_seq;
    setState(() => _error = null);
    try {
      final meta = await ref.read(khoMetaProvider.future);
      final page = await ref.read(khoUnitsReaderProvider).available(q: _q);
      if (!mounted || seq != _seq) return;
      setState(
        () => _units = [for (final u in page) SellItem.unit(u, meta: meta)],
      );
    } catch (e) {
      if (mounted && seq == _seq) {
        setState(() {
          _units = null;
          _error = e;
        });
      }
    }
  }

  void _search(String q) {
    setState(() => _q = q);
    unawaited(_load());
  }

  void _toggle(SellItem i) => setState(() {
    if (_picked.remove(i.id) == null) _picked[i.id] = (item: i, qty: 1);
  });

  @override
  Widget build(BuildContext context) {
    final n = _picked.length;
    return OmniSheetBody(
      fill: true,
      header: const OmniSheetHeader(title: 'Thêm hàng'),
      footer: FilledButton(
        key: const ValueKey('pick-stock-done'),
        onPressed: n == 0
            ? null
            : () => Navigator.of(context).pop([
                for (final p in _picked.values)
                  p.item.pick(widget.buyer, qty: p.qty),
              ]),
        child: Text(n == 0 ? 'Chọn hàng' : 'Thêm $n món'),
      ),
      children: [
        OmniSearchField(
          key: const ValueKey('pick-stock-search'),
          hint: 'Tìm serial, model',
          onChanged: _search,
        ),
        OmniSegmented(
          labels: [Vocab.unitCap, 'Hàng mới'],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        if (_tab == 0) _unitList() else _goodsList(),
      ],
    );
  }

  Widget _unitList() {
    if (_error case final e?) {
      return OmniErrorView(error: e, onRetry: () => unawaited(_load()));
    }
    final units = _units;
    if (units == null) return const InvSkeleton(count: 5);
    // Cây đã chọn giữ ở đầu khi đổi từ khoá.
    final ids = {for (final u in units) u.id};
    return _list([
      for (final p in _picked.values)
        if (p.item.kind == DraftKind.unit && !ids.contains(p.item.id)) p.item,
      ...units,
    ]);
  }

  Widget _goodsList() {
    final res = ref.watch(khoItemsProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull;
    final items = res.valueOrNull;
    if (items == null) {
      return res.hasError
          ? OmniErrorView(
              error: res.error!,
              onRetry: () => ref.invalidate(khoItemsProvider),
            )
          : const InvSkeleton(count: 5);
    }
    return _list([
      for (final i in items)
        if (i.available > 0 &&
            omniMatchesAny([i.brand, i.model, i.code, i.color], _q))
          SellItem.goods(i, meta: meta),
    ]);
  }

  Widget _list(List<SellItem> rows) {
    if (rows.isEmpty) {
      return const OmniEmptyState(
        compact: true,
        title: 'Không có hàng nào khớp',
      );
    }
    return OmniGroupSection(
      dividerIndent: 16,
      children: [for (final i in rows) _row(i)],
    );
  }

  Widget _row(SellItem i) {
    final buyer = widget.buyer;
    final inCart = widget.taken.contains(i.pick(buyer).line.source);
    final locked = i.retailLocked(buyer);
    final price = i.priceFor(buyer);
    final picked = _picked[i.id];
    final row = OmniMoneyRow(
      key: ValueKey('pick-stock-${i.id}'),
      title: i.name,
      amount: price == null ? 'Chưa có giá' : KhoUi.vnd(price),
      subtitle: Text(
        [
          ?i.serial,
          if (i.specs.isNotEmpty) i.specs,
          if (i.hasQty) 'Còn ${i.roomFor(buyer)}',
          if (inCart)
            'Đã có trong đơn'
          else if (locked)
            'Chỉ bán lẻ, không bán cho đại lý'
          else
            ?i.note,
        ].join(' · '),
      ),
      selected: picked != null,
      onTap: inCart || locked ? null : () => _toggle(i),
    );
    if (picked == null || !i.hasQty) {
      return inCart || locked ? Opacity(opacity: .5, child: row) : row;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        OmniGroupRow(
          title: 'Số lượng',
          chevron: false,
          trailing: InvStepper(
            value: picked.qty,
            min: 1,
            max: i.roomFor(buyer) ?? 1,
            onChanged: (q) => setState(() => _picked[i.id] = (item: i, qty: q)),
          ),
        ),
      ],
    );
  }
}
