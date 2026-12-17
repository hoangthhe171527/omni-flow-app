import '../demo_backend.dart';
import '../demo_seed.dart';

/// Bảo hành cho bản demo: cây đã giao còn hạn, gần hết, hết hạn; yêu cầu đủ
/// trạng thái, chạy được từ lúc mở tới lúc thu tiền.
void registerWarrantyDemo(DemoRoutes r) {
  final s = _WarrantyStore();
  const base = '/kho/warranty';

  r.get('$base/summary', (_) => ok(s.summary()));
  r.get('$base/units', (req) {
    final hit = [
      for (final u in s.units)
        if (_match(req, [u['label'], u['serial'], u['customer_name']]) &&
            (req.q('customer_id') ?? u['customer_id']) == u['customer_id'])
          s.unit(u),
    ];
    final state = req.q('state') ?? 'all';
    return _page(
      req,
      [
        for (final u in hit)
          if (state == 'all' || u['state'] == state) u,
      ],
      {
        'all': hit.length,
        for (final k in ['in', 'soon', 'out'])
          k: hit.where((u) => u['state'] == k).length,
      },
    );
  });
  r.get('$base/claims', (req) {
    bool same(String query, Map<String, dynamic> c) =>
        (req.q(query) ?? c[query]) == c[query];
    final hit = [
      for (final c in s.claims)
        if (_match(req, [
              c['code'],
              c['unit_label'],
              c['serial'],
              c['customer_name'],
              c['description'],
            ]) &&
            same('assignee_id', c) &&
            same('unit_id', c) &&
            same('order_id', c))
          s.view(c),
    ];
    bool inTab(Map<String, dynamic> c, String tab) =>
        tab == 'all' ||
        (tab == 'late' ? c['late'] == true : c['status'] == tab);
    final tab = req.q('status') ?? 'all';
    return _page(
      req,
      [
        for (final c in hit)
          if (inTab(c, tab)) c,
      ],
      {for (final k in _tabs) k: hit.where((c) => inTab(c, k)).length},
    );
  });
  r.get('$base/claims/{id}', (req) => s.reply(req));
  r.get(
    '$base/technicians',
    (_) => ok([
      for (final p in demoPeople.skip(1))
        {
          'user_id': p.id,
          'name': p.name,
          'team': p.jobTitle,
          'open': s.claims
              .where(
                (c) => c['assignee_id'] == p.id && c['status'] == 'in_progress',
              )
              .length,
        },
    ]),
  );
  r.post('$base/claims', (req) => s.open(req.json));
  for (final action in _WarrantyStore.actions.keys) {
    r.post('$base/claims/{id}/$action', (req) => s.run(req, action));
  }
}

/// Ghi chú nội bộ của mọi đơn demo; đơn `so-022` có sẵn hai ghi chú.
void registerOrderNotesDemo(DemoRoutes r) {
  final now = DateTime.now().toUtc();
  Map<String, dynamic> note(
    DemoPerson by,
    String body,
    DateTime at, [
    List<DemoPerson> mentions = const [],
  ]) => {
    'id': demoNewId(),
    'body': body,
    'deleted': false,
    'mentions': [
      for (final p in mentions) {'id': p.id, 'name': p.name},
    ],
    'created_by_name': by.name,
    'created_at': at.toIso8601String(),
    'mine': by.id == demoMeId,
    'from_order': null,
  };
  // Mới nhất trước, như API.
  final notes = <String, List<Map<String, dynamic>>>{
    'so-022': [
      note(
        demoMe,
        'khách muốn lấy đợt 2 vào buổi sáng, báo trước một ngày.',
        now.subtract(const Duration(hours: 3)),
        [demoPeople[2]],
      ),
      note(
        demoPeople[2],
        'Đợt 1 giao xong, khách khen tiếng đàn.',
        now.subtract(const Duration(days: 2)),
      ),
    ],
  };
  const path = '/orders/{id}/notes';
  r.get(path, (req) {
    final rows = notes[req.params['id']] ?? const [];
    return DemoResponse(200, {
      'success': true,
      'data': rows,
      'next_cursor': null,
    });
  });
  r.get(
    '/orders/{id}/note-people',
    (_) => ok([
      for (final p in demoPeople.skip(1)) {'id': p.id, 'name': p.name},
    ]),
  );
  r.post(path, (req) {
    final ids = (req.json['mentions'] as List? ?? const []).cast<String>();
    final row = note(demoMe, '${req.json['body']}', DateTime.now().toUtc(), [
      for (final p in demoPeople)
        if (ids.contains(p.id)) p,
    ]);
    (notes[req.params['id']!] ??= []).insert(0, row);
    return DemoResponse(201, {
      'success': true,
      'data': row,
      'skipped_mentions': const <Object>[],
    });
  });
  r.delete('$path/{noteId}', (req) {
    for (final n in notes[req.params['id']] ?? const []) {
      if (n['id'] == req.params['noteId']) {
        n.addAll({'body': null, 'deleted': true, 'mentions': const <Object>[]});
      }
    }
    return ok(null);
  });
}

