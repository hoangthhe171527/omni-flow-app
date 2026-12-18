import '../demo_backend.dart';

/// Hai đơn chưa giao của Vũ Thanh Bình (`so-025`, `so-026`) cho bản demo: lịch
/// thu, huỷ chia tiền, hoàn nốt, gộp đơn và yêu cầu gộp (Bản Chính đợt 3B).
/// Đứng trước `/orders/{id}` của Nhập khẩu.
void registerOrderMergeDemo(DemoRoutes r) {
  final s = _MergeStore();

  r.get('/orders', (req) {
    final group = req.q('group') ?? 'live';
    final open = [
      for (final o in s.orders)
        if (group == 'off' ? _dead(o) : !_dead(o)) o,
    ];
    final rows = group == 'wait' || group == 'done'
        ? const <Map<String, dynamic>>[]
        : open;
    return ok(
      rows,
      pagination: {
        'current_page': 1,
        'last_page': 1,
        'per_page': 50,
        'total': rows.length,
      },
    );
  });
  r.post('/orders/merge/preview', (req) => ok(s.preview(_ids(req))));
  r.post('/orders/merge', (req) => ok(s.merge(_ids(req))));
  r.get(
    '/order-merge-requests',
    (req) => ok([
      if (s.request['status'] == 'pending' &&
          (req.q('order_id') == null ||
              (s.request['order_ids']! as List).contains(req.q('order_id'))))
        s.request,
    ]),
  );
  r.get('/order-merge-requests/{id}', (_) => ok(s.request));
  r.post('/order-merge-requests/{id}/approve', (_) {
    final o = s.merge((s.request['order_ids']! as List).cast());
    return ok(o);
  });
  r.post('/order-merge-requests/{id}/reject', (req) {
    s.request.addAll({'status': 'rejected', 'decision_note': req.json['note']});
    return ok(s.request);
  });

  for (final id in _MergeStore.ids) {
    final path = '/orders/$id';
    DemoResponse view() => s.find(id) == null ? notFound() : ok(s.find(id));
    r.get(path, (_) => view());
    r.get(
      '$path/units',
      (_) => ok({'units': s.find(id)?['units'] ?? const <Object>[]}),
    );
    r.get(
      '$path/merge-candidates',
      (_) => ok({
        'order': s.find(id),
        'candidates': [
          for (final o in s.orders)
            if (o['id'] != id && !_dead(o)) o,
        ],
      }),
    );
    r.put('$path/payment-plan', (req) {
      s.plan(id, (req.json['plan'] as List? ?? const []).cast<Map>());
      return view();
    });
    r.post('$path/payments', (req) {
      s.pay(id, req.json);
      return view();
    });
    r.post('$path/cancel', (req) {
      s.cancel(id, req.json);
      return view();
    });
    r.post('$path/extend-hold', (req) {
      s.find(id)?['hold_until'] = req.json['hold_until'];
      return view();
    });
    r.post('$path/release-hold', (req) {
      s.cancel(id, const {'reason': 'Quá hạn giữ hàng, khách chưa cọc'});
      return view();
    });
    r.post('$path/cancel-refunds', (req) {
      s.refund(id, (req.json['amount'] as num).round());
      return view();
    });
  }
}

List<String> _ids(DemoRequest req) =>
    (req.json['order_ids'] as List? ?? const []).cast<String>();

bool _dead(Map<String, dynamic> o) =>
    o['status'] == 'cancelled' || o['status'] == 'merged';

class _MergeStore {
  static const ids = ['so-025', 'so-026', 'so-040'];

  static Map<String, dynamic> _order(
    String id,
    String code,
    String product,
    String serial,
    int total,
    int paid,
  ) => {
    'id': id,
    'code': code,
    'customer_id': 'c-so-025',
    'customer_name': 'Vũ Thanh Bình',
    'customer_phone': '0903412778',
    'owner_name': 'Trần Minh',
    'status': 'processing',
    'product': product,
    'value': total,
    'total': total,
    'paid': paid,
    'pay_status': paid == 0 ? 'unpaid' : 'partial',
    'deliver_on': '2026-12-20',
    'created_at': '2026-12-11T02:00:00Z',
    'lines': [
      {
        'id': 'l-$id',
        'name': product,
        'kind': 'unit',
        'unit_id': 'u-$id',
        'serial': serial,
        'quantity': 1,
        'unit_price': total,
        'amount': total,
        'order_code': code,
      },
    ],
    'units': [
      {
        'id': 'u-$id',
        'label': product,
        'serial': serial,
        'price': total,
        'bucket': 'ready',
        'location': 'Kho chính',
      },
    ],
    'payments': [
      if (paid > 0)
        {
          'id': 'p-$id',
          'amount': paid,
          'paid_at': '2026-12-11',
          'method': 'transfer',
          'note': 'Cọc',
        },
    ],
    'payment_plan': <Map<String, dynamic>>[],
  };

  final orders = [
    _order(
      'so-025',
      'DH-1211-025',
      'YAMAHA U2H',
      '2654107',
      35500000,
      10000000,
    ),
    _order('so-026', 'DH-1211-026', 'Casio AP-470', 'C47019', 28900000, 0),
  ];

  final request = <String, dynamic>{
    'id': 'mr-1',
    'status': 'pending',
    'customer_name': 'Vũ Thanh Bình',
    'order_ids': ['so-025', 'so-026'],
    'order_codes': ['DH-1211-025', 'DH-1211-026'],
    'reason': 'Khách muốn giao và trả tiền một lần',
    'requested_by_name': 'Trần Minh',
    'created_at': '2026-12-12T02:30:00Z',
    'can_decide': true,
  };

