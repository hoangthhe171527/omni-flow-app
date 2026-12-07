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
          // Việc Đàn điện (Đợt 3b): cờ đã duyệt cho dòng Tân trang / Mở lại.
          if (kind == 'k-ep') 'ep': {'done': work == 'done', 'mark': null},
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

/// Mã hàng mới demo (KHO-3): tồn theo kho, đơn giữ, lô sắp về, dành bán lẻ.
/// Số tồn / giữ / còn bán / giá trị tính lại ở [_itemOut] như `KhoItems`.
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
    'avg_cost': 900000,
    'stock': [
      {'warehouse_id': 'w-main', 'qty': 6, 'held': 2, 'retail_qty': 2},
      {'warehouse_id': 'w-q7', 'qty': 4, 'held': 0, 'retail_qty': 0},
    ],
    'held_orders': ['dh-148'],
    'incoming': 0,
    'incoming_lots': <String>[],
    'photo': null,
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
    'avg_cost': 9000000,
    'stock': [
      {'warehouse_id': 'w-main', 'qty': 6, 'held': 0, 'retail_qty': 0},
    ],
    'held_orders': <String>[],
    'incoming': 2,
    'incoming_lots': ['EP 63'],
    'photo': null,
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
    'avg_cost': 180000,
    'stock': <Map<String, dynamic>>[],
    'held_orders': <String>[],
    'incoming': 0,
    'incoming_lots': <String>[],
    'photo': null,
  },
];

var _itemSeq = 3;
var _nkSeq = 52;

Map<String, dynamic> _itemOut(Map<String, dynamic> i) {
  final stock = (i['stock'] as List).cast<Map<String, dynamic>>();
  final qty = stock.fold<int>(0, (a, r) => a + (r['qty'] as int));
  final held = stock.fold<int>(0, (a, r) => a + (r['held'] as int));
  final retail = stock.fold<int>(0, (a, r) => a + (r['retail_qty'] as int));
  return {
    ...i,
    'qty': qty,
    'held': held,
    'available': qty - held < 0 ? 0 : qty - held,
    'retail_qty': retail,
    'value': qty * ((i['avg_cost'] as int?) ?? 0),
    'held_orders': held > 0 ? i['held_orders'] : const <String>[],
  };
}

/// Sổ hàng mới demo theo mã (`ledger` của `GET /kho/items/{id}`).
final _itemLedger = <String, List<Map<String, dynamic>>>{
  'it-ghe': [
    _lrow('it-ghe', 'nk-50', 'NK', 'NK-0050', '2026-11-20', 'w-main', 6, 0),
    _lrow('it-ghe', 'nk-52', 'NK', 'NK-0052', '2026-12-04', 'w-main', 6, 0),
    _lrow('it-ghe', 'xk-204', 'XK', 'XK-0204', '2026-12-05', 'w-main', 0, 2),
    _lrow(
      'it-ghe',
      'ck-12',
      'CK',
      'CK-0012',
      '2026-12-06',
      'w-main',
      0,
      4,
      kind: 'transfer_out',
    ),
    _lrow(
      'it-ghe',
      'ck-12',
      'CK',
      'CK-0012',
      '2026-12-06',
      'w-q7',
      4,
      0,
      kind: 'transfer_in',
    ),
  ],
  'it-p145': [
    _lrow('it-p145', 'nk-51', 'NK', 'NK-0051', '2026-11-28', 'w-main', 6, 0),
  ],
};

Map<String, dynamic> _lrow(
  String item,
  String doc,
  String type,
  String code,
  String date,
  String wh,
  int qtyIn,
  int qtyOut, {
  String? kind,
  int price = 900000,
}) => {
  'id': 'lg-$doc-$wh',
  'at': '${date}T09:00:00+07:00',
  'date': date,
  'doc_id': doc,
  'doc_type': type,
  'doc_code': code,
  'kind': kind ?? (qtyIn > 0 ? 'in' : 'out'),
  'item_id': item,
  'warehouse_id': wh,
  'qty_in': qtyIn,
  'qty_out': qtyOut,
  'value_in': qtyIn * price,
  'value_out': qtyOut * price,
};

/// Tổng một số của mọi mã hàng mới (ô số Tồn kho, KHO-1).
int _itemSum(String key) =>
    _items.fold<int>(0, (a, i) => a + (_itemOut(i)[key] as int));

String _itemName(Map<String, dynamic> i) => [
  i['brand'],
  i['model'],
  i['color'],
].where((x) => x is String && x.isNotEmpty).join(' ');

