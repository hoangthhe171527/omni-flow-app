import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Nguồn của một việc trong Lịch nhắc (`GET /sales/calendar`, Bản Chính 6C).
enum SalesCalendarKind {
  thu('thu', 'Thu tiền'),
  giao('giao', 'Giao hàng'),
  giu('giu', 'Giữ hàng'),
  bh('bh', 'Bảo hành'),
  tay('tay', 'Nhắc tay');

  const SalesCalendarKind(this.code, this.label);
  final String code;
  final String label;

  static SalesCalendarKind? of(String? code) {
    for (final k in values) {
      if (k.code == code) return k;
    }
    return null;
  }
}

/// Một việc của Lịch nhắc — năm nguồn chung một dạng.
@immutable
class SalesCalendarRow {
  const SalesCalendarRow({
    required this.key,
    required this.kind,
    required this.id,
    required this.on,
    this.time,
    this.title,
    this.amount,
    this.planName,
    this.batchNo,
    this.batchOf,
    this.waitsStock = false,
    this.product,
    this.customerId,
    this.customerName,
    this.customerPhone,
    this.orderId,
    this.orderCode,
    this.claimCode,
    this.unitLabel,
    this.assigneeName,
    this.rep,
  });

  /// Null khi API trả nguồn app chưa biết (bỏ qua dòng, không đoán).
  static SalesCalendarRow? fromJson(Map<String, dynamic> j) {
    final kind = SalesCalendarKind.of(j.str('kind'));
    final on = DateTime.tryParse(j.str('on') ?? '');
    if (kind == null || on == null) return null;
    final batch = j['batch'] is Map
        ? (j['batch'] as Map).cast<String, dynamic>()
        : null;
    return SalesCalendarRow(
      key: j.str('key') ?? '${kind.code}-${j.str('id')}',
      kind: kind,
      id: j.str('id') ?? '',
      on: on,
      time: j.str('time'),
      title: j.str('title'),
      amount: j.dbl('amount')?.round(),
      planName: j.str('plan_name'),
      batchNo: batch?.intOr('no'),
      batchOf: batch?.intOr('of'),
      waitsStock: j['waits_stock'] == true,
      product: j.str('product'),
      customerId: j.str('customer_id'),
      customerName: j.str('customer_name'),
      customerPhone: j.str('customer_phone'),
      orderId: j.str('order_id'),
      orderCode: j.str('order_code'),
      claimCode: j.str('claim_code'),
      unitLabel: j.str('unit_label'),
      assigneeName: j.str('assignee_name'),
      rep: j.str('rep'),
    );
  }

  final String key;
  final SalesCalendarKind kind;

  /// Mã đơn (thu / giao / giữ), mã yêu cầu bảo hành hoặc mã nhắc tay.
  final String id;
  final DateTime on;
  final String? time;
  final String? title;
  final int? amount;
  final String? planName;
  final int? batchNo;
  final int? batchOf;
  final bool waitsStock;
  final String? product;
  final String? customerId;
  final String? customerName;
  final String? customerPhone;
  final String? orderId;
  final String? orderCode;
  final String? claimCode;
  final String? unitLabel;
  final String? assigneeName;

  /// Người phụ trách (đơn: người được ghi công; nhắc tay: chủ nhắc).
  final String? rep;

  /// Tên việc theo nguồn: "Thu còn lại", "Giao đợt 2/3", "Hết hạn giữ hàng"…
  String get label => switch (kind) {
    SalesCalendarKind.thu => 'Thu ${(planName ?? '').toLowerCase()}'.trim(),
    SalesCalendarKind.giao =>
      batchNo != null && batchOf != null
          ? 'Giao đợt $batchNo/$batchOf'
          : 'Giao hàng',
    SalesCalendarKind.giu => 'Hết hạn giữ hàng',
    SalesCalendarKind.bh => 'Bảo hành ${unitLabel ?? claimCode ?? ''}'.trim(),
    SalesCalendarKind.tay => title ?? '',
  };

  /// Mã đơn / yêu cầu kèm khách: "DH-0149 · Chị Lan".
  String get ref => [
    orderCode ?? claimCode,
    customerName,
  ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
}

/// Một trang Lịch nhắc: số đếm theo nguồn + dòng + con trỏ trang sau.
@immutable
class SalesCalendarResult {
  const SalesCalendarResult({
    required this.date,
    this.counts = const {},
    this.rows = const [],
    this.nextCursor,
  });

