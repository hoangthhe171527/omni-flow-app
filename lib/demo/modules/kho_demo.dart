import '../demo_backend.dart';

/// Máy chủ demo của **Tồn kho** (KHO-1): `GET /kho/units` (+ `summary`,
/// `values`), `/kho/items`, `/kho/units/{id}`, Dành bán lẻ, Chuyển kho, Sửa
/// nhanh — lọc / sắp như `KhoStockController::units`. Mở trên bản web demo
/// bằng `?shell=1` (capability `kho`), route `/kho/stock`.
///
/// Cây thuộc ba lô đã về của demo Nhập khẩu (EP 63 · EP 61 · EP 58), thêm cây
/// thu mua / nhập lẻ / khách trả; hai kho (Kho chính, Kho Q7 — `/kho/meta`
/// ở `import_demo.dart`).

Map<String, dynamic> _u(
  String id,
  String serial,
  String brand,
  String model, {
  String kind = 'k-up',
  String source = 'import',
  String? lot,
  String? lotText,
  String received = '2026-11-28',
  String wh = 'w-main',
  String sale = 'available',
  bool retail = false,
  int? cost,
  bool costFinal = true,
  int? ws,
  int? rt,
  int? yen,
  int? invoiceYen,
  int days = 9,
  int agedDays = 90,
  String? color,
  String? size,
  String? pedal,
  String? orderId,
  String? returnedAt,
  String? work,
  bool issue = false,
  String? note,
}) => {
  'id': id,
  'serial': serial,
  'kind_id': kind,
  'brand': brand,
  'model': model,
  'color': color,
  'size': size,
  'pedal': pedal,
  'source': source,
  'lot_id': lot,
  'lot_text': lotText,
  'received_at': received,
  'warehouse_id': wh,
  'sale': sale,
  'retail_only': retail,
  'cost': cost,
  'cost_final': costFinal,
  'ws': ws,
  'rt': rt,
  'yen': yen,
  'invoice_yen': invoiceYen,
  'days': days,
  'aged_days': agedDays,
  'order_id': orderId,
  'returned_at': returnedAt,
  'note': note,
  'refurb_tpl': kind == 'k-ep' ? 'electric' : 'piano',
  'work': work == null
      ? null
      : {
          'task_id': 't-$id',
          'title': 'Tân trang $model',
          'state': work,
          'done': work == 'done' ? 4 : (work == 'doing' ? 2 : 0),
          'total': 4,
          'issue': issue ? 'Phím kẹt' : null,
        },
};

/// Lô → NCC (`supplier_id` của cây theo lô).
const _lotSupplier = {
  'nk-63': 'sp-tokyo',
  'nk-61': 'sp-kyushu',
  'nk-58': 'sp-kyushu',
};

