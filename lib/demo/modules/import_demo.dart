import '../demo_backend.dart';

/// Máy chủ demo của **Nhập khẩu** (`GET /kho/lots`, `/nk/*`): dữ liệu khớp
/// artifact NK-2b (VVbw) — EP 63B trễ hẹn ở cảng, EP 64 trên tàu WAN HAI 316…
/// Có trạng thái trong RAM: đổi chặng, ghi ngày, tick việc, ghi / hoàn cược,
/// Lô mới đều đổi dữ liệu. Tiền lô (NK-A): EP 64 trả trước, EP 63B còn trả.

const _steps = [
  {
    'id': 's1',
    'stage': 'ordered',
    'name': 'Đặt hàng',
    'docs': ['Tạo lô trên phần mềm', 'Nhập danh sách hàng', 'Sale Contract'],
  },
  {
    'id': 's2',
    'stage': 'ordered',
    'name': 'Thanh toán, nhận chứng từ',
    'docs': ['Ghi khoản thanh toán tiền hàng', 'Commercial Invoice'],
  },
  {
    'id': 's3',
    'stage': 'departed',
    'name': 'Xuất cảng Nhật',
    'docs': ['Ngày xuất cảng (ETD)', 'Vận đơn (B/L)'],
  },
  {
    'id': 's4',
    'stage': 'on_board',
    'name': 'Trên tàu',
    'docs': ['Ngày dự kiến về (ETA)', 'Gửi bộ chứng từ gốc cho đại lý'],
  },
  {
    'id': 's5',
    'stage': 'at_port',
    'name': 'Về cảng',
    'docs': ['Tờ khai hải quan', 'Đóng cược vỏ container'],
  },
];

const _stages = [
  'ordered',
  'departed',
  'on_board',
  'at_port',
  'clearing',
  'received',
];

/// Việc API tự đánh dấu từ dữ liệu lô (giống `ImportRules::autoDone`, rút gọn).
String? _auto(String doc, Map<String, dynamic> lot) {
  final ship = lot['ship'] as Map<String, dynamic>;
  final d = doc.toLowerCase();
  String? day(Object? v) =>
      v is String && v.length >= 10 ? v.substring(0, 10) : null;
  if (d.contains('tạo lô')) return day(lot['created_at']);
  if (d.contains('danh sách hàng')) return day(lot['created_at']);
  if (d.contains('etd')) return day(ship['etd']) ?? '';
  if (d.contains('b/l')) {
    return ship['bl'] == null ? '' : day(ship['etd']) ?? '';
  }
  if (d.contains('eta')) return day(lot['eta']) ?? '';
  return null;
}

Map<String, dynamic> _proc(Map<String, dynamic> lot) {
  final manual = {
    for (final p in lot['proc_done'] as List) (p as Map)['key']: p['at'],
  };
  final stage = _stages.indexOf(lot['stage'] as String);
  final items = <Map<String, dynamic>>[];
  var done = 0;
  String? current;
  for (final st in _steps) {
    final si = _stages.indexOf(st['stage']! as String);
    var open = false;
    for (final doc in st['docs']! as List<String>) {
      final key = '${st['id']}|$doc';
      final auto = _auto(doc, lot);
      final autoDone = auto != null && auto.isNotEmpty;
      final isDone = autoDone || manual.containsKey(key);
      if (isDone) {
        done++;
      } else {
        open = true;
      }
      items.add({
        'key': key,
        'step_id': st['id'],
        'doc': doc,
        'done': isDone,
        'source': autoDone
            ? 'auto'
            : (manual.containsKey(key) ? 'manual' : null),
        'at': autoDone ? auto : manual[key],
        'auto': auto != null,
      });
    }
    if (current == null && si == stage && open) current = st['id']! as String;
  }
  return {
    'done': done,
    'total': items.length,
    'current_step': current ?? 's${(stage + 1).clamp(1, 5)}',
    'missing': const <String>[],
    'items': items,
  };
}

