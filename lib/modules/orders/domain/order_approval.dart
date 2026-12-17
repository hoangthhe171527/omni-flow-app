import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';

/// Loại cờ cảnh báo của đơn (`flags[].code`, Bản Chính đợt 2 · B2). Cờ chỉ để
/// người duyệt cân nhắc, không chặn duyệt.
enum OrderFlagKind {
  belowFloor('below_floor', 'Dưới giá sàn'),
  priceTier('price_tier_mismatch', 'Sai bảng giá'),
  overCredit('over_credit', 'Vượt hạn mức nợ');

  const OrderFlagKind(this.wire, this.label);
  final String wire;
  final String label;
}

/// Một cờ: loại, món dính cờ, số so sánh ([limit] = sàn / hạn mức, [actual] =
/// giá bán / nợ sau đơn).
class OrderFlag {
  const OrderFlag({required this.kind, this.lineName, this.limit, this.actual});

  /// Cờ lạ (server thêm loại mới) bị bỏ qua, không vỡ màn.
  static OrderFlag? parse(Map<String, dynamic> j) {
    final code = j.str('code');
    final kind = OrderFlagKind.values.where((k) => k.wire == code).firstOrNull;
    return kind == null
        ? null
        : OrderFlag(
            kind: kind,
            lineName: j.str('line_name'),
            limit: j.dbl('limit'),
            actual: j.dbl('actual'),
          );
  }

  static List<OrderFlag> listOf(Map<String, dynamic> j) => [
    for (final f in j.mapList('flags')) ?parse(f),
  ];

  final OrderFlagKind kind;
  final String? lineName;
  final double? limit;
  final double? actual;

  /// "KAWAI BL-71: bán 30.000.000, sàn 32.000.000" / "nợ …, hạn mức …"; rỗng
  /// khi server không gửi số.
  String get detail {
    final numbers = limit == null || actual == null
        ? null
        : kind == OrderFlagKind.overCredit
        ? 'nợ ${_n(actual!)}, hạn mức ${_n(limit!)}'
        : 'bán ${_n(actual!)}, sàn ${_n(limit!)}';
    return [?lineName, ?numbers].join(': ');
  }

  /// "Dưới giá sàn · KAWAI BL-71: bán …".
  String get text =>
      [kind.label, detail].where((s) => s.isNotEmpty).join(' · ');

  static String _n(double v) => Formatters.money(v, suffix: '');
}

/// Nhãn các loại cờ, mỗi loại một lần ("Dưới giá sàn, Vượt hạn mức nợ").
String orderFlagLabels(Iterable<OrderFlag> flags) =>
    {for (final f in flags) f.kind.label}.join(', ');

/// Vì sao đơn huỷ (`cancellation`): từ chối duyệt hoặc huỷ thường.
class OrderCancellation {
  const OrderCancellation({
    this.rejected = false,
    this.reason = '',
    this.byName,
  });

  static OrderCancellation? parse(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    return OrderCancellation(
      rejected: j.str('kind') == 'rejected',
      reason: j.strOr('reason', '').trim(),
      byName: j.str('by_name'),
    );
  }

  final bool rejected;
  final String reason;
  final String? byName;
}

/// Đơn đang chờ duyệt, đủ cho tấm Duyệt / Từ chối (danh sách, chi tiết đơn,
/// Việc cần làm cùng dùng).
class ApprovableOrder {
  const ApprovableOrder({
    required this.id,
    required this.code,
    this.customerName = '',
    this.total = 0,
    this.paid = 0,
    this.flags = const [],
  });

  final String id;
  final String code;
  final String customerName;
  final double total;
  final double paid;

  /// Cờ đang lưu trên đơn; tấm Duyệt đọc lại vì nợ của khách đổi theo ngày.
  final List<OrderFlag> flags;
}

/// Kết quả từng đơn của `POST /orders/approve`.
typedef OrderApproveResult = ({
  String id,
  String code,
  bool ok,
  String? message,
});
