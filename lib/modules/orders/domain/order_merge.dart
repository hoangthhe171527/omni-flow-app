import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import 'order_list.dart';

/// Đơn ở đầu kia của một lần gộp (`merged_into`, `merged_from[]`).
typedef OrderRef = ({String id, String code});

OrderRef? orderRef(Object? raw) {
  if (raw is! Map) return null;
  final j = raw.cast<String, dynamic>();
  final id = j.str('id');
  return id == null ? null : (id: id, code: j.strOr('code', id));
}

/// Vì sao một đơn cùng khách không gộp được với đơn đang chọn. Mã lạ (API mới
/// hơn app) vẫn chặn, hiện như đơn đã đóng.
String? mergeBlock(Object? raw) => switch (raw) {
  null => null,
  'partly_delivered' => 'Đã giao một phần',
  'returned' => 'Đã có hàng trả lại',
  'other_creator' => 'Người khác lập đơn',
  'other_seller' => 'Người bán khác',
  _ => 'Đơn đã đóng',
};

/// Một đơn của khách trong tấm Gộp đơn (`GET /orders/{id}/merge-candidates`).
class MergeCandidate {
  const MergeCandidate({
    required this.id,
    required this.code,
    this.product = '',
    this.total = 0,
    this.status = OrderStatus.newOrder,
    this.block,
  });

  factory MergeCandidate.fromJson(Map<String, dynamic> j) => MergeCandidate(
    id: j.strOr('id', ''),
    code: j.strOr('code', ''),
    product: j.strOr('product', ''),
    total: j.dbl('total') ?? 0,
    status: OrderStatus.parse(j['status']),
    block: mergeBlock(j['reason']),
  );

  final String id;
  final String code;
  final String product;
  final double total;
  final OrderStatus status;

  /// null = gộp được.
  final String? block;
}

/// Cách tính VAT của đơn mới khi các đơn cũ tính khác nhau. Hỗ trợ mọi mức
/// thuế suất động theo `sales_policy.vat_rates` (`0|5|8|10|12|15|20`) + `none`.
enum MergeVat {
  none('none', 'Không xuất VAT'),
  zero('0', 'Cộng VAT 0%'),
  five('5', 'Cộng VAT 5%'),
  eight('8', 'Cộng VAT 8%'),
  ten('10', 'Cộng VAT 10%'),
  twelve('12', 'Cộng VAT 12%'),
  fifteen('15', 'Cộng VAT 15%'),
  twenty('20', 'Cộng VAT 20%');

  const MergeVat(this.wire, this.label);
  final String wire;
  final String label;

  static MergeVat? parse(Object? raw) {
    final s = raw is num ? raw.toInt().toString() : raw?.toString().trim();
    if (s == null || s.isEmpty) return null;
    for (final v in values) {
      if (v.wire == s) return v;
    }
    return null;
  }

  /// Danh sách lựa chọn theo `sales_policy.vat_rates` (luôn có `none` ở cuối).
  static List<MergeVat> forRates(List<int> rates) {
    final out = <MergeVat>[];
    for (final r in rates) {
      final matched = parse(r);
      if (matched != null && matched != none && !out.contains(matched)) {
        out.add(matched);
      }
    }
    if (out.isEmpty) out.add(eight);
    out.add(none);
    return out;
  }
}

/// Điều người gộp cần biết về đơn mới (`notices[]`); mã lạ bỏ qua.
String? mergeNotice(String raw) => switch (raw) {
  'needs_approval' => 'Có đơn chưa duyệt nên đơn mới phải duyệt lại.',
  'stock_and_lot' =>
    'Có cả hàng sẵn và hàng chờ lô. Gộp xong nên chia đợt giao.',
  'batches_dropped' => 'Đợt giao đã chia ở đơn cũ không giữ lại.',
  'plan_dropped' => 'Lịch thu ở đơn cũ không giữ lại.',
  'credit_waits_full_payment' =>
    'Doanh số và hoa hồng của các đơn đã thu đủ sẽ chờ đơn mới thu đủ.',
  _ => null,
};

/// Đơn mới sẽ ra sao (`POST /orders/merge/preview`). Mọi số do máy chủ tính.
class MergePreview {
  const MergePreview({
    this.status = OrderStatus.newOrder,
    this.lines = const [],
    this.goods = 0,
    this.vat = 0,
    this.vatMixed = false,
    this.total = 0,
    this.paid = 0,
    this.remaining = 0,
    this.deliverOn,
    this.notices = const [],
  });

