import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import 'order_approval.dart';
import 'order_merge.dart';

export 'order_approval.dart';

/// Loại khách để lọc danh sách đơn (`customer_tier`, đồng bộ Web Đợt 2).
enum OrderCustomerTier {
  retail('retail', 'Khách lẻ'),
  dealer('dealer', 'Đại lý'),
  ctv('ctv', 'Giáo viên / CTV');

  const OrderCustomerTier(this.wire, this.label);
  final String wire;
  final String label;

  static OrderCustomerTier? tryParse(Object? raw) => switch (raw) {
    'retail' => retail,
    'dealer' => dealer,
    'ctv' => ctv,
    _ => null,
  };
}

/// Dữ liệu tổng hợp từ `GET /orders/summary` (dải tóm tắt 2×2 + đếm tab).
class OrderSummaryData {
  const OrderSummaryData({
    required this.tabCounts,
    this.total = 0,
    this.totalValue = 0,
    this.totalVat = 0,
    this.totalPaid = 0,
    this.outstanding = 0,
  });

  final OrderTabCounts tabCounts;
  final int total;
  final double totalValue;
  final double totalVat;
  final double totalPaid;
  final double outstanding;

  double get grandTotal => totalValue + totalVat;
}

/// Trạng thái thu tiền của đơn (`pay_status`).
enum OrderPayStatus {
  unpaid('Chưa thu'),
  partial('Thu một phần'),
  paid('Đã thu đủ');

  const OrderPayStatus(this.label);
  final String label;

  static OrderPayStatus parse(Object? raw) => switch (raw) {
    'paid' => paid,
    'partial' => partial,
    _ => unpaid,
  };
}

/// Trạng thái đơn một trục (rà soát Bán hàng, chốt 01/12/2026 — câu 15; API
/// `OrderLifecycle`): Chờ duyệt → Đã xác nhận → Đã giao → Hoàn tất (server tự
/// suy khi đã giao + thu đủ) | Đã huỷ | Đã gộp. Chờ duyệt → Đã xác nhận chỉ qua
/// lệnh duyệt (`POST /orders/approve`, Bản Chính đợt 2).
///
/// [merged] (Bản Chính 16/12/2026): đơn đã gộp vào đơn mới, chỉ để xem; chỉ
/// server đặt, app không gửi lên.
enum OrderStatus {
  newOrder('new', 'Chờ duyệt'),
  processing('processing', 'Đã xác nhận'),
  delivered('delivered', 'Đã giao'),
  completed('completed', 'Hoàn tất'),
  cancelled('cancelled', 'Đã huỷ'),
  merged('merged', 'Đã gộp');

  const OrderStatus(this.wire, this.label);

  /// Giá trị ghi lên API (chỉ trong `OrderLifecycle::WRITABLE`).
  final String wire;
  final String label;

  static OrderStatus parse(Object? raw) => switch (raw) {
    'processing' => processing,
    'delivered' => delivered,
    'completed' => completed,
    'cancelled' => cancelled,
    'merged' => merged,
    // `pending` (Chờ xử lý, đơn cũ) đi như Chờ duyệt.
    _ => newOrder,
  };

  /// Đã giao hàng (đã xuất kho): Đã giao + Hoàn tất.
  bool get shipped => this == delivered || this == completed;

  /// Đơn chết (`OrderStatuses::DEAD` của API): đã huỷ hoặc đã gộp. Không thu
  /// tiền, không tính còn nợ, không cộng tổng, không sửa.
  bool get dead => this == cancelled || this == merged;

  /// Còn sửa hàng được (thêm / gỡ cây, gộp đơn): chưa giao, chưa chết.
  bool get open => !shipped && !dead;
}

/// Bước hiển thị của đơn trên app (artifact Bán hàng, Đợt 2): như
/// [OrderStatus] + "Sẵn sàng giao" — trạng thái SUY (đơn Đã xác nhận có đủ cây
/// xong, `units_progress.ready` của API), không lưu, không bao giờ gửi lên.
enum OrderStage {
  newOrder('Chờ duyệt'),
  confirmed('Đã xác nhận'),
  ready('Sẵn sàng giao'),
  delivered('Đã giao'),
  completed('Hoàn tất'),
  cancelled('Đã huỷ'),
  merged('Đã gộp');

  const OrderStage(this.label);
  final String label;

  static OrderStage of(OrderStatus s, {required bool ready}) => switch (s) {
    OrderStatus.newOrder => newOrder,
    OrderStatus.processing => ready ? OrderStage.ready : confirmed,
    OrderStatus.delivered => delivered,
    OrderStatus.completed => completed,
    OrderStatus.cancelled => cancelled,
    OrderStatus.merged => merged,
  };
}

/// Tiến độ cây của đơn (`units_progress` khi gọi danh sách `with_units=1`).
typedef OrderUnitsProgress = ({int total, int done, bool ready});

