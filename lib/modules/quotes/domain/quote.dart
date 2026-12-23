import 'package:flutter/foundation.dart';

import '../../../core/domain/item_specs.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';

/// Trạng thái báo giá; `expired` do máy chủ suy từ hạn hiệu lực.
enum QuoteStatus {
  draft('Nháp'),
  sent('Đã gửi'),
  accepted('Đồng ý'),
  rejected('Từ chối'),
  expired('Hết hạn');

  const QuoteStatus(this.label);

  final String label;

  /// Chưa có kết quả: còn sửa, gia hạn, xoá được.
  bool get open => this == draft || this == sent || this == expired;

  static QuoteStatus parse(Object? raw) =>
      values.asNameMap()['$raw'] ?? QuoteStatus.draft;
}

/// Món của báo giá trong kho (`availability.state`).
enum QuoteStock { ok, held, sold, short }

/// Một món của báo giá. [raw] giữ nguyên dòng máy chủ trả để gửi lại khi sửa
/// món khác — không mất trường app chưa biết.
@immutable
class QuoteLine {
  const QuoteLine(this.raw);

  final Map<String, dynamic> raw;

  Map<String, dynamic> get _ref => raw.child('item_ref');

  String get kind => _ref.str('kind') ?? 'free';
  String? get refId => _ref.str('id');

  /// Tên món; báo giá cũ chỉ có `description`.
  String get name => raw.str('name') ?? raw.str('description') ?? '—';
  String? get serial => raw.str('serial');

  /// Bản chụp thuộc tính của món; máy chủ tự ghi, app gửi lại cũng bỏ qua.
  List<ItemSpec> get specs => ItemSpec.parseList(raw['specs']);
  int get qty => raw.intOr('qty', 1) < 1 ? 1 : raw.intOr('qty', 1);
  int get unitPrice => (raw.dbl('unit_price') ?? 0).round();
  int get amount => qty * unitPrice;

  /// Một cây cụ thể: số lượng luôn là 1.
  bool get single => kind == 'unit' || kind == 'lot';

  /// null = dòng không gắn món kho, hoặc báo giá đã có kết quả.
  QuoteStock? get stock => QuoteStock.values.asNameMap()[_avail.str('state')];
  int? get available =>
      _avail['available'] == null ? null : _avail.intOr('available');
  Map<String, dynamic> get _avail => raw.child('availability');

  bool get gone => switch (stock) {
    null || QuoteStock.ok => false,
    _ => true,
  };

  /// Vì sao không lên đơn được; null khi còn bán.
  String? get goneText => switch (stock) {
    QuoteStock.held => 'Đơn khác đã giữ',
    QuoteStock.sold => 'Đã có người mua',
    QuoteStock.short => 'Chỉ còn ${available ?? 0}',
    _ => null,
  };

  QuoteLine copyWith({int? qty, int? unitPrice}) =>
      QuoteLine({...raw, 'qty': ?qty, 'unit_price': ?unitPrice});

  /// Dòng gửi lại máy chủ: bỏ phần máy chủ tính lúc đọc.
  Map<String, Object?> get body => {...raw}..remove('availability');
}

/// Một báo giá (`GET /quotes`, `GET /quotes/{id}`). Tiền do máy chủ tính.
@immutable
class Quote {
  const Quote({
    required this.id,
    required this.no,
    required this.status,
    this.title,
    this.customerId,
    this.customerName = '',
    this.opportunityId,
    this.total = 0,
    this.vatMode = 'none',
    this.vatAmount = 0,
    this.priceMode,
    this.note,
    this.lines = const [],
    this.validUntil,
    this.createdAt,
    this.orderId,
    this.orderCode,
    this.rejectedReason,
    this.goneCount = 0,
    this.ownerName,
  });