Map<String, dynamic> _lot(
  String id,
  String code,
  String stage,
  String supplier,
  int units, {
  String? eta,
  String? etd,
  String? vessel,
  String? bl,
  String? port,
  String? container,
  String? forwarder,
  String? receivedAt,
  List<String> manual = const [],
  Map<String, Object?> money = const {},
  List<Map<String, dynamic>> deposits = const [],
  List<Map<String, dynamic>> costs = const [],
  String? customs,
}) => {
  'id': id,
  'code': code,
  'supplier_name': supplier,
  'status': stage == 'received'
      ? 'received'
      : (stage == 'ordered' ? 'ordered' : 'in_transit'),
  'stage': stage,
  'eta': eta,
  'container': container,
  'received_at': receivedAt,
  'created_at': '2026-11-10T03:00:00Z',
  'ship': {
    'stage': stage,
    'etd': etd,
    'ata': null,
    'vessel': vessel,
    'bl': bl,
    'port': port,
    'forwarder_id': forwarder,
  },
  'proc_done': [
    for (final k in manual) {'key': k, 'at': '2026-11-26'},
  ],
  'totals': {'units': units, ...money},
  'deposits': [...deposits],
  'costs': [
    for (final c in costs) {...c},
  ],
  'customs': {'status': ?customs},
  'closed': false,
};

final _lots = <Map<String, dynamic>>[
  _lot(
    'nk-63b',
    'EP 63B',
    'at_port',
    'Kyushu Musical',
    12,
    eta: '2026-11-28',
    etd: '2026-11-14',
    bl: 'KMLC 7781',
    port: 'Cát Lái',
    forwarder: 'fw-saomai',
    manual: ['s1|Sale Contract', 's2|Commercial Invoice'],
    money: {'goods_yen': 2860000, 'paid_yen': 2000000, 'due_yen': 860000},
    costs: [
      _cost(
        'c63-1',
        'Tiền hàng theo invoice',
        jpy: 2000000,
        vnd: 326000000,
        paid: '2026-11-20',
        cat: 'goods',
      ),
      _cost(
        'c63-2',
        'Tiền hàng còn lại',
        jpy: 860000,
        due: '2026-12-08',
        cat: 'goods',
      ),
      _cost(
        'c63-3',
        'Thuế nhập khẩu',
        vnd: 14200000,
        cat: 'duty',
        src: 'customs:duty',
      ),
      _cost(
        'c63-4',
        'Phí trừ cược vỏ container',
        vnd: 800000,
        paid: '2026-12-03',
        cat: 'port',
        dep: 'dp-1',
      ),
    ],
    customs: 'declared',
    deposits: [
      {
        'id': 'dp-1',
        'amount': 6000000,
        'date': '2026-11-29',
        'holder': 'Sao Mai Logistics',
        'note': 'Cont 40HC',
        'status': 'held',
        'returned': 0,
      },
    ],
  ),
  _lot(
    'nk-64',
    'EP 64',
    'on_board',
    'Tokyo Gakki',
    54,
    eta: '2026-12-06',
    etd: '2026-11-24',
    vessel: 'WAN HAI 316',
    bl: 'WHLC 0234',
    container: 'TGHU 812 004 1',
    forwarder: 'fw-saomai',
    money: {'goods_yen': 4950000, 'paid_yen': 5000000, 'due_yen': -50000},
    costs: [
      _cost(
        'c64-1',
        'Đặt cọc 30%',
        jpy: 1440000,
        vnd: 233856000,
        paid: '2026-11-12',
        cat: 'goods',
      ),
      _cost(
        'c64-2',
        'Đợt 2',
        jpy: 3560000,
        vnd: 580636000,
        paid: '2026-11-26',
        cat: 'goods',
      ),
      _cost(
        'c64-3',
        'Cước biển (FOB)',
        vnd: 18500000,
        due: '2026-12-10',
        cat: 'sea',
      ),
      _cost(
        'c64-4',
        'Thuế NK + VAT',
        vnd: 22800000,
        cat: 'vat',
        src: 'customs:vat',
      ),
      _cost(
        'c64-5',
        'Bảng kê Sao Mai',
        vnd: 5000000,
        paid: '2026-12-02',
        cat: 'service',
        bill: 'bk-1',
      ),
    ],
    manual: [
      's1|Sale Contract',
      's2|Ghi khoản thanh toán tiền hàng',
      's2|Commercial Invoice',
      's4|Gửi bộ chứng từ gốc cho đại lý',
    ],
  ),
  _lot(
    'nk-67',
    'EP 67',
    'on_board',
    'Osaka Piano Trade',
    20,
    eta: '2026-12-10',
    etd: '2026-11-27',
  ),
  _lot(
    'nk-65',
    'EP 65',
    'departed',
    'Osaka Piano Trade',
    18,
    eta: '2026-12-18',
    etd: '2026-11-29',
    forwarder: 'fw-saomai',
  ),
  _lot('nk-66', 'EP 66', 'ordered', 'Tokyo Gakki', 32),
  _lot(
    'nk-63',
    'EP 63',
    'received',
    'Tokyo Gakki',
    30,
    eta: '2026-11-25',
    receivedAt: '2026-11-28',
    forwarder: 'fw-vinatrans',
  ),
  _lot(
    'nk-58',
    'EP 58',
    'received',
    'Kyushu Musical',
    24,
    receivedAt: '2026-09-20',
  ),
];

