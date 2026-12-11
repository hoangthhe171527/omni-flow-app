part of 'sell_sheet.dart';

/// Tiền của tấm theo các dòng đang có (Tạo đơn 9): tiền hàng chưa VAT, VAT,
/// giá vốn dự kiến. Dòng theo thứ tự gửi: cây → hàng mới → đặt trước theo lô
/// → dòng khác ([net] dùng cùng chỉ số).
class _SellTotals {
  const _SellTotals({
    required this.total,
    required this.vat,
    this.split,
    this.cost,
  });

  /// Tiền hàng chưa VAT (= giá trị đơn).
  final int total;
  final int vat;

  /// Tách "Đã gồm VAT"; null ở chế độ khác.
  final VatSplit? split;

  /// Giá vốn dự kiến; null = người xem không có `kho.cost`.
  final int? cost;

  /// Tổng thanh toán.
  int get grand => total + vat;

  /// Lợi nhuận dự kiến GỒM VAT (quyết định 06/12/2026).
  int? get profit => cost == null ? null : grand - cost!;

  /// Đơn giá gửi đi của dòng thứ [i]: "Đã gồm VAT" thì giá chưa VAT.
  int net(int i, int typed) => split == null ? typed : split!.nets[i];
}

extension _SellSheetMoney on _SellSheetState {
  List<_Item> get _itemsNow => _canItems ? _items : const <_Item>[];

  /// [full] = đơn mới (có VAT); [seeCost] = có `kho.cost`.
  _SellTotals _totals({required bool full, required bool seeCost}) {
    final items = _itemsNow;
    final lines = <({int price, int qty})>[
      for (final u in _units) (price: _prices[u.id] ?? 0, qty: 1),
      for (final i in items) (price: i.price ?? 0, qty: i.qty),
      for (var i = 0; i < widget.presale.length; i++)
        (price: _lotPrice[i] ?? 0, qty: _lotQty[i] ?? 0),
      for (final x in _extras) (price: x.unitPrice, qty: x.qty),
    ];
    final typed = lines.fold<int>(0, (a, l) => a + l.price * l.qty);
    final split = full && _vatMode == 'incl'
        ? SellMoney.splitVatIncluded(lines)
        : null;
    final total = split?.goods ?? typed;
    return _SellTotals(
      total: total,
      vat: !full ? 0 : split?.vat ?? _vat(total),
      split: split,
      cost: seeCost
          ? [
              for (final u in _units) (u.cost ?? 0).round(),
              for (final i in items) i.qty * (i.product.fixedCost ?? 0).round(),
              for (final x in _extras) x.qty * (x.unitCost ?? 0),
            ].fold<int>(0, (a, b) => a + b)
          : null,
    );
  }

  /// Cảnh báo giá từng cây: dưới vốn chỉ với người xem được vốn; dưới sàn
  /// với mọi người.
  PriceFlag? _flagOf(InventoryUnit u, {required bool seeCost}) =>
      SellMoney.priceFlag(_prices[u.id], u.floor, seeCost ? u.cost : null);

  /// Câu cảnh báo dưới dòng cây: "Dưới giá sàn 30.000.000 ₫".
  String _flagText(InventoryUnit u, PriceFlag f) =>
      '${f.label} ${_vnd(f == PriceFlag.belowCost ? u.cost : u.floor)}';

  /// Hỏi lại trước khi tạo đơn (mục 3): giá dưới sàn / dưới vốn, công nợ
  /// sau đơn vượt hạn mức. Không có gì cần hỏi → true ngay.
  Future<bool> _confirmRisks({
    required _SellTotals money,
    required bool seeCost,
    required String label,
    required bool full,
  }) async {
    final low = [
      for (final u in _units)
        if (_flagOf(u, seeCost: seeCost) case final f?)
          '${[u.name, ?u.serial].join(' · ')}: ${_vnd(_prices[u.id])}, '
              '${f.label.toLowerCase()} ${_vnd(f == PriceFlag.belowCost ? u.cost : u.floor)}',
    ];
    final credit = _customer == null
        ? null
        : ref.read(sellCreditProvider(_customer!.id)).valueOrNull;
    final add = money.grand - (full ? _deposit : 0);
    final check = credit == null
        ? null
        : SellMoney.creditCheck(credit.debt, credit.limit, add);
    final over = check != null && check.over;
    if (low.isEmpty && !over) return true;
    return showOmniConfirm(
      context: context,
      title: [
        label,
        if (money.grand > 0) _vnd(money.grand),
        'cho ${_customer?.name ?? 'khách'}?',
      ].join(' '),
      message: [
        ...low,
        if (over)
          'Công nợ sau đơn ${_vnd(check.after)}, vượt hạn mức '
              '${_vnd(credit!.limit)}.',
      ].join('\n'),
      confirmLabel: 'Vẫn ${label.toLowerCase()}',
      cancelLabel: 'Quay lại sửa',
    );
  }
}

/// Số ở đầu nhóm (tổng, lãi): chữ phụ, số thẳng hàng.
class _SellSum extends StatelessWidget {
  const _SellSum(this.text);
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