final _units = <Map<String, dynamic>>[
  _u(
    'ku-1',
    '4410023',
    'YAMAHA',
    'U1H',
    lot: 'nk-58',
    lotText: 'EP 58',
    received: '2026-05-28',
    days: 193,
    agedDays: 180,
    sale: 'reserved',
    orderId: 'dh-148',
    cost: 17493000,
    ws: 26500000,
    rt: 28900000,
    yen: 84000,
    invoiceYen: 80000,
    color: 'Đen',
    size: '121',
    pedal: '3',
    work: 'done',
  ),
  _u(
    'ku-2',
    '2076942',
    'YAMAHA',
    'U3H',
    lot: 'nk-61',
    lotText: 'EP 61',
    received: '2026-09-11',
    days: 87,
    cost: 22450000,
    ws: 32000000,
    rt: 35500000,
    yen: 110000,
    color: 'Đen',
    size: '131',
    pedal: '3',
    work: 'todo',
  ),
  _u(
    'ku-3',
    '5310288',
    'YAMAHA',
    'U3H',
    lot: 'nk-63',
    lotText: 'EP 63',
    days: 9,
    cost: 23100000,
    costFinal: false,
    ws: 32500000,
    rt: 36000000,
    yen: 112000,
    color: 'Nâu gỗ',
    size: '131',
    pedal: '3',
    work: 'doing',
    retail: true,
  ),
  _u(
    'ku-4',
    'K3001187',
    'KAWAI',
    'K-300',
    lot: 'nk-63',
    lotText: 'EP 63',
    wh: 'w-q7',
    days: 9,
    cost: 31600000,
    costFinal: false,
    ws: 47000000,
    rt: 52000000,
    yen: 150000,
    color: 'Đen',
    size: '122',
    pedal: '3',
    work: 'done',
  ),
  _u(
    'ku-5',
    '3156821',
    'YAMAHA',
    'U1H',
    lot: 'nk-63',
    lotText: 'EP 63',
    days: 9,
    cost: 18300000,
    costFinal: false,
    ws: 27000000,
    rt: 29500000,
    yen: 88000,
    color: 'Trắng',
    size: '121',
    pedal: '3',
  ),
  _u(
    'ku-6',
    'KU1-201',
    'KAWAI',
    'KU-1',
    lot: 'nk-58',
    lotText: 'EP 58',
    received: '2026-05-20',
    days: 201,
    agedDays: 180,
    cost: 15800000,
    ws: 23000000,
    rt: 25500000,
    color: 'Nâu gỗ',
    size: '128',
    pedal: '2',
    work: 'done',
  ),
  _u(
    'ku-7',
    'K880102',
    'KAWAI',
    'CA48A',
    kind: 'k-ep',
    source: 'buyback',
    lotText: 'PM-0118',
    received: '2026-11-14',
    days: 23,
    agedDays: 60,
    cost: 9500000,
    ws: 15500000,
    rt: 17500000,
    color: 'Đen',
    pedal: '3',
    work: 'doing',
    issue: true,
  ),
  _u(
    'ku-8',
    'AP470-55',
    'CASIO',
    'AP-470',
    kind: 'k-ep',
    source: 'manual',
    lotText: 'NL-0004',
    received: '2026-10-01',
    days: 67,
    agedDays: 60,
    cost: 7200000,
    ws: 11500000,
    rt: 12900000,
    color: 'Trắng',
  ),
  _u(
    'ku-9',
    'CLP635-9',
    'YAMAHA',
    'CLP-635',
    kind: 'k-ep',
    source: 'return',
    lotText: 'TH-0009',
    received: '2026-08-10',
    returnedAt: '2026-12-01',
    days: 6,
    agedDays: 60,
    wh: 'w-q7',
    cost: 14200000,
    ws: 19500000,
    rt: 21500000,
    work: 'done',
  ),
  _u(
    'ku-10',
    '',
    'ROLAND',
    'FP-30X',
    kind: 'k-ep',
    lot: 'nk-61',
    lotText: 'EP 61',
    received: '2026-09-11',
    days: 87,
    agedDays: 60,
    cost: 8100000,
    ws: 12000000,
    rt: 13900000,
    retail: true,
  ),
];

final _items = <Map<String, dynamic>>[
  {
    'id': 'it-ghe',
    'code': 'N-0001',
    'kind_id': 'k-acc',
    'brand': 'YAMAHA',
    'model': 'Ghế piano BC-1',
    'color': 'Đen',
    'ws': 1200000,
    'rt': 1500000,
    'qty': 10,
    'held': 2,
    'available': 8,
    'incoming': 0,
    'value': 9000000,
  },
  {
    'id': 'it-p145',
    'code': 'N-0002',
    'kind_id': 'k-new',
    'brand': 'YAMAHA',
    'model': 'P-145',
    'color': 'Đen',
    'ws': 10500000,
    'rt': 11900000,
    'qty': 6,
    'held': 0,
    'available': 6,
    'incoming': 2,
    'value': 54000000,
  },
  {
    'id': 'it-led',
    'code': 'N-0003',
    'kind_id': 'k-acc',
    'brand': '',
    'model': 'Đèn piano LED',
    'color': '',
    'ws': 250000,
    'rt': 390000,
    'qty': 0,
    'held': 0,
    'available': 0,
    'incoming': 0,
    'value': 0,
  },
];

var _ckSeq = 12;

bool _inStock(Map<String, dynamic> u) =>
    u['sale'] == 'available' || u['sale'] == 'reserved';

String _workState(Map<String, dynamic> u) {
  final w = u['work'];
  if (w is! Map) return 'none';
  if (w['issue'] != null) return 'issue';
  return switch (w['state']) {
    'done' => 'done',
    'doing' => 'doing',
    _ => 'todo',
  };
}