const _tabs = ['all', 'new', 'in_progress', 'late', 'done', 'rejected'];

bool _match(DemoRequest req, List<Object?> fields) {
  final q = req.q('search')?.toLowerCase();
  return q == null ||
      fields.any((f) => f != null && '$f'.toLowerCase().contains(q));
}

DemoResponse _page(
  DemoRequest req,
  List<Map<String, dynamic>> rows,
  Map<String, int> counts,
) => DemoResponse(200, {
  'success': true,
  'data': rows,
  'meta': {
    'page': 1,
    'per_page': req.qInt('per_page', 50),
    'total': rows.length,
    'last_page': 1,
  },
  'counts': counts,
});

String _day(int offset) => DateTime.now()
    .add(Duration(days: offset))
    .toIso8601String()
    .substring(0, 10);

class _WarrantyStore {
  _WarrantyStore() {
    _claim(
      0,
      'Phím La giữa kẹt, bấm không lên',
      status: 'in_progress',
      opened: -6,
      due: -1,
      tech: 1,
      files: ['Phím kẹt.jpg', 'Tiếng đàn.mp4'],
    );
    _claim(
      1,
      'Bàn đạp phải kêu cót két',
      status: 'in_progress',
      opened: -2,
      due: 2,
      tech: 2,
    );
    _claim(2, 'Nhiều phím lệch dây, tiếng rè', opened: 0, charge: 1200000);
    _claim(
      3,
      'Đứt dây Đô trầm',
      status: 'done',
      opened: -10,
      due: -5,
      tech: 2,
      charge: 900000,
      fee: 300000,
      result: 'Thay dây mới, thử lại đủ tám quãng.',
    );
    _claim(
      4,
      'Xước vỏ khi khách tự chuyển nhà',
      status: 'rejected',
      opened: -9,
      reason: 'Hư hỏng do vận chuyển, không thuộc bảo hành.',
    );
  }

  static const actions = {
    'assign': 'assigned',
    'complete': 'completed',
    'reject': 'rejected',
    'reopen': 'reopened',
    'collect': 'charge_paid',
    'pay-fee': 'fee_paid',
  };

  static Map<String, dynamic> _u(
    String id,
    String label,
    String serial,
    String customer,
    String customerId,
    String phone,
    String orderId,
    String order,
    int given,
    int? until,
  ) => {
    'id': id,
    'label': label,
    'serial': serial,
    'customer_id': customerId,
    'customer_name': customer,
    'customer_phone': phone,
    'order_id': orderId,
    'order_code': order,
    'delivered_on': _day(given),
    'warranty_until': until == null ? null : _day(until),
    'left': until,
  };