  factory MergePreview.fromJson(Map<String, dynamic> j) => MergePreview(
    status: OrderStatus.parse(j['status']),
    lines: [
      for (final l in j.mapList('lines'))
        (
          id: l.strOr('id', ''),
          name: l.strOr('name', ''),
          qty: l.dbl('quantity') ?? 1,
          orderCode: l.strOr('order_code', ''),
          amount: l.dbl('amount'),
        ),
    ],
    goods: j.dbl('goods') ?? 0,
    vat: j.dbl('vat_amount') ?? 0,
    vatMixed: j['vat_mixed'] == true,
    total: j.dbl('total') ?? 0,
    paid: j.dbl('paid') ?? 0,
    remaining: j.dbl('remaining') ?? 0,
    deliverOn: j.day('deliver_on'),
    notices: j.strList('notices').map(mergeNotice).nonNulls.toList(),
  );

  final OrderStatus status;

  /// `amount` null = người xem không có quyền giá dòng đơn.
  final List<
    ({String id, String name, double qty, String orderCode, double? amount})
  >
  lines;
  final double goods;
  final double vat;

  /// Các đơn tính VAT khác nhau: phải chọn một cách cho đơn mới.
  final bool vatMixed;
  final double total;
  final double paid;
  final double remaining;
  final DateTime? deliverOn;
  final List<String> notices;
}

enum MergeRequestStatus {
  pending,
  approved,
  rejected,
  withdrawn,
  expired;

  static MergeRequestStatus parse(Object? raw) => values.firstWhere(
    (s) => s.name == raw,
    orElse: () => MergeRequestStatus.expired,
  );
}

/// Yêu cầu gộp người bán gửi quản trị (`/order-merge-requests`).
class MergeRequest {
  const MergeRequest({
    required this.id,
    required this.status,
    this.customerName = '',
    this.orderIds = const [],
    this.orderCodes = const [],
    this.reason = '',
    this.requestedByName,
    this.createdAt,
    this.decisionNote,
    this.result,
    this.canDecide = false,
    this.canWithdraw = false,
  });

  factory MergeRequest.fromJson(Map<String, dynamic> j) => MergeRequest(
    id: j.strOr('id', ''),
    status: MergeRequestStatus.parse(j['status']),
    customerName: j.strOr('customer_name', ''),
    orderIds: j.strList('order_ids'),
    orderCodes: j.strList('order_codes'),
    reason: j.strOr('reason', ''),
    requestedByName: j.str('requested_by_name'),
    createdAt: DateUtilsX.parse(j['created_at']),
    decisionNote: j.str('decision_note'),
    result: orderRef({
      'id': j['result_order_id'],
      'code': j['result_order_code'],
    }),
    canDecide: j['can_decide'] == true,
    canWithdraw: j['can_withdraw'] == true,
  );

  final String id;
  final MergeRequestStatus status;
  final String customerName;
  final List<String> orderIds;
  final List<String> orderCodes;
  final String reason;
  final String? requestedByName;
  final DateTime? createdAt;
  final String? decisionNote;

  /// Đơn mới, khi đã gộp.
  final OrderRef? result;
  final bool canDecide;
  final bool canWithdraw;

  bool get pending => status == MergeRequestStatus.pending;

  /// Kết quả của yêu cầu đã xử lý.
  String get outcome => [
    switch (status) {
      MergeRequestStatus.pending => 'Đang chờ quản trị xử lý.',
      MergeRequestStatus.approved =>
        'Đã gộp thành ${result?.code ?? 'đơn mới'}.',
      MergeRequestStatus.rejected => 'Yêu cầu bị từ chối.',
      MergeRequestStatus.withdrawn => 'Người gửi đã rút yêu cầu.',
      MergeRequestStatus.expired => 'Yêu cầu hết hiệu lực vì đơn đã thay đổi.',
    },
    ?decisionNote,
  ].join(' ');
}

abstract final class MergeRule {
  static const min = 2;
  static const max = 10;
}

/// Đơn lúc gộp (`merged_snapshot`). Hàng và tiền đã chuyển sang đơn mới nên
/// các số thường của đơn cũ bằng 0.
class MergedSnapshot {
  const MergedSnapshot({this.total = 0, this.paid = 0, this.lines = const []});

  /// null = đơn chưa gộp, hoặc gộp từ trước khi có bản chụp.
  static MergedSnapshot? parse(Object? raw) => switch (raw) {
    final Map<String, dynamic> j when j['total'] != null => MergedSnapshot(
      total: j.dbl('total') ?? 0,
      paid: j.dbl('paid') ?? 0,
      lines: [
        for (final l in j.mapList('lines'))
          (name: l.strOr('name', ''), quantity: l.intOr('quantity', 1)),
      ],
    ),
    _ => null,
  };

  /// Gồm VAT.
  final double total;
  final double paid;
  final List<({String name, int quantity})> lines;
}