/// Khoá so trùng như API `Text::key` (demo: chữ thường, bỏ khoảng trắng).
String _demoKey(List<Object?> parts) => parts
    .map((p) => '${p ?? ''}'.toLowerCase().replaceAll(RegExp(r'\s+'), ''))
    .join('|');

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

// ---------------- KHO-2: trang cây ----------------

/// Ảnh đàn demo (đường `/api/v1/kho/media/…` không có ở demo: ô hiện icon).
Map<String, dynamic> _photo(int n) => {
  'id': 'ph-$n',
  'name': 'anh-$n.jpg',
  'url': '/api/v1/kho/media/demo/anh-$n.jpg',
  'mime_type': 'image/jpeg',
  'size': 240000,
  'uploaded_at': '2026-11-28T09:00:00+07:00',
};

/// Phần thêm của chi tiết cây (KhoUnitProfile): ảnh, giá vốn đủ, lô, hóa
/// đơn, mã hàng, NCC — theo id cây.
final _unitExtra = <String, Map<String, dynamic>>{
  'ku-1': {
    'photos': [for (var i = 1; i <= 4; i++) _photo(i)],
    'refurb_cost': 2100000,
    'materials': {'total': 200000, 'moves': const <Object>[]},
    'loose_cost': 150000,
    'cost_full': {
      'base': 17493000,
      'refurb': 2100000,
      'materials': 200000,
      'loose': 150000,
      'alloc': 1927000,
      'refurb_total': 4377000,
      'full': 21870000,
    },
    'lot': {'id': 'nk-58', 'code': 'EP 58', 'closed': true, 'rate': 178.5},
    'invoice': null,
    'catalog_code': 'U1H',
    'floor': 25000000,
  },
  'ku-2': {
    'photos': [_photo(5)],
    'lot': {'id': 'nk-61', 'code': 'EP 61', 'closed': true, 'rate': 181.2},
    'invoice': {'status': 'created', 'no': '0001245', 'date': '2026-12-02'},
  },
};

var _orderSeq = 150;

/// Gỡ cây khỏi đơn: giá cây, giá trị trước / sau, đã thu, cọc (demo).
Map<String, dynamic> _removal(Map<String, dynamic> u) {
  final price = (u['rt'] as int?) ?? 0;
  const before = 31212000;
  const paid = 10000000;
  final after = (before - price).clamp(0, before);
  return {
    'removed': {'unit_id': u['id'], 'price': price},
    'value_before': before,
    'value_after': after,
    'paid': paid,
    'deposit': paid,
    'deposit_over_value': paid > after,
    'blocked': null,
  };
}

