import '../demo_backend.dart';
import '../demo_seed.dart';

/// Bán hàng mới Đợt 3 cho bản demo: `GET /sales/todo` (bốn nhóm đơn, lọc
/// `user_id`), `GET /sales/process` (bước mặc định — `steps: null`) và duyệt
/// đơn `POST /orders/approve` (đơn rời nhóm Chờ duyệt, sang Giao hàng).
void registerSalesDemo(DemoRoutes r) {
  final store = _SalesTodoStore();

  r.get('/sales/todo', (req) => ok(store.todo(req.q('user_id'))));
  r.get('/sales/today', (req) => ok(store.today(req.q('user_id'))));
  r.get('/sales/calendar', (req) => ok(store.calendar(req.q('kind'))));
  r.get('/sales/activities', (req) => ok(store.activities(req.q('type'))));
  r.post('/crm/reminders/{id}/complete', (req) => ok({'id': req.params['id']}));
  r.get('/sales/process', (_) => ok({'steps': null, 'count_when': 'deliver'}));
  r.get(
    '/sales/summary',
    (req) => ok(_summary(req.q('month') ?? '2026-12', req.q('user_id'))),
  );
  r.get('/orders/{id}/approval', (req) {
    final o = store.wait.where((o) => o['id'] == req.params['id']).firstOrNull;
    return ok({
      'id': req.params['id'],
      'flags': [
        if (o?['below_cost'] == true)
          {
            'code': 'below_floor',
            'line_name': o!['product'],
            'limit': 30000000,
            'actual': o['total'],
          },
      ],
    });
  });
  r.post('/orders/approve', (req) {
    final ids = (req.json['ids'] as List? ?? const []).cast<String>();
    return ok([
      for (final id in ids)
        if (store.wait.where((o) => o['id'] == id).firstOrNull case final o?)
          () {
            store.wait.remove(o);
            store.ship.insert(0, {...o, 'status': 'processing'});
            return {'id': id, 'code': o['code'], 'ok': true};
          }()
        else
          {
            'id': id,
            'code': id,
            'ok': false,
            'message': 'Đơn không còn chờ duyệt.',
          },
    ]);
  });
}

class _SalesTodoStore {
  static final _minh = demoPeople[1];
  static final _bao = demoPeople[2];

  static Map<String, dynamic> _o(
    String id,
    String code,
    String status,
    DemoPerson rep,
    String customer,
    String product,
    int total,
    int paid, {
    String? holdUntil,
    bool belowCost = false,
    String? tier,
  }) => {
    'id': id,
    'code': code,
    'status': status,
    'rep': rep.id,
    'rep_name': rep.name,
    'customer_id': 'c-$id',
    'customer_name': customer,
    'customer_tier': tier,
    'product': product,
    'total': total,
    'paid': paid,
    'outstanding': total - paid,
    'created_at': '2026-12-10T09:00:00+07:00',
    'closed_at': null,
    'hold_until': holdUntil,
    'below_cost': belowCost,
  };

  final wait = [
    _o(
      'so-031',
      'DH-1212-031',
      'new',
      _minh,
      'Lê Thu Hà',
      'YAMAHA U3H',
      58000000,
      0,
    ),
    _o(
      'so-029',
      'DH-1212-029',
      'new',
      _bao,
      'Trường Mầm non Hoa Sen',
      'KAWAI KU-2',
      38500000,
      0,
      belowCost: true,
      tier: 'dealer',
    ),
  ];
  final hold = [
    _o(
      'so-014',
      'DH-1205-014',
      'processing',
      _minh,
      'Nguyễn Hoàng Long',
      'YAMAHA U1H',
      64500000,
      0,
      holdUntil: '2026-12-08',
    ),
  ];
  final ship = [
    _o(
      'so-022',
      'DH-1210-022',
      'partial',
      _bao,
      'Phạm Minh Đức',
      '3 cây',
      203500000,
      163500000,
    ),
    _o(
      'so-025',
      'DH-1211-025',
      'processing',
      _minh,
      'Vũ Thanh Bình',
      'YAMAHA U2H',
      35500000,
      10000000,
    ),
    _o(
      'so-027',
      'DH-1211-027',
      'processing',
      _minh,
      'Đỗ Quang Huy',
      'Roland HP704',
      26000000,
      26000000,
    ),
  ];
  late final owe = [
    ship[0],
    _o(
      'so-018',
      'DH-1209-018',
      'delivered',
      _bao,
      'Trần Văn Nam',
      'Casio AP-470',
      28900000,
      23400000,
    ),
  ];