  /// Khách trùng `crm_demo`; đơn `so-022` trùng `order_batches_demo`.
  final units = [
    _u(
      'bu-1',
      'YAMAHA U1H',
      '3156821',
      'Phạm Minh Đức',
      'c-so-022',
      '0912345678',
      'so-022',
      'DH-1210-022',
      -8,
      357,
    ),
    _u(
      'ku-s1',
      'YAMAHA W106',
      'W3006104',
      'Nguyễn Thị Lan',
      '01900000-0000-7000-8000-0000000c0001',
      '0900100001',
      'dh-139',
      'DH-0139',
      -13,
      352,
    ),
    _u(
      'ku-s3',
      'YAMAHA U1M',
      'U1M-77120',
      'Trần Văn Hùng',
      '01900000-0000-7000-8000-0000000c0002',
      '0900100002',
      'dh-120',
      'DH-0120',
      -420,
      -55,
    ),
    _u(
      'ku-s2',
      'KAWAI K-200',
      '2381507',
      'Trần Văn Hùng',
      '01900000-0000-7000-8000-0000000c0002',
      '0900100002',
      'dh-137',
      'DH-0137',
      -380,
      -15,
    ),
    _u(
      'ku-s4',
      'YAMAHA U3H',
      '2076110',
      'Nguyễn Thị Lan',
      '01900000-0000-7000-8000-0000000c0001',
      '0900100001',
      'dh-098',
      'DH-0098',
      -347,
      18,
    ),
  ];

  /// Mới mở trước.
  final claims = <Map<String, dynamic>>[];
  int _no = 5;

  void _claim(
    int unit,
    String description, {
    String status = 'new',
    required int opened,
    int? due,
    int? tech,
    int charge = 0,
    int fee = 0,
    String? result,
    String? reason,
    List<String> files = const [],
  }) {
    final u = units[unit];
    final by = tech == null ? null : demoPeople[tech];
    final covered = ((u['left'] as int?) ?? -1) >= opened;
    final closed = status == 'done' || status == 'rejected';
    claims.add({
      'id': 'bh-${claims.length + 1}',
      'code': 'BH-${'${5 - claims.length}'.padLeft(4, '0')}',
      'rev': 1,
      'status': status,
      'unit_id': u['id'],
      'unit_label': u['label'],
      for (final k in [
        'serial',
        'order_id',
        'order_code',
        'customer_id',
        'customer_name',
        'customer_phone',
      ])
        k: u[k],
      'customer_address': '12 Nguyễn Trãi, Thanh Xuân, Hà Nội',
      'unit_warranty_until': u['warranty_until'],
      'opened_on': _day(opened),
      'description': description,
      'files': [
        for (final (i, name) in files.indexed)
          {
            'id': 'bhf-$i',
            'name': name,
            'url': '/api/v1/kho/media/demo/bhf-$i',
            'size': 480000 * (i + 1),
            'mime': name.endsWith('mp4') ? 'video/mp4' : 'image/jpeg',
          },
      ],
      'in_warranty': covered,
      'assignee_id': by?.id,
      'assignee_name': by?.name,
      'due_on': due == null ? null : _day(due),
      'customer_charge': charge,
      'technician_fee': fee,
      'result': result,
      'reject_reason': reason,
      'closed_on': closed ? _day(due ?? opened) : null,
      'events': [
        if (closed)
          _event(
            status == 'done' ? 'completed' : 'rejected',
            note: result ?? reason,
            day: due ?? opened,
          ),
        if (by != null)
          _event('assigned', tech: by.name, due: _day(due!), day: opened),
        _event('opened', day: opened),
      ],
    });
  }

  static Map<String, dynamic> _event(
    String action, {
    String? note,
    String? tech,
    String? due,
    int? amount,
    int day = 0,
  }) => {
    'at': DateTime.now().add(Duration(days: day)).toUtc().toIso8601String(),
    'action': action,
    'note': note,
    'by_name': demoMe.name,
    'assignee_name': tech,
    'due_on': due,
    'amount': amount,
  };

  static bool _isOpen(Map<String, dynamic> c) =>
      c['status'] == 'new' || c['status'] == 'in_progress';

  Map<String, dynamic> unit(Map<String, dynamic> u) {
    final left = u['left'] as int?;
    final open = claims
        .where((c) => c['unit_id'] == u['id'] && _isOpen(c))
        .firstOrNull;
    return {
      ...u,
      'days_left': left,
      'state': switch (left) {
        null => 'none',
        < 0 => 'out',
        <= 30 => 'soon',
        _ => 'in',
      },
      'open_claim': open == null
          ? null
          : {'id': open['id'], 'code': open['code'], 'status': open['status']},
    };
  }