bool _inTab(Map<String, dynamic> u, String tab) => switch (tab) {
  'available' => u['sale'] == 'available',
  'reserved' => u['sale'] == 'reserved',
  'retail' => _inStock(u) && u['retail_only'] == true,
  'aged' => _inStock(u) && (u['days'] as int) > (u['aged_days'] as int),
  _ => _inStock(u),
};

/// Lọc như `KhoUnits::filters` (bỏ cột [skip] — dùng cho giá trị cột).
bool _matches(Map<String, dynamic> u, DemoRequest req, {String? skip}) {
  final q = req.q('q')?.toLowerCase();
  if (q != null &&
      ![
        u['serial'],
        u['brand'],
        u['model'],
      ].any((v) => '${v ?? ''}'.toLowerCase().contains(q))) {
    return false;
  }
  bool eq(String key, String field) {
    final v = req.q(key);
    return v == null || u[field] == v;
  }

  if (!eq('kind_id', 'kind_id') ||
      !eq('warehouse_id', 'warehouse_id') ||
      !eq('lot_id', 'lot_id') ||
      !eq('source', 'source')) {
    return false;
  }
  final sup = req.q('supplier_id');
  if (sup != null) {
    final has = _lotSupplier[u['lot_id']];
    if (sup == '__none' ? has != null : has != sup) return false;
  }
  final work = req.q('work');
  if (work != null && _workState(u) != work) return false;
  final ch = req.q('channel');
  if (ch == 'retail' && u['retail_only'] != true) return false;
  if (ch == 'all' && u['retail_only'] == true) return false;
  for (final f in const ['color', 'size', 'pedal']) {
    if (f == skip) continue;
    final raw = req.q(f);
    if (raw == null) continue;
    final want = raw.split(',');
    final v = '${u[f] ?? ''}';
    if (!want.contains(v.isEmpty ? '__none' : v)) return false;
  }
  return true;
}

Object? _sortValue(Map<String, dynamic> u, String key) => switch (key) {
  'name' => '${u['brand']} ${u['model']}',
  'lot' => u['lot_text'] ?? '',
  'received' => u['received_at'] ?? '',
  'invYen' => u['invoice_yen'],
  _ => u[key],
};

int _cmp(Object? a, Object? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  if (a is num && b is num) return a.compareTo(b);
  return '$a'.toLowerCase().compareTo('$b'.toLowerCase());
}

Map<String, dynamic> _present(Map<String, dynamic> u) => {
  ...u,
  'supplier_id': _lotSupplier[u['lot_id']],
};

DemoResponse _fieldError(String field, String message) => DemoResponse(422, {
  'success': false,
  'message': message,
  'errors': {
    field: [message],
  },
});