/// Đường phải khớp TRƯỚC `/orders/{id}` của demo Nhập khẩu (gọi trước
/// `registerImportDemo`): tài khoản nhận cọc của tấm Bán / Đặt trước.
void registerKhoOrderDemo(DemoRoutes r) {
  r.get(
    '/orders/money-accounts',
    (_) => ok([
      {'id': 'ma-vcb', 'name': 'Vietcombank'},
      {'id': 'ma-cash', 'name': 'Tiền mặt'},
    ]),
  );
}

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
        'qty': _itemSum('qty'),
        'held': _itemSum('held'),
        'available': _itemSum('available'),
        'value': _itemSum('value'),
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
      ...?_unitExtra[u['id']],
      'supplier': switch (_lotSupplier[u['lot_id']]) {
        'sp-tokyo' => {'id': 'sp-tokyo', 'name': 'Tokyo Piano Trading'},
        'sp-kyushu' => {'id': 'sp-kyushu', 'name': 'Kyushu Gakki'},
        _ => null,
      },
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
    if (body.containsKey('received_at') &&
        '${body['received_at']}'.compareTo('2026-11-01') < 0) {
      return _fieldError(
        'received_at',
        'Sổ đã khóa đến hết tháng 10/2026. Nhờ admin mở khóa ở Tài chính › '
            'Khóa sổ.',
      );
    }
    for (final f in const [
      'kind_id',
      'brand',
      'model',
      'serial',
      'color',
      'size',
      'pedal',
      'ws',
      'rt',
      'note',
      'received_at',
      'retail_only',
      'yen',
      'invoice_yen',
      'cost',
    ]) {
      if (body.containsKey(f)) u[f] = body[f];
    }
    final extra = _unitExtra.putIfAbsent('${u['id']}', () => {});
    if (body['photos'] is List) extra['photos'] = body['photos'];
    if (body.containsKey('refurb_cost')) {
      extra['refurb_cost'] = body['refurb_cost'];
    }
    return ok({..._present(u), ...extra});
  });

  // Xoá cây (KH-21): chỉ cây nhập lẻ còn bán.
  r.delete('/kho/units/{id}', (req) {
    final u = _units.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (u == null) return notFound();
    if (u['source'] != 'manual' || u['sale'] != 'available') {
      return unprocessable(
        'Cây đã có phiếu khác, không xoá được — lập phiếu điều chỉnh.',
      );
    }
    _units.remove(u);
    return ok(const <String, Object>{});
  });

  // Thẻ kho của một cây (`/kho/reports/card?unit_id=`): dòng nhập + giữ.
  r.get('/kho/reports/card', (req) {
    if (req.q('item_id') case final itemId?) return _itemCard(itemId, req);
    final u = _units.where((x) => x['id'] == req.q('unit_id')).firstOrNull;
    if (u == null) {
      return ok({
        'rows': const <Object>[],
        'closing': {'qty': 0},
      });
    }
    final manual = u['source'] == 'manual';
    return ok({
      'rows': [
        {
          'date': u['received_at'],
          'doc_id': 'doc-${u['id']}',
          'doc_type': manual ? 'NL' : 'LO',
          'doc_label': manual ? 'Nhập lẻ' : 'Nhận lô',
          'doc_code': u['lot_text'] ?? 'LO-0043',
          'kind': 'inbound',
          'warehouse_id': u['warehouse_id'],
          'qty_in': 1,
          'qty_out': 0,
          'balance': {'qty': 1, 'value': u['cost']},
          'note': {'lot_code': manual ? null : u['lot_text']},
        },
      ],
      'opening': {'qty': 0},
      'closing': {'qty': _inStock(u) ? 1 : 0},
    });
  });

  // Bán / Đặt trước từ cây (`POST /orders/from-units`).
  r.post('/orders/from-units', (req) {
    final body = req.json;
    if (body['customer_id'] is! String) {
      return _fieldError('customer_id', 'Chọn khách.');
    }
    final mode = body['vat_mode'];
    if (mode == 'custom' && body['vat_amount'] is! num) {
      return _fieldError('vat_amount', 'Nhập số tiền VAT.');
    }
    final ids = (body['unit_ids'] as List?)?.cast<String>() ?? const [];
    final taken = [
      for (final u in _units)
        if (ids.contains(u['id']) && u['sale'] != 'available') u,
    ];
    if (taken.isNotEmpty) {
      return DemoResponse(409, {
        'success': false,
        'message': 'Cây vừa được giữ cho đơn khác.',
      });
    }
    _orderSeq++;
    final id = 'dh-$_orderSeq';
    for (final u in _units) {
      if (ids.contains(u['id'])) {
        u['sale'] = 'reserved';
        u['order_id'] = id;
      }
    }
    return created({
      'id': id,
      'code': 'DH-2026-0$_orderSeq',
      'price_warnings': const <Object>[],
    });
  });
  r.get('/orders/{id}/units/{uid}/removal', (req) {
    final u = _units.where((x) => x['id'] == req.params['uid']).firstOrNull;
    if (u == null) return notFound();
    return ok(_removal(u));
  });
  r.delete('/orders/{id}/units/{uid}', (req) {
    final u = _units.where((x) => x['id'] == req.params['uid']).firstOrNull;
    if (u == null) return notFound();
    final removal = _removal(u);
    u['sale'] = 'available';
    u['order_id'] = null;
    return DemoResponse(200, {
      'success': true,
      'data': const <String, Object>{},
      'meta': removal,
    });
  });

  // Tân trang đàn điện từ trang cây.
  r.post('/tasks/ep/from-units', (req) {
    final ids = (req.json['unit_ids'] as List?)?.cast<String>() ?? const [];
    var made = 0;
    final skipped = <String>[];
    for (final u in _units) {
      if (!ids.contains(u['id'])) continue;
      if (u['work'] != null) {
        skipped.add('${u['id']}');
        continue;
      }
      u['work'] = {
        'task_id': 't-${u['id']}',
        'title': 'Tân trang ${u['model']}',
        'state': 'todo',
        'done': 0,
        'total': 4,
        'issue': null,
        'ep': {'done': false, 'mark': null},
      };
      made++;
    }
    return DemoResponse(201, {
      'success': true,
      'data': const <Object>[],
      'meta': {
        'created': made,
        'skipped': skipped,
        'not_electric': const <String>[],
      },
    });
  });
  r.post('/tasks/{id}/ep/reopen', (req) {
    for (final u in _units) {
      final w = u['work'];
      if (w is Map && w['task_id'] == req.params['id']) {
        w['state'] = 'todo';
        w['ep'] = {'done': false, 'mark': null};
      }
    }
    return ok(const <String, Object>{});
  });
  // Việc lẻ: demo không có kế hoạch hệ thống — việc tạo không thuộc bảng.
  r.get('/tasks/loose/project', (_) => ok({'id': ''}));

  // ---------------- KHO-3: Hàng mới ----------------
  r.get('/kho/items', (req) {
    final kind = req.q('kind_id');
    final wh = req.q('warehouse_id');
    return ok([
      for (final i in _items)
        if (kind == null || i['kind_id'] == kind)
          if (wh == null)
            _itemOut(i)
          else
            _itemOut({
              ...i,
              'stock': [
                for (final r
                    in (i['stock'] as List).cast<Map<String, dynamic>>())
                  if (r['warehouse_id'] == wh) r,
              ],
            }),
    ]);
  });
  r.get('/kho/items-ledger', (req) {
    final rows = [
      for (final e in _itemLedger.entries)
        for (final r in e.value)
          {
            ...r,
            'name': switch (_items.where((i) => i['id'] == e.key).firstOrNull) {
              final i? => _itemName(i),
              null => null,
            },
          },
    ]..sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
    final limit = int.tryParse(req.q('limit') ?? '') ?? 10;
    return ok(rows.take(limit).toList());
  });
  r.get('/kho/items/{id}', (req) {
    final i = _items.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (i == null) return notFound();
    return ok({..._itemOut(i), 'ledger': _itemLedger[i['id']] ?? const []});
  });
  r.put('/kho/items/{id}/retail-qty', (req) {
    final i = _items.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (i == null) return notFound();
    final n = req.json['retail_qty'];
    final qty = _itemOut(i)['qty'] as int;
    if (n is! int || n < 0) {
      return _fieldError('retail_qty', 'Số chiếc không hợp lệ.');
    }
    if (n > qty) {
      return _fieldError('retail_qty', 'Tối đa $qty chiếc (số đang tồn).');
    }
    final stock = (i['stock'] as List).cast<Map<String, dynamic>>();
    var left = n;
    for (final r in stock) {
      final take = left < (r['qty'] as int) ? left : r['qty'] as int;
      r['retail_qty'] = take;
      left -= take;
    }
    return ok(_itemOut(i));
  });
  r.put('/kho/items/{id}', (req) {
    final i = _items.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (i == null) return notFound();
    final b = req.json;
    final model = '${b['model'] ?? i['model']}'.trim();
    if (model.isEmpty) return _fieldError('model', 'Nhập model / tên hàng.');
    final key = _demoKey([
      b['brand'] ?? i['brand'],
      model,
      b['color'] ?? i['color'],
    ]);
    final dup = _items.any(
      (x) => x != i && _demoKey([x['brand'], x['model'], x['color']]) == key,
    );
    if (dup) return _fieldError('model', 'Model này đã có trong Hàng mới.');
    for (final k in const [
      'kind_id',
      'brand',
      'model',
      'color',
      'ws',
      'rt',
      'photo',
      'note',
    ]) {
      if (b.containsKey(k)) {
        i[k] = b[k] ?? (k == 'brand' || k == 'color' ? '' : null);
      }
    }
    return ok(_itemOut(i));
  });
  r.delete('/kho/items/{id}', (req) {
    final i = _items.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (i == null) return notFound();
    final o = _itemOut(i);
    if ((o['qty'] as int) > 0 || (o['held'] as int) > 0) {
      return _fieldError(
        'id',
        'Mã hàng còn tồn hoặc đang giữ cho đơn, không xoá được.',
      );
    }
    _items.remove(i);
    return ok({'deleted': true});
  });
  // Nhập hàng mới (`POST /kho/new-goods`): mã có sẵn hoặc mã mới, Kho chính.
  r.post('/kho/new-goods', (req) {
    final lines = (req.json['lines'] as List?)?.cast<Map<String, dynamic>>();
    if (lines == null || lines.isEmpty) {
      return _fieldError('lines', 'Chưa có dòng hàng nào.');
    }
    final l = lines.first;
    final price = l['price'];
    final qty = l['qty'];
    if (price is! int || price < 1) {
      return _fieldError('lines.0.price', 'Đơn giá nhập phải từ 1đ.');
    }
    if (qty is! int || qty < 1) {
      return _fieldError('lines.0.qty', 'Số lượng phải từ 1.');
    }
    Map<String, dynamic>? item;
    if (l['item_id'] case final String id) {
      item = _items.where((x) => x['id'] == id).firstOrNull;
      if (item == null) {
        return _fieldError('lines.0.item_id', 'Không tìm thấy.');
      }
    } else {
      final n = (l['item'] as Map?)?.cast<String, dynamic>() ?? const {};
      final model = '${n['model'] ?? ''}'.trim();
      if (model.isEmpty) return _fieldError('model', 'Nhập model.');
      final key = _demoKey([n['brand'], model, n['color']]);
      if (_items.any(
        (x) => _demoKey([x['brand'], x['model'], x['color']]) == key,
      )) {
        return _fieldError('model', 'Model này đã có trong Hàng mới.');
      }
      _itemSeq++;
      item = {
        'id': 'it-new-$_itemSeq',
        'code': 'N-${_itemSeq.toString().padLeft(4, '0')}',
        'kind_id': n['kind_id'] ?? 'k-acc',
        'brand': n['brand'] ?? '',
        'model': model,
        'color': n['color'] ?? '',
        'ws': n['ws'],
        'rt': n['rt'],
        'avg_cost': price,
        'stock': <Map<String, dynamic>>[],
        'held_orders': <String>[],
        'incoming': 0,
        'incoming_lots': <String>[],
        'photo': null,
      };
      _items.add(item);
    }
    final stock = (item['stock'] as List).cast<Map<String, dynamic>>();
    final main = stock.where((r) => r['warehouse_id'] == 'w-main').firstOrNull;
    final before = _itemOut(item)['qty'] as int;
    final avg = (item['avg_cost'] as int?) ?? 0;
    item['avg_cost'] = before + qty == 0
        ? price
        : ((before * avg + qty * price) / (before + qty)).round();
    if (main == null) {
      stock.add({
        'warehouse_id': 'w-main',
        'qty': qty,
        'held': 0,
        'retail_qty': 0,
      });
    } else {
      main['qty'] = (main['qty'] as int) + qty;
    }
    _nkSeq++;
    final code = 'NK-${_nkSeq.toString().padLeft(4, '0')}';
    final date = '${req.json['date'] ?? '2026-12-07'}';
    (_itemLedger[item['id'] as String] ??= []).add(
      _lrow(
        item['id'] as String,
        'nk-$_nkSeq',
        'NK',
        code,
        date,
        'w-main',
        qty,
        0,
        price: price,
      ),
    );
    return created({'id': 'nk-$_nkSeq', 'type': 'NK', 'code': code});
  });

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

