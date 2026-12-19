import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Một đơn của hàng đợi `GET /sales/today` (Bản Chính 6B).
@immutable
class SalesTodayOrder {
  const SalesTodayOrder({
    required this.id,
    required this.total,
    required this.outstanding,
    this.code,
    this.status = '',
    this.repName,
    this.customerName,
    this.product,
    this.holdUntil,
    this.deliveredOn,
    this.nextDeliveryOn,
    this.planName,
    this.planDueOn,
    this.planDue = 0,
  });

  factory SalesTodayOrder.fromJson(Map<String, dynamic> j) {
    final plan = j['plan_late'] is Map
        ? (j['plan_late'] as Map).cast<String, dynamic>()
        : null;
    return SalesTodayOrder(
      id: j.str('id') ?? '',
      code: j.str('code'),
      status: j.str('status') ?? '',
      repName: j.str('rep_name'),
      customerName: j.str('customer_name'),
      product: j.str('product'),
      total: (j.dbl('total') ?? 0).round(),
      outstanding: (j.dbl('outstanding') ?? 0).round(),
      holdUntil: _day(j['hold_until']),
      deliveredOn: _day(j['delivered_on']),
      nextDeliveryOn: _day(j['next_delivery_on']),
      planName: plan?.str('name'),
      planDueOn: _day(plan?['due_on']),
      planDue: (plan?.dbl('due') ?? 0).round(),
    );
  }

  final String id;
  final String? code;
  final String status;
  final String? repName;
  final String? customerName;
  final String? product;
  final int total;
  final int outstanding;
  final DateTime? holdUntil;
  final DateTime? deliveredOn;
  final DateTime? nextDeliveryOn;
  final String? planName;
  final DateTime? planDueOn;
  final int planDue;

  /// "DH-0149 · Chị Lan".
  String get title => [code, customerName].whereType<String>().join(' · ');
}

/// Một dòng không phải đơn (yêu cầu gộp, trả lại khách, nhắc, lô…).
@immutable
class SalesTodayItem {
  const SalesTodayItem({
    required this.id,
    required this.title,
    this.sub,
    this.amount,
    this.orderId,
    this.on,
  });

  final String id;
  final String title;
  final String? sub;
  final int? amount;

  /// Đơn để mở khi chạm; null = không mở đơn.
  final String? orderId;

  /// Mốc ngày của dòng (hạn nhắc, ngày huỷ, ETA lô…).
  final DateTime? on;
}

/// Hàng đợi: tối đa 5 dòng + tổng đủ ([count]) + tiền khi có.
@immutable
class SalesTodayQueue<T> {
  const SalesTodayQueue({this.count = 0, this.amount, this.rows = const []});

  static SalesTodayQueue<T> parse<T>(
    Object? raw,
    T Function(Map<String, dynamic>) row,
  ) {
    if (raw is! Map) return SalesTodayQueue<T>();
    final j = raw.cast<String, dynamic>();
    return SalesTodayQueue<T>(
      count: j.intOr('count'),
      amount: j.dbl('amount')?.round(),
      rows: [for (final r in j.mapList('rows')) row(r)],
    );
  }

  final int count;
  final int? amount;
  final List<T> rows;
}

/// `GET /sales/today` — khối Hôm nay + hàng đợi việc của Tổng quan (Bản Chính
/// 6B, một lượt gọi). Phần Kho / bảo hành null khi người xem không có quyền.
@immutable
class SalesToday {
  const SalesToday({
    required this.date,
    this.unreadInboxCount,
    this.ordersToday = 0,
    this.ordersTodayAmount = 0,
    this.collected = 0,
    this.deliveries = 0,
    this.reminders = const SalesTodayQueue(),
    this.leads = const SalesTodayQueue(),
    this.quotes = const SalesTodayQueue(),
    this.aged,
    this.lateLots,
    this.wait = const SalesTodayQueue(),
    this.merge = const SalesTodayQueue(),
    this.planLate = const SalesTodayQueue(),
    this.hold = const SalesTodayQueue(),
    this.owe30 = const SalesTodayQueue(),
    this.shipSoon = const SalesTodayQueue(),
    this.refund = const SalesTodayQueue(),
    this.remind = const SalesTodayQueue(),
    this.warrantyNew = 0,
    this.warrantyLate = 0,
  });