  Map<String, dynamic> todo(String? userId) {
    List<Map<String, dynamic>> of(List<Map<String, dynamic>> l) => [
      for (final o in l)
        if (userId == null || o['rep'] == userId) o,
    ];
    final g = {
      'wait': of(wait),
      'hold': of(hold),
      'ship': of(ship),
      'owe': of(owe),
    };
    return {
      'user_id': userId,
      'scope_user_ids': null,
      'truncated': false,
      'counts': {
        for (final e in g.entries) e.key: e.value.length,
        'owe_amount': g['owe']!.fold<int>(
          0,
          (s, o) => s + (o['outstanding'] as int),
        ),
      },
      'groups': g,
    };
  }

  /// `GET /sales/today` của demo (Bản Chính 6B): hàng đợi lấy từ cùng kho đơn
  /// với `/sales/todo`; phần Kho / nhắc / lô để trống.
  Map<String, dynamic> today(String? userId) {
    List<Map<String, dynamic>> of(List<Map<String, dynamic>> l) => [
      for (final o in l)
        if (userId == null || o['rep'] == userId) o,
    ];
    Map<String, dynamic> queue(
      List<Map<String, dynamic>> l, {
      bool owe = false,
    }) => {
      'count': l.length,
      if (owe)
        'amount': l.fold<int>(0, (s, o) => s + (o['outstanding'] as int)),
      'rows': l.take(5).toList(),
    };
    const empty = {'count': 0, 'rows': <Object>[]};
    return {
      'date': '2026-12-18',
      'user_id': userId,
      'today': {
        'orders': {'count': 0, 'amount': 0},
        'collected': 0,
        'deliveries': 0,
        'reminders': empty,
        'leads': empty,
        'quotes': empty,
        'aged': null,
        'late_lots': null,
      },
      'queues': {
        'wait': queue(of(wait)),
        'merge': empty,
        'plan_late': empty,
        'hold': queue(of(hold)),
        'owe30': queue(of(owe), owe: true),
        'ship_soon': queue(of(ship)),
        'refund': empty,
        'remind': empty,
        'warranty': null,
      },
    };
  }

  /// `GET /sales/calendar` của demo (Bản Chính 6C): giữ hàng, thu còn nợ,
  /// sắp giao lấy từ cùng kho đơn; không có bảo hành / nhắc tay.
  Map<String, dynamic> calendar(String? kind) {
    Map<String, dynamic> row(String k, Map<String, dynamic> o, String on) => {
      'key': '$k-${o['id']}',
      'kind': k,
      'id': o['id'],
      'on': on,
      'product': o['product'],
      'customer_id': o['customer_id'],
      'customer_name': o['customer_name'],
      'order_id': o['id'],
      'order_code': o['code'],
      'rep': o['rep'],
      'rep_name': o['rep_name'],
      if (k == 'thu') ...{'plan_name': 'Còn lại', 'amount': o['outstanding']},
    };
    final all = [
      for (final o in hold) row('giu', o, o['hold_until'] as String),
      for (final o in ship) row('giao', o, '2026-12-19'),
      for (final o in owe) row('thu', o, '2026-12-22'),
    ]..sort((a, b) => (a['on'] as String).compareTo(b['on'] as String));
    final rows = [
      for (final r in all)
        if (kind == null || r['kind'] == kind) r,
    ];
    int n(String k) => all.where((r) => r['kind'] == k).length;
    return {
      'date': '2026-12-18',
      'to': '2027-01-17',
      'counts': {
        'all': all.length,
        for (final k in const ['thu', 'giao', 'giu', 'bh', 'tay']) k: n(k),
        'late': rows
            .where((r) => (r['on'] as String).compareTo('2026-12-18') < 0)
            .length,
        'today': rows.where((r) => r['on'] == '2026-12-18').length,
        'soon': rows
            .where((r) => (r['on'] as String).compareTo('2026-12-18') > 0)
            .length,
      },
      'rows': rows,
      'next_cursor': null,
    };
  }

  /// `GET /sales/activities` của demo: tạo đơn (chờ duyệt) + thu tiền.
  Map<String, dynamic> activities(String? type) {
    final rows = <Map<String, dynamic>>[
      for (final o in wait)
        {
          'key': 'order-${o['id']}',
          'source': 'order',
          'id': o['id'],
          'at': o['created_at'],
          'timed': true,
          'type': 'sys',
          'order_id': o['id'],
          'order_code': o['code'],
          'amount': o['total'],
          'product': o['product'],
          'customer_id': o['customer_id'],
          'customer_name': o['customer_name'],
          'by_name': o['rep_name'],
        },
      for (final o in owe)
        if ((o['paid'] as int) > 0)
          {
            'key': 'payment-${o['id']}',
            'source': 'payment',
            'id': '${o['id']}@pay',
            'at': '2026-12-11T10:30:00+07:00',
            'timed': true,
            'type': 'sys',
            'order_id': o['id'],
            'order_code': o['code'],
            'amount': o['paid'],
            'customer_id': o['customer_id'],
            'customer_name': o['customer_name'],
            'by_name': o['rep_name'],
          },
    ]..sort((a, b) => (b['at'] as String).compareTo(a['at'] as String));
    return {
      'rows': [
        for (final r in rows)
          if (type == null || r['type'] == type) r,
      ],
      'next_cursor': null,
    };
  }
}