Map<String, dynamic> _present(Map<String, dynamic> l) => {
  ...l,
  'proc': _proc(l),
};

Map<String, dynamic> _cost(
  String cid,
  String name, {
  int jpy = 0,
  int vnd = 0,
  String? paid,
  String? due,
  String? cat,
  String? src,
  String? dep,
  String? bill,
}) => {
  'cid': cid,
  'name': name,
  'jpy': jpy,
  'vnd': vnd,
  'status': paid == null ? 'planned' : 'paid',
  'date': paid,
  'due_date': due,
  'account_id': null,
  'refund': false,
  'cat': cat,
  'files': const <Object>[],
  'src': ?src,
  'dep_id': ?dep,
  'bill_id': ?bill,
};

/// Ghi một khoản như API: Đã trả phải có ngày, không sau hôm nay (demo
/// 05/12/2026). Trả câu lỗi hoặc null.
String? _applyCost(Map<String, dynamic> c, Map<String, dynamic> body) {
  for (final k in const [
    'name',
    'jpy',
    'vnd',
    'status',
    'date',
    'due_date',
    'account_id',
    'files',
  ]) {
    if (body.containsKey(k)) c[k] = body[k];
  }
  if (c['status'] == 'paid') {
    final d = c['date'];
    if (d is! String || d.isEmpty) return 'Khoản Đã trả cần ngày trả.';
    if (d.compareTo('2026-12-05') > 0) return 'Ngày trả chưa tới.';
  }
  if ((c['name'] as String? ?? '').trim().isEmpty) return 'Nhập tên khoản.';
  return null;
}

void _retotal(Map<String, dynamic> lot) {
  final totals = lot['totals'] as Map<String, dynamic>;
  if (!totals.containsKey('due_yen')) return;
  // Tiền hàng theo danh sách đặt giữ nguyên; đã trả = tổng ¥ khoản Đã trả.
  var paid = 0;
  for (final c in (lot['costs'] as List).cast<Map<String, dynamic>>()) {
    if (c['status'] == 'paid') paid += (c['jpy'] as num? ?? 0).toInt();
  }
  totals
    ..['paid_yen'] = paid
    ..['due_yen'] = (totals['goods_yen'] as num).toInt() - paid;
}

Map<String, dynamic>? _find(DemoRequest req) =>
    _lots.where((l) => l['id'] == req.params['id']).firstOrNull;

var _seq = 1;