  Map<String, dynamic>? find(String id) =>
      orders.where((o) => o['id'] == id).firstOrNull;

  static int _sum(Iterable<Map<String, dynamic>> l, String k) =>
      l.fold(0, (s, o) => s + (o[k] as num).round());

  List<Map<String, dynamic>> _pick(List<String> ids) => [
    for (final id in ids) ?find(id),
  ];

  static List<T> _all<T>(Iterable<Map<String, dynamic>> l, String k) => [
    for (final o in l) ...(o[k] as List).cast<T>(),
  ];

  Map<String, dynamic> preview(List<String> ids) {
    final from = _pick(ids);
    final total = _sum(from, 'total');
    final paid = _sum(from, 'paid');
    return {
      'status': 'processing',
      'lines': _all<Map<String, dynamic>>(from, 'lines'),
      'goods': total,
      'vat_mode': 'none',
      'vat_amount': 0,
      'vat_mixed': false,
      'total': total,
      'paid': paid,
      'remaining': total - paid,
      'deliver_on': '2026-12-20',
      'notices': [
        if (from.any((o) => (o['payment_plan'] as List).isNotEmpty))
          'plan_dropped',
      ],
    };
  }

  Map<String, dynamic> merge(List<String> ids) {
    final from = _pick(ids);
    final paid = _sum(from, 'paid');
    final into = {
      ...from.first,
      'id': 'so-040',
      'code': 'DH-1212-040',
      'product': from.map((o) => o['product']).join(', '),
      'value': _sum(from, 'total'),
      'total': _sum(from, 'total'),
      'paid': paid,
      'pay_status': paid == 0 ? 'unpaid' : 'partial',
      'lines': _all<Map<String, dynamic>>(from, 'lines'),
      'units': _all<Map<String, dynamic>>(from, 'units'),
      'payments': _all<Map<String, dynamic>>(from, 'payments'),
      'payment_plan': <Map<String, dynamic>>[],
      'merged_from': [
        for (final o in from) {'id': o['id'], 'code': o['code']},
      ],
    };
    for (final o in from) {
      o.addAll({
        'status': 'merged',
        'merged_into': {'id': into['id'], 'code': into['code']},
        'payment_plan': <Map<String, dynamic>>[],
        'units': const <Map<String, dynamic>>[],
        'merged_snapshot': {
          'total': o['total'],
          'value': o['total'],
          'paid': o['paid'],
          'lines': [
            for (final l in o['lines'] as List)
              {'name': l['name'], 'quantity': l['quantity'] ?? 1},
          ],
        },
        'lines': const <Map<String, dynamic>>[],
        'payments': const <Map<String, dynamic>>[],
        'value': 0,
        'total': 0,
        'paid': 0,
      });
    }
    orders.insert(0, into);
    request.addAll({
      'status': 'approved',
      'result_order_id': into['id'],
      'result_order_code': into['code'],
    });
    return into;
  }

  void plan(String id, List<Map> rows) {
    final o = find(id)!;
    o['payment_plan'] = [
      for (final (i, x) in rows.indexed) {...x, 'id': 'pl-$i'},
    ];
    _pour(o);
  }

  void pay(String id, Map<String, dynamic> j) {
    final o = find(id)!;
    (o['payments'] as List).add({
      ...j,
      'id': 'p-${(o['payments'] as List).length + 1}',
    });
    o['paid'] = (o['paid'] as int) + (j['amount'] as num).round();
    o['pay_status'] = (o['paid'] as int) >= (o['total'] as int)
        ? 'paid'
        : 'partial';
    _pour(o);
  }

  /// Rót tiền đã thu vào các đợt theo thứ tự, như máy chủ.
  static void _pour(Map<String, dynamic> o) {
    var left = o['paid'] as int;
    var planned = 0;
    for (final p in (o['payment_plan'] as List).cast<Map>()) {
      final amount = (p['amount'] as num).round();
      final paid = left > amount ? amount : left;
      left -= paid;
      planned += amount;
      final due = '${p['due_on']}';
      p['paid'] = paid;
      p['due'] = amount - paid;
      p['state'] = paid == amount
          ? 'paid'
          : due.compareTo('2026-12-12') < 0
          ? 'overdue'
          : due == '2026-12-12'
          ? 'due_today'
          : 'upcoming';
    }
    o['unplanned'] = planned == 0 ? 0 : (o['total'] as int) - planned;
  }

  void cancel(String id, Map<String, dynamic> j) {
    final o = find(id)!;
    final paid = o['paid'] as int;
    final refund = (j['refund'] as num? ?? 0).round();
    final keep = (j['keep'] as num? ?? 0).round();
    o.addAll({
      'status': 'cancelled',
      'units': const <Map<String, dynamic>>[],
      'payment_plan': <Map<String, dynamic>>[],
      'cancellation': {'kind': 'cancelled', 'reason': j['reason']},
      if (paid > 0)
        'cancel_settlement': {
          'paid': paid,
          'refunded': refund,
          'kept': keep,
          'owed': paid - refund - keep,
          'date': '2026-12-12',
        },
    });
  }

  void refund(String id, int amount) {
    final c = find(id)!['cancel_settlement'] as Map<String, dynamic>;
    c['refunded'] = (c['refunded'] as int) + amount;
    c['owed'] = (c['owed'] as int) - amount;
  }
}