/// Thẻ kho của một mã hàng mới demo (`/kho/reports/card?item_id=`): đầu kỳ
/// = dòng trước `from`; mọi kho thì hai vế chuyển kho thành một dòng xám.
DemoResponse _itemCard(String itemId, DemoRequest req) {
  final i = _items.where((x) => x['id'] == itemId).firstOrNull;
  if (i == null) return notFound();
  final from = req.q('from') ?? '2000-01-01';
  final wh = req.q('warehouse_id');
  final avg = (i['avg_cost'] as int?) ?? 0;
  final all = [
    for (final r in _itemLedger[itemId] ?? const <Map<String, dynamic>>[])
      if (wh == null || r['warehouse_id'] == wh) r,
  ]..sort((a, b) => '${a['at']}'.compareTo('${b['at']}'));
  var qty = 0;
  for (final r in all) {
    if ('${r['date']}'.compareTo(from) >= 0) break;
    qty += (r['qty_in'] as int) - (r['qty_out'] as int);
  }
  final opening = qty;
  var inQty = 0, outQty = 0;
  final rows = <Map<String, dynamic>>[];
  final seen = <String>{};
  for (final r in all) {
    if ('${r['date']}'.compareTo(from) < 0) continue;
    final transfer = '${r['kind']}'.startsWith('transfer');
    if (transfer && wh == null) {
      if (!seen.add('${r['doc_id']}')) continue;
      rows.add({
        'date': r['date'],
        'doc_id': r['doc_id'],
        'doc_type': 'CK',
        'doc_label': 'Chuyển kho',
        'doc_code': r['doc_code'],
        'kind': 'transfer',
        'muted': true,
        'qty_in': 0,
        'qty_out': 0,
        'value': 0,
        'from_warehouse_ids': ['w-main'],
        'to_warehouse_ids': ['w-q7'],
        'balance': {'qty': qty, 'value': qty * avg},
        'note': const <String, Object?>{},
      });
      continue;
    }
    final d = (r['qty_in'] as int) - (r['qty_out'] as int);
    qty += d;
    if (d > 0) inQty += d;
    if (d < 0) outQty -= d;
    rows.add({
      'date': r['date'],
      'doc_id': r['doc_id'],
      'doc_type': r['doc_type'],
      'doc_label': r['doc_type'] == 'NK' ? 'Nhập hàng mới' : 'Xuất bán',
      'doc_code': r['doc_code'],
      'kind': d >= 0 ? 'inbound' : 'outbound',
      'warehouse_id': r['warehouse_id'],
      'qty_in': r['qty_in'],
      'qty_out': r['qty_out'],
      'value': (r['value_in'] as int) - (r['value_out'] as int),
      'balance': {'qty': qty, 'value': qty * avg},
      'note': r['doc_type'] == 'XK'
          ? const {'order_code': 'DH-2026-0139'}
          : const <String, Object?>{},
    });
  }
  return ok({
    'subject': {'type': 'item', 'id': itemId, 'label': _itemName(i)},
    'opening': {'qty': opening, 'value': opening * avg},
    'rows': rows,
    'totals': {
      'in': {'qty': inQty, 'value': inQty * avg},
      'out': {'qty': outQty, 'value': outQty * avg},
    },
    'closing': {'qty': qty, 'value': qty * avg},
    'truncated': false,
  });
}