/// `GET /sales/summary` của demo: ba người bán, số của "Người dùng Demo" khớp
/// chỉ tiêu `/kpi/my` của demo (tiền hàng 412.500.000đ, lợi nhuận
/// 98.200.000đ); doanh thu hiện GỒM VAT 10%.
Map<String, dynamic> _summary(String month, String? userId) {
  Map<String, dynamic> person(
    DemoPerson p,
    int revNet,
    int profitNet,
    int orders, {
    int ship = 0,
    int owe = 0,
  }) => {
    'user_id': p.id,
    'name': p.name,
    'membership_id': p.membershipId,
    'basis': 'credit',
    'revenue': (revNet * 1.1).round(),
    'revenue_net': revNet,
    'profit': profitNet + (revNet * .1).round(),
    'profit_net': profitNet,
    'orders': orders,
    'owe_amount': owe * 20500000,
    'todo': {'wait': 0, 'ship': ship, 'owe': owe, 'hold': 0},
  };
  final all = [
    person(demoPeople[0], 412500000, 98200000, 9, ship: 2, owe: 1),
    person(demoPeople[1], 286000000, 61500000, 7, ship: 1),
    person(demoPeople[2], 154000000, -2100000, 4, owe: 1),
  ];
  final people = userId == null
      ? all
      : all.where((p) => p['user_id'] == userId).toList();
  int sum(String k) => people.fold(0, (s, p) => s + (p[k] as int));
  final y = int.tryParse(month.split('-').first) ?? 2026;
  final m = int.tryParse(month.split('-').last) ?? 12;
  // Cột tháng đang xem bằng đúng doanh thu, các tháng trước theo tỉ lệ.
  final total = sum('revenue');
  return {
    'month': month,
    'basis': 'credit',
    'count_when': 'deliver',
    'credit_from': '2026-06',
    'scope_user_ids': null,
    'people': people,
    'team': {
      'revenue': sum('revenue'),
      'revenue_net': sum('revenue_net'),
      'profit': sum('profit'),
      'profit_net': sum('profit_net'),
      'orders': sum('orders'),
      'owe_amount': sum('owe_amount'),
      'below_cost': userId == null ? 1 : 0,
      'todo': {
        'wait': userId == null ? 2 : 0,
        'ship': people.fold(0, (s, p) => s + (p['todo']['ship'] as int)),
        'owe': people.fold(0, (s, p) => s + (p['todo']['owe'] as int)),
        'hold': userId == null ? 1 : 0,
      },
    },
    'series': [
      for (var i = 5; i >= 0; i--)
        {
          'month': _ym(y, m - i),
          'basis': 'credit',
          'revenue': ([720, 810, 905, 780, 960, 940][5 - i] / 940 * total)
              .round(),
          'revenue_net': 0,
          'profit': 0,
          'profit_net': 0,
          'orders': 0,
        },
    ],
    'recent_orders': [
      {
        'id': 'so-1',
        'code': 'DH-1212-031',
        'status': 'delivered',
        'rep': demoPeople[0].id,
        'customer_id': 'c-1',
        'customer_name': 'Lê Thu Hà',
        'product': 'YAMAHA U3H',
        'total': 68000000,
        'paid': 68000000,
        'outstanding': 0,
        'closed_at': '2026-12-12T09:00:00+07:00',
        'created_at': '2026-12-11T09:00:00+07:00',
        'hold_until': null,
        'below_cost': false,
      },
      {
        'id': 'so-2',
        'code': 'DH-1210-024',
        'status': 'processing',
        'rep': demoPeople[0].id,
        'customer_id': 'c-2',
        'customer_name': 'Trường Mầm non Hoa Sen',
        'product': 'KAWAI BL-71',
        'total': 40500000,
        'paid': 20000000,
        'outstanding': 20500000,
        'closed_at': null,
        'created_at': '2026-12-10T09:00:00+07:00',
        'hold_until': null,
        'below_cost': false,
      },
    ],
  };
}

String _ym(int y, int m) {
  final d = DateTime(y, m);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}