void registerImportDemo(DemoRoutes r) {
  r.get('/kho/lots', (_) => ok([for (final l in _lots) _present(l)]));
  r.get('/kho/lots/{id}', (req) {
    final lot = _find(req);
    return lot == null ? notFound() : ok(_present(lot));
  });
  r.post('/kho/lots', (req) {
    final code = (req.json['code'] as String? ?? '').trim();
    if (code.isEmpty) return unprocessable('Nhập mã lô.');
    if (_lots.any((l) => l['code'] == code)) {
      return unprocessable('Mã lô đã có.');
    }
    final lot = _lot(
      'nk-new-${_seq++}',
      code,
      'ordered',
      'Tokyo Gakki',
      0,
      eta: req.json['eta'] as String?,
    );
    _lots.insert(0, lot);
    return created(_present(lot));
  });
  r.get(
    '/kho/suppliers',
    (_) => ok([
      {'id': 'sp-tokyo', 'code': 'TG', 'name': 'Tokyo Gakki'},
      {'id': 'sp-osaka', 'code': 'OP', 'name': 'Osaka Piano Trade'},
      {'id': 'sp-kyushu', 'code': 'KM', 'name': 'Kyushu Musical'},
    ]),
  );
  r.get(
    '/kho/money-accounts',
    (_) => ok([
      {'id': 'ma-vcb', 'name': 'Vietcombank'},
      {'id': 'ma-cash', 'name': 'Tiền mặt'},
    ]),
  );
  r.post('/kho/lots/{id}/costs', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    final c = _cost('c-${_seq++}', '');
    final err = _applyCost(c, req.json);
    if (err != null) return unprocessable(err);
    (lot['costs'] as List).add(c);
    _retotal(lot);
    return created(_present(lot));
  });
  r.put('/kho/lots/{id}/costs/{cid}', (req) {
    final lot = _find(req);
    final c = (lot?['costs'] as List?)
        ?.cast<Map<String, dynamic>>()
        .where((c) => c['cid'] == req.params['cid'])
        .firstOrNull;
    if (lot == null || c == null) return notFound();
    final copy = {...c};
    final err = _applyCost(copy, req.json);
    if (err != null) return unprocessable(err);
    c.addAll(copy);
    _retotal(lot);
    return ok(_present(lot));
  });
  r.delete('/kho/lots/{id}/costs/{cid}', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    (lot['costs'] as List).removeWhere(
      (c) => (c as Map)['cid'] == req.params['cid'],
    );
    _retotal(lot);
    return ok(_present(lot));
  });
  r.post('/nk/lots/{id}/deposits', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    final amount = req.json['amount'];
    if (amount is! int || amount < 1) return unprocessable('Nhập số tiền.');
    (lot['deposits'] as List).add({
      'id': 'dp-${_seq++}',
      'amount': amount,
      'date': req.json['date'],
      'holder': req.json['holder'],
      'note': req.json['note'],
      'account_id': req.json['account_id'],
      'status': 'held',
      'returned': 0,
    });
    return created(_present(lot));
  });
  r.post('/nk/lots/{id}/deposits/{dep}/return', (req) {
    final lot = _find(req);
    final dep = (lot?['deposits'] as List?)
        ?.cast<Map<String, dynamic>>()
        .where((d) => d['id'] == req.params['dep'])
        .firstOrNull;
    if (lot == null || dep == null) return notFound();
    if (dep['status'] == 'returned') return unprocessable('Cược đã hoàn.');
    final back = req.json['returned'];
    if (back is! int || back < 0 || back > (dep['amount'] as int)) {
      return unprocessable('Số hoàn không quá số cược.');
    }
    dep
      ..['status'] = 'returned'
      ..['returned'] = back
      ..['returned_at'] = req.json['date']
      ..['reason'] = req.json['reason'];
    return ok(_present(lot));
  });
  r.delete('/nk/lots/{id}/deposits/{dep}', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    (lot['deposits'] as List).removeWhere(
      (d) => (d as Map)['id'] == req.params['dep'] && d['status'] == 'held',
    );
    return ok(_present(lot));
  });
  r.get('/nk/settings', (_) => ok({'vat_into_cost': true, 'process': _steps}));
  r.get(
    '/nk/forwarders',
    (_) => ok([
      {'id': 'fw-saomai', 'name': 'Sao Mai Logistics', 'short': 'Sao Mai'},
      {'id': 'fw-vinatrans', 'name': 'Vinatrans', 'short': null},
    ]),
  );
  r.put('/nk/lots/{id}/ship', (req) {
    final lot = _lots.where((l) => l['id'] == req.params['id']).firstOrNull;
    if (lot == null) return notFound();
    final ship = lot['ship'] as Map<String, dynamic>;
    final body = req.json;
    if (body['stage'] case final String s) {
      if (s == 'received') {
        return unprocessable('Lô về kho bằng Nhận lô ở Kho.');
      }
      lot['stage'] = s;
      ship['stage'] = s;
    }
    for (final k in const [
      'etd',
      'ata',
      'vessel',
      'bl',
      'port',
      'forwarder_id',
    ]) {
      if (body.containsKey(k)) ship[k] = body[k];
    }
    for (final k in const ['eta', 'container']) {
      if (body.containsKey(k)) lot[k] = body[k];
    }
    return ok(_present(lot));
  });
  r.put('/nk/lots/{id}/proc', (req) {
    final lot = _lots.where((l) => l['id'] == req.params['id']).firstOrNull;
    if (lot == null) return notFound();
    final key = req.json['key'];
    final list = [
      for (final p in lot['proc_done'] as List)
        if ((p as Map)['key'] != key) p,
    ];
    if (req.json['done'] == true) list.add({'key': key, 'at': '2026-11-30'});
    lot['proc_done'] = list;
    return ok(_present(lot));
  });
}