// ---------------- KHO-3: Danh mục hàng ----------------

/// Loại hàng đủ trường (`/kho/kinds`): cùng id với `/kho/meta` của demo
/// Nhập khẩu, thêm loại cha "Piano cơ".
final _kindsFull = <Map<String, dynamic>>[
  {
    'id': 'k-pc',
    'name': 'Piano cơ',
    'tracking': 'unit',
    'refurb_tpl': 'acoustic',
    'aged_days': 90,
    'warranty_months': null,
    'parent_id': null,
  },
  {
    'id': 'k-up',
    'name': 'Piano Upright cũ',
    'tracking': 'unit',
    'refurb_tpl': 'acoustic',
    'aged_days': 180,
    'warranty_months': 12,
    'parent_id': 'k-pc',
  },
  {
    'id': 'k-grand',
    'name': 'Grand mới',
    'tracking': 'unit',
    'refurb_tpl': 'acoustic',
    'aged_days': null,
    'warranty_months': null,
    'parent_id': 'k-pc',
  },
  {
    'id': 'k-ep',
    'name': 'Piano điện cũ',
    'tracking': 'unit',
    'refurb_tpl': 'electric',
    'aged_days': 90,
    'warranty_months': 6,
    'parent_id': null,
  },
  {
    'id': 'k-new',
    'name': 'Piano điện mới',
    'tracking': 'qty',
    'refurb_tpl': 'none',
    'aged_days': null,
    'warranty_months': 12,
    'parent_id': null,
  },
  {
    'id': 'k-acc',
    'name': 'Phụ kiện',
    'tracking': 'qty',
    'refurb_tpl': 'none',
    'aged_days': null,
    'warranty_months': null,
    'parent_id': null,
  },
];

