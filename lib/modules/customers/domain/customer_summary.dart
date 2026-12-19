import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import 'customer_tier.dart';

/// `GET /customers/{id}/summary`: nợ, doanh số, đơn và hạng của một khách.
class CustomerSummary {
  const CustomerSummary({
    this.ordersCount = 0,
    this.opportunitiesCount = 0,
    this.debt = 0,
    this.refundDue = 0,
    this.creditLimit = 0,
    this.sales12m = 0,
    this.revenueYtd = 0,
    this.avgOrderIntervalDays,
    this.lastOrderAt,
    this.tier,
  });

  factory CustomerSummary.fromJson(Map<String, dynamic> json) =>
      CustomerSummary(
        ordersCount: json.child('orders').intOr('count'),
        opportunitiesCount: json.intOr('opportunities_count'),
        debt: json.dbl('debt')?.round() ?? 0,
        refundDue: json.dbl('refund_due')?.round() ?? 0,
        creditLimit: json.dbl('credit_limit')?.round() ?? 0,
        sales12m: json.dbl('sales_12m')?.round() ?? 0,
        revenueYtd: json.dbl('revenue_ytd')?.round() ?? 0,
        avgOrderIntervalDays: json['avg_order_interval_days'] is num
            ? (json['avg_order_interval_days'] as num).round()
            : null,
        lastOrderAt: DateUtilsX.parse(json['last_order_at']),
        tier: CustomerTier.maybe(json['tier']),
      );

  final int ordersCount;
  final int opportunitiesCount;

  /// Còn phải thu của đơn và phí dịch vụ.
  final int debt;

  /// Khách trả dư, còn phải trả lại.
  final int refundDue;

  /// Hạn mức nợ; 0 = không giới hạn.
  final int creditLimit;
  final int sales12m;

  /// Doanh số năm hiện tại (calendar YTD giờ VN, Wave 2).
  final int revenueYtd;

  /// Số ngày trung bình giữa các đơn khi có >= 2 đơn hợp lệ (Wave 2).
  final int? avgOrderIntervalDays;
  final DateTime? lastOrderAt;
  final CustomerTier? tier;

  bool get overLimit => creditLimit > 0 && debt > creditLimit;

  /// Số tiền còn được nợ; âm = đã vượt.
  int get creditLeft => creditLimit - debt;

  /// Phần hạn mức đã dùng (1 = hết); null khi không đặt hạn mức.
  double? get creditUsed => creditLimit > 0 ? debt / creditLimit : null;
}