  factory SalesToday.fromJson(Map<String, dynamic> j) {
    final t = _obj(j['today']);
    final q = _obj(j['queues']);
    final orders = _obj(t['orders']);
    final aged = t['aged'] is Map ? _obj(t['aged']) : null;
    final warranty = q['warranty'] is Map ? _obj(q['warranty']) : null;
    SalesTodayItem reminder(Map<String, dynamic> r) => SalesTodayItem(
      id: r.str('id') ?? '',
      title: r.str('customer_name') ?? r.str('title') ?? '',
      sub: r.str('title'),
      on: _day(r['due_at']),
    );
    return SalesToday(
      date: _day(j['date']) ?? DateTime.now(),
      unreadInboxCount: t['unread_inbox_count'] is num
          ? (t['unread_inbox_count'] as num).toInt()
          : null,
      ordersToday: orders.intOr('count'),
      ordersTodayAmount: (orders.dbl('amount') ?? 0).round(),
      collected: (t.dbl('collected') ?? 0).round(),
      deliveries: t.intOr('deliveries'),
      reminders: SalesTodayQueue.parse(t['reminders'], reminder),
      leads: SalesTodayQueue.parse(
        t['leads'],
        (r) => SalesTodayItem(
          id: r.str('id') ?? '',
          title: r.str('title') ?? '',
          sub: r.str('customer_name'),
        ),
      ),
      quotes: SalesTodayQueue.parse(
        t['quotes'],
        (r) => SalesTodayItem(
          id: r.str('id') ?? '',
          title: [
            r.str('quote_no'),
            r.str('customer_name'),
          ].whereType<String>().join(' · '),
        ),
      ),
      aged: aged == null
          ? null
          : (
              count: aged.intOr('count'),
              oldestDays: aged['oldest_days'] is num
                  ? (aged['oldest_days'] as num).toInt()
                  : null,
              cost: aged.dbl('cost')?.round(),
            ),
      lateLots: t['late_lots'] is Map
          ? SalesTodayQueue.parse(
              t['late_lots'],
              (r) => SalesTodayItem(
                id: r.str('id') ?? '',
                title: r.str('code') ?? '',
                amount: r.intOr('days_late'),
                on: _day(r['eta']),
              ),
            )
          : null,
      wait: SalesTodayQueue.parse(q['wait'], SalesTodayOrder.fromJson),
      merge: SalesTodayQueue.parse(
        q['merge'],
        (r) => SalesTodayItem(
          id: r.str('id') ?? '',
          title: [
            r.strList('order_codes').join(', '),
            r.str('customer_name'),
          ].where((s) => s != null && s.isNotEmpty).join(' · '),
          sub: [
            r.str('requested_by_name'),
            r.str('reason'),
          ].whereType<String>().join(': '),
          orderId: r.strList('order_ids').firstOrNull,
        ),
      ),
      planLate: SalesTodayQueue.parse(q['plan_late'], SalesTodayOrder.fromJson),
      hold: SalesTodayQueue.parse(q['hold'], SalesTodayOrder.fromJson),
      owe30: SalesTodayQueue.parse(q['owe30'], SalesTodayOrder.fromJson),
      shipSoon: SalesTodayQueue.parse(q['ship_soon'], SalesTodayOrder.fromJson),
      refund: SalesTodayQueue.parse(
        q['refund'],
        (r) => SalesTodayItem(
          id: r.str('id') ?? '',
          title: [
            r.str('code'),
            r.str('customer_name'),
          ].whereType<String>().join(' · '),
          sub: r.str('reason') == 'cancelled' ? 'cancelled' : 'overpaid',
          amount: (r.dbl('amount') ?? 0).round(),
          orderId: r.str('id'),
          on: _day(r['cancelled_on']),
        ),
      ),
      remind: SalesTodayQueue.parse(q['remind'], reminder),
      warrantyNew: warranty?.intOr('new') ?? 0,
      warrantyLate: warranty?.intOr('late') ?? 0,
    );
  }

  final DateTime date;

  /// Số hội thoại Hộp thư chưa đọc (`today.unread_inbox_count`, Wave 3); null nếu API cũ.
  final int? unreadInboxCount;
  final int ordersToday;
  final int ordersTodayAmount;
  final int collected;
  final int deliveries;
  final SalesTodayQueue<SalesTodayItem> reminders;
  final SalesTodayQueue<SalesTodayItem> leads;
  final SalesTodayQueue<SalesTodayItem> quotes;
  final ({int count, int? oldestDays, int? cost})? aged;
  final SalesTodayQueue<SalesTodayItem>? lateLots;
  final SalesTodayQueue<SalesTodayOrder> wait;
  final SalesTodayQueue<SalesTodayItem> merge;
  final SalesTodayQueue<SalesTodayOrder> planLate;
  final SalesTodayQueue<SalesTodayOrder> hold;
  final SalesTodayQueue<SalesTodayOrder> owe30;
  final SalesTodayQueue<SalesTodayOrder> shipSoon;
  final SalesTodayQueue<SalesTodayItem> refund;
  final SalesTodayQueue<SalesTodayItem> remind;
  final int warrantyNew;
  final int warrantyLate;

  /// Tổng việc của mọi hàng đợi (0 = không có việc).
  int get queueTotal =>
      wait.count +
      merge.count +
      planLate.count +
      hold.count +
      owe30.count +
      shipSoon.count +
      refund.count +
      remind.count +
      warrantyNew +
      warrantyLate;
}

Map<String, dynamic> _obj(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const <String, dynamic>{};

/// Ngày (`YYYY-MM-DD`) hoặc giờ ISO → ngày theo giờ máy.
DateTime? _day(Object? v) {
  if (v is! String || v.isEmpty) return null;
  final d = DateTime.tryParse(v);
  if (d == null) return null;
  return v.length <= 10 ? d : d.toLocal();
}