  Map<String, dynamic> view(Map<String, dynamic> c) {
    final status = c['status'];
    final doing = status == 'in_progress';
    final done = status == 'done';
    final charge = done && c['charge_paid'] == null
        ? c['customer_charge'] as int
        : 0;
    final fee = done && c['fee_paid'] == null ? c['technician_fee'] as int : 0;
    return {
      ...c,
      'late': doing && '${c['due_on']}'.compareTo(_day(0)) < 0,
      'charge_due': charge,
      'fee_due': fee,
      'can': {
        'assign': _isOpen(c),
        'complete': doing,
        'reject': _isOpen(c),
        'reopen':
            !_isOpen(c) && c['charge_paid'] == null && c['fee_paid'] == null,
        'collect': charge > 0,
        'pay_fee': fee > 0,
      },
    };
  }

  Map<String, dynamic> summary() {
    final all = units.map(unit).toList();
    final rows = claims.map(view).toList();
    int units_(String state) => all.where((u) => u['state'] == state).length;
    int count(String status) => rows.where((c) => c['status'] == status).length;
    return {
      'sold': all.length,
      'covered': units_('in') + units_('soon'),
      'soon': units_('soon'),
      'new': count('new'),
      'in_progress': count('in_progress'),
      'late': rows.where((c) => c['late'] == true).length,
      'technician_fee_month': rows
          .where((c) => c['status'] == 'done')
          .fold<int>(0, (n, c) => n + (c['technician_fee'] as int)),
    };
  }

  Map<String, dynamic>? _find(DemoRequest req) =>
      claims.where((c) => c['id'] == req.params['id']).firstOrNull;

  DemoResponse reply(DemoRequest req) => switch (_find(req)) {
    final c? => ok(view(c)),
    null => notFound('Không tìm thấy yêu cầu bảo hành.'),
  };

  DemoResponse open(Map<String, dynamic> j) {
    final at = units.indexWhere((u) => u['id'] == j['unit_id']);
    if (at < 0) return notFound();
    _claim(
      at,
      '${j['description']}',
      opened: 0,
      charge: (j['customer_charge'] as num?)?.round() ?? 0,
    );
    final c = claims.removeLast();
    _no++;
    c['id'] = 'bh-$_no';
    c['code'] = 'BH-${'$_no'.padLeft(4, '0')}';
    c['files'] = j['files'] ?? const <Object>[];
    claims.insert(0, c);
    return created(view(c));
  }

  DemoResponse run(DemoRequest req, String action) {
    final c = _find(req);
    if (c == null) return notFound();
    final j = req.json;
    final tech = demoPeople.where((p) => p.id == j['assignee_id']).firstOrNull;
    final amount = switch (action) {
      'collect' => c['customer_charge'] as int,
      'pay-fee' => c['technician_fee'] as int,
      _ => null,
    };
    final paid = {
      'amount': amount,
      'date': j['date'],
      'account_name': j['account_id'] == 'ma-cash' ? 'Tiền mặt' : 'Vietcombank',
    };
    c.addAll({
      'rev': (c['rev'] as int) + 1,
      ...switch (action) {
        'assign' || 'reopen' => {
          'status': 'in_progress',
          'assignee_id': tech?.id,
          'assignee_name': tech?.name,
          'due_on': j['due_on'],
          'result': null,
          'reject_reason': null,
          'closed_on': null,
        },
        'complete' => {
          'status': 'done',
          'result': j['result'],
          'technician_fee': (j['technician_fee'] as num?)?.round() ?? 0,
          'customer_charge': (j['customer_charge'] as num?)?.round() ?? 0,
          'closed_on': _day(0),
        },
        'reject' => {
          'status': 'rejected',
          'reject_reason': j['reason'],
          'closed_on': _day(0),
        },
        'collect' => {'charge_paid': paid},
        _ => {'fee_paid': paid},
      },
    });
    (c['events'] as List).insert(
      0,
      _event(
        actions[action]!,
        note: (j['result'] ?? j['reason']) as String?,
        tech: tech?.name,
        due: j['due_on'] as String?,
        amount: amount,
      ),
    );
    return ok(view(c));
  }
}