final _catalog = <Map<String, dynamic>>[
  {
    'id': 'cat-1',
    'kind_id': 'k-up',
    'brand': 'YAMAHA',
    'model': 'U3H',
    'name': 'YAMAHA U3H',
    'size': '131',
    'keys': 88,
    'pedal': '3',
    'ws': 33000000,
    'rt': 35500000,
    'floor': 32000000,
    'refurb_tpl': null,
    'desc': 'Đàn Nhật nội địa, máy cơ zin',
    'note': null,
    'photo': null,
  },
  {
    'id': 'cat-2',
    'kind_id': 'k-up',
    'brand': 'KAWAI',
    'model': 'KS-2F',
    'name': 'KAWAI KS-2F',
    'size': '128',
    'keys': 88,
    'pedal': '3',
    'ws': 21000000,
    'rt': 24900000,
    'floor': null,
    'refurb_tpl': null,
    'desc': null,
    'note': null,
    'photo': null,
  },
  {
    'id': 'cat-3',
    'kind_id': 'k-up',
    'brand': 'YAMAHA',
    'model': 'U1H',
    'name': 'YAMAHA U1H',
    'size': '121',
    'keys': 88,
    'pedal': '3',
    'ws': 26500000,
    'rt': 28900000,
    'floor': 25000000,
    'refurb_tpl': null,
    'desc': null,
    'note': null,
    'photo': null,
  },
  {
    'id': 'cat-4',
    'kind_id': 'k-up',
    'brand': 'KAWAI',
    'model': 'K-300',
    'name': 'KAWAI K-300',
    'size': '122',
    'keys': 88,
    'pedal': '3',
    'ws': 48500000,
    'rt': 52000000,
    'floor': 46000000,
    'refurb_tpl': null,
    'desc': null,
    'note': null,
    'photo': null,
  },
  {
    'id': 'cat-5',
    'kind_id': 'k-acc',
    'brand': 'YAMAHA',
    'model': 'Ghế piano BC-1',
    'name': 'Ghế piano Yamaha',
    'size': null,
    'keys': null,
    'pedal': null,
    'ws': 1200000,
    'rt': 1500000,
    'floor': null,
    'refurb_tpl': 'none',
    'desc': null,
    'note': null,
    'photo': null,
  },
];
var _catSeq = 5;
var _kindSeq = 0;