void registerKhoDemo(DemoRoutes r) {
  r.get('/kho/units/summary', (req) {
    final rows = [
      for (final u in _units)
        if (_matches(u, req)) u,
    ];
    final tabs = <String, int>{};
    final cost = <String, int>{};
    for (final t in const ['all', 'available', 'reserved', 'retail', 'aged']) {
      final inTab = rows.where((u) => _inTab(u, t));
      tabs[t] = inTab.length;
      cost[t] = inTab.fold<int>(0, (a, u) => a + ((u['cost'] as int?) ?? 0));
    }
    final orders = {
      for (final u in rows)
        if (u['sale'] == 'reserved') u['order_id'],
    };
    return ok({
      'tabs': tabs,
      'cost': cost,
      'reserved_orders': orders.length,
      'no_supplier': rows
          .where((u) => _inStock(u) && _lotSupplier[u['lot_id']] == null)
          .length,
      'items': {
        'models': _items.length,
        'qty': _items.fold<int>(0, (a, i) => a + (i['qty'] as int)),
        'held': _items.fold<int>(0, (a, i) => a + (i['held'] as int)),
        'available': _items.fold<int>(0, (a, i) => a + (i['available'] as int)),
        'value': _items.fold<int>(0, (a, i) => a + (i['value'] as int)),
      },
    });
  });

  r.get('/kho/units/values', (req) {
    final field = req.q('field') ?? 'color';
    final tab = req.q('tab') ?? 'all';
    final counts = <String?, int>{};
    for (final u in _units) {
      if (!_inTab(u, tab) || !_matches(u, req, skip: field)) continue;
      final v = '${u[field] ?? ''}';
      final key = v.isEmpty ? null : v;
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final keys = counts.keys.toList()..sort((a, b) => _cmp(a, b));
    return ok([
      for (final k in keys) {'value': k, 'count': counts[k]},
    ]);
  });

  r.get('/kho/units', (req) {
    final tab = req.q('tab') ?? 'all';
    final rows = [
      for (final u in _units)
        if (_inTab(u, tab) && _matches(u, req)) u,
    ];
    final sort = req.q('sort');
    if (sort != null) {
      final desc = req.q('dir') == 'desc';
      rows.sort((a, b) {
        final c = _cmp(_sortValue(a, sort), _sortValue(b, sort));
        return desc ? -c : c;
      });
    }
    final perPage = req.qInt('per_page', 20).clamp(5, 100);
    final page = req.qInt('page', 1).clamp(1, 1000);
    final start = (page - 1) * perPage;
    final slice = start >= rows.length
        ? const <Map<String, dynamic>>[]
        : rows.sublist(start, (start + perPage).clamp(0, rows.length));
    return DemoResponse(200, {
      'success': true,
      'data': [for (final u in slice) _present(u)],
      'meta': {'total': rows.length, 'page': page, 'per_page': perPage},
    });
  });

  r.get('/kho/units/{id}', (req) {
    final u = _units.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (u == null) return notFound();
    final w = u['work'];
    return ok({
      ..._present(u),
      'work': [
        if (w is Map)
          {...w, 'role': 'refurb', 'step': null, 'project_name': 'Đội đàn cơ'},
      ],
      'ledger': [
        {
          'id': 'mv-${u['id']}',
          'date': u['received_at'],
          'doc_id': 'doc-${u['id']}',
          'doc_type': u['source'] == 'manual' ? 'NL' : 'LO',
          'doc_code': u['lot_text'] ?? 'LO-0043',
          'warehouse_id': u['warehouse_id'],
          'qty_in': 1,
          'qty_out': 0,
        },
      ],
    });
  });

  r.put('/kho/units/{id}', (req) {
    final u = _units.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (u == null) return notFound();
    final body = req.json;
    for (final f in const ['ws', 'rt']) {
      final v = body[f];
      if (body.containsKey(f) && v != null && (v is! num || v < 0)) {
        return _fieldError(f, 'Giá không hợp lệ.');
      }
    }
    for (final f in const ['color', 'size', 'pedal', 'ws', 'rt', 'note']) {
      if (body.containsKey(f)) u[f] = body[f];
    }
    return ok(_present(u));
  });

  r.get('/kho/items', (_) => ok(_items));

  // Dành bán lẻ hàng loạt: cây đang giữ cho đơn bỏ qua (KH-22).
  r.post('/kho/units-retail', (req) {
    final ids = (req.json['ids'] as List?)?.cast<String>() ?? const [];
    final on = req.json['retail_only'] == true;
    var n = 0;
    for (final u in _units) {
      if (!ids.contains(u['id']) || u['sale'] == 'reserved') continue;
      if (u['retail_only'] != on) n++;
      u['retail_only'] = on;
    }
    return ok({'changed': n});
  });

  r.post('/kho/transfers', (req) {
    final to = req.json['to_warehouse_id'];
    if (to is! String || (to != 'w-main' && to != 'w-q7')) {
      return _fieldError('to_warehouse_id', 'Chọn kho đích.');
    }
    final ids = (req.json['unit_ids'] as List?)?.cast<String>() ?? const [];
    final moving = [
      for (final u in _units)
        if (ids.contains(u['id']) && _inStock(u) && u['warehouse_id'] != to) u,
    ];
    if (moving.isEmpty) {
      return unprocessable('Không có hàng nào cần chuyển.');
    }
    for (final u in moving) {
      u['warehouse_id'] = to;
    }
    _ckSeq++;
    return created({
      'doc': {
        'id': 'ck-$_ckSeq',
        'type': 'CK',
        'code': 'CK-${_ckSeq.toString().padLeft(4, '0')}',
      },
      'warnings': const <Object>[],
    });
  });
}