  factory Quote.fromJson(Map<String, dynamic> j) => Quote(
    id: j.strOr('id', ''),
    no: j.str('quote_no') ?? j.strOr('id', ''),
    status: QuoteStatus.parse(j['status']),
    title: j.str('title'),
    customerId: j.str('customer_id'),
    customerName: j.strOr('customer_name', ''),
    opportunityId: j.str('opportunity_id'),
    total: j.dbl('total_amount') ?? 0,
    vatMode: j.strOr('vat_mode', 'none'),
    vatAmount: j.dbl('vat_amount') ?? 0,
    priceMode: j.str('price_mode'),
    note: j.str('note'),
    lines: [for (final l in j.mapList('line_items')) QuoteLine(l)],
    validUntil: quoteDay(j.str('valid_until')),
    createdAt: DateTime.tryParse(j.strOr('created_at', '')),
    orderId: j.str('order_id'),
    orderCode: j.str('order_code'),
    rejectedReason: j.str('rejected_reason'),
    goneCount: j.intOr('unavailable_count'),
    ownerName: j.str('owner_name') ?? j.str('created_by_name'),
  );

  final String id;
  final String no;
  final QuoteStatus status;
  final String? title;
  final String? customerId;
  final String customerName;
  final String? opportunityId;

  /// Tổng thanh toán (gồm VAT).
  final double total;

  /// `none` | `8` | `custom`.
  final String vatMode;
  final double vatAmount;

  /// `wholesale` | `retail` | `custom`.
  final String? priceMode;
  final String? note;
  final List<QuoteLine> lines;
  final DateTime? validUntil;
  final DateTime? createdAt;

  /// Đơn đã tạo từ báo giá: báo giá khoá lại.
  final String? orderId;
  final String? orderCode;
  final String? rejectedReason;

  /// Số món không còn bán (máy chủ đếm).
  final int goneCount;

  /// Tên người lập báo giá (nếu API gửi `owner_name` / `created_by_name`).
  final String? ownerName;

  /// Báo giá cũ không có dòng hàng: chỉ có tổng.
  double get goods =>
      lines.isEmpty ? total - vatAmount : lines.fold(0, (s, l) => s + l.amount);

  bool get hasOrder => orderId != null;
  bool get editable => !hasOrder && status.open;
  List<QuoteLine> get gone => [
    for (final l in lines)
      if (l.gone) l,
  ];

  /// "Đàn A và 2 món"; báo giá chỉ có tệp thì tiêu đề.
  String get summary => lines.isEmpty
      ? (title ?? '')
      : lines.length == 1
      ? lines.first.name
      : '${lines.first.name} và ${lines.length - 1} món';

  /// Hạn còn lại so với hôm nay (giờ Việt Nam); báo giá đã có kết quả thì null.
  String? left(DateTime today) {
    final until = validUntil;
    if (until == null || !status.open) return null;
    final t = VnTime.day(today);
    final n = DateTime.utc(
      until.year,
      until.month,
      until.day,
    ).difference(t).inDays;
    return n < 0
        ? 'Hết hạn ${Formatters.dayMonth(until)}'
        : n == 0
        ? 'Hết hạn hôm nay'
        : 'Còn $n ngày';
  }

  /// Thân báo giá mới soạn từ báo giá này: số và hạn do máy chủ cấp lại.
  Map<String, Object?> copyBody() => {
    'customer_id': ?customerId,
    'sales_opportunity_id': ?opportunityId,
    'title': ?title,
    if (lines.isEmpty)
      'total_amount': total
    else ...{
      'line_items': [for (final l in lines) l.body..remove('id')],
      'price_mode': ?priceMode,
      'vat_mode': vatMode,
      if (vatMode == 'custom') 'vat_amount': vatAmount.round(),
    },
    'note': ?note,
  };
}

/// Hạn hiệu lực là NGÀY: đọc 10 ký tự đầu, không đổi múi giờ (như web).
DateTime? quoteDay(String? raw) {
  if (raw == null || raw.length < 10) return null;
  final d = DateTime.tryParse(raw.substring(0, 10));
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

/// Gia hạn: 7 ngày tính từ hôm nay (giờ Việt Nam).
DateTime quoteRenewDay(DateTime now) {
  final t = VnTime.day(now);
  return DateTime(t.year, t.month, t.day + 7);
}
