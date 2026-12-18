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
  // Đa ngành Đợt 4: chỉ khoá chung (số đơn vị nhỏ của `fx_currency`).
  'fx': yen,
  'invoice_fx': invoiceYen,
  'fx_currency': yen != null || invoiceYen != null ? 'JPY' : null,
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

/// Tóm tắt một cây cho việc (`unit` của `GET /tasks/{id}` khi việc gắn cây,
/// như `UnitLookupPort::summaries` bên API) — demo Công việc dùng khi gắn cây
/// (`PUT /tasks/{id}/subject`). null = không có cây.
Map<String, dynamic>? demoKhoUnitSummary(String id) {
  final u = _units.where((x) => x['id'] == id).firstOrNull;
  if (u == null) return null;
  return {
    'id': u['id'],
    'maker': u['brand'],
    'model': u['model'],
    'serial': u['serial'],
    'lot_code': u['lot_text'],
    'place': 'in_stock',
    'sale': u['sale'],
  };
}

/// Đàn điện (VIEC-3) vừa tạo việc cho cây [unitId] của Kho: dòng Tân trang
/// của cây hiện "đang làm" như lượt `from-units` của Kho trước đây.
void demoKhoEpStarted(String unitId, String taskId) {
  final u = _units.where((x) => x['id'] == unitId).firstOrNull;
  if (u == null || u['work'] != null) return;
  u['work'] = {
    'task_id': taskId,
    'title': 'Tân trang ${u['model']}',
    'state': 'todo',
    'done': 0,
    'total': 4,
    'issue': null,
    'ep': {'done': false, 'mark': null},
  };
}

/// Đàn điện mở lại việc [taskId]: dòng Tân trang của cây về "chờ làm".
void demoKhoEpReopened(String taskId) {
  for (final u in _units) {
    final w = u['work'];
    if (w is Map && w['task_id'] == taskId) {
      w['state'] = 'todo';
      w['ep'] = {'done': false, 'mark': null};
    }
  }
}

/// Cây hoặc hàng mới của một dòng giỏ, dạng `DemoGoods` (`order_draft_demo`).
Map<String, dynamic>? demoKhoGoods(
  Map<String, dynamic> line, {
  bool dealer = false,
}) {
  final unit = _units.where((u) => u['id'] == line['unit_id']).firstOrNull;
  if (unit != null) {
    return {
      'kind': 'unit',
      'state': switch (unit['sale']) {
        'available' =>
          dealer && unit['retail_only'] == true ? 'retail_only' : 'ok',
        'reserved' => 'held',
        _ => 'sold',
      },
      'name': '${unit['brand']} ${unit['model']}',
      'serial': unit['serial'],
      'ws': unit['ws'],
      'rt': unit['rt'],
      'cost': unit['cost'],
      'floor': (((unit['ws'] as int?) ?? 0) * 95 / 100000).round() * 1000,
      'category': unit['kind_id'] == 'k-ep' ? 'Đàn điện' : 'Upright',
      'refurb_tpl': unit['refurb_tpl'],
    };
  }
  final raw = _items.where((i) => i['id'] == line['item_id']).firstOrNull;
  if (raw == null) return null;
  final item = _itemOut(raw);
  final free = item['available'] as int;
  final kept = free - (item['retail_qty'] as int);
  final room = dealer ? (kept < 0 ? 0 : kept) : free;
  final want = line['qty'] as int? ?? 1;
  return {
    'kind': 'item',
    'state': room >= want ? 'ok' : (free >= want ? 'retail_only' : 'short'),
    'available': room,
    'name': _itemName(raw),
    'ws': item['ws'],
    'rt': item['rt'],
    'cost': item['avg_cost'],
  };
}

/// Các dòng của [order] vừa tạo từ giỏ: cây và hàng mới sang đang giữ.
void demoKhoHold(Map<String, dynamic> order, List<Map<String, dynamic>> lines) {
  for (final l in lines) {
    for (final u in _units.where((u) => u['id'] == l['unit_id'])) {
      u['sale'] = 'reserved';
      u['order_id'] = order['id'];
    }
    for (final i in _items.where((i) => i['id'] == l['item_id'])) {
      final stock = (i['stock'] as List).cast<Map<String, dynamic>>();
      var rest = l['qty'] as int? ?? 1;
      for (final r in stock) {
        final free = (r['qty'] as int) - (r['held'] as int);
        final take = free < rest ? free : rest;
        if (take <= 0) continue;
        r['held'] = (r['held'] as int) + take;
        rest -= take;
      }
      (i['held_orders'] as List).add(order['id']);
    }
  }
}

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
    'attrs': _attrsView(i, const ['color']),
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
  // "Thêm nhiều cây" của tấm Bán (`serials=a,b`): khớp serial bỏ khoảng trắng.
  final serials = req.q('serials');
  if (serials != null &&
      !serials
          .split(',')
          .map((s) => s.replaceAll(' ', '').toUpperCase())
          .contains('${u['serial'] ?? ''}'.replaceAll(' ', '').toUpperCase())) {
    return false;
  }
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
  'invYen' => u['invoice_fx'],
  'yen' => u['fx'],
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
  // Giá sàn demo: vốn + 15%, tròn 100.000 (API: `floor` của cây).
  if (u['cost'] case final int c) 'floor': (c * 1.15 / 100000).round() * 100000,
  ...u,
  'supplier_id': _lotSupplier[u['lot_id']],
  'attrs': _attrsView(u, const ['color', 'size', 'pedal']),
};

/// `attrs` trả client như API (`ItemAttrs::view`, Đợt 3c §2): thuộc tính cũ
/// [roots] phản chiếu trường gốc, cộng khoá mới đã lưu; bỏ giá trị rỗng.
Map<String, Object?> _attrsView(Map<String, dynamic> row, List<String> roots) {
  bool has(Object? v) => v != null && '$v'.trim().isNotEmpty;
  return {
    for (final k in roots)
      if (has(row[k])) k: row[k],
    if (row['attrs'] case final Map stored)
      for (final MapEntry(:key, :value) in stored.entries)
        if (has(value) && !roots.contains(key)) key as String: value,
  };
}