  factory SalesCalendarResult.fromJson(Map<String, dynamic> j) {
    final counts = <String, int>{};
    if (j['counts'] is Map) {
      (j['counts'] as Map).forEach((k, v) {
        if (v is num) counts['$k'] = v.toInt();
      });
    }
    return SalesCalendarResult(
      date: DateTime.tryParse(j.str('date') ?? '') ?? DateTime.now(),
      counts: counts,
      rows: [for (final r in j.mapList('rows')) ?SalesCalendarRow.fromJson(r)],
      nextCursor: j.str('next_cursor'),
    );
  }

  final DateTime date;
  final Map<String, int> counts;
  final List<SalesCalendarRow> rows;
  final String? nextCursor;
}

/// Loại dòng của Hoạt động; `sys` = máy ghi.
enum SalesActivityType {
  call('call', 'Gọi điện'),
  meet('meet', 'Gặp mặt'),
  msg('msg', 'Tin nhắn'),
  email('email', 'Email'),
  note('note', 'Ghi chú'),
  sys('sys', 'Hệ thống');

  const SalesActivityType(this.code, this.label);
  final String code;
  final String label;

  static SalesActivityType of(String? code) =>
      values.firstWhere((t) => t.code == code, orElse: () => note);
}

/// Một dòng của Hoạt động (`GET /sales/activities`, Bản Chính 6C).
@immutable
class SalesActivityRow {
  const SalesActivityRow({
    required this.key,
    required this.source,
    required this.id,
    required this.at,
    required this.type,
    this.timed = true,
    this.content,
    this.amount,
    this.product,
    this.customerId,
    this.customerName,
    this.orderId,
    this.orderCode,
    this.quoteId,
    this.quoteNo,
    this.claimId,
    this.claimCode,
    this.unitLabel,
    this.byName,
  });

  static SalesActivityRow? fromJson(Map<String, dynamic> j) {
    final at = DateTime.tryParse(j.str('at') ?? '');
    if (at == null) return null;
    return SalesActivityRow(
      key: j.str('key') ?? '',
      source: j.str('source') ?? 'log',
      id: j.str('id') ?? '',
      at: at.toLocal(),
      timed: j['timed'] != false,
      type: SalesActivityType.of(j.str('type')),
      content: j.str('content'),
      amount: j.dbl('amount')?.round(),
      product: j.str('product'),
      customerId: j.str('customer_id'),
      customerName: j.str('customer_name'),
      orderId: j.str('order_id'),
      orderCode: j.str('order_code'),
      quoteId: j.str('quote_id'),
      quoteNo: j.str('quote_no'),
      claimId: j.str('claim_id'),
      claimCode: j.str('claim_code'),
      unitLabel: j.str('unit_label'),
      byName: j.str('by_name'),
    );
  }

  final String key;

  /// `log` · `order` · `payment` · `refund` · `quote` · `warranty`.
  final String source;
  final String id;
  final DateTime at;

  /// Bảo hành chỉ có ngày mở, không giờ.
  final bool timed;
  final SalesActivityType type;
  final String? content;
  final int? amount;
  final String? product;
  final String? customerId;
  final String? customerName;
  final String? orderId;
  final String? orderCode;
  final String? quoteId;
  final String? quoteNo;
  final String? claimId;
  final String? claimCode;
  final String? unitLabel;
  final String? byName;

  String get title => switch (source) {
    'order' => 'Tạo đơn ${orderCode ?? ''}'.trim(),
    'payment' => 'Thu tiền ${orderCode ?? ''}'.trim(),
    'refund' => 'Hoàn tiền ${orderCode ?? ''}'.trim(),
    'quote' => 'Báo giá ${quoteNo ?? ''}'.trim(),
    'warranty' => 'Yêu cầu bảo hành ${claimCode ?? ''}'.trim(),
    _ => content ?? '',
  };
}

/// Một trang Hoạt động.
@immutable
class SalesActivityResult {
  const SalesActivityResult({this.rows = const [], this.nextCursor});

  factory SalesActivityResult.fromJson(Map<String, dynamic> j) =>
      SalesActivityResult(
        rows: [
          for (final r in j.mapList('rows')) ?SalesActivityRow.fromJson(r),
        ],
        nextCursor: j.str('next_cursor'),
      );

  final List<SalesActivityRow> rows;
  final String? nextCursor;
}