OrderUnitsProgress? _unitsProgress(Object? raw) {
  if (raw is! Map) return null;
  final j = raw.cast<String, dynamic>();
  return (
    total: j.intOr('total'),
    done: j.intOr('done'),
    ready: j['ready'] == true,
  );
}

/// Hình thức thu (`ORDER_PAYMENT_METHODS` của web).
enum PaymentMethod {
  cash('cash', 'Tiền mặt'),
  transfer('transfer', 'Chuyển khoản'),
  card('card', 'Thẻ'),
  other('other', 'Khác'),

  /// Đợt thu do phiếu mua "Trừ vào đơn" ghi (Kho Đợt 3a KH-25): chỉ đọc —
  /// không chọn được khi ghi thu, xoá phiếu mua ở Kho mới gỡ được (API 422).
  tradeIn('trade_in', 'Thu cũ đổi mới'),

  /// Tiền hoàn khi khách trả hàng (Sổ quỹ API-3): đợt thu ÂM do phiếu `TH`
  /// ghi, chỉ đọc — huỷ phiếu trả ở Kho mới gỡ được (API 422 `payment`).
  returnRefund('return_refund', 'Hoàn tiền');

  const PaymentMethod(this.wire, this.label);
  final String wire;
  final String label;

  /// Hình thức chọn được khi ghi thu (bỏ [tradeIn], [returnRefund]).
  static List<PaymentMethod> get recordable =>
      values.where((m) => m != tradeIn && m != returnRefund).toList();

  static PaymentMethod parse(Object? raw) => values.firstWhere(
    (m) => m.wire == raw,
    orElse: () => PaymentMethod.other,
  );
}

/// Một dòng của danh sách đơn (`GET /orders`).
class OrderRow {
  const OrderRow({
    required this.id,
    required this.code,
    required this.customerName,
    this.product = '',
    this.value = 0,
    this.vat = 0,
    this.paid = 0,
    this.status = OrderStatus.newOrder,
    this.payStatus = OrderPayStatus.unpaid,
    this.createdAt,
    this.deliverOn,
    this.deliveredOn,
    this.units,
    this.customerId,
    this.settlement,
    this.holdUntil,
    this.flags = const [],
    this.batches = 0,
    this.batchesDelivered = 0,
    this.mergedSnapshot,
    this.customerTier,
  });

  factory OrderRow.fromJson(Map<String, dynamic> j) => OrderRow(
    id: j.strOr('id', ''),
    code: j.str('code') ?? j.strOr('id', ''),
    customerName: j.strOr('customer_name', ''),
    product: j.strOr('product', ''),
    value: j.dbl('value') ?? 0,
    vat: j.dbl('vat_amount') ?? 0,
    paid: j.dbl('paid') ?? 0,
    status: OrderStatus.parse(j['status']),
    payStatus: OrderPayStatus.parse(j['pay_status']),
    createdAt: DateUtilsX.parse(j['closed_at'] ?? j['created_at']),
    deliverOn: j.day('deliver_on'),
    deliveredOn: j.day('delivered_on'),
    units: _unitsProgress(j['units_progress']),
    customerId: j.str('customer_id'),
    settlement: CancelSettlement.parse(j['cancel_settlement']),
    holdUntil: j.day('hold_until'),
    flags: OrderFlag.listOf(j),
    batches: j.mapList('batches').length,
    batchesDelivered: j
        .mapList('batches')
        .where((b) => b.day('delivered_on') != null)
        .length,
    mergedSnapshot: MergedSnapshot.parse(j['merged_snapshot']),
    customerTier: OrderCustomerTier.tryParse(
      j['customer_price_tier'] ?? j['customer_tier'],
    ),
  );

  final String id;
  final String code;
  final String customerName;
  final String product;

  /// Tiền hàng, chưa VAT.
  final double value;
  final double vat;
  final double paid;

  /// Tổng khách phải trả: tiền hàng + VAT.
  double get total => value + vat;
  final OrderStatus status;
  final OrderPayStatus payStatus;
  final DateTime? createdAt;

  /// Hẹn giao / ngày đã giao (`Y-m-d`, câu 15).
  final DateTime? deliverOn;
  final DateTime? deliveredOn;

  /// null = API không gửi (thiếu `with_units`).
  final OrderUnitsProgress? units;

  final String? customerId;

  /// Quyết toán của đơn huỷ đã thu tiền.
  final CancelSettlement? settlement;

  /// Hạn giữ hàng (`hold_until`); chỉ có nghĩa khi đơn còn mở.
  final DateTime? holdUntil;

  /// Cờ cảnh báo lưu trên đơn — chỉ hiện khi còn chờ duyệt.
  final List<OrderFlag> flags;

