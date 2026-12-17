import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';

/// Ba chứng từ của đơn (Bản Chính đợt 3), khoá như `prints` của API.
enum OrderDocType {
  invoice('Hoá đơn bán hàng'),
  delivery('Phiếu xuất kho'),
  warranty('Phiếu bảo hành');

  const OrderDocType(this.label);
  final String label;
}

/// Số lần in một chứng từ (chỉ lượt In, không tính chia sẻ).
class OrderPrintStat {
  const OrderPrintStat({this.count = 0, this.lastAt, this.lastByName});

  final int count;
  final DateTime? lastAt;
  final String? lastByName;

  /// "Đã in 2 lần · 12/12 10:30, Anh Minh" / "Chưa in".
  String get text {
    if (count == 0) return 'Chưa in';
    final at = lastAt;
    final when = at == null
        ? null
        : '${Formatters.dayMonth(at)} ${Formatters.time(at)}';
    final last = [?when, ?lastByName].join(', ');
    return last.isEmpty ? 'Đã in $count lần' : 'Đã in $count lần · $last';
  }
}

typedef OrderPrints = Map<OrderDocType, OrderPrintStat>;

OrderPrints parseOrderPrints(Map<String, dynamic> j) => {
  for (final t in OrderDocType.values)
    t: switch (j.child(t.name)) {
      final p => OrderPrintStat(
        count: p.intOr('count'),
        lastAt: DateUtilsX.parse(p['last_at']),
        lastByName: p.str('last_by_name'),
      ),
    },
};