Map<String, int> _modelStock() {
  final out = <String, int>{};
  for (final u in _units) {
    if (!_inStock(u)) continue;
    final k = _demoKey([u['brand'], u['model']]);
    out[k] = (out[k] ?? 0) + 1;
  }
  return out;
}

DemoResponse? _catalogInvalid(Map<String, dynamic> b, {String? selfId}) {
  final model = '${b['model'] ?? ''}'.trim();
  if (model.isEmpty) return _fieldError('model', 'Nhập mã hàng.');
  if (!_kindsFull.any((k) => k['id'] == b['kind_id'])) {
    return _fieldError('kind_id', 'Chọn loại hàng.');
  }
  final key = _demoKey([b['brand'], model]);
  final dup = _catalog.any(
    (c) => c['id'] != selfId && _demoKey([c['brand'], c['model']]) == key,
  );
  if (dup) {
    return _fieldError(
      'model',
      'Mã ${'${b['brand'] ?? ''} $model'.trim()} đã có trong danh mục.',
    );
  }
  return null;
}

Map<String, dynamic> _catalogAttrs(Map<String, dynamic> b) {
  final brand = '${b['brand'] ?? ''}'.trim();
  final model = '${b['model']}'.trim();
  final name = '${b['name'] ?? ''}'.trim();
  return {
    for (final k in const [
      'kind_id',
      'size',
      'keys',
      'pedal',
      'ws',
      'rt',
      'floor',
      'refurb_tpl',
      'desc',
      'note',
      'photo',
    ])
      k: b[k],
    'brand': brand,
    'model': model,
    'name': name.isEmpty ? '$brand $model'.trim() : name,
  };
}