  /// Số đợt giao và số đợt đã giao; 0 = đơn giao một lần.
  final int batches;
  final int batchesDelivered;

  /// Hàng và tiền của đơn lúc gộp (đơn Đã gộp).
  final MergedSnapshot? mergedSnapshot;

  /// Loại khách (`retail` | `dealer` | `ctv`), null nếu API không gửi.
  final OrderCustomerTier? customerTier;

  bool get waiting => status == OrderStatus.newOrder;

  ApprovableOrder get approvable => ApprovableOrder(
    id: id,
    code: code,
    customerName: customerName,
    total: total,
    paid: paid,
    flags: flags,
  );

  /// Đã huỷ hoặc đã gộp ([OrderStatus.dead]).
  bool get dead => status.dead;
  double get remaining => dead || paid >= total ? 0 : total - paid;

  OrderStage get stage => OrderStage.of(status, ready: units?.ready ?? false);
}

/// Một đợt thu trong sổ thu của đơn (`payments[]`).
class OrderPayment {
  const OrderPayment({
    required this.id,
    required this.amount,
    this.paidAt,
    this.method = PaymentMethod.other,
    this.note,
    this.sourceId,
    this.sourceCode,
    this.fromKho = false,
  });

  factory OrderPayment.fromJson(Map<String, dynamic> j) {
    final src = j['source'];
    final source = src is Map ? src.cast<String, dynamic>() : null;
    return OrderPayment(
      id: j.strOr('id', ''),
      amount: j.dbl('amount') ?? 0,
      paidAt: DateUtilsX.parse(j['paid_at']),
      method: PaymentMethod.parse(j['method']),
      note: j.str('note'),
      sourceId: source?.str('id'),
      sourceCode: source?.str('code'),
      fromKho: source != null,
    );
  }

  final String id;
  final double amount;
  final DateTime? paidAt;
  final PaymentMethod method;
  final String? note;

  /// Phiếu Kho sinh ra đợt thu (`source.id`), để trả đàn thu cũ khi huỷ đơn.
  final String? sourceId;

  /// Mã chứng từ Kho sinh ra đợt thu (`source.code`): phiếu mua `PM-0028`
  /// (KH-25) hoặc phiếu khách trả `TH-0012` (đợt thu âm, Sổ quỹ API-3).
  final String? sourceCode;

  /// Đợt thu do chứng từ Kho ghi (`source` khác null): không xoá trên đơn
  /// (`DELETE` → 422 `payment`), gỡ bằng cách xoá phiếu mua. App không có
  /// nút xoá đợt thu; cờ này để dòng ghi rõ nguồn.
  final bool fromKho;
}

/// Tab của danh sách đơn (Bản Chính đợt 2): mỗi tab là một `group` server lọc
/// và đếm (`by_group`). "Tất cả" không gồm đơn đã huỷ / đã gộp; "Còn nợ" không
/// tính đơn chờ duyệt.
enum OrderListFilter {
  live('Tất cả'),
  wait('Chờ duyệt'),
  ship('Cần giao'),
  owe('Còn nợ'),
  done('Đã giao'),
  off('Đã huỷ, đã gộp');

  const OrderListFilter(this.label);
  final String label;
}

/// Số đơn mỗi tab (`GET /orders/summary` `by_group`), cùng bộ lọc với danh
/// sách. Thiếu khoá = 0.
typedef OrderTabCounts = Map<OrderListFilter, int>;

/// Khoảng ngày chốt của đơn trong tấm lọc.
enum OrderWhen {
  week('7 ngày'),
  month('Tháng này'),
  lastMonth('Tháng trước');

  const OrderWhen(this.label);
  final String label;

  /// Khoảng `closed_from` / `closed_to` tính từ hôm nay.
  (DateTime, DateTime) range(DateTime today) {
    final day = DateTime(today.year, today.month, today.day);
    return switch (this) {
      week => (day.subtract(const Duration(days: 6)), day),
      month => (DateTime(day.year, day.month), day),
      lastMonth => (
        DateTime(day.year, day.month - 1),
        DateTime(day.year, day.month, 0),
      ),
    };
  }
}

/// Quyết toán của đơn huỷ đã thu tiền (`cancel_settlement`): đã thu = đã hoàn +
/// giữ lại + còn nợ khách.
class CancelSettlement {
  const CancelSettlement({
    this.paid = 0,
    this.refunded = 0,
    this.kept = 0,
    this.owed = 0,
    this.date,
  });

  static CancelSettlement? parse(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    return CancelSettlement(
      paid: j.intOr('paid'),
      refunded: j.intOr('refunded'),
      kept: j.intOr('kept'),
      owed: j.intOr('owed'),
      date: j.day('date'),
    );
  }

  final int paid;
  final int refunded;
  final int kept;

  /// Còn phải trả khách.
  final int owed;
  final DateTime? date;
}