/// Ghi `attrs` của thân (vá từng khoá, null = xoá) như API (§3): thuộc tính
/// cũ [roots] vào trường gốc, khoá mới vào `attrs` đã lưu.
void _attrsWrite(Map<String, dynamic> row, Object? sent, List<String> roots) {
  if (sent is! Map) return;
  final stored = {...?(row['attrs'] as Map?)?.cast<String, Object?>()};
  for (final MapEntry(:key, :value) in sent.entries) {
    if (roots.contains(key)) {
      row[key as String] = value;
    } else if (value == null) {
      stored.remove(key);
    } else {
      stored[key as String] = value;
    }
  }
  row['attrs'] = stored;
}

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
/// `registerImportDemo`): tài khoản nhận cọc của đơn.
void registerKhoOrderDemo(DemoRoutes r) {
  r.get(
    '/orders/money-accounts',
    (_) => ok([
      {'id': 'ma-vcb', 'name': 'Vietcombank', 'kind': 'bank'},
      {'id': 'ma-cash', 'name': 'Tiền mặt', 'kind': 'cash'},
    ]),
  );
  // KHO-6: đơn của Hàng đã giao / Khách trả (mã + khách) — đường riêng từng
  // đơn, đơn khác rơi xuống `/orders/{id}` của Nhập khẩu.
  for (final e in _demoOrders.entries) {
    r.get('/orders/${e.key}', (_) => ok(e.value));
  }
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
    final u = _unitById(req.params['id']);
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
      'fx',
      'invoice_fx',
      'cost',
    ]) {
      if (body.containsKey(f)) u[f] = body[f];
    }
    _attrsWrite(u, body['attrs'], const ['color', 'size', 'pedal']);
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

  // Thêm hàng vào đơn đang mở (`POST /orders/from-units` kèm `order_id`): cây
  // sang đang giữ. Tạo đơn mới đi qua giỏ (`order_draft_demo`).
  r.post('/orders/from-units', (req) {
    final body = req.json;
    final ids = (body['unit_ids'] as List?)?.cast<String>() ?? const [];
    final id = body['order_id'] as String?;
    if (id == null) return _fieldError('order_id', 'Chọn đơn.');
    final picked = [
      for (final u in _units)
        if (ids.contains(u['id'])) u,
    ];
    if (picked.any((u) => u['sale'] != 'available')) {
      return DemoResponse(409, {
        'success': false,
        'message': 'Cây vừa được giữ cho đơn khác.',
      });
    }
    for (final u in picked) {
      u['sale'] = 'reserved';
      u['order_id'] = id;
    }
    return created({
      'id': id,
      'status': 'processing',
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

  // Tân trang đàn điện (`/tasks/ep/from-units`, `/tasks/{id}/ep/reopen`):
  // chuyển sang `ep_demo.dart` (VIEC-3) — Kho nhận lại cờ "đang tân trang"
  // qua [demoKhoEpStarted] / [demoKhoEpReopened].
  // Việc lẻ: kế hoạch hệ thống `/tasks/loose/project` nay ở work_demo
  // (VIEC-4) — việc tạo từ trang cây vào đúng bảng Việc lẻ.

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

  r.post('/kho/transfers', _transfer);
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
    'tone': 1,
    'import_default': false,
  },
  {
    'id': 'k-up',
    'name': 'Piano Upright cũ',
    'tracking': 'unit',
    'refurb_tpl': 'acoustic',
    'aged_days': 180,
    'warranty_months': 12,
    'parent_id': 'k-pc',
    'tone': null,
    'import_default': true,
  },
  {
    'id': 'k-grand',
    'name': 'Grand mới',
    'tracking': 'unit',
    'refurb_tpl': 'acoustic',
    'aged_days': null,
    'warranty_months': null,
    'parent_id': 'k-pc',
    'tone': null,
    'import_default': false,
  },
  {
    'id': 'k-ep',
    'name': 'Piano điện cũ',
    'tracking': 'unit',
    'refurb_tpl': 'electric',
    'aged_days': 90,
    'warranty_months': 6,
    'parent_id': null,
    'tone': null,
    'import_default': false,
  },
  {
    'id': 'k-new',
    'name': 'Piano điện mới',
    'tracking': 'qty',
    'refurb_tpl': 'none',
    'aged_days': null,
    'warranty_months': 12,
    'parent_id': null,
    'tone': null,
    'import_default': false,
  },
  {
    'id': 'k-acc',
    'name': 'Phụ kiện',
    'tracking': 'qty',
    'refurb_tpl': 'none',
    'aged_days': null,
    'warranty_months': null,
    'parent_id': null,
    'tone': null,
    'import_default': false,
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

/// Bộ thuộc tính gói piano (`industry_packs.php` → `kind_attrs.piano`, Đợt 3c).
const _packAttrs = <Map<String, dynamic>>[
  {
    'key': 'color',
    'label': 'Màu sắc',
    'type': 'text',
    'filterable': true,
    'sortable': true,
    'identity': true,
    'on': ['unit', 'item'],
  },
  {
    'key': 'size',
    'label': 'Size',
    'type': 'text',
    'filterable': true,
    'sortable': true,
    'identity': false,
    'on': ['unit', 'catalog'],
  },
  {
    'key': 'pedal',
    'label': 'Số pedal',
    'type': 'text',
    'filterable': true,
    'sortable': true,
    'identity': false,
    'on': ['unit', 'catalog'],
    'default': '3',
  },
  {
    'key': 'keys',
    'label': 'Số phím',
    'type': 'number',
    'filterable': false,
    'sortable': false,
    'identity': false,
    'on': ['catalog'],
  },
];

/// Loại hàng như API trả (§1 `05-THUOC-TINH.md`): bộ hiệu lực `attrs` (riêng
/// → loại cha gần nhất có bộ riêng → gói) + `attrs_source`. Bộ riêng lưu ở
/// `own_attrs` (không trả).
Map<String, dynamic> _kindOut(Map<String, dynamic> k) {
  List<dynamic>? attrs;
  String source = 'pack';
  if (k['own_attrs'] is List) {
    attrs = k['own_attrs'] as List;
    source = 'own';
  } else {
    var p = k['parent_id'];
    final seen = <Object?>{};
    while (p != null && seen.add(p)) {
      final parent = _kindsFull.where((x) => x['id'] == p).firstOrNull;
      if (parent == null) break;
      source = 'parent';
      if (parent['own_attrs'] is List) {
        attrs = parent['own_attrs'] as List;
        break;
      }
      p = parent['parent_id'];
    }
  }
  return {
    for (final e in k.entries)
      if (e.key != 'own_attrs') e.key: e.value,
    'attrs': attrs ?? _packAttrs,
    'attrs_source': source,
  };
}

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
  b = {...b};
  _attrsWrite(b, b['attrs'], const ['size', 'keys', 'pedal']);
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
    'attrs': b['attrs'],
  };
}

/// Mã hàng trả client: `attrs` phản chiếu `size` · `keys` · `pedal` (§2).
Map<String, dynamic> _catalogOut(Map<String, dynamic> c) => {
  ...c,
  'attrs': _attrsView(c, const ['size', 'keys', 'pedal']),
};

/// Danh mục hàng (KHO-3): đăng ký TRƯỚC demo Nhập khẩu để `GET /kho/catalog`
/// đọc bảng có thể sửa ở đây.
void registerKhoCatalogDemo(DemoRoutes r) {
  r.get('/kho/kinds', (_) => ok([for (final k in _kindsFull) _kindOut(k)]));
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

  /// Đợt 2a / 3c: `tone`, `import_default` (một loại mỗi công ty, chỉ loại
  /// theo cây), `attrs` (mảng = khai riêng, null = kế thừa) — chỉ khi gửi.
  void kindExtras(Map<String, dynamic> k, Map<String, dynamic> b) {
    if (b.containsKey('tone')) k['tone'] = b['tone'];
    if (b.containsKey('attrs')) k['own_attrs'] = b['attrs'];
    if (k['tracking'] == 'qty') {
      k['import_default'] = false;
    } else if (b['import_default'] == true) {
      for (final x in _kindsFull) {
        x['import_default'] = false;
      }
      k['import_default'] = true;
    } else if (b['import_default'] == false) {
      k['import_default'] = false;
    }
  }

  r.post('/kho/kinds', (req) {
    if (kindInvalid(req.json, null) case final e?) return e;
    _kindSeq++;
    final k = <String, dynamic>{
      'id': 'k-demo-$_kindSeq',
      'tone': null,
      'import_default': false,
      ...kindAttrs(req.json),
    };
    _kindsFull.add(k);
    kindExtras(k, req.json);
    return created(_kindOut(k));
  });
  r.put('/kho/kinds/{id}', (req) {
    final k = _kindsFull.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (k == null) return notFound();
    if (kindInvalid(req.json, k['id'] as String) case final e?) return e;
    k.addAll(kindAttrs(req.json));
    kindExtras(k, req.json);
    return ok(_kindOut(k));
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
  r.get('/kho/catalog', (_) => ok([for (final c in _catalog) _catalogOut(c)]));
  r.post('/kho/catalog', (req) {
    if (_catalogInvalid(req.json) case final e?) return e;
    _catSeq++;
    final c = {'id': 'cat-$_catSeq', ..._catalogAttrs(req.json)};
    _catalog.add(c);
    return created(_catalogOut(c));
  });
  r.put('/kho/catalog/{id}', (req) {
    final c = _catalog.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (c == null) return notFound();
    final merged = {...c, ...req.json};
    if (_catalogInvalid(merged, selfId: c['id'] as String) case final e?) {
      return e;
    }
    c.addAll(_catalogAttrs(merged));
    return ok(_catalogOut(c));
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
      'warehouses': _whStats(),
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

// ---------------- KHO-4: Nhập hàng ----------------

/// Sổ Nhập kho của demo (`/kho/docs?type=LO,PM,NL,NK,TH`) — tháng 12 + 11,
/// khớp artifact kho-in / kho-purchases (07/12/2026).
final _inDocs = <Map<String, dynamic>>[
  {
    'id': 'lo-43',
    'type': 'LO',
    'code': 'LO-0043',
    'date': '2026-12-06',
    'status': 'posted',
    'warehouse_id': 'w-main',
    'lines': [
      for (var i = 0; i < 24; i++)
        {
          'unit_id': null,
          'name': 'Piano lô NK43819',
          'serial': '',
          'cost': 12500000,
        },
    ],
    'qty_lines': const <Object>[],
    'ref': {'lot_id': 'nk-63', 'lot_code': 'NK43819'},
    'meta': {'supplier_name': 'Tanaka Gakki'},
  },
  {
    'id': 'nk-52',
    'type': 'NK',
    'code': 'NK-0052',
    'date': '2026-12-04',
    'status': 'posted',
    'warehouse_id': 'w-main',
    'lines': const <Object>[],
    'qty_lines': [
      {
        'item_id': 'it-ghe',
        'name': 'Ghế piano Yamaha',
        'qty': 10,
        'price': 650000,
      },
    ],
    'meta': {'supplier_name': 'Nhạc cụ Sài Gòn'},
  },
  {
    'id': 'nl-7',
    'type': 'NL',
    'code': 'NL-0007',
    'date': '2026-12-02',
    'status': 'posted',
    'warehouse_id': 'w-main',
    'lines': [
      {
        'unit_id': 'ku-1',
        'name': 'YAMAHA U2H',
        'serial': '3102877',
        'cost': 18300000,
      },
    ],
    'qty_lines': const <Object>[],
  },
  {
    'id': 'th-9',
    'type': 'TH',
    'code': 'TH-0009',
    'date': '2026-12-01',
    'status': 'posted',
    'warehouse_id': 'w-main',
    'lines': [
      {
        'unit_id': 'ku-s4',
        'name': 'KAWAI KS-2F',
        'serial': '2210744',
        'price': 31500000,
        'cost': 21000000,
      },
    ],
    'qty_lines': const <Object>[],
    'reason': 'Khách đổi ý',
    'by_name': 'Lan',
    'ref': {'order_id': 'dh-128'},
    'meta': {'refund': 31500000, 'value': 31500000, 'account_id': 'ma-vcb'},
  },
  // KHO-6: phiếu khách trả thêm (Kho Q7, một phiếu đã huỷ — viên xám).
  {
    'id': 'th-8',
    'type': 'TH',
    'code': 'TH-0008',
    'date': '2026-11-28',
    'status': 'posted',
    'warehouse_id': 'w-q7',
    'lines': const <Object>[],
    'qty_lines': [
      {
        'item_id': 'it-led',
        'name': 'Đèn piano LED',
        'qty': 1,
        'price': 850000,
        'cost': 180000,
      },
    ],
    'reason': 'Đèn không sáng',
    'by_name': 'Minh',
    'ref': {'order_id': 'dh-131'},
    'meta': {'refund': 850000, 'value': 850000, 'account_id': 'ma-cash'},
  },
  {
    'id': 'th-7',
    'type': 'TH',
    'code': 'TH-0007',
    'date': '2026-11-20',
    'status': 'cancelled',
    'warehouse_id': 'w-main',
    'lines': const <Object>[],
    'qty_lines': [
      {
        'item_id': 'it-ghe',
        'name': 'Ghế piano BC-1',
        'qty': 1,
        'price': 1200000,
        'cost': 900000,
      },
    ],
    'reason': 'nhận nhầm',
    'by_name': 'Lan',
    'ref': {'order_id': 'dh-125'},
    'meta': {'refund': 0, 'value': 1200000},
  },
];

/// Phiếu mua của demo (PM-0118 thu mua còn nợ, PM-0117 NCC trả đủ, PM-0115
/// thu mua tiền mặt ≥ 5.000.000đ).
final _purchases = <Map<String, dynamic>>[
  _pm(
    'pm-118',
    'PM-0118',
    '2026-12-05',
    seller: {
      'name': 'Nguyễn Văn Hùng',
      'phone': '0912334556',
      'addr': '25 Lê Văn Sỹ, Q3, TP.HCM',
      'id_no': '079088001234',
      'id_date': '2021-03-12',
      'id_place': 'Cục CS QLHC',
    },
    lines: [('YAMAHA UX3', '4870215', 22000000)],
    fee: 800000,
    pays: [
      {
        'id': 'p1',
        'date': '2026-12-05',
        'amount': 10000000,
        'method': 'bank',
        'account_id': 'ma-vcb',
      },
    ],
  ),
  _pm(
    'pm-117',
    'PM-0117',
    '2026-11-28',
    supplier: 'Nhạc cụ Sài Gòn',
    invoiceNo: '0004512',
    lines: [
      ('YAMAHA U3H', '5321904', 24000000),
      ('KAWAI KU-2', '1180223', 24000000),
      ('YAMAHA U1H', '4411902', 24000000),
      ('KAWAI K-300', '2290115', 24000000),
    ],
    pays: [
      {
        'id': 'p2',
        'date': '2026-11-28',
        'amount': 96000000,
        'method': 'bank',
        'account_id': 'ma-vcb',
      },
    ],
  ),
  _pm(
    'pm-115',
    'PM-0115',
    '2026-11-25',
    seller: {'name': 'Trần Thị Mai', 'phone': '0903118245'},
    lines: [('KAWAI KU-1', '0981124', 15000000)],
    pays: [
      {
        'id': 'p3',
        'date': '2026-11-25',
        'amount': 15000000,
        'method': 'cash',
        'account_id': 'ma-cash',
      },
    ],
  ),
];

var _pmSeq = 118;
var _nlSeq = 7;
var _tdSeq = 0;

Map<String, dynamic> _pm(
  String id,
  String code,
  String date, {
  Map<String, dynamic>? seller,
  String? supplier,
  String? invoiceNo,
  required List<(String, String, int)> lines,
  int fee = 0,
  List<Map<String, dynamic>> pays = const [],
  String? orderId,
}) {
  final share = lines.isEmpty ? 0 : fee ~/ lines.length;
  return {
    'id': id,
    'type': 'PM',
    'code': code,
    'date': date,
    'status': 'posted',
    'warehouse_id': 'w-main',
    'lines': [
      for (final (i, l) in lines.indexed)
        {
          'unit_id': '$id-u$i',
          'name': l.$1,
          'serial': l.$2,
          'price': l.$3,
          // Phí chia đều, cây cuối nhận phần dư (`LotCosting::withFee`).
          'cost':
              l.$3 +
              share +
              (i == lines.length - 1 ? fee - share * lines.length : 0),
        },
    ],
    'qty_lines': const <Object>[],
    'ref': {'order_id': ?orderId},
    'meta': {
      'source': seller == null ? 'domestic' : 'buyback',
      'supplier_name': supplier,
      'seller': seller,
      'invoice_no': invoiceNo,
      'fee': fee,
      'pays': [...pays],
    },
  };
}

/// Phiếu mua kèm `totals`, `warnings`, hiện trạng cây (như `KhoPurchases`).
Map<String, dynamic> _pmOut(Map<String, dynamic> d) {
  final lines = (d['lines'] as List).cast<Map<String, dynamic>>();
  final meta = d['meta'] as Map;
  final pays = (meta['pays'] as List).cast<Map<String, dynamic>>();
  final total = lines.fold<int>(0, (a, l) => a + (l['cost'] as int));
  final paid = pays.fold<int>(0, (a, p) => a + (p['amount'] as int));
  final cash = pays.fold<int>(
    0,
    (a, p) => a + (p['method'] == 'cash' ? p['amount'] as int : 0),
  );
  return {
    ...d,
    'lines': [
      for (final l in lines)
        {
          ...l,
          'current': {'sale': 'available'},
        },
    ],
    'totals': {
      'total': total,
      'paid': paid,
      'due': total - paid < 0 ? 0 : total - paid,
      'cash': cash,
      'units': lines.length,
    },
    'warnings': meta['source'] == 'buyback' && cash >= 5000000
        ? ['cash_over_limit']
        : const <String>[],
  };
}

bool _docHit(Map<String, dynamic> d, DemoRequest req) {
  final types = (req.q('type') ?? '').split(',').where((t) => t.isNotEmpty);
  if (types.isNotEmpty && !types.contains(d['type'])) return false;
  // Bản Chính 6E (API #353): `status` nhiều giá trị nối dấu phẩy; `todo=1` =
  // chờ nhận / chờ duyệt / chờ giá hoặc có yêu cầu huỷ chờ duyệt.
  final status = req.q('status')?.split(',');
  if (status != null && !status.contains(d['status'])) return false;
  if (req.q('todo') == '1' &&
      !const [
        'in_transit',
        'pending',
        'awaiting_price',
      ].contains(d['status']) &&
      (d['void_request'] as Map?)?['status'] != 'pending') {
    return false;
  }
  // KHO-5 (API #278): lọc lý do phiếu điều chỉnh; kho = kho phiếu hoặc kho
  // đích (`MongoKhoStockRepository::docs`).
  final reason = req.q('reason');
  if (reason != null && d['reason'] != reason) return false;
  // VIEC-5 (API #278): nguồn phiếu mua (`meta.source`: domestic / buyback).
  final source = req.q('source');
  if (source != null && (d['meta'] as Map?)?['source'] != source) {
    return false;
  }
  final wh = req.q('warehouse_id');
  if (wh != null && d['warehouse_id'] != wh && d['to_warehouse_id'] != wh) {
    return false;
  }
  // KHO-6 (Đợt 4 KH-31): phiếu có ít nhất một dòng thuộc lô / loại (gồm
  // loại con).
  final lot = req.q('lot_id');
  if (lot != null &&
      !(d['lines'] as List).cast<Map>().any((l) => l['lot_id'] == lot)) {
    return false;
  }
  final kind = req.q('kind_id');
  if (kind != null) {
    final kinds = {
      kind,
      for (final k in _kindsFull)
        if (k['parent_id'] == kind) k['id'],
    };
    final lines = [
      ...(d['lines'] as List).cast<Map>(),
      ...(d['qty_lines'] as List).cast<Map>(),
    ];
    if (!lines.any((l) => kinds.contains(l['kind_id']))) return false;
  }
  final date = '${d['date']}';
  final from = req.q('from');
  final to = req.q('to');
  if (from != null && date.compareTo(from) < 0) return false;
  if (to != null && date.compareTo(to) > 0) return false;
  final q = req.q('q')?.toLowerCase();
  if (q == null) return true;
  final hay = [
    d['code'],
    for (final l in (d['lines'] as List).cast<Map>()) ...[
      l['name'],
      l['serial'],
    ],
    for (final l in (d['qty_lines'] as List).cast<Map>()) l['name'],
  ].join(' ').toLowerCase();
  return hay.contains(q);
}

List<Map<String, dynamic>> _allInDocs() =>
    [..._inDocs, ..._purchases, ..._ops, ..._outDocs]
      ..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));

/// Cột của mẫu nhập tồn (`StockImportCells::COLUMNS`).
const _importColumns = <(String, String, bool, List<String>)>[
  ('kind', 'Loại hàng', true, ['loai hang', 'loai', 'nhom hang', 'kind']),
  ('brand', 'Hãng', false, ['hang', 'thuong hieu', 'hang sx', 'brand']),
  ('model', 'Model', true, ['model', 'ma model', 'ten model']),
  ('serial', 'Serial', false, ['serial', 'so serial', 'seri', 'sn']),
  ('color', 'Màu sắc', false, ['mau sac', 'mau', 'color']),
  ('size', 'Size', false, ['size', 'kich thuoc', 'chieu cao']),
  ('pedal', 'Số pedal', false, ['so pedal', 'pedal']),
  ('qty', 'Số lượng', false, ['so luong', 'sl', 'qty']),
  ('warehouse', 'Kho', false, ['kho', 'kho hang', 'warehouse']),
  ('received_at', 'Ngày về kho', false, ['ngay ve kho', 'ngay nhap']),
  ('lot', 'Lô', false, ['lo', 'lo hang', 'ma lo', 'ep']),
  ('source', 'Nguồn hàng', false, ['nguon hang', 'nguon', 'source']),
  ('yen', 'Giá Yên', false, ['gia yen', 'yen', 'gia jpy']),
  ('cost', 'Giá vốn', false, ['gia von', 'von', 'cost']),
  ('ws', 'Giá sỉ', false, ['gia si', 'gia ban si']),
  ('rt', 'Giá lẻ', false, ['gia le', 'gia ban le']),
  ('retail_only', 'Bán lẻ', false, ['ban le', 'chi ban le']),
  ('note', 'Ghi chú', false, ['ghi chu', 'note']),
];

final _imports = <Map<String, dynamic>>[
  {
    'id': 'imp-1',
    'client_batch_id': null,
    'file_name': 'ton-kho-12-2026.xlsx',
    'date': '2026-12-01',
    'status': 'done',
    'summary': {
      'rows': 162,
      'ready': 160,
      'units': 142,
      'item_lines': 3,
      'item_qty': 18,
      'cost_total': 2840000000,
      'skipped': 2,
      'errors': 0,
    },
    'units': 142,
    'doc_codes': ['TD-0001', 'TD-0002'],
    'kinds_created': 0,
    'warehouses_created': 0,
    'not_imported_count': 2,
    'created_at': '2026-12-01T07:20:00Z',
    'undone_at': null,
  },
  {
    'id': 'imp-0',
    'client_batch_id': null,
    'file_name': 'Dán từ Excel',
    'date': '2026-11-28',
    'status': 'done',
    'summary': {
      'rows': 12,
      'ready': 12,
      'units': 12,
      'item_lines': 0,
      'item_qty': 0,
      'cost_total': 210000000,
      'skipped': 0,
      'errors': 0,
    },
    'units': 12,
    'doc_codes': ['TD-0000'],
    'kinds_created': 0,
    'warehouses_created': 0,
    'not_imported_count': 0,
    'created_at': '2026-11-28T02:05:00Z',
    'undone_at': '2026-11-28T03:00:00Z',
  },
];

/// Phân loại dòng nhập tồn như `KhoStockImport::preview` (rút gọn).
Map<String, dynamic> _importPreview(Map<String, dynamic> body) {
  final rows = (body['rows'] as List? ?? const []).cast<Map>();
  final date = '${(body['options'] as Map?)?['date'] ?? '2026-12-07'}';
  final tracking = {
    for (final k in (body['create_kinds'] as List? ?? const []).cast<Map>())
      '${k['name']}': '${k['tracking']}',
  };
  String norm(Object? v) => '${v ?? ''}'.trim().toLowerCase();
  final kinds = {for (final k in _kindsFull) norm(k['name']): k};
  const warehouses = {'kho chính': 'Kho chính', 'kho q7': 'Kho Q7'};
  final taken = {for (final u in _units) norm(u['serial'])}..remove('');
  final seen = <String>{};
  final newKinds = <String, int>{};
  final newWh = <String, int>{};
  final out = <Map<String, dynamic>>[];
  for (final r in rows) {
    final kindName = '${r['kind'] ?? ''}'.trim();
    final model = '${r['model'] ?? ''}'.trim();
    final serial = '${r['serial'] ?? ''}'.trim();
    final whName = '${r['warehouse'] ?? ''}'.trim();
    final kind = kinds[norm(kindName)];
    final kindNew = kind == null && kindName.isNotEmpty;
    final track = kind?['tracking'] ?? tracking[kindName] ?? 'unit';
    final whNew = whName.isNotEmpty && !warehouses.containsKey(norm(whName));
    final cost = r['cost'] is num ? (r['cost'] as num).round() : null;
    final qty = r['qty'] is num ? (r['qty'] as num).round() : 1;
    var status = track == 'qty' ? 'qty_in' : 'unit_new';
    String? message;
    if (kindName.isEmpty || model.isEmpty) {
      status = 'error';
      message = kindName.isEmpty ? 'Thiếu Loại hàng' : 'Thiếu Model';
    } else if (r['cost'] != null && cost == null) {
      status = 'error';
      message = 'Giá vốn không đọc được';
    } else if (serial.isNotEmpty && taken.contains(norm(serial))) {
      status = 'skip_serial_exists';
      message = 'Serial $serial đã có trong kho';
    } else if (serial.isNotEmpty && !seen.add(norm(serial))) {
      status = 'skip_serial_dup_file';
      message = 'Serial $serial trùng trong tệp';
    }
    if (kindNew) newKinds[kindName] = (newKinds[kindName] ?? 0) + 1;
    if (whNew) newWh[whName] = (newWh[whName] ?? 0) + 1;
    out.add({
      'line': r['line'],
      'status': status,
      'reason': null,
      'reason_field': null,
      'message': message,
      'kind_name': kind?['name'] ?? kindName,
      'kind_new': kindNew,
      'tracking': track,
      'warehouse_name': whName.isEmpty
          ? 'Kho chính'
          : (warehouses[norm(whName)] ?? whName),
      'warehouse_new': whNew,
      'brand': '${r['brand'] ?? ''}',
      'model': model,
      'serial': serial,
      'qty': qty,
      'received_at': date,
      'cost': cost,
    });
  }
  bool isReady(Map<String, dynamic> r) =>
      r['status'] == 'unit_new' || r['status'] == 'qty_in';
  final ready = out.where(isReady).toList();
  return {
    'date': date,
    'period_locked': date.substring(0, 7).compareTo('2026-10') <= 0
        ? 'Sổ đã khóa đến hết tháng 10/2026. Nhờ admin mở khóa ở Tài chính › '
              'Khóa sổ nếu cần sửa.'
        : null,
    'can': {'settings': true, 'cost': true},
    'rows': out,
    'new_kinds': [
      for (final e in newKinds.entries)
        {
          'name': e.key,
          'guess': 'unit',
          'tracking': tracking[e.key] ?? 'unit',
          'rows': e.value,
          'create': true,
        },
    ],
    'new_warehouses': [
      for (final e in newWh.entries)
        {'name': e.key, 'rows': e.value, 'create': true},
    ],
    'summary': {
      'rows': out.length,
      'ready': ready.length,
      'units': ready.where((r) => r['status'] == 'unit_new').length,
      'item_lines': ready.where((r) => r['status'] == 'qty_in').length,
      'item_qty': ready
          .where((r) => r['status'] == 'qty_in')
          .fold<int>(0, (a, r) => a + (r['qty'] as int)),
      'cost_total': ready.fold<int>(
        0,
        (a, r) => a + ((r['cost'] as int?) ?? 0) * (r['qty'] as int),
      ),
      'skipped': out.where((r) => '${r['status']}'.startsWith('skip')).length,
      'errors': out.where((r) => r['status'] == 'error').length,
    },
  };
}

/// Nhập hàng (KHO-4): sổ Nhập kho, Mua trong nước (lập / trả / xoá), Nhập lẻ,
/// Nhập tồn từ Excel. Mở trên web demo bằng `?shell=1` → Kho › Nhập hàng
/// (`/kho/in`, `/kho/purchases`), hoặc Tồn kho › ⋯ › Nhập từ Excel
/// (`/kho/stock/import`).
void registerKhoInboundDemo(DemoRoutes r) {
  r.get('/kho/docs/summary', (req) {
    var docs = 0, units = 0, qty = 0, cost = 0, price = 0, refund = 0;
    // KHO-6: `exclude_returned` bỏ hàng khách đã trả khỏi số giao / tiền.
    final noBack = req.q('exclude_returned') != null;
    final byReason = <String, Map<String, int>>{};
    final orders = <String, int>{};
    for (final d in _allInDocs()) {
      if (!_docHit(d, req)) continue;
      docs++;
      if (d['type'] == 'DC') _dcSum(byReason, d);
      refund += ((d['meta'] as Map?)?['refund'] as int?) ?? 0;
      final orderId = (d['ref'] as Map?)?['order_id'];
      if (d['type'] == 'XK' && orderId is String) {
        orders[orderId] = _orderMoney[orderId]?['due'] ?? 0;
      }
      for (final l in (d['lines'] as List).cast<Map>()) {
        if (noBack && l['returned'] == true) continue;
        units++;
        cost += (l['cost'] as int?) ?? 0;
        price += (l['price'] as int?) ?? 0;
      }
      for (final l in (d['qty_lines'] as List).cast<Map>()) {
        final n =
            ((l['qty'] as int?) ?? 0) -
            (noBack ? (l['returned_qty'] as int?) ?? 0 : 0);
        qty += n;
        cost += ((l['cost'] ?? l['price']) as int? ?? 0) * n;
        price += ((l['price'] as int?) ?? 0) * n;
      }
    }
    final due = orders.values.where((v) => v > 0);
    return ok({
      'orders': orders.length,
      'docs': docs,
      'units': units,
      'qty': qty,
      'cost': cost,
      'price': price,
      'profit': price - cost,
      'refund': refund,
      'receivable': due.fold<int>(0, (a, v) => a + v),
      'receivable_orders': due.length,
      'by_reason': byReason,
    });
  });
  r.get('/kho/docs', (req) {
    final rows = [
      for (final d in _allInDocs())
        if (_docHit(d, req)) d,
    ];
    final perPage = req.qInt('per_page', 20).clamp(5, 100);
    final page = req.qInt('page', 1).clamp(1, 1000);
    final start = (page - 1) * perPage;
    final slice = start >= rows.length
        ? const <Map<String, dynamic>>[]
        : rows.sublist(start, (start + perPage).clamp(0, rows.length));
    return DemoResponse(200, {
      'success': true,
      'data': slice,
      'meta': {'total': rows.length, 'page': page, 'per_page': perPage},
    });
  });

  r.get('/kho/purchases', (req) {
    final src = req.q('source');
    final q = req.q('q')?.toLowerCase();
    bool hit(Map<String, dynamic> p) {
      final meta = p['meta'] as Map;
      if (src != null && meta['source'] != src) return false;
      if (q == null) return true;
      return [
        p['code'],
        meta['supplier_name'],
        (meta['seller'] as Map?)?['name'],
        for (final l in (p['lines'] as List).cast<Map>()) l['serial'],
      ].join(' ').toLowerCase().contains(q);
    }

    final rows = [
      for (final p in _purchases.map(_pmOut))
        if (hit(p)) p,
    ]..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
    final all = [
      for (final p in _purchases.map(_pmOut))
        if (p['status'] == 'posted') p,
    ];
    int sum(Iterable<Map<String, dynamic>> xs, String k) =>
        xs.fold(0, (a, p) => a + ((p['totals'] as Map)[k] as int));
    final month = all.where((p) => '${p['date']}'.startsWith('2026-12'));
    final buyback = month.where(
      (p) => (p['meta'] as Map)['source'] == 'buyback',
    );
    return DemoResponse(200, {
      'success': true,
      'data': rows,
      'meta': {
        'total': rows.length,
        'page': 1,
        'per_page': 100,
        'summary': {
          'month': '2026-12',
          'month_total': sum(month, 'total'),
          'month_docs': month.length,
          'month_units': sum(month, 'units'),
          'due': sum(all, 'due'),
          'due_docs': all
              .where((p) => ((p['totals'] as Map)['due'] as int) > 0)
              .length,
          'buyback_units': sum(buyback, 'units'),
          'buyback_total': sum(buyback, 'total'),
        },
      },
    });
  });
  r.get('/kho/purchases/{id}', (req) {
    final p = _purchases.where((x) => x['id'] == req.params['id']).firstOrNull;
    return p == null ? notFound() : ok(_pmOut(p));
  });
  r.post('/kho/purchases', (req) {
    final b = req.json;
    final buyback = b['source'] == 'buyback';
    final lines = (b['lines'] as List? ?? const []).cast<Map>();
    if (lines.isEmpty) return _fieldError('lines', 'Thêm ít nhất một cây.');
    if (!buyback && b['supplier_id'] == null) {
      return _fieldError('supplier_id', 'Chọn nhà cung cấp trong nước.');
    }
    final seller = (b['seller'] as Map?)?.cast<String, dynamic>();
    if (buyback && '${seller?['name'] ?? ''}'.trim().isEmpty) {
      return _fieldError('seller.name', 'Nhập họ tên người bán.');
    }
    for (final (i, l) in lines.indexed) {
      final s = '${l['serial'] ?? ''}'.trim();
      if (s.isNotEmpty && _units.any((u) => u['serial'] == s)) {
        return _fieldError('lines.$i.serial', 'Serial $s đã có trong tồn kho.');
      }
    }
    _pmSeq++;
    final id = 'pm-$_pmSeq';
    final pays = [
      for (final (i, p) in (b['pays'] as List? ?? const []).cast<Map>().indexed)
        {
          'id': '$id-p$i',
          'date': p['date'],
          'amount': p['amount'],
          'method': p['method'],
          'account_id': p['account_id'],
        },
    ];
    final doc = _pm(
      id,
      'PM-${_pmSeq.toString().padLeft(4, '0')}',
      '${b['date'] ?? '2026-12-07'}',
      seller: buyback ? seller : null,
      supplier: buyback ? null : 'Nhạc cụ Sài Gòn',
      invoiceNo: b['invoice_no'] as String?,
      lines: [
        for (final l in lines)
          (
            '${l['brand'] ?? ''} ${l['model'] ?? ''}'.trim(),
            '${l['serial'] ?? ''}',
            ((l['price'] as num?) ?? 0).round(),
          ),
      ],
      fee: (b['fee'] as num?)?.round() ?? 0,
      pays: pays,
      orderId: b['order_id'] as String?,
    );
    _purchases.insert(0, doc);
    return created(_pmOut(doc));
  });
  r.post('/kho/purchases/{id}/pays', (req) {
    final p = _purchases.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (p == null) return notFound();
    final due = (_pmOut(p)['totals'] as Map)['due'] as int;
    final amount = (req.json['amount'] as num?)?.round() ?? 0;
    if (amount < 1 || amount > due) {
      return _fieldError('pays', 'Số tiền trả vượt quá số còn nợ.');
    }
    ((p['meta'] as Map)['pays'] as List).add({
      'id': '${p['id']}-p${DateTime.now().millisecondsSinceEpoch}',
      'date': req.json['date'],
      'amount': amount,
      'method': req.json['method'],
      'account_id': req.json['account_id'],
    });
    return ok(_pmOut(p));
  });
  // Nhập lẻ 1 cây (`POST /kho/units`): cây Còn bán + phiếu NL.
  r.post('/kho/units', (req) {
    final b = req.json;
    final model = '${b['model'] ?? ''}'.trim();
    if (model.isEmpty) return _fieldError('model', 'Nhập model.');
    final serial = '${b['serial'] ?? ''}'.trim();
    if (serial.isNotEmpty && _units.any((u) => u['serial'] == serial)) {
      return _fieldError('serial', 'Serial $serial đã có trong tồn kho.');
    }
    final date = '${b['received_at'] ?? '2026-12-07'}';
    _nlSeq++;
    final color = '${b['color'] ?? ''}'.trim();
    final u = _u(
      'nl-u$_nlSeq',
      serial,
      '${b['brand'] ?? ''}',
      model,
      kind: '${b['kind_id'] ?? 'k-up'}',
      source: 'manual',
      received: date,
      cost: (b['cost'] as num?)?.round(),
      color: color.isEmpty ? null : color,
      days: 0,
    );
    _units.insert(0, u);
    _inDocs.insert(0, {
      'id': 'nl-$_nlSeq',
      'type': 'NL',
      'code': 'NL-${_nlSeq.toString().padLeft(4, '0')}',
      'date': date,
      'status': 'posted',
      'warehouse_id': 'w-main',
      'lines': [
        {
          'unit_id': u['id'],
          'name': '${u['brand']} ${u['model']}'.trim(),
          'serial': serial,
          'cost': u['cost'] ?? 0,
        },
      ],
      'qty_lines': const <Object>[],
    });
    return created(_present(u));
  });

  // Nhập tồn từ Excel (KH-23).
  r.get(
    '/kho/imports/template',
    (_) => ok({
      'columns': [
        for (final (key, label, required, aliases) in _importColumns)
          {
            'key': key,
            'label': label,
            'required': required,
            'aliases': aliases,
          },
      ],
      'sources': ['Nhập khẩu', 'Trong nước', 'Thu mua', 'Khác'],
      'max_rows': 5000,
      'file_name': 'mau-nhap-ton-kho.xlsx',
    }),
  );
  r.post('/kho/imports/preview', (req) => ok(_importPreview(req.json)));
  r.post('/kho/imports', (req) {
    final batch = '${req.json['client_batch_id'] ?? ''}';
    final again = _imports
        .where((i) => i['client_batch_id'] == batch)
        .firstOrNull;
    if (again != null) {
      return ok({
        'import': again,
        'not_imported': const <Object>[],
        'replayed': true,
      });
    }
    final p = _importPreview(req.json);
    final rows = (p['rows'] as List).cast<Map<String, dynamic>>();
    final ready = [
      for (final r in rows)
        if (r['status'] == 'unit_new' || r['status'] == 'qty_in') r,
    ];
    final whs = {for (final r in ready) r['warehouse_name']};
    final codes = [
      for (var i = 0; i < whs.length; i++)
        'TD-${(++_tdSeq).toString().padLeft(4, '0')}',
    ];
    for (final r in ready.where((r) => r['status'] == 'unit_new')) {
      _units.insert(
        0,
        _u(
          'td-u$_tdSeq-${r['line']}',
          '${r['serial']}',
          '${r['brand']}',
          '${r['model']}',
          source: 'manual',
          received: '${p['date']}',
          cost: r['cost'] as int?,
          days: 0,
        ),
      );
    }
    final imp = <String, dynamic>{
      'id': 'imp-${_imports.length + 1}',
      'client_batch_id': batch,
      'file_name': req.json['file_name'],
      'date': p['date'],
      'status': 'done',
      'summary': p['summary'],
      'units': ready.where((r) => r['status'] == 'unit_new').length,
      'doc_codes': codes,
      'kinds_created': (req.json['create_kinds'] as List? ?? const []).length,
      'warehouses_created':
          (req.json['create_warehouses'] as List? ?? const []).length,
      'not_imported_count': rows.length - ready.length,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'undone_at': null,
    };
    _imports.insert(0, imp);
    return created({
      'import': imp,
      'not_imported': [
        for (final r in rows)
          if (!ready.contains(r))
            {
              'line': r['line'],
              'status': r['status'],
              'reason': null,
              'field': null,
              'model': r['model'],
              'serial': r['serial'],
              'message': r['message'],
            },
      ],
      'replayed': false,
    });
  });
  r.get('/kho/imports', (_) => ok(_imports));
  r.get('/kho/imports/{id}', (req) {
    final i = _imports.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (i == null) return notFound();
    return ok({
      'import': i,
      'not_imported': [
        if ((i['not_imported_count'] as int) > 0)
          {
            'line': 18,
            'status': 'skip_serial_exists',
            'model': 'YAMAHA U1H',
            'serial': '4410023',
            'message': 'Serial 4410023 đã có trong kho',
          },
      ],
    });
  });
  r.post('/kho/imports/{id}/undo', (req) {
    final i = _imports.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (i == null) return notFound();
    if (i['undone_at'] != null) {
      return _fieldError('import', 'Lượt nhập đã hoàn tác.');
    }
    i['undone_at'] = DateTime.now().toUtc().toIso8601String();
    return ok({'import': i});
  });
}

// ---------------- KHO-5: chuyển kho, kiểm kê, điều chỉnh ----------------

/// Hôm nay `YYYY-MM-DD` (giờ máy) cho chứng từ demo mới.
String _demoToday() {
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-'
      '${n.day.toString().padLeft(2, '0')}';
}

/// Dòng cây của chứng từ (tên, serial, giá vốn, lô).
Map<String, dynamic> _unitLine(Map<String, dynamic> u) => {
  'unit_id': u['id'],
  'name': '${u['brand']} ${u['model']}'.trim(),
  'serial': u['serial'],
  'cost': u['cost'],
  'kind_id': u['kind_id'],
  'lot_text': u['lot_text'],
};

Map<String, dynamic>? _unitById(Object? id) =>
    [..._units, ..._soldUnits].where((u) => u['id'] == id).firstOrNull;

Map<String, dynamic>? _itemById(Object? id) =>
    _items.where((i) => i['id'] == id).firstOrNull;

/// Tồn của một mã ở một kho (`stock[]`), null khi chưa có dòng.
Map<String, dynamic>? _stockAt(Map<String, dynamic> item, Object? wh) =>
    (item['stock'] as List)
        .cast<Map<String, dynamic>>()
        .where((s) => s['warehouse_id'] == wh)
        .firstOrNull;

int _dcCost(Map<String, dynamic> d) {
  var c = 0;
  for (final l in (d['lines'] as List).cast<Map>()) {
    c += (l['cost'] as int?) ?? 0;
  }
  for (final l in (d['qty_lines'] as List).cast<Map>()) {
    c += ((l['cost'] as int?) ?? 0) * ((l['qty'] as int?) ?? 0);
  }
  return c;
}

/// Cộng một phiếu điều chỉnh vào `by_reason` của `/kho/docs/summary`.
void _dcSum(Map<String, Map<String, int>> by, Map<String, dynamic> d) {
  final b = by.putIfAbsent(
    '${d['reason']}',
    () => {'docs': 0, 'units': 0, 'qty': 0, 'amount': 0, 'cost': 0},
  );
  b['docs'] = b['docs']! + 1;
  b['units'] = b['units']! + (d['lines'] as List).length;
  b['amount'] = b['amount']! + (((d['meta'] as Map)['amount'] as int?) ?? 0);
  b['cost'] = b['cost']! + _dcCost(d);
  for (final l in (d['qty_lines'] as List).cast<Map>()) {
    b['qty'] = b['qty']! + ((l['qty'] as int?) ?? 0);
  }
}

var _kkSeq = 7;
var _dcSeq = 31;

/// Chứng từ CK · KK · DC của demo (nối vào sổ `/kho/docs`). Dựng lần đầu
/// đọc, từ cây / hàng mới demo.
/// Cài đặt "Chuyển kho cần kho đến xác nhận" (Bản Chính 5B-2).
bool _transferConfirm = false;

final _ops = _seedOps();

List<Map<String, dynamic>> _seedOps() {
  Map<String, dynamic> u(String id) => _unitLine(_unitById(id)!);
  final mainUnits = [
    for (final x in _units)
      if (x['warehouse_id'] == 'w-main' && _inStock(x)) x,
  ];
  const none = <Object>[];
  const empty = <String, Object>{};
  return [
    {
      'id': 'ck-12',
      'type': 'CK',
      'code': 'CK-0012',
      'date': '2026-12-06',
      'status': 'posted',
      'to_warehouse_id': 'w-q7',
      'lines': [
        {...u('ku-4'), 'from': 'w-main'},
        {...u('ku-9'), 'from': 'w-main'},
      ],
      'qty_lines': [
        {
          'item_id': 'it-ghe',
          'name': 'Ghế piano BC-1',
          'qty': 4,
          'from': 'w-main',
        },
      ],
      'note': null,
      'by_name': 'Minh',
      'ref': empty,
      'meta': empty,
    },
    {
      'id': 'ck-11',
      'type': 'CK',
      'code': 'CK-0011',
      'date': '2026-12-02',
      'status': 'posted',
      'to_warehouse_id': 'w-main',
      'lines': [
        {...u('ku-1'), 'from': 'w-q7'},
      ],
      'qty_lines': none,
      'note': 'Khách xem đàn ở showroom chính',
      'by_name': 'Lan',
      'ref': empty,
      'meta': empty,
    },
    {
      'id': 'kk-7',
      'type': 'KK',
      'code': 'KK-0007',
      'date': '2026-12-07',
      'status': 'counting',
      'warehouse_id': 'w-main',
      'lines': [
        for (var i = 0; i < mainUnits.length; i++)
          {
            ..._unitLine(mainUnits[i]),
            'r': i < 3 ? 'ok' : (i == 3 ? 'miss' : null),
          },
      ],
      'qty_lines': [
        {'item_id': 'it-ghe', 'name': 'Ghế piano BC-1', 'sys': 6, 'cnt': 5},
        {'item_id': 'it-p145', 'name': 'P-145', 'sys': 6, 'cnt': null},
      ],
      'by_name': 'Lan',
      'meta': empty,
    },
    {
      'id': 'kk-6',
      'type': 'KK',
      'code': 'KK-0006',
      'date': '2026-11-30',
      'status': 'posted',
      'warehouse_id': 'w-q7',
      'lines': [
        {...u('ku-4'), 'r': 'miss'},
        {...u('ku-9'), 'r': 'ok'},
      ],
      'qty_lines': [
        {
          'item_id': 'it-led',
          'name': 'Đèn piano LED',
          'sys': 5,
          'cnt': 4,
          'diff': -1,
          'cost': 180000,
        },
      ],
      'by_name': 'Minh',
      'meta': <String, Object?>{
        'done_date': '2026-11-30',
        'missing': 1,
        'ok': 1,
      },
    },
    {
      'id': 'kk-5',
      'type': 'KK',
      'code': 'KK-0005',
      'date': '2026-10-31',
      'status': 'posted',
      'warehouse_id': 'w-main',
      'lines': [
        {...u('ku-2'), 'r': 'ok'},
        {...u('ku-5'), 'r': 'ok'},
      ],
      'qty_lines': none,
      'by_name': 'Lan',
      'meta': <String, Object?>{
        'done_date': '2026-10-31',
        'missing': 0,
        'ok': 2,
      },
    },
    {
      'id': 'dc-31',
      'type': 'DC',
      'code': 'DC-0031',
      'date': '2026-12-06',
      'status': 'pending',
      'reason': 'liquidated',
      'lines': [u('ku-7')],
      'qty_lines': [
        {
          'item_id': 'it-ghe',
          'name': 'Ghế piano BC-1',
          'qty': 1,
          'cost': 650000,
          'warehouse_id': 'w-main',
        },
      ],
      'note': null,
      'by_name': 'Lan',
      'meta': <String, Object?>{
        'amount': 4500000,
        'account_id': 'ma-vcb',
        'buyer': 'Trần Văn Bình',
        'files': none,
        'requested': {'by': 'u-lan'},
      },
    },
    {
      'id': 'dc-30',
      'type': 'DC',
      'code': 'DC-0030',
      'date': '2026-12-05',
      'status': 'pending',
      'reason': 'damaged',
      'lines': none,
      'qty_lines': [
        {
          'item_id': 'it-ghe',
          'name': 'Ghế piano BC-1',
          'qty': 2,
          'cost': 900000,
          'warehouse_id': 'w-main',
        },
      ],
      'note': 'Gãy chân khi vận chuyển',
      'by_name': 'Minh',
      'meta': <String, Object?>{'amount': 0, 'files': none},
    },
    {
      'id': 'dc-29',
      'type': 'DC',
      'code': 'DC-0029',
      'date': '2026-12-01',
      'status': 'posted',
      'reason': 'internal',
      'lines': none,
      'qty_lines': [
        {
          'item_id': 'it-p145',
          'name': 'P-145',
          'qty': 1,
          'cost': 9000000,
          'warehouse_id': 'w-main',
        },
      ],
      'note': 'Dùng cho lớp dạy thử',
      'by_name': 'Lan',
      'meta': <String, Object?>{'amount': 0, 'files': none},
    },
    {
      'id': 'dc-27',
      'type': 'DC',
      'code': 'DC-0027',
      'date': '2026-11-28',
      'status': 'posted',
      'reason': 'lost',
      'lines': [
        {
          'unit_id': 'ku-lost',
          'name': 'YAMAHA U1M',
          'serial': '2984410',
          'cost': 15800000,
        },
      ],
      'qty_lines': none,
      'note': null,
      'by_name': 'Lan',
      'meta': <String, Object?>{
        'amount': 0,
        'files': none,
        'cancel_request': {
          'by': 'u-lan',
          'at': '2026-12-05T09:00:00+07:00',
          'reason': 'Đã tìm thấy đàn ở Kho Q7',
        },
      },
    },
    {
      'id': 'dc-26',
      'type': 'DC',
      'code': 'DC-0026',
      'date': '2026-11-26',
      'status': 'rejected',
      'reason': 'damaged',
      'lines': none,
      'qty_lines': [
        {
          'item_id': 'it-led',
          'name': 'Đèn piano LED',
          'qty': 1,
          'cost': 180000,
          'warehouse_id': 'w-main',
        },
      ],
      'note': null,
      'by_name': 'Minh',
      'meta': <String, Object?>{
        'amount': 0,
        'files': none,
        'rejected': {'by': 'u-admin', 'reason': null},
      },
    },
  ];
}

Map<String, dynamic>? _opById(String? id) =>
    _ops.where((d) => d['id'] == id).firstOrNull;

/// Ghi phiếu điều chỉnh vào tồn: cây thành Đã xuất huỷ, hàng mới trừ kho
/// ([undo]: huỷ phiếu, trả lại tồn).
void _dcApply(Map<String, dynamic> d, {bool undo = false}) {
  for (final l in (d['lines'] as List).cast<Map>()) {
    final u = _unitById(l['unit_id']);
    if (u != null) u['sale'] = undo ? 'available' : 'written_off';
  }
  for (final l in (d['qty_lines'] as List).cast<Map>()) {
    final i = _itemById(l['item_id']);
    final at = i == null ? null : _stockAt(i, l['warehouse_id']);
    if (at == null) continue;
    final n = (l['qty'] as int?) ?? 0;
    at['qty'] = (at['qty'] as int) + (undo ? n : -n);
  }
}

bool _demoLocked(String date) =>
    date.length >= 7 && date.substring(0, 7).compareTo('2026-10') <= 0;

const _demoLockedText =
    'Sổ đã khóa đến hết tháng 10/2026. Nhờ admin mở khóa ở Tài chính › Khóa '
    'sổ nếu cần sửa.';

/// `POST /kho/transfers` như `KhoTransfers` (rút gọn): cây chưa ở kho đích +
/// dòng hàng mới; cây đang giữ vẫn chuyển kèm cảnh báo. Ghi phiếu CK vào sổ.
DemoResponse _transfer(DemoRequest req) {
  final to = req.json['to_warehouse_id'];
  if (to is! String || (to != 'w-main' && to != 'w-q7')) {
    return _fieldError('to_warehouse_id', 'Chọn kho đích.');
  }
  final ids = (req.json['unit_ids'] as List?)?.cast<String>() ?? const [];
  for (final id in ids) {
    final u = _unitById(id);
    if (u != null && !_inStock(u)) {
      return _fieldError(
        'unit_ids',
        'Cây ${u['brand']} ${u['model']} không còn trong kho.',
      );
    }
  }
  final moving = [
    for (final u in _units)
      if (ids.contains(u['id']) && _inStock(u) && u['warehouse_id'] != to) u,
  ];
  final picks = <(Map<String, dynamic>, Map<String, dynamic>, Object?, int)>[];
  final items = (req.json['items'] as List? ?? const []).cast<Map>();
  for (var n = 0; n < items.length; n++) {
    final l = items[n];
    final from = l['from_warehouse_id'];
    final q = (l['qty'] as num?)?.toInt() ?? 0;
    if (from == to || q < 1) continue;
    final i = _itemById(l['item_id']);
    final src = i == null ? null : _stockAt(i, from);
    if (i == null || src == null || (src['qty'] as int) < q) {
      return _fieldError('items.$n.qty', 'Không đủ hàng ở kho nguồn.');
    }
    picks.add((i, src, from, q));
  }
  if (moving.isEmpty && picks.isEmpty) {
    return _fieldError('unit_ids', 'Không có hàng nào cần chuyển.');
  }
  final lines = [
    for (final u in moving) {..._unitLine(u), 'from': u['warehouse_id']},
  ];
  final warnings = [
    for (final u in moving)
      if (u['sale'] == 'reserved') {'unit_id': u['id'], 'code': 'reserved'},
  ];
  for (final u in moving) {
    u['warehouse_id'] = to;
  }
  final qtyLines = <Map<String, dynamic>>[];
  for (final (i, src, from, q) in picks) {
    src['qty'] = (src['qty'] as int) - q;
    final dst = _stockAt(i, to);
    if (dst == null) {
      (i['stock'] as List).add({
        'warehouse_id': to,
        'qty': q,
        'held': 0,
        'retail_qty': 0,
      });
    } else {
      dst['qty'] = (dst['qty'] as int) + q;
    }
    qtyLines.add({
      'item_id': i['id'],
      'name': i['model'],
      'qty': q,
      'from': from,
    });
  }
  _ckSeq++;
  final doc = <String, dynamic>{
    'id': 'ck-$_ckSeq',
    'type': 'CK',
    'code': 'CK-${_ckSeq.toString().padLeft(4, '0')}',
    'date': _demoToday(),
    'status': 'posted',
    'to_warehouse_id': to,
    'lines': lines,
    'qty_lines': qtyLines,
    'note': req.json['note'],
    'by_name': 'Bạn',
    'ref': const <String, Object>{},
    'meta': const <String, Object>{},
  };
  _ops.add(doc);
  return created({'doc': doc, 'warnings': warnings});
}

/// Chuyển kho · Kiểm kê · Điều chỉnh (KHO-5) như `KhoCounts` /
/// `KhoAdjustments` (rút gọn). Mở trên web demo bằng `?shell=1` → Kho › Tồn
/// kho › Chuyển kho / Kiểm kê / Điều chỉnh kho (`/kho/moves`, `/kho/counts`,
/// `/kho/adjustments`). Đăng ký SAU `registerKhoInboundDemo` (sổ chung
/// `/kho/docs`, `/kho/docs/summary`).
void registerKhoOpsDemo(DemoRoutes r) {
  r.get('/kho/docs/{id}', (req) {
    final d = _opById(req.params['id']);
    return d == null ? notFound() : ok(d);
  });

  // ---- kiểm kê ----
  r.post('/kho/counts', (req) {
    final wh = (req.json['warehouse_id'] as String?) ?? 'w-main';
    final busy = _ops.any(
      (d) =>
          d['type'] == 'KK' &&
          d['status'] == 'counting' &&
          d['warehouse_id'] == wh,
    );
    if (busy) {
      return _fieldError(
        'warehouse_id',
        'Kho này đang có một phiếu kiểm kê chưa xong.',
      );
    }
    _kkSeq++;
    final doc = <String, dynamic>{
      'id': 'kk-$_kkSeq',
      'type': 'KK',
      'code': 'KK-${_kkSeq.toString().padLeft(4, '0')}',
      'date': _demoToday(),
      'status': 'counting',
      'warehouse_id': wh,
      'lines': [
        for (final u in _units)
          if (u['warehouse_id'] == wh && _inStock(u))
            {..._unitLine(u), 'r': null},
      ],
      'qty_lines': [
        for (final i in _items)
          if (_stockAt(i, wh) case final s? when (s['qty'] as int) > 0)
            {
              'item_id': i['id'],
              'name': i['model'],
              'sys': s['qty'],
              'cnt': null,
            },
      ],
      'by_name': 'Bạn',
      'meta': const <String, Object>{},
    };
    _ops.add(doc);
    return created(doc);
  });

  r.put('/kho/counts/{id}', (req) {
    final d = _opById(req.params['id']);
    if (d == null) return notFound();
    final lines = (d['lines'] as List).cast<Map<String, dynamic>>();
    for (final l in (req.json['lines'] as List? ?? const []).cast<Map>()) {
      for (final x in lines) {
        if (x['unit_id'] == l['unit_id']) x['r'] = l['r'];
      }
    }
    final qty = (d['qty_lines'] as List).cast<Map<String, dynamic>>();
    for (final l in (req.json['qty_lines'] as List? ?? const []).cast<Map>()) {
      for (final x in qty) {
        if (x['item_id'] == l['item_id']) x['cnt'] = l['cnt'];
      }
    }
    return ok(d);
  });

  r.post('/kho/counts/{id}/scan', (req) {
    final d = _opById(req.params['id']);
    if (d == null) return notFound();
    final serial = '${req.json['serial'] ?? ''}'.trim().toLowerCase();
    final lines = (d['lines'] as List).cast<Map<String, dynamic>>();
    final hit = lines
        .where((l) => '${l['serial']}'.toLowerCase() == serial)
        .firstOrNull;
    if (hit != null) {
      hit['r'] = 'ok';
      return ok({'result': 'found', 'line': hit, 'unit': null});
    }
    final u = _units
        .where((x) => '${x['serial']}'.toLowerCase() == serial)
        .firstOrNull;
    return ok({
      'result': u == null ? 'unknown' : 'not_in_list',
      'line': null,
      'unit': u == null
          ? null
          : {
              'id': u['id'],
              'model': u['model'],
              'warehouse_id': u['warehouse_id'],
              'sale': u['sale'],
            },
    });
  });

  r.post('/kho/counts/{id}/serial', (req) {
    final d = _opById(req.params['id']);
    if (d == null) return notFound();
    final lines = (d['lines'] as List).cast<Map<String, dynamic>>();
    final line = lines
        .where((l) => l['unit_id'] == req.json['unit_id'])
        .firstOrNull;
    if (line == null) {
      return _fieldError(
        'unit_id',
        'Cây không có trong danh sách của phiếu kiểm kê.',
      );
    }
    final serial = '${req.json['serial'] ?? ''}'.trim();
    if (serial.isEmpty || serial == line['serial']) {
      return _fieldError(
        'serial',
        'Nhập serial thật của cây (khác serial đang ghi).',
      );
    }
    if (_units.any((u) => u['serial'] == serial)) {
      return _fieldError('serial', 'Serial $serial đã có trong tồn kho.');
    }
    // Bản Chính 5B: chỉ ghi Sai serial; sổ đổi lúc hoàn tất (`fix_serials`).
    line['r'] = 'wrong';
    line['serial_found'] = serial;
    return ok(d);
  });

  r.post('/kho/counts/{id}/complete', (req) {
    final d = _opById(req.params['id']);
    if (d == null) return notFound();
    if (d['status'] != 'counting') {
      return _fieldError('id', 'Phiếu kiểm kê đã xong hoặc đã bỏ.');
    }
    // Bản Chính 5B: không ghi sổ — Không thấy + hàng mới lệch thành một
    // phiếu điều chỉnh chờ duyệt; chưa kiểm giữ nguyên.
    final fix = req.json['fix_serials'] != false;
    var missing = 0, seen = 0, wrong = 0, unchecked = 0;
    final adjUnits = <Map<String, dynamic>>[];
    for (final l in (d['lines'] as List).cast<Map<String, dynamic>>()) {
      switch (l['r']) {
        case 'miss':
          missing++;
          if (_unitById(l['unit_id']) case final u?) {
            adjUnits.add({..._unitLine(u), 'qty': -1});
          }
        case 'ok':
          seen++;
        case 'wrong':
          wrong++;
          final to = l['serial_found'];
          if (fix && to is String) {
            l['ser'] = {'from': l['serial'], 'to': to};
            l['serial'] = to;
            _unitById(l['unit_id'])?['serial'] = to;
          }
        default:
          unchecked++;
      }
    }
    final adjItems = <Map<String, dynamic>>[];
    for (final l in (d['qty_lines'] as List).cast<Map<String, dynamic>>()) {
      final cnt = l['cnt'];
      if (cnt is! int) continue;
      final i = _itemById(l['item_id']);
      final at = i == null ? null : _stockAt(i, d['warehouse_id']);
      final now = (at?['qty'] as int?) ?? (l['sys'] as int);
      l['book'] = now;
      l['diff'] = cnt - now;
      l['cost'] = i?['avg_cost'];
      if (cnt != now) {
        adjItems.add({
          'item_id': l['item_id'],
          'name': l['name'],
          'qty': cnt - now,
          'cost': i?['avg_cost'],
          'warehouse_id': d['warehouse_id'],
        });
      }
    }
    String? dcId, dcCode;
    if (adjUnits.isNotEmpty || adjItems.isNotEmpty) {
      _dcSeq++;
      dcId = 'dc-$_dcSeq';
      dcCode = 'DC-${_dcSeq.toString().padLeft(4, '0')}';
      _ops.add({
        'id': dcId,
        'type': 'DC',
        'code': dcCode,
        'date': _demoToday(),
        'status': 'pending',
        'reason': 'count',
        'warehouse_id': d['warehouse_id'],
        'lines': adjUnits,
        'qty_lines': adjItems,
        'by_name': 'Bạn',
        'ref': {'count_doc_id': d['id'], 'count_code': d['code']},
        'meta': <String, dynamic>{'files': const <Object>[]},
      });
    }
    d['status'] = 'posted';
    d['meta'] = {
      ...?(d['meta'] as Map?)?.cast<String, dynamic>(),
      'done_date': _demoToday(),
      'done_by': 'Bạn',
      'missing': missing,
      'ok': seen,
      'wrong': wrong,
      'unchecked': unchecked,
      'adjust_doc_id': dcId,
      'adjust_code': dcCode,
    };
    return ok(d);
  });

  r.delete('/kho/counts/{id}', (req) {
    final d = _opById(req.params['id']);
    if (d == null) return notFound();
    d['status'] = 'cancelled';
    return ok({'deleted': true});
  });

  // ---- điều chỉnh ----
  r.post('/kho/adjustments', _createAdjustment);

  DemoResponse? pendingOnly(Map<String, dynamic>? d) {
    if (d == null) return notFound();
    if (d['status'] != 'pending') {
      return _fieldError('id', 'Phiếu điều chỉnh không còn chờ duyệt.');
    }
    return null;
  }

  r.post('/kho/adjustments/{id}/approve', (req) {
    final d = _opById(req.params['id']);
    if (pendingOnly(d) case final e?) return e;
    if (_demoLocked('${d!['date']}')) {
      return _fieldError('date', _demoLockedText);
    }
    d['status'] = 'posted';
    _dcApply(d);
    return ok(d);
  });

  r.post('/kho/adjustments/{id}/reject', (req) {
    final d = _opById(req.params['id']);
    if (pendingOnly(d) case final e?) return e;
    d!['status'] = 'rejected';
    (d['meta'] as Map)['rejected'] = {
      'by': 'u-admin',
      'reason': req.json['reason'],
    };
    return ok(d);
  });

  r.put('/kho/adjustments/{id}/files', (req) {
    final d = _opById(req.params['id']);
    if (d == null) return notFound();
    (d['meta'] as Map)['files'] = req.json['files'] ?? const <Object>[];
    return ok(d);
  });

  r.put('/kho/adjustments/{id}', (req) {
    final d = _opById(req.params['id']);
    if (d == null) return notFound();
    if (d['status'] != 'posted') {
      return _fieldError('id', 'Chỉ sửa được phiếu điều chỉnh đã ghi.');
    }
    final b = req.json;
    if (b['date'] case final String date) {
      if (_demoLocked(date)) return _fieldError('date', _demoLockedText);
      d['date'] = date;
    }
    final meta = d['meta'] as Map;
    if (b.containsKey('note')) d['note'] = b['note'];
    if (b.containsKey('buyer')) meta['buyer'] = b['buyer'];
    if (b['amount'] case final num a) meta['amount'] = a.toInt();
    if (b['account_id'] case final String acc) meta['account_id'] = acc;
    return ok(d);
  });
}

/// `POST /kho/adjustments` như `KhoAdjustments::create` (rút gọn): cây Còn
/// bán, hàng mới đủ tồn, thu về cần tài khoản, tháng khoá sổ chặn. Vai demo
/// duyệt được → phiếu Đã ghi ngay.
DemoResponse _createAdjustment(DemoRequest req) {
  final b = req.json;
  final reason = b['reason'];
  if (reason is! String ||
      !const ['damaged', 'lost', 'liquidated', 'internal'].contains(reason)) {
    return _fieldError('reason', 'Chọn lý do điều chỉnh.');
  }
  final date = (b['date'] as String?) ?? _demoToday();
  if (_demoLocked(date)) return _fieldError('date', _demoLockedText);
  final lines = <Map<String, dynamic>>[];
  for (final id in (b['unit_ids'] as List? ?? const []).cast<String>()) {
    final u = _unitById(id);
    if (u == null || u['sale'] != 'available') {
      final name = u == null ? id : '${u['brand']} ${u['model']}';
      return _fieldError(
        'unit_ids',
        'Cây $name không ở trạng thái Còn bán (cây Đã giữ không điều chỉnh '
            'được).',
      );
    }
    lines.add(_unitLine(u));
  }
  final qtyLines = <Map<String, dynamic>>[];
  final items = (b['items'] as List? ?? const []).cast<Map>();
  for (var n = 0; n < items.length; n++) {
    final l = items[n];
    final i = _itemById(l['item_id']);
    final wh = (l['warehouse_id'] as String?) ?? 'w-main';
    final at = i == null ? null : _stockAt(i, wh);
    final q = (l['qty'] as num?)?.toInt() ?? 0;
    if (i == null || at == null || (at['qty'] as int) < q) {
      return _fieldError('items.$n.qty', 'Không đủ hàng còn bán trong kho.');
    }
    qtyLines.add({
      'item_id': i['id'],
      'name': i['model'],
      'qty': q,
      'cost': i['avg_cost'],
      'warehouse_id': wh,
    });
  }
  if (lines.isEmpty && qtyLines.isEmpty) {
    return _fieldError(
      'unit_ids',
      'Phiếu điều chỉnh cần ít nhất một cây hoặc một dòng hàng mới.',
    );
  }
  final amount = reason == 'liquidated'
      ? (b['amount'] as num?)?.toInt() ?? 0
      : 0;
  if (amount > 0 && b['account_id'] == null) {
    return _fieldError(
      'account_id',
      'Có tiền thu về thì chọn tài khoản nhận tiền, để tiền vào đúng Sổ quỹ.',
    );
  }
  _dcSeq++;
  final doc = <String, dynamic>{
    'id': 'dc-$_dcSeq',
    'type': 'DC',
    'code': 'DC-${_dcSeq.toString().padLeft(4, '0')}',
    'date': date,
    'status': 'posted',
    'reason': reason,
    'lines': lines,
    'qty_lines': qtyLines,
    'note': b['note'],
    'by_name': 'Bạn',
    'meta': {
      'amount': amount,
      'account_id': amount > 0 ? b['account_id'] : null,
      'buyer': reason == 'liquidated' ? b['buyer'] : null,
      'files': b['files'] ?? const <Object>[],
    },
  };
  _dcApply(doc);
  _ops.add(doc);
  return created(doc);
}

// ---------------- KHO-6: Xuất hàng ----------------

/// Đơn của các lần giao demo (`GET /orders/{id}` rút gọn).
final _demoOrders = <String, Map<String, dynamic>>{
  'dh-139': {
    'id': 'dh-139',
    'code': 'DH-2026-0139',
    'customer_name': 'Lê Hoàng Nam',
  },
  'dh-137': {
    'id': 'dh-137',
    'code': 'DH-2026-0137',
    'customer_name': 'Phạm Minh Đức',
  },
  'dh-131': {
    'id': 'dh-131',
    'code': 'DH-2026-0131',
    'customer_name': 'Trần Quốc Bảo',
  },
  'dh-128': {
    'id': 'dh-128',
    'code': 'DH-2026-0128',
    'customer_name': 'Lê Thu Hà',
  },
  'dh-125': {
    'id': 'dh-125',
    'code': 'DH-2026-0125',
    'customer_name': 'Nguyễn An',
  },
  'dh-120': {
    'id': 'dh-120',
    'code': 'DH-2026-0120',
    'customer_name': 'Võ Thanh Tâm',
  },
};

/// Tiền đơn như `KhoOrderMoney::of` (tổng gồm VAT, đã thu, còn thu).
final _orderMoney = <String, Map<String, int>>{
  'dh-139': {
    'total': 44400000,
    'paid': 24400000,
    'due': 20000000,
    'goods': 44400000,
    'vat': 0,
  },
  'dh-137': {
    'total': 33480000,
    'paid': 33480000,
    'due': 0,
    'goods': 31000000,
    'vat': 2480000,
  },
  'dh-128': {'total': 0, 'paid': 0, 'due': 0, 'goods': 0, 'vat': 0},
  'dh-120': {
    'total': 24900000,
    'paid': 24900000,
    'due': 0,
    'goods': 24900000,
    'vat': 0,
  },
};

/// Cây đã giao / khách đã trả của demo (không nằm trong Tồn kho demo).
final _soldUnits = <Map<String, dynamic>>[
  {
    ..._u(
      'ku-s1',
      'W3006104',
      'YAMAHA',
      'W106',
      lot: 'nk-58',
      lotText: 'EP 58',
      received: '2026-05-28',
      sale: 'delivered',
      orderId: 'dh-139',
      cost: 32200000,
      yen: 92000,
      invoiceYen: 92000,
    ),
    'sold_price': 42000000,
    'delivered_at': '2026-12-05',
    'customer_id': 'kh-139',
  },
  {
    ..._u(
      'ku-s2',
      '2381507',
      'KAWAI',
      'K-200',
      lot: 'nk-61',
      lotText: 'EP 61',
      received: '2026-09-11',
      sale: 'delivered',
      orderId: 'dh-137',
      cost: 23500000,
      yen: 118000,
    ),
    'sold_price': 31000000,
    'delivered_at': '2026-12-03',
    'customer_id': 'kh-137',
    'invoice': {
      'status': 'created',
      'no': '0001284',
      'date': '2026-12-03',
      'price': 31000000,
      'vr': '8',
    },
  },
  {
    ..._u(
      'ku-s3',
      'U1M-77120',
      'YAMAHA',
      'U1M',
      lot: 'nk-58',
      lotText: 'EP 58',
      received: '2026-05-28',
      sale: 'delivered',
      orderId: 'dh-120',
      cost: 17000000,
      yen: 76000,
      invoiceYen: 74000,
    ),
    'sold_price': 24900000,
    'delivered_at': '2026-10-28',
    'customer_id': 'kh-120',
    // Hóa đơn tạo trong tháng 10 (đã khoá sổ): chọn nhiều báo bỏ qua.
    'invoice': {
      'status': 'created',
      'no': '0001190',
      'date': '2026-10-28',
      'price': 24900000,
      'vr': '10',
    },
  },
  {
    // Khách trả 01/12 (TH-0009): về Còn bán ở Kho chính.
    ..._u(
      'ku-s4',
      '2210744',
      'KAWAI',
      'KS-2F',
      source: 'manual',
      received: '2026-10-02',
      returnedAt: '2026-12-01',
      cost: 21000000,
    ),
  },
];

/// Tỉ lệ ₫/¥ của lô (giá Invoice theo lô khi chưa điền tỉ giá).
const _lotRates = {'nk-58': 178.5, 'nk-61': 181.2};

Map<String, dynamic> _xkLine(
  String unitId,
  int price, {
  bool returned = false,
}) {
  final u = _unitById(unitId)!;
  return {
    ..._unitLine(u),
    'brand': u['brand'],
    'model': u['model'],
    'lot_id': u['lot_id'],
    'lot_code': u['lot_text'],
    'price': price,
    'vat': 0,
    'revalue': 0,
    'returned': returned,
    'invoice': u['invoice'] ?? {'status': 'none'},
  };
}

/// Phiếu xuất XK của demo (Hàng đã giao) — mới nhất trước.
final _outDocs = <Map<String, dynamic>>[
  {
    'id': 'xk-204',
    'type': 'XK',
    'code': 'XK-0204',
    'date': '2026-12-05',
    'status': 'posted',
    'warehouse_id': 'w-main',
    'lines': [_xkLine('ku-s1', 42000000)],
    'qty_lines': [
      {
        'item_id': 'it-ghe',
        'name': 'Ghế piano BC-1',
        'brand': 'YAMAHA',
        'model': 'Ghế piano BC-1',
        'kind_id': 'k-acc',
        'qty': 2,
        'returned_qty': 0,
        'price': 1200000,
        'cost': 900000,
        'vat': 0,
      },
    ],
    'ref': {'order_id': 'dh-139'},
    'order_money': {'total': 44400000, 'paid': 24400000, 'due': 20000000},
    'by_name': 'Minh',
  },
  {
    'id': 'xk-203',
    'type': 'XK',
    'code': 'XK-0203',
    'date': '2026-12-03',
    'status': 'posted',
    'warehouse_id': 'w-main',
    'lines': [
      {..._xkLine('ku-s2', 31000000), 'vat': 2480000},
    ],
    'qty_lines': const <Object>[],
    'ref': {'order_id': 'dh-137'},
    'order_money': {'total': 33480000, 'paid': 33480000, 'due': 0},
    'by_name': 'Lan',
  },
  {
    'id': 'xk-198',
    'type': 'XK',
    'code': 'XK-0198',
    'date': '2026-11-28',
    'status': 'posted',
    'warehouse_id': 'w-main',
    'lines': [_xkLine('ku-s4', 31500000, returned: true)],
    'qty_lines': const <Object>[],
    'ref': {'order_id': 'dh-128'},
    'order_money': {'total': 0, 'paid': 0, 'due': 0},
    'by_name': 'Lan',
  },
  {
    'id': 'xk-180',
    'type': 'XK',
    'code': 'XK-0180',
    'date': '2026-10-28',
    'status': 'posted',
    'warehouse_id': 'w-main',
    'lines': [_xkLine('ku-s3', 24900000)],
    'qty_lines': const <Object>[],
    'ref': {'order_id': 'dh-120'},
    'order_money': {'total': 24900000, 'paid': 24900000, 'due': 0},
    'by_name': 'Minh',
  },
];

var _thSeq = 9;

/// Trần hoàn như `KhoOrderMoney::refundMax` (demo: không VAT theo %).
int _refundMax(String orderId, int value) {
  final m = _orderMoney[orderId];
  if (m == null) return 0;
  final v = value < m['paid']! - (m['total']! - value)
      ? value
      : m['paid']! - (m['total']! - value);
  return v < 0 ? 0 : v;
}

/// Giá trị hàng trả + kiểm như `KhoReturns::collect`; lỗi → 422 theo ô.
({int value, DemoResponse? error, List<Map<String, dynamic>> units})
_returnCollect(Map<String, dynamic> b) {
  final orderId = '${b['order_id'] ?? ''}';
  final doc = _outDocs
      .where((d) => (d['ref'] as Map)['order_id'] == orderId)
      .firstOrNull;
  if (doc == null) {
    return (
      value: 0,
      error: _fieldError('order_id', 'Không tìm thấy đơn.'),
      units: const [],
    );
  }
  var value = 0;
  final units = <Map<String, dynamic>>[];
  for (final id in (b['unit_ids'] as List? ?? const []).cast<String>()) {
    final l = (doc['lines'] as List)
        .cast<Map<String, dynamic>>()
        .where((x) => x['unit_id'] == id)
        .firstOrNull;
    if (l == null || l['returned'] == true) {
      return (
        value: 0,
        error: _fieldError('unit_ids', 'Cây không còn ở trạng thái Đã giao.'),
        units: const [],
      );
    }
    value += (l['price'] as int?) ?? 0;
    units.add(l);
  }
  final items = (b['items'] as List? ?? const []).cast<Map>();
  for (final (n, it) in items.indexed) {
    final l = (doc['qty_lines'] as List)
        .cast<Map<String, dynamic>>()
        .where((x) => x['item_id'] == it['item_id'])
        .firstOrNull;
    final qty = (it['qty'] as num?)?.toInt() ?? 0;
    final left = l == null
        ? 0
        : (l['qty'] as int) - ((l['returned_qty'] as int?) ?? 0);
    if (qty < 1 || qty > left) {
      return (
        value: 0,
        error: _fieldError(
          'items.$n.qty',
          'Số lượng trả vượt số đã giao trừ số đã trả.',
        ),
        units: const [],
      );
    }
    value += qty * ((l!['price'] as int?) ?? 0);
  }
  if (units.isEmpty && items.isEmpty) {
    return (
      value: 0,
      error: _fieldError('unit_ids', 'Chọn ít nhất một món khách trả.'),
      units: const [],
    );
  }
  return (value: value, error: null, units: units);
}

/// Một dòng màn Xuất hóa đơn VAT như `KhoSalesInvoices::row`.
Map<String, dynamic> _invoiceRow(Map<String, dynamic> u) {
  final inv = (u['invoice'] as Map?)?.cast<String, dynamic>() ?? const {};
  final status = inv['status'] == 'created' || inv['status'] == 'issued'
      ? inv['status'] as String
      : 'none';
  final jpy = (u['invoice_fx'] ?? u['fx']) as int?;
  final rateSet = inv['rate'] is num && (inv['rate'] as num) > 0;
  final lotRate = _lotRates[u['lot_id']];
  final rate = rateSet ? (inv['rate'] as num).toDouble() : lotRate;
  final vnd = jpy != null && rate != null
      ? (jpy * rate).round()
      : u['cost'] as int?;
  final price = inv['price'] as int?;
  final order = _demoOrders[u['order_id']];
  return {
    'id': u['id'],
    'brand': u['brand'],
    'model': u['model'],
    'serial': u['serial'],
    'kind_id': u['kind_id'],
    'lot_id': u['lot_id'],
    'lot_code': u['lot_text'],
    'sale': u['sale'],
    'order_id': u['order_id'],
    'customer_id': u['customer_id'],
    'customer_name': order?['customer_name'],
    'invoice_fx': jpy,
    'by_fx': u['invoice_fx'] == null && u['fx'] != null,
    'fx_currency': jpy == null ? null : 'JPY',
    'rate': rate,
    'rate_set': rateSet,
    'lot_rate': lotRate,
    'invoice_vnd': vnd,
    'sale_price': u['sold_price'] ?? u['order_price'],
    'invoice': {
      'status': status,
      'no': status == 'none' ? null : inv['no'],
      'date': status == 'none' ? null : inv['date'],
      'price': price,
      'vr': inv['vr'],
      'note': inv['note'],
    },
    'profit': price != null && vnd != null ? price - vnd : null,
    'sort': '${u['delivered_at'] ?? u['received_at'] ?? ''}',
  };
}

/// Cây của màn VAT theo lọc (`q`, `scope`, `lot_id`).
List<Map<String, dynamic>> _invoiceRows(DemoRequest req) {
  final scope = req.q('scope') ?? 'all';
  final lot = req.q('lot_id');
  final q = req.q('q')?.toLowerCase();
  final rows = [
    for (final u in [..._units, ..._soldUnits])
      if ((scope == 'in'
              ? _inStock(u)
              : scope == 'out'
              ? u['sale'] == 'delivered'
              : _inStock(u) || u['sale'] == 'delivered') &&
          (lot == null || u['lot_id'] == lot))
        _invoiceRow(u),
  ];
  return [
    for (final r in rows)
      if (q == null ||
          [
            r['brand'],
            r['model'],
            r['serial'],
            (r['invoice'] as Map)['no'],
            r['customer_name'],
          ].join(' ').toLowerCase().contains(q))
        r,
  ]..sort((a, b) => '${b['sort']}'.compareTo('${a['sort']}'));
}

/// Ghi hóa đơn của cây như `KhoSalesInvoices::save` (bỏ khoá rỗng).
void _saveInvoice(Map<String, dynamic> u, Map<String, Object?> next) {
  final clean = {
    for (final e in next.entries)
      if (e.value != null && e.value != '') e.key: e.value,
  };
  u['invoice'] = clean.isEmpty ? null : clean;
}

/// Hàng đã giao · Khách trả hàng · Xuất hóa đơn VAT (KHO-6). Mở trên web demo
/// bằng `?shell=1` → Kho › Xuất hàng (`/kho/out`, `/kho/returns`,
/// `/kho/vat`).
void registerKhoOutDemo(DemoRoutes r) {
  r.post('/kho/returns/preview', (req) {
    final c = _returnCollect(req.json);
    if (c.error case final e?) return e;
    final orderId = '${req.json['order_id']}';
    return ok({'value': c.value, 'refund_max': _refundMax(orderId, c.value)});
  });

  r.post('/kho/returns', (req) {
    final b = req.json;
    final date = '${b['date'] ?? '2026-12-07'}';
    if (_demoLocked(date)) return _fieldError('date', _demoLockedText);
    final c = _returnCollect(b);
    if (c.error case final e?) return e;
    // Bản Chính 5B-2: cây cần tân trang lại (`refurb_unit_ids`).
    final refurbIds = [
      for (final l in c.units)
        if ((b['refurb_unit_ids'] as List? ?? const []).contains(l['unit_id']))
          l['unit_id'],
    ];
    final orderId = '${b['order_id']}';
    final refund = (b['refund'] as num?)?.toInt() ?? 0;
    final max = _refundMax(orderId, c.value);
    if (refund > max) {
      return _fieldError(
        'refund',
        'Số tiền hoàn không được vượt ${_dots(max)} đ (phần khách đã trả cho '
            'hàng trả lại).',
      );
    }
    if (refund > 0 && b['account_id'] == null) {
      return _fieldError('account_id', 'Chọn tài khoản');
    }
    final doc = _outDocs.firstWhere(
      (d) => (d['ref'] as Map)['order_id'] == orderId,
    );
    final unitIds = (b['unit_ids'] as List? ?? const []).cast<String>();
    final items = (b['items'] as List? ?? const []).cast<Map>();
    for (final l in (doc['lines'] as List).cast<Map<String, dynamic>>()) {
      if (unitIds.contains(l['unit_id'])) {
        l['returned'] = true;
        _unitById(l['unit_id'])?['sale'] = 'available';
      }
    }
    final qtyLines = <Map<String, dynamic>>[];
    for (final it in items) {
      final l = (doc['qty_lines'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((x) => x['item_id'] == it['item_id']);
      final n = (it['qty'] as num).toInt();
      l['returned_qty'] = ((l['returned_qty'] as int?) ?? 0) + n;
      qtyLines.add({
        'item_id': l['item_id'],
        'name': l['name'],
        'qty': n,
        'price': l['price'],
        'cost': l['cost'],
      });
    }
    final m = _orderMoney[orderId];
    if (m != null) {
      m['total'] = m['total']! - c.value;
      m['paid'] = m['paid']! - refund;
      m['due'] = m['total']! - m['paid']! < 0 ? 0 : m['total']! - m['paid']!;
      doc['order_money'] = {
        'total': m['total'],
        'paid': m['paid'],
        'due': m['due'],
      };
    }
    _thSeq++;
    final th = {
      'id': 'th-$_thSeq',
      'type': 'TH',
      'code': 'TH-${_thSeq.toString().padLeft(4, '0')}',
      'date': date,
      'status': 'posted',
      'warehouse_id': b['warehouse_id'] ?? 'w-main',
      'lines': [
        for (final l in c.units)
          {
            'unit_id': l['unit_id'],
            'name': l['name'],
            'serial': l['serial'],
            'price': l['price'],
            'cost': l['cost'],
          },
      ],
      'qty_lines': qtyLines,
      'reason': b['reason'],
      'by_name': 'Bạn',
      'ref': {'order_id': orderId},
      'meta': {
        'refund': refund,
        'value': c.value,
        'account_id': b['account_id'],
        'reset_refurb': refurbIds.isNotEmpty,
        if (refurbIds.isNotEmpty)
          'refurb_reset': {
            'created': {for (final id in refurbIds) '$id': 't-new'},
            'skipped': <String, String>{},
          },
      },
    };
    _ops.add(th);
    return created(th);
  });

  // ---- Bản Chính 5B-2: huỷ / xin huỷ / duyệt huỷ chung + nhận chuyển kho.
  // Vai demo có `kho.close`: huỷ ngay.
  Map<String, dynamic>? anyDoc(String? id) =>
      _allInDocs().where((x) => x['id'] == id).firstOrNull;
  DemoResponse cancelDoc(Map<String, dynamic> d) {
    if (d['type'] == 'PM') {
      _purchases.remove(d);
    } else {
      if (d['type'] == 'DC' && d['status'] == 'posted') {
        _dcApply(d, undo: true);
      }
      d['status'] = 'cancelled';
    }
    d['void_request'] = null;
    return ok({'doc': d, 'requested': false});
  }

  r.post('/kho/docs/{id}/void-request', (req) {
    final reason = '${req.json['reason'] ?? ''}'.trim();
    if (reason.length < 3) {
      return _fieldError('reason', 'Ghi lý do, ít nhất 3 ký tự.');
    }
    final d = anyDoc(req.params['id']);
    if (d == null) return notFound();
    if (d['status'] == 'cancelled') return _fieldError('id', 'Phiếu đã huỷ.');
    return cancelDoc(d);
  });

  // Yêu cầu đang chờ: `void_request` mới hoặc `meta.cancel_request` cũ (DC).
  Map? pendingOf(Map<String, dynamic> d) {
    final v = d['void_request'];
    if (v is Map && v['status'] == 'pending') return v;
    final c = (d['meta'] as Map?)?['cancel_request'];
    return c is Map && c['approved'] != true ? c : null;
  }

  r.post('/kho/docs/{id}/void-request/approve', (req) {
    final d = anyDoc(req.params['id']);
    if (d == null) return notFound();
    if (pendingOf(d) == null) {
      return _fieldError('id', 'Phiếu này không có yêu cầu huỷ đang chờ.');
    }
    (d['meta'] as Map?)?['cancel_request'] = null;
    cancelDoc(d);
    return ok(d);
  });

  r.post('/kho/docs/{id}/void-request/reject', (req) {
    final d = anyDoc(req.params['id']);
    if (d == null) return notFound();
    final v = pendingOf(d);
    if (v == null) {
      return _fieldError('id', 'Phiếu này không có yêu cầu huỷ đang chờ.');
    }
    (d['meta'] as Map?)?['cancel_request'] = null;
    d['void_request'] = {
      ...v,
      'status': 'rejected',
      'decided_by': 'u-admin',
      'decide_note': req.json['note'],
    };
    return ok(d);
  });

  // Bản Chính 5B-3: điền giá phiếu NK / PM chờ giá → ghi sổ.
  r.put('/kho/docs/{id}/prices', (req) {
    final d = anyDoc(req.params['id']);
    if (d == null) return notFound();
    if (d['status'] != 'awaiting_price') {
      return _fieldError('id', 'Phiếu này không chờ giá.');
    }
    final prices = (req.json['prices'] as List? ?? const []).cast<num>();
    final lines = ((d['type'] == 'NK' ? d['qty_lines'] : d['lines']) as List)
        .cast<Map>();
    if (prices.length != lines.length) {
      return _fieldError('prices', 'Cần đúng ${lines.length} giá.');
    }
    for (final (i, l) in lines.indexed) {
      l['price'] = prices[i].round();
    }
    d['status'] = 'posted';
    return ok(d);
  });

  r.post('/kho/docs/{id}/receive', (req) {
    final d = _opById(req.params['id']);
    if (d == null || d['type'] != 'CK') return notFound();
    if (d['status'] != 'in_transit') {
      return _fieldError('id', 'Phiếu không còn chờ nhận.');
    }
    final mu = (req.json['missing_unit_ids'] as List? ?? const []).toSet();
    final mi = (req.json['missing_item_ids'] as List? ?? const []).toSet();
    final lines = (d['lines'] as List).cast<Map>();
    final qty = (d['qty_lines'] as List).cast<Map>();
    d['status'] = 'posted';
    d['lines'] = [
      for (final l in lines)
        if (!mu.contains(l['unit_id'])) l,
    ];
    d['qty_lines'] = [
      for (final l in qty)
        if (!mi.contains(l['item_id'])) l,
    ];
    (d['meta'] as Map)['received'] = {
      'by': 'u-admin',
      'on': '2026-12-07',
      'note': req.json['note'],
      'missing': [
        for (final l in lines)
          if (mu.contains(l['unit_id'])) l,
        for (final l in qty)
          if (mi.contains(l['item_id'])) l,
      ],
    };
    return ok(d);
  });

  r.get('/kho/invoices', (req) {
    final base = _invoiceRows(req);
    final tab = req.q('status');
    final rows = tab == null
        ? base
        : [
            for (final x in base)
              if ((x['invoice'] as Map)['status'] == tab) x,
          ];
    final counts = {'all': base.length, 'none': 0, 'created': 0, 'issued': 0};
    final kpi = {
      'none_vnd': 0,
      'created_price': 0,
      'issued_price': 0,
      'vnd': 0,
    };
    var jpy = 0;
    for (final x in base) {
      final inv = x['invoice'] as Map;
      final st = inv['status'] as String;
      counts[st] = counts[st]! + 1;
      jpy += (x['invoice_fx'] as int?) ?? 0;
      kpi['vnd'] = kpi['vnd']! + ((x['invoice_vnd'] as int?) ?? 0);
      if (st == 'none') {
        kpi['none_vnd'] = kpi['none_vnd']! + ((x['invoice_vnd'] as int?) ?? 0);
      } else {
        kpi['${st}_price'] =
            kpi['${st}_price']! + ((inv['price'] as int?) ?? 0);
      }
    }
    final perPage = req.qInt('per_page', 50).clamp(5, 100);
    final page = req.qInt('page', 1).clamp(1, 1000);
    final start = (page - 1) * perPage;
    final slice = start >= rows.length
        ? const <Map<String, dynamic>>[]
        : rows.sublist(start, (start + perPage).clamp(0, rows.length));
    return DemoResponse(200, {
      'data': slice,
      'meta': {
        'total': rows.length,
        'page': page,
        'per_page': perPage,
        'counts': counts,
        'kpi': {
          ...kpi,
          'fx': {if (jpy > 0) 'JPY': jpy},
        },
        'truncated': false,
      },
    });
  });

  r.put('/kho/units/{id}/invoice', (req) {
    final u = _unitById(req.params['id']);
    if (u == null) return notFound();
    final b = req.json;
    final old = (u['invoice'] as Map?)?.cast<String, dynamic>() ?? const {};
    if (old['date'] is String && _demoLocked(old['date'] as String)) {
      return _fieldError('date', _demoLockedText);
    }
    Object? pick(String k) => b.containsKey(k) ? b[k] : old[k];
    var status =
        b['status'] as String? ??
        (old['status'] == 'created' || old['status'] == 'issued'
            ? old['status'] as String
            : 'none');
    if (!b.containsKey('status') &&
        status == 'none' &&
        '${b['no'] ?? ''}'.trim().isNotEmpty) {
      status = 'created';
    }
    final next = <String, Object?>{
      'note': pick('note'),
      'rate': pick('rate'),
      'price': pick('price'),
      'vr': pick('vr'),
    };
    if (status != 'none') {
      final date = '${pick('date') ?? '2026-12-07'}';
      if (_demoLocked(date)) return _fieldError('date', _demoLockedText);
      next.addAll({'status': status, 'no': pick('no'), 'date': date});
    }
    _saveInvoice(u, next);
    return ok(_invoiceRow(u));
  });

  r.post('/kho/units/invoice-mark', (req) {
    final ids = (req.json['ids'] as List? ?? const []).cast<String>();
    final issued = req.json['issued'] == true;
    var updated = 0, locked = 0;
    for (final id in ids) {
      final u = _unitById(id);
      if (u == null) continue;
      final inv = (u['invoice'] as Map?)?.cast<String, dynamic>() ?? {};
      final date = '${inv['date'] ?? ''}';
      if ((date.isNotEmpty && _demoLocked(date)) ||
          (issued && date.isEmpty && _demoLocked('2026-12-07'))) {
        locked++;
        continue;
      }
      if (issued == (inv['status'] == 'issued')) continue;
      final next = <String, Object?>{
        'note': inv['note'],
        'rate': inv['rate'],
        'price': inv['price'],
        'vr': inv['vr'],
        if (issued) ...{
          'status': 'issued',
          'no': inv['no'],
          'date': date.isEmpty ? '2026-12-07' : date,
        },
      };
      _saveInvoice(u, next);
      updated++;
    }
    return ok({'updated': updated, 'locked': locked});
  });

  r.post('/kho/units/invoice-rate', (req) {
    final b = req.json;
    final rate = (b['rate'] as num?)?.toDouble();
    final tab = b['status'] as String?;
    final onlyEmpty = b['only_empty'] == true;
    final rows = _invoiceRows(
      DemoRequest(
        method: 'GET',
        path: '/kho/invoices',
        params: const {},
        query: {
          for (final k in const ['q', 'scope', 'lot_id'])
            if (b[k] != null) k: '${b[k]}',
        },
        body: null,
      ),
    );
    var updated = 0;
    for (final x in rows) {
      final inv = x['invoice'] as Map;
      if ((tab != null && inv['status'] != tab) ||
          (onlyEmpty && x['rate_set'] == true)) {
        continue;
      }
      final u = _unitById(x['id'])!;
      final old = (u['invoice'] as Map?)?.cast<String, dynamic>() ?? {};
      _saveInvoice(u, {...old, 'rate': rate});
      updated++;
    }
    return ok({'updated': updated});
  });
}

/// `42000000` thành `42.000.000` (câu lỗi demo).
String _dots(int n) =>
    '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

// ---------------- KHO-7: Báo cáo kho + Danh sách kho ----------------

/// Kho của demo (`/kho/meta` của Nhập khẩu đọc cùng danh sách): sửa được ở
/// Danh sách kho.
final khoDemoWarehouses = <Map<String, dynamic>>[
  {
    'id': 'w-main',
    'name': 'Kho chính',
    'addr': '12 Nguyễn Văn Linh',
    'is_default': true,
    'off': false,
  },
  {
    'id': 'w-q7',
    'name': 'Kho Q7',
    'addr': 'Phú Mỹ Hưng',
    'is_default': false,
    'off': false,
  },
];

/// Từ 2 kho đang dùng (API `KhoSetup::multiWarehouse`).
bool khoDemoMultiWarehouse() =>
    khoDemoWarehouses.where((w) => w['off'] != true).length >= 2;

/// "YAMAHA U3H · 2076942" của một cây demo (Vật tư xưởng VIEC-5 — lượt xuất
/// cho cây, như `KhoMaterials::withUnits`); không thấy cây → null.
String? khoDemoUnitLabel(String id) {
  final u = _units.where((x) => x['id'] == id).firstOrNull;
  if (u == null) return null;
  final name = '${u['brand'] ?? ''} ${u['model'] ?? ''}'.trim();
  final serial = '${u['serial'] ?? ''}';
  return serial.isEmpty ? name : '$name · $serial';
}

var _whSeq = 2;
final _sellerWarehouses = <String, List<String>>{};

/// Nhãn loại chứng từ như API `DocTypes`.
const _docLabels = {
  'LO': 'Nhận lô',
  'PM': 'Mua trong nước',
  'NL': 'Nhập lẻ',
  'TH': 'Khách trả',
  'XK': 'Xuất bán',
  'NK': 'Nhập hàng mới',
  'CK': 'Chuyển kho',
};

/// Một chuyển động của sổ demo (cây hoặc hàng mới).
typedef _Move = ({
  String date,
  String docId,
  String code,
  String type,
  String kindId,
  String rowKey,
  String rowLabel,
  bool byQty,
  String warehouseId,
  int qtyIn,
  int qtyOut,
  int value,
  Map<String, Object?> note,
});

/// Sổ demo: nhập / xuất của mọi cây (tồn + đã giao) và sổ hàng mới.
List<_Move> _moves({bool byItem = false}) {
  final out = <_Move>[];
  for (final u in [..._units, ..._soldUnits]) {
    final kind = '${u['kind_id']}';
    final key = byItem ? 'm:${u['brand']}|${u['model']}' : kind;
    final label = byItem
        ? '${u['brand']} ${u['model']}'
        : _kindsFull.firstWhere(
                (k) => k['id'] == kind,
                orElse: () => {'name': kind},
              )['name']
              as String;
    final cost = (u['cost'] as int?) ?? 0;
    final type = switch (u['source']) {
      'buyback' => 'PM',
      'manual' => 'NL',
      _ => 'LO',
    };
    final id = '${u['id']}';
    out.add((
      date: '${u['received_at']}',
      docId: 'doc-$id',
      code: type == 'LO' ? 'LO-${u['lot_text'] ?? ''}' : '$type-$id',
      type: type,
      kindId: kind,
      rowKey: key,
      rowLabel: label,
      byQty: false,
      warehouseId: '${u['warehouse_id']}',
      qtyIn: 1,
      qtyOut: 0,
      value: cost,
      note: {
        if (type == 'LO') 'lot_id': u['lot_id'],
        if (type == 'LO') 'lot_code': u['lot_text'],
      },
    ));
    if (u['delivered_at'] case final String d) {
      out.add((
        date: d,
        docId: 'xk-$id',
        code: 'XK-$id',
        type: 'XK',
        kindId: kind,
        rowKey: key,
        rowLabel: label,
        byQty: false,
        warehouseId: '${u['warehouse_id']}',
        qtyIn: 0,
        qtyOut: 1,
        value: cost,
        note: {'order_id': u['order_id'], 'order_code': 'DH-${u['order_id']}'},
      ));
    }
  }
  for (final e in _itemLedger.entries) {
    final i = _items.firstWhere((x) => x['id'] == e.key);
    final kind = '${i['kind_id']}';
    for (final r in e.value) {
      if ('${r['kind']}'.startsWith('transfer')) continue;
      out.add((
        date: '${r['date']}',
        docId: '${r['doc_id']}',
        code: '${r['doc_code']}',
        type: '${r['doc_type']}',
        kindId: kind,
        rowKey: byItem ? 'i:${e.key}' : kind,
        rowLabel: byItem
            ? _itemName(i)
            : _kindsFull.firstWhere(
                    (k) => k['id'] == kind,
                    orElse: () => {'name': kind},
                  )['name']
                  as String,
        byQty: true,
        warehouseId: '${r['warehouse_id']}',
        qtyIn: r['qty_in'] as int,
        qtyOut: r['qty_out'] as int,
        value: (r['value_in'] as int) + (r['value_out'] as int),
        note: r['doc_type'] == 'XK'
            ? const {'order_code': 'DH-2026-0139'}
            : const <String, Object?>{},
      ));
    }
  }
  return out;
}

({String from, String to, String? wh, String? kind}) _period(DemoRequest req) {
  final today = DateTime.now();
  final iso =
      '${today.year}-${today.month.toString().padLeft(2, '0')}-'
      '${today.day.toString().padLeft(2, '0')}';
  return (
    from: req.q('from') ?? '${iso.substring(0, 8)}01',
    to: req.q('to') ?? iso,
    wh: req.q('warehouse_id'),
    kind: req.q('kind_id'),
  );
}

Map<String, dynamic> _nxt(DemoRequest req) {
  final p = _period(req);
  final byItem = req.q('group') == 'item';
  final rows = <String, Map<String, dynamic>>{};
  Map<String, dynamic> qv() => {'qty': 0, 'value': 0};
  for (final m in _moves(byItem: byItem)) {
    if (p.wh != null && m.warehouseId != p.wh) continue;
    if (p.kind != null && m.kindId != p.kind) continue;
    if (m.date.compareTo(p.to) > 0) continue;
    final r = rows.putIfAbsent(
      m.rowKey,
      () => {
        'key': m.rowKey,
        'tracking': m.byQty ? 'qty' : 'unit',
        'kind_id': m.kindId,
        'kind_name': _kindsFull.firstWhere(
          (k) => k['id'] == m.kindId,
          orElse: () => {'name': ''},
        )['name'],
        'label': m.rowLabel,
        'opening': qv(),
        'in': qv(),
        'out': qv(),
        'revalue': {'value': 0},
        'closing': qv(),
        'docs': <String, Map<String, dynamic>>{},
      },
    );
    void add(String k, int qty, int value) {
      final b = r[k] as Map<String, dynamic>;
      b['qty'] = (b['qty'] as int) + qty;
      b['value'] = (b['value'] as int) + value;
    }

    final d = m.qtyIn - m.qtyOut;
    final v = m.qtyIn > 0 ? m.value : -m.value;
    if (m.date.compareTo(p.from) < 0) {
      add('opening', d, v);
    } else {
      final col = m.qtyIn > 0 ? 'in' : 'out';
      add(col, m.qtyIn + m.qtyOut, m.value);
      final docs = r['docs'] as Map<String, Map<String, dynamic>>;
      final t = docs.putIfAbsent(
        m.type,
        () => {
          'type': m.type,
          'label': _docLabels[m.type] ?? m.type,
          'in': qv(),
          'out': qv(),
        },
      );
      final b = t[col] as Map<String, dynamic>;
      b['qty'] = (b['qty'] as int) + m.qtyIn + m.qtyOut;
      b['value'] = (b['value'] as int) + m.value;
    }
    add('closing', d, v);
  }
  final list = [
    for (final r in rows.values)
      {...r, 'docs': (r['docs'] as Map).values.toList()},
  ];
  int sum(String tracking, String k) => list
      .where((r) => r['tracking'] == tracking)
      .fold(0, (a, r) => a + ((r[k] as Map)['qty'] as int));
  int val(String k) =>
      list.fold(0, (a, r) => a + ((r[k] as Map)['value'] as int));
  return {
    'from': p.from,
    'to': p.to,
    'group': byItem ? 'item' : 'kind',
    'transfers_netted': p.wh == null && khoDemoMultiWarehouse(),
    'rows': list,
    'totals': {
      'unit': {
        for (final k in const ['opening', 'in', 'out', 'closing'])
          k: sum('unit', k),
      },
      'qty': {
        for (final k in const ['opening', 'in', 'out', 'closing'])
          k: sum('qty', k),
      },
      'value': {
        for (final k in const ['opening', 'in', 'out', 'closing']) k: val(k),
        'revalue': 0,
        'revalue_on_sold': 0,
      },
    },
  };
}

DemoResponse _nxtDocs(DemoRequest req) {
  final p = _period(req);
  final row = req.q('row');
  final col = req.q('col');
  final type = req.q('doc_type');
  if (row == null || col == null) return _fieldError('row', 'Thiếu ô.');
  final list = [
    for (final m in _moves(byItem: req.q('group') == 'item'))
      if (m.rowKey == row &&
          (p.wh == null || m.warehouseId == p.wh) &&
          m.date.compareTo(p.from) >= 0 &&
          m.date.compareTo(p.to) <= 0 &&
          (col == 'in' ? m.qtyIn > 0 : col == 'out' && m.qtyOut > 0) &&
          (type == null || m.type == type))
        m,
  ]..sort((a, b) => b.date.compareTo(a.date));
  final perPage = req.qInt('per_page', 50).clamp(5, 100);
  final page = req.qInt('page', 1).clamp(1, 1000);
  final start = (page - 1) * perPage;
  final slice = start >= list.length
      ? const <_Move>[]
      : list.sublist(start, (start + perPage).clamp(0, list.length));
  return DemoResponse(200, {
    'success': true,
    'data': [
      for (final m in slice)
        {
          'doc_id': m.docId,
          'code': m.code,
          'type': m.type,
          'type_label': _docLabels[m.type] ?? m.type,
          'date': m.date,
          'note': m.note,
          'qty': m.qtyIn + m.qtyOut,
          'value': m.value,
        },
    ],
    'meta': {
      'total': list.length,
      'page': page,
      'per_page': perPage,
      'sum': {
        'qty': list.fold<int>(0, (a, m) => a + m.qtyIn + m.qtyOut),
        'value': list.fold<int>(0, (a, m) => a + m.value),
      },
    },
  });
}

Map<String, dynamic> _flow(DemoRequest req) {
  final nxt = _nxt(req);
  Map<String, dynamic> side(String tracking) {
    final rows = (nxt['rows'] as List).cast<Map<String, dynamic>>().where(
      (r) => r['tracking'] == tracking,
    );
    final ins = <String, Map<String, dynamic>>{};
    final outs = <String, Map<String, dynamic>>{};
    int o = 0, ov = 0, c = 0, cv = 0;
    for (final r in rows) {
      o += (r['opening'] as Map)['qty'] as int;
      ov += (r['opening'] as Map)['value'] as int;
      c += (r['closing'] as Map)['qty'] as int;
      cv += (r['closing'] as Map)['value'] as int;
      for (final d in (r['docs'] as List).cast<Map<String, dynamic>>()) {
        for (final (k, into) in [('in', ins), ('out', outs)]) {
          final q = (d[k] as Map)['qty'] as int;
          if (q == 0) continue;
          final b = into.putIfAbsent(
            '${d['type']}',
            () => {
              'type': d['type'],
              'label': d['label'],
              'qty': 0,
              'value': 0,
            },
          );
          b['qty'] = (b['qty'] as int) + q;
          b['value'] = (b['value'] as int) + ((d[k] as Map)['value'] as int);
        }
      }
    }
    return {
      'opening': {'qty': o, 'value': ov},
      'closing': {'qty': c, 'value': cv},
      'in': ins.values.toList(),
      'out': outs.values.toList(),
      'revalue': {'value': 0},
    };
  }

  final lots = <String, Map<String, dynamic>>{};
  for (final u in [..._units, ..._soldUnits]) {
    final id = u['lot_id'] as String?;
    if (id == null) continue;
    final l = lots.putIfAbsent(
      id,
      () => {
        'id': id,
        'code': u['lot_text'] ?? id,
        'status': 'received',
        'received_at': u['received_at'],
        'late_days': 0,
        'units': 0,
        'coming': 0,
        'pre': 0,
        'in_stock': 0,
        'held': 0,
        'delivered': 0,
        'returned': 0,
        'written_off': 0,
        'news': 0,
        'news_coming': 0,
      },
    );
    void inc(String k) => l[k] = (l[k] as int) + 1;
    inc('units');
    if (u['sale'] == 'available') inc('in_stock');
    if (u['sale'] == 'reserved') inc('held');
    if (u['sale'] == 'delivered') inc('delivered');
  }
  return {
    'from': nxt['from'],
    'to': nxt['to'],
    'transfers_netted': nxt['transfers_netted'],
    'unit': side('unit'),
    'qty': side('qty'),
    'incoming': {
      'units': 24,
      'pre': 3,
      'news': 2,
      'lots': [
        {'id': 'nk-64', 'code': 'EP 64', 'units': 24, 'pre': 3, 'news': 2},
      ],
    },
    'lots': lots.values.toList(),
  };
}

Map<String, dynamic> _agedReport(DemoRequest req) {
  final wh = req.q('warehouse_id');
  final kind = req.q('kind_id');
  const edges = [30, 90, 180, 365];
  int bucket(int days) {
    for (final (i, e) in edges.indexed) {
      if (days <= e) return i;
    }
    return 4;
  }

  final stock = [
    for (final u in _units)
      if (_inStock(u) &&
          (wh == null || u['warehouse_id'] == wh) &&
          (kind == null || u['kind_id'] == kind))
        u,
  ];
  final counts = List.filled(5, 0);
  var over = 0, overValue = 0, days = 0;
  final units = <Map<String, dynamic>>[];
  for (final u in stock) {
    final d = u['days'] as int;
    days += d;
    counts[bucket(d)]++;
    final od = d - (u['aged_days'] as int);
    if (od > 0) {
      over++;
      overValue += (u['cost'] as int?) ?? 0;
      units.add({
        ..._present(u),
        'over_days': od,
        'since': u['returned_at'] ?? u['received_at'],
        'since_return': u['returned_at'] != null,
      });
    }
  }
  units.sort((a, b) => (b['over_days'] as int) - (a['over_days'] as int));
  final kinds = <String, Map<String, dynamic>>{};
  for (final u in stock) {
    final k = kinds.putIfAbsent(
      '${u['kind_id']}',
      () => {
        'kind_id': u['kind_id'],
        'kind_name': _kindsFull.firstWhere(
          (x) => x['id'] == u['kind_id'],
          orElse: () => {'name': ''},
        )['name'],
        'threshold': u['aged_days'],
        'qty': 0,
        'counts': List.filled(5, 0),
        'over': {'qty': 0, 'value': 0},
      },
    );
    k['qty'] = (k['qty'] as int) + 1;
    (k['counts'] as List<int>)[bucket(u['days'] as int)]++;
  }
  return {
    'as_of': _period(req).to,
    'buckets': [
      for (final (i, e) in [0, 31, 91, 181, 366].indexed)
        {'from': e, 'to': i < 4 ? edges[i] : null},
    ],
    'kinds': kinds.values.toList(),
    'totals': {
      'qty': stock.length,
      'counts': counts,
      'over': {'qty': over, 'value': overValue},
      'over_180': {'qty': counts[3] + counts[4], 'value': 0},
      'avg_days': stock.isEmpty ? null : (days / stock.length).round(),
    },
    'units': units,
    'units_total': units.length,
    'items': [
      {
        'id': 'it-p145',
        'code': 'N-0002',
        'name': 'YAMAHA P-145 Đen',
        'kind_id': 'k-new',
        'qty': 6,
        'value': 54000000,
        'since': '2026-08-20',
        'since_sale': false,
        'days': 110,
        'threshold': 90,
        'over_days': 20,
      },
    ],
    'items_total': 1,
  };
}

Map<String, dynamic> _whStats() {
  final out = <String, Map<String, int>>{};
  Map<String, int> of(String id) =>
      out.putIfAbsent(id, () => {'units': 0, 'items': 0, 'value': 0});
  for (final u in _units.where(_inStock)) {
    final s = of('${u['warehouse_id']}');
    s['units'] = s['units']! + 1;
    s['value'] = s['value']! + ((u['cost'] as int?) ?? 0);
  }
  for (final i in _items) {
    for (final st in (i['stock'] as List).cast<Map<String, dynamic>>()) {
      final s = of('${st['warehouse_id']}');
      final q = st['qty'] as int;
      s['items'] = s['items']! + q;
      s['value'] = s['value']! + q * ((i['avg_cost'] as int?) ?? 0);
    }
  }
  return out;
}

bool _whHasStock(String id) {
  final s = _whStats()[id];
  return s != null && (s['units']! > 0 || s['items']! > 0);
}

String? _whNameTaken(String name, String? except) {
  final key = _demoKey([name]);
  for (final w in khoDemoWarehouses) {
    if (w['id'] != except && _demoKey([w['name']]) == key) {
      return 'Đã có kho tên này.';
    }
  }
  return null;
}

/// Báo cáo kho + Danh sách kho (KHO-7). Đăng ký TRƯỚC `registerKhoDemo`:
/// `/kho/units/work-summary` phải khớp trước `/kho/units/{id}`.
void registerKhoReportsDemo(DemoRoutes r) {
  r.get('/kho/reports/nxt', (req) => ok(_nxt(req)));
  r.get('/kho/reports/nxt/docs', _nxtDocs);
  r.get('/kho/reports/flow', (req) => ok(_flow(req)));
  r.get('/kho/reports/aged', (req) => ok(_agedReport(req)));
  r.get('/kho/units/work-summary', (_) {
    final out = {'none': 0, 'todo': 0, 'doing': 0, 'done': 0, 'issue': 0};
    for (final u in _units.where(_inStock)) {
      final s = _workState(u);
      out[s] = (out[s] ?? 0) + 1;
    }
    return ok(out);
  });
  r.get('/kho/warehouses', (_) => ok(khoDemoWarehouses));
  r.post('/kho/warehouses', (req) {
    final name = '${req.json['name'] ?? ''}'.trim();
    if (name.isEmpty) return _fieldError('name', 'Nhập tên kho.');
    if (name.length > 60) {
      return _fieldError('name', 'Tên kho tối đa 60 ký tự.');
    }
    if (_whNameTaken(name, null) case final m?) return _fieldError('name', m);
    final w = {
      'id': 'w-${++_whSeq}',
      'name': name,
      'addr': req.json['addr'],
      'is_default': false,
      'off': false,
    };
    khoDemoWarehouses.add(w);
    return DemoResponse(201, {'success': true, 'data': w});
  });
  r.put('/kho/warehouses/{id}', (req) {
    final w = khoDemoWarehouses
        .where((x) => x['id'] == req.params['id'])
        .firstOrNull;
    if (w == null) return _fieldError('id', 'Không tìm thấy.');
    final b = req.json;
    if (b['name'] is String) {
      final name = (b['name'] as String).trim();
      if (name.isEmpty) return _fieldError('name', 'Nhập tên kho.');
      if (_whNameTaken(name, w['id'] as String) case final m?) {
        return _fieldError('name', m);
      }
      w['name'] = name;
    }
    if (b.containsKey('addr')) w['addr'] = b['addr'];
    if (b['off'] is bool && b['off'] != w['off']) {
      if (b['off'] == true) {
        if (w['is_default'] == true) {
          return _fieldError('off', 'Kho mặc định không ngừng dùng được.');
        }
        if (_whHasStock(w['id'] as String)) {
          return _fieldError(
            'off',
            'Kho còn hàng: chuyển hết hàng sang kho khác trước.',
          );
        }
      }
      w['off'] = b['off'];
    }
    return ok(w);
  });
  r.delete('/kho/warehouses/{id}', (req) {
    final w = khoDemoWarehouses
        .where((x) => x['id'] == req.params['id'])
        .firstOrNull;
    if (w == null) return _fieldError('id', 'Không tìm thấy.');
    if (w['is_default'] == true) {
      return _fieldError('id', 'Kho mặc định không xoá được.');
    }
    if (_whHasStock(w['id'] as String)) {
      return _fieldError('id', 'Kho còn hàng, không xoá được.');
    }
    khoDemoWarehouses.remove(w);
    return ok({'deleted': true});
  });
  r.get(
    '/kho/settings',
    (_) => ok({
      'prefixes': const <String, String>{},
      'seller_warehouses': _sellerWarehouses,
      'transfer_confirm': _transferConfirm,
    }),
  );
  r.put('/kho/settings', (req) {
    if (req.json['transfer_confirm'] case final bool on) _transferConfirm = on;
    final raw = req.json['seller_warehouses'];
    if (raw is Map) {
      final valid = {for (final w in khoDemoWarehouses) w['id']};
      for (final MapEntry(:key, :value) in raw.entries) {
        final ids = [for (final v in value as List) '$v'];
        if (!ids.every(valid.contains)) {
          return _fieldError('seller_warehouses', 'Kho không dùng được.');
        }
        _sellerWarehouses['$key'] = ids;
      }
    }
    return ok({
      'prefixes': const <String, String>{},
      'seller_warehouses': _sellerWarehouses,
      'transfer_confirm': _transferConfirm,
    });
  });
}