/// Danh mục hàng (KHO-3): đăng ký TRƯỚC demo Nhập khẩu để `GET /kho/catalog`
/// đọc bảng có thể sửa ở đây.
void registerKhoCatalogDemo(DemoRoutes r) {
  r.get('/kho/kinds', (_) => ok(_kindsFull));
  r.get('/kho/kinds/{id}/usage', (req) {
    final id = req.params['id'];
    final children = _kindsFull.where((k) => k['parent_id'] == id).length;
    final catalog = _catalog.where((c) => c['kind_id'] == id).length;
    final units = _units.where((u) => u['kind_id'] == id).length;
    final items = _items.where((i) => i['kind_id'] == id).length;
    return ok({
      'catalog': catalog,
      'units': units,
      'items': items,
      'lots': units > 0 ? 1 : 0,
      'children': children,
      'deletable': children == 0 && catalog == 0 && units == 0 && items == 0,
    });
  });
  DemoResponse? kindInvalid(Map<String, dynamic> b, String? selfId) {
    final name = '${b['name'] ?? ''}'.trim();
    if (name.isEmpty) return _fieldError('name', 'Nhập tên loại.');
    final taken = _kindsFull.any(
      (k) =>
          k['id'] != selfId &&
          '${k['name']}'.toLowerCase() == name.toLowerCase(),
    );
    if (taken) return _fieldError('name', 'Tên loại hàng đã có.');
    final aged = b['aged_days'];
    if (aged is int && (aged < 1 || aged > 3650)) {
      return _fieldError('aged_days', 'Số ngày tồn lâu từ 1 đến 3650.');
    }
    return null;
  }

  Map<String, dynamic> kindAttrs(Map<String, dynamic> b) {
    final qty = b['tracking'] == 'qty';
    return {
      'name': '${b['name']}'.trim(),
      'parent_id': b['parent_id'],
      'tracking': qty ? 'qty' : 'unit',
      'refurb_tpl': qty ? 'none' : (b['refurb_tpl'] ?? 'acoustic'),
      'warranty_months': b['warranty_months'],
      'aged_days': qty ? null : b['aged_days'],
    };
  }

  r.post('/kho/kinds', (req) {
    if (kindInvalid(req.json, null) case final e?) return e;
    _kindSeq++;
    final k = {'id': 'k-demo-$_kindSeq', ...kindAttrs(req.json)};
    _kindsFull.add(k);
    return created(k);
  });
  r.put('/kho/kinds/{id}', (req) {
    final k = _kindsFull.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (k == null) return notFound();
    if (kindInvalid(req.json, k['id'] as String) case final e?) return e;
    k.addAll(kindAttrs(req.json));
    return ok(k);
  });
  r.delete('/kho/kinds/{id}', (req) {
    final id = req.params['id'];
    final used =
        _kindsFull.any((k) => k['parent_id'] == id) ||
        _catalog.any((c) => c['kind_id'] == id) ||
        _units.any((u) => u['kind_id'] == id) ||
        _items.any((i) => i['kind_id'] == id);
    if (used) {
      return _fieldError('id', 'Loại hàng đang được dùng nên không xoá được.');
    }
    _kindsFull.removeWhere((k) => k['id'] == id);
    return ok({'deleted': true});
  });
  r.get('/kho/catalog', (_) => ok(_catalog));
  r.post('/kho/catalog', (req) {
    if (_catalogInvalid(req.json) case final e?) return e;
    _catSeq++;
    final c = {'id': 'cat-$_catSeq', ..._catalogAttrs(req.json)};
    _catalog.add(c);
    return created(c);
  });
  r.put('/kho/catalog/{id}', (req) {
    final c = _catalog.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (c == null) return notFound();
    final merged = {...c, ...req.json};
    if (_catalogInvalid(merged, selfId: c['id'] as String) case final e?) {
      return e;
    }
    c.addAll(_catalogAttrs(merged));
    return ok(c);
  });
  r.delete('/kho/catalog/{id}', (req) {
    _catalog.removeWhere((c) => c['id'] == req.params['id']);
    return ok({'deleted': true});
  });
  r.get('/kho/stats', (_) {
    final kinds = <String, Map<String, int>>{};
    for (final u in _units.where(_inStock)) {
      final k = kinds[u['kind_id'] as String] ??= {'units': 0, 'items': 0};
      k['units'] = k['units']! + 1;
    }
    return ok({
      'warehouses': const <String, Object>{},
      'kinds': kinds,
      'models': _modelStock(),
      'refurb': {
        for (final u in _units.where(_inStock))
          if ((u['work'] as Map?)?['state'] case 'todo' || 'doing')
            _demoKey([u['brand'], u['model']]): 1,
      },
    });
  });
  List<Map<String, dynamic>> candidates() {
    final have = {
      for (final c in _catalog) _demoKey([c['brand'], c['model']]),
    };
    final out = <String, Map<String, dynamic>>{};
    for (final u in _units.where(_inStock)) {
      final key = _demoKey([u['brand'], u['model']]);
      if (have.contains(key)) continue;
      final c = out[key];
      if (c != null) {
        c['units'] = (c['units'] as int) + 1;
        continue;
      }
      out[key] = {
        'key': key,
        'brand': u['brand'],
        'model': u['model'],
        'kind_id': u['kind_id'],
        'size': u['size'],
        'pedal': u['pedal'],
        'ws': u['ws'],
        'rt': u['rt'],
        'units': 1,
      };
    }
    return out.values.toList();
  }

  r.get('/kho/catalog-pull', (_) => ok(candidates()));
  r.post('/kho/catalog-pull', (req) {
    final keys = (req.json['keys'] as List?)?.cast<String>();
    var n = 0;
    for (final c in candidates()) {
      if (keys != null && !keys.contains(c['key'])) continue;
      _catSeq++;
      _catalog.add({'id': 'cat-$_catSeq', ..._catalogAttrs(c)});
      n++;
    }
    return ok({'created': n});
  });
}
