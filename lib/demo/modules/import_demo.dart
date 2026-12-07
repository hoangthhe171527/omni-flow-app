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
  String? note,
  List<Map<String, String>> log = const [],
  String? orderedAt,
  Map<String, Object?>? reclose,
  int? invoiceYen,
  String? inco,
  int pre = 0,
  String? invoice,
  List<Map<String, dynamic>> items = const [],
  List<Map<String, dynamic>> news = const [],
  bool closed = false,
  double? closedRate,
  List<Map<String, dynamic>> files = const [],
  String presaleMode = 'none',
}) => {
  'id': id,
  'code': code,
  'supplier_name': supplier,
  'supplier_id': _supplierIds[supplier],
  'invoice': ?invoice,
  'presale_mode': presaleMode,
  'presale_sales': <String>[],
  'files': [
    for (final f in files) {...f},
  ],
  'rate': 186.0,
  'applied_rate': 186.0,
  'closed_rate': ?closedRate,
  'items': [
    for (final i in items) {...i},
  ],
  'news': [
    for (final n in news) {...n},
  ],
  'ordered_at': ?orderedAt,
  'reclose': ?reclose,
  'invoice_yen': ?invoiceYen,
  'inco': ?inco,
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
    'forwarder_name': switch (forwarder) {
      'fw-saomai' => 'Sao Mai',
      'fw-vinatrans' => 'Vinatrans',
      _ => null,
    },
    'note': ?note,
    'log': [...log],
  },
  'proc_done': [
    for (final k in manual) {'key': k, 'at': '2026-11-26'},
  ],
  'totals': {
    'units': items.isEmpty ? units : items.length,
    'news_qty': news.fold<int>(0, (s, n) => s + (n['qty'] as int)),
    'pre': pre,
    ...money,
  },
  'deposits': [...deposits],
  'costs': [
    for (final c in costs) {...c},
  ],
  'customs': {'status': ?customs},
  'closed': closed,
};

/// Hai khoản chia nhiều lô mẫu (NK-5, `split` của khoản lô).
const _spInsurance = {
  'id': 'sp-bh',
  'name': 'Bảo hiểm hàng hóa',
  'amount': 7810000,
  'by': 'yen',
};
const _spOutside = {
  'id': 'sp-ngoai',
  'name': 'Chi ngoài hải quan',
  'amount': 2200000,
  'by': 'units',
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
    note: 'Cont 40HC, hẹn kéo về kho sáng thứ Hai.',
    orderedAt: '2026-10-20',
    inco: 'FOB',
    invoiceYen: 2000000,
    pre: 3,
    log: const [
      {'stage': 'ordered', 'at': '2026-10-20'},
      {'stage': 'departed', 'at': '2026-11-14'},
      {'stage': 'on_board', 'at': '2026-11-15'},
      {'stage': 'at_port', 'at': '2026-11-28'},
    ],
    manual: ['s1|Sale Contract', 's2|Commercial Invoice'],
    // NK-3: cây để Nhập kho (một cây khách đã đặt trước).
    items: [
      _item('i63b-1', 'U1H', '4410031', color: 'Đen', yen: 126000),
      _item('i63b-2', 'U3H', '2076971', color: 'Đen', yen: 168000),
      _item('i63b-3', 'KS-2F', '', brand: 'KAWAI', yen: 98000),
      _item('i63b-4', 'U1H', '4415218', color: 'Đen', yen: 124000),
    ],
    files: [
      _file(
        'f63b-1',
        'Contract TG-2610.pdf',
        'contract',
        1258291,
        '2026-10-20',
      ),
      _file('f63b-2', 'INV-KM-2611.pdf', 'invoice', 430080, '2026-11-26'),
    ],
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
      // Khoản chia nhiều lô (NK-5): bảo hiểm theo tiền yên, chi ngoài hải
      // quan theo số món (còn dự kiến).
      _cost(
        'c63b-sp1',
        'Bảo hiểm hàng hóa (chia 2 lô)',
        vnd: 2860000,
        paid: '2026-12-05',
        cat: 'other',
        split: _spInsurance,
      ),
      {
        ..._cost(
          'c63b-sp2',
          'Chi ngoài hải quan (chia 2 lô)',
          vnd: 400000,
          cat: 'other',
          split: _spOutside,
        ),
        'date': '2026-11-20',
      },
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
        'Tiền hàng thanh toán ngoài · lần 1',
        jpy: 1440000,
        vnd: 233856000,
        paid: '2026-10-30',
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
      _cost(
        'c64-sp1',
        'Bảo hiểm hàng hóa (chia 2 lô)',
        vnd: 4950000,
        paid: '2026-12-05',
        cat: 'other',
        split: _spInsurance,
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
    costs: [
      {
        ..._cost(
          'c65-sp2',
          'Chi ngoài hải quan (chia 2 lô)',
          vnd: 1800000,
          cat: 'other',
          split: _spOutside,
        ),
        'date': '2026-11-20',
      },
    ],
  ),
  _lot(
    'nk-66',
    'EP 66',
    'ordered',
    'Tokyo Gakki',
    32,
    orderedAt: '2026-12-02',
    invoice: 'TG-2612-19',
    inco: 'FOB',
    pre: 1,
    presaleMode: 'sales',
    items: [
      {
        ..._item(
          'i66-1',
          'U1H',
          '4410038',
          color: 'Đen',
          yen: 126000,
          rt: 28900000,
        ),
        'ws': 27500000,
        'pre': {'order_id': 'dh-148', 'customer_id': 'kh-1', 'price': 28900000},
      },
      _item('i66-2', 'U3H', '2076971', color: 'Đen', yen: 168000, rt: 35500000),
      _item('i66-3', 'U3H', '5302211', color: 'Nâu', yen: 158000),
      _item('i66-4', 'KS-2F', '', brand: 'KAWAI', color: 'Đen', yen: 98000),
    ],
    news: [
      {
        'nid': 'n66-1',
        'kind_id': 'k-acc',
        'brand': 'Yamaha',
        'model': 'Ghế piano',
        'color': 'Đen',
        'qty': 10,
        'yen': 4500,
        'ws': 900000,
        'rt': 1200000,
        'received_qty': 0,
      },
    ],
  ),
  _lot(
    'nk-63',
    'EP 63',
    'received',
    'Tokyo Gakki',
    30,
    eta: '2026-11-25',
    etd: '2026-11-08',
    receivedAt: '2026-11-28',
    forwarder: 'fw-vinatrans',
    invoice: 'TG-2611-02',
    reclose: const {'reason': 'deposit', 'at': '2026-12-02'},
    // NK-3: biên bản kiểm đếm (một cây khác list, một cây báo thiếu) + chốt.
    items: [
      {
        ..._item('i63-1', 'U1H', '4402211', yen: 126000),
        'status': 'received',
        'unit_id': 'u-63-1',
      },
      {
        ..._item('i63-2', 'U3H', '2071180', yen: 168000),
        'status': 'received',
        'unit_id': 'u-63-2',
      },
      {
        ..._item('i63-3', 'K-300', 'F118421', brand: 'KAWAI', yen: 150000),
        'status': 'received',
        'unit_id': 'u-63-3',
        'actual': {'model': 'K-300', 'serial': 'F118424'},
      },
      {..._item('i63-4', 'U1H', '4402290', yen: 120000), 'status': 'missing'},
    ],
    money: {
      'goods_yen': 564000,
      'paid_yen': 564000,
      'due_yen': 0,
      'received_yen': 444000,
      'cost_basis_vnd': 94350000,
      'suggested_rate': 212.5,
      'per_unit_vnd': 0,
      'received': 3,
      'missing': 1,
      // Một khoản chưa trả → chốt phải ghi đè (artifact nk-close-override).
      'planned_costs': 1,
      'planned_vnd': 3200000,
      'yen_without_vnd': 0,
    },
    costs: [
      _cost(
        'c63-1',
        'Phí lưu bãi Vinatrans',
        vnd: 3200000,
        due: '2026-12-10',
        cat: 'port',
      ),
    ],
  ),
  // Chi phí nhập hàng (NK-5): lô về kho, trả đủ, không khoản dự kiến →
  // "Chốt được ngay".
  _lot(
    'nk-61',
    'EP 61',
    'received',
    'Kyushu Musical',
    8,
    eta: '2026-11-18',
    etd: '2026-11-02',
    receivedAt: '2026-11-21',
    orderedAt: '2026-10-08',
    invoice: 'KM-2610-04',
    invoiceYen: 1500000,
    money: {
      'goods_yen': 1600000,
      'paid_yen': 1600000,
      'due_yen': 0,
      'received_yen': 1600000,
      'cost_basis_vnd': 338240000,
      'suggested_rate': 211.4,
      'diff_vnd': 40640000,
      'received': 8,
      'planned_costs': 0,
      'yen_without_vnd': 0,
    },
    costs: [
      _cost(
        'c61-1',
        'Tiền hàng theo invoice',
        jpy: 1600000,
        vnd: 297600000,
        paid: '2026-11-05',
        cat: 'goods',
      ),
      _cost(
        'c61-2',
        'Thuế nhập khẩu',
        vnd: 24800000,
        paid: '2026-11-19',
        cat: 'duty',
      ),
      _cost(
        'c61-3',
        'Cước biển quốc tế',
        vnd: 15840000,
        paid: '2026-11-20',
        cat: 'sea',
      ),
    ],
  ),
  _lot(
    'nk-58',
    'EP 58',
    'received',
    'Kyushu Musical',
    24,
    receivedAt: '2026-09-20',
    closed: true,
    closedRate: 209.8,
    money: {'goods_yen': 3200000, 'paid_yen': 3200000, 'due_yen': 0},
  ),
];

const _supplierIds = {
  'Tokyo Gakki': 'sp-tokyo',
  'Osaka Piano Trade': 'sp-osaka',
  'Kyushu Musical': 'sp-kyushu',
};

/// NCC demo (`GET /kho/suppliers`, NK-4): mặc định cho lô mới (`rate0`,
/// `inco0`, `iplace0`), hồ sơ đủ ô (liên hệ, tài khoản…), một NCC ngừng
/// giao dịch (form lô không cho chọn) và một NCC trong nước chưa có lô (xoá
/// được).
final _suppliers = <Map<String, dynamic>>[
  {
    'id': 'sp-tokyo',
    'code': 'NCC001',
    'name': 'Tokyo Gakki',
    'type': 'import',
    'currency': 'JPY',
    'country': 'Nhật Bản',
    'rate0': 210.0,
    'inco0': 'FOB',
    'iplace0': 'Osaka',
    'contact': 'Tanaka Hiroshi',
    'phone': '+81 6 6312 4410',
    'fax': '+81 6 6312 4411',
    'email': 'sales@tokyo-gakki.jp',
    'address': '2-14 Umeda, Kita-ku, Osaka',
    'note': 'Trả 30% khi đặt, 70% trước khi xuất cảng',
    'accts': [
      {
        'kind': 'company',
        'no': '0123456',
        'owner': 'Tokyo Gakki Co.',
        'bank': 'MUFG Bank',
        'swift': 'BOTKJPJT',
      },
      {
        'kind': 'personal',
        'no': '8812034',
        'owner': 'Tanaka Hiroshi',
        'bank': 'Japan Post Bank',
        'swift': null,
      },
    ],
    'off': false,
  },
  {
    'id': 'sp-osaka',
    'code': 'NCC002',
    'name': 'Osaka Piano Trade',
    'type': 'import',
    'currency': 'JPY',
    'country': 'Nhật Bản',
    'rate0': 205.5,
    'inco0': 'CIF',
    'iplace0': 'Cát Lái',
    'contact': 'Suzuki Kenta',
    'phone': '+81 53 441 2210',
    'accts': <Object>[],
    'off': false,
  },
  {
    'id': 'sp-kyushu',
    'code': 'NCC003',
    'name': 'Kyushu Musical',
    'type': 'import',
    'currency': 'JPY',
    'country': 'Nhật Bản',
    'accts': <Object>[],
    'off': false,
  },
  {
    'id': 'sp-old',
    'code': 'NCC004',
    'name': 'Nhạc cụ Sài Gòn',
    'type': 'domestic',
    'currency': 'VND',
    'accts': <Object>[],
    'off': true,
  },
  {
    'id': 'sp-pianoviet',
    'code': 'NCC005',
    'name': 'Piano Việt',
    'type': 'domestic',
    'currency': 'VND',
    'country': 'Việt Nam',
    'phone': '0903 412 778',
    'address': '12 Nguyễn Trãi, Q.1, TP.HCM',
    'accts': <Object>[],
    'off': false,
  },
];

/// Lịch sử sửa NCC demo (`/audit/logs?target_type=kho_supplier`).
final _supplierAudit = <String, List<Map<String, dynamic>>>{
  'sp-tokyo': [
    {
      'id': 'au-sp-tokyo-2',
      'action': 'updated',
      'target_type': 'kho_supplier',
      'target_id': 'sp-tokyo',
      'payload': {
        'fields': {'phone': 1, 'note': 1},
      },
      'created_at': '2026-12-01T02:05:00Z',
    },
    {
      'id': 'au-sp-tokyo-1',
      'action': 'updated',
      'target_type': 'kho_supplier',
      'target_id': 'sp-tokyo',
      'payload': {
        'fields': {'accts': 1},
      },
      'created_at': '2026-11-20T07:40:00Z',
    },
  ],
};

var _supSeq = 6;

/// Ghi NCC như API (`SaveSupplierRequest` + `KhoSuppliers`, rút gọn): tên bắt
/// buộc, tên / mã không trùng NCC khác. Trả lỗi 422 hoặc null.
DemoResponse? _applySupplier(
  Map<String, dynamic> s,
  Map<String, dynamic> body, {
  required bool isNew,
}) {
  if (body.containsKey('name') || isNew) {
    final name = '${body['name'] ?? ''}'.trim();
    if (name.isEmpty) return _fieldError('name', 'Nhập tên nhà cung cấp.');
    final taken = _suppliers.any(
      (x) =>
          x['id'] != s['id'] &&
          '${x['name']}'.toLowerCase() == name.toLowerCase(),
    );
    if (taken) return _fieldError('name', 'Đã có nhà cung cấp trùng tên.');
  }
  final code = '${body['code'] ?? ''}'.trim();
  if (code.isNotEmpty) {
    final taken = _suppliers.any(
      (x) => x['id'] != s['id'] && x['code'] == code,
    );
    if (taken) {
      return _fieldError('code', 'Mã $code đã dùng cho nhà cung cấp khác.');
    }
    s['code'] = code;
  } else if (isNew) {
    s['code'] = 'NCC${(_supSeq++).toString().padLeft(3, '0')}';
  }
  for (final k in const [
    'name',
    'type',
    'currency',
    'country',
    'rate0',
    'inco0',
    'iplace0',
    'contact',
    'phone',
    'fax',
    'email',
    'address',
    'note',
    'accts',
    'off',
  ]) {
    if (body.containsKey(k)) s[k] = body[k];
  }
  if (s['name'] is String) s['name'] = (s['name'] as String).trim();
  return null;
}

/// Loại hàng demo (`/kho/meta` → `kinds`): theo từng cây + theo số lượng.
const _kinds = [
  {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
  {'id': 'k-ep', 'name': 'Piano điện cũ', 'tracking': 'unit'},
  {'id': 'k-new', 'name': 'Piano điện mới', 'tracking': 'qty'},
  {'id': 'k-acc', 'name': 'Phụ kiện', 'tracking': 'qty'},
];

/// Serial đã có trong tồn kho của demo — lưu lô có serial này → 422 như API
/// (`kho.lot_serials_taken`).
const _stockSerials = {'4410099'};

Map<String, dynamic> _item(
  String iid,
  String model,
  String serial, {
  String brand = 'YAMAHA',
  String kind = 'k-up',
  String? color,
  int? yen,
  int? rt,
}) => {
  'iid': iid,
  'kind_id': kind,
  'brand': brand,
  'model': model,
  'serial': serial,
  'color': color,
  'size': null,
  'pedal': '3',
  'yen': yen ?? 0,
  'invoice_yen': null,
  'ws': null,
  'rt': rt,
  'retail_only': false,
  'presale': false,
  'pre': null,
  'status': 'pending',
  'extra': false,
};

Map<String, dynamic> _file(
  String id,
  String name,
  String type,
  int size,
  String at,
) => {
  'id': id,
  'name': name,
  'url': 'https://example.com/demo/$id',
  'mime_type': name.endsWith('.pdf')
      ? 'application/pdf'
      : 'application/octet-stream',
  'size': size,
  'uploaded_at': '${at}T02:00:00Z',
  'type': type,
};

/// Đơn đặt trước demo (`GET /orders/{id}`, hộp Sửa đặt trước).
final _orders = <String, Map<String, dynamic>>{
  'dh-148': {
    'id': 'dh-148',
    'code': 'DH-2026-0148',
    'customer_name': 'Nguyễn Văn An',
    'owner_name': 'Trần Minh',
    'status': 'confirmed',
    'pending_lines': [
      {
        'line_id': 'ln-148-1',
        'kind': 'lot',
        'lot_id': 'nk-66',
        'iid': 'i66-1',
        'name': 'YAMAHA U1H',
        'qty': 1,
      },
    ],
  },
};

String _serialKey(Object? s) =>
    '${s ?? ''}'.toLowerCase().replaceAll(RegExp(r'\s+'), '');

/// Lưới cây / hàng mới như `KhoLots::itemsFrom` / `newsFrom` (rút gọn): mỗi
/// cây cần model, serial không trùng nhau và không trùng tồn kho. Trả lỗi 422
/// hoặc null.
DemoResponse? _applyItems(Map<String, dynamic> lot, Map<String, dynamic> body) {
  if (body.containsKey('items') || body.containsKey('news')) {
    if (lot['status'] == 'received') {
      return _fieldError(
        'items',
        'Lô đã về kho: không sửa danh sách hàng được nữa.',
      );
    }
  }
  if (body['items'] is List) {
    final rows = (body['items'] as List).cast<Map>();
    final seen = <String, int>{};
    final errors = <String, List<String>>{};
    final taken = <String>[];
    for (var n = 0; n < rows.length; n++) {
      final r = rows[n];
      if ('${r['model'] ?? ''}'.trim().isEmpty) {
        return _fieldError('items.$n.model', 'Cần nhập model.');
      }
      final k = _serialKey(r['serial']);
      if (k.isEmpty) continue;
      if (seen.containsKey(k) || _stockSerials.contains(k)) {
        taken.add('${r['serial']}');
        errors['items.$n.serial'] = [
          'Serial ${r['serial']} đã có trong tồn kho hoặc trùng dòng khác.',
        ];
      }
      seen[k] = n;
    }
    if (errors.isNotEmpty) {
      final msg =
          'Chưa lưu được: ${taken.length} serial bị trùng (${taken.join(', ')}).';
      return DemoResponse(422, {
        'success': false,
        'message': msg,
        'errors': {
          'items': [msg],
          ...errors,
        },
      });
    }
    final old = {
      for (final i in (lot['items'] as List).cast<Map<String, dynamic>>())
        i['iid']: i,
    };
    lot['items'] = [
      for (final r in rows)
        {
          ...?old[r['iid']],
          ..._item('i-${_seq++}', '', ''),
          ...?old[r['iid']],
          ...Map<String, dynamic>.from(r),
          'iid': old.containsKey(r['iid']) ? r['iid'] : 'i-${_seq++}',
        },
    ];
  }
  if (body['news'] is List) {
    lot['news'] = [
      for (final r in (body['news'] as List).cast<Map>())
        {
          'received_qty': 0,
          ...Map<String, dynamic>.from(r),
          'nid': r['nid'] ?? 'n-${_seq++}',
        },
    ];
  }
  final totals = lot['totals'] as Map<String, dynamic>;
  totals['units'] = (lot['items'] as List).length;
  totals['news_qty'] = (lot['news'] as List).fold<int>(
    0,
    (s, n) => s + ((n as Map)['qty'] as num).toInt(),
  );
  return null;
}

const _headerKeys = [
  'code',
  'invoice',
  'invoice_yen',
  'ordered_at',
  'delivered_at',
  'eta',
  'rate',
  'inco',
  'inco_place',
  'container',
  'seal',
  'vat_into_cost',
  'presale_mode',
];

/// Đầu lô như `KhoLots::header` (rút gọn): mã ≤ 60 không trùng, NCC đang
/// giao dịch. Trả lỗi 422 hoặc null.
DemoResponse? _applyHeader(
  Map<String, dynamic> lot,
  Map<String, dynamic> body,
) {
  if (body.containsKey('code')) {
    final code = '${body['code'] ?? ''}'.trim();
    if (code.isEmpty) return _fieldError('code', 'Cần nhập mã lô.');
    if (code.length > 60) {
      return _fieldError('code', 'Mã lô tối đa 60 ký tự.');
    }
    if (_lots.any((l) => l != lot && l['code'] == code)) {
      return _fieldError('code', 'Mã lô đã có.');
    }
  }
  if (body.containsKey('supplier_id') &&
      body['supplier_id'] != lot['supplier_id']) {
    final s = _suppliers
        .where((x) => x['id'] == body['supplier_id'])
        .firstOrNull;
    if (s == null) {
      return _fieldError('supplier_id', 'Không tìm thấy nhà cung cấp.');
    }
    if (s['off'] == true) {
      return _fieldError(
        'supplier_id',
        'Nhà cung cấp đã ngừng giao dịch, chọn nhà cung cấp khác.',
      );
    }
    lot['supplier_id'] = s['id'];
    lot['supplier_name'] = s['name'];
  }
  for (final k in _headerKeys) {
    if (body.containsKey(k)) lot[k] = body[k];
  }
  return null;
}

/// Lý do chưa xoá được lô như `KhoLots::deleteBlockers`.
List<String> _deleteBlockers(Map<String, dynamic> lot) {
  final reasons = <String>[];
  if (lot['status'] == 'received') {
    reasons.add('Lô đã nhận hàng vào kho: bỏ nhập kho trước khi xóa.');
  }
  final costs = (lot['costs'] as List).cast<Map<String, dynamic>>();
  if (costs.isNotEmpty) {
    final vnd = costs.fold<int>(
      0,
      (s, c) => s + (c['vnd'] as num).abs().toInt(),
    );
    final amount = vnd.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    reasons.add(
      '${costs.length} khoản chi đã ghi (tổng $amount đ): xóa ở Sửa khoản '
      'thanh toán; khoản thuộc bảng kê phí hải quan thì xóa bảng kê ở hồ sơ '
      'đại lý.',
    );
  }
  final pre = ((lot['totals'] as Map)['pre'] as num?)?.toInt() ?? 0;
  if (pre > 0) {
    reasons.add(
      '$pre cây khách đã đặt trước: bỏ đặt trước ở trang lô hoặc hủy đơn.',
    );
  }
  if ((lot['deposits'] as List).any((d) => (d as Map)['status'] == 'held')) {
    reasons.add('Tiền cược vỏ container chưa ghi hoàn.');
  }
  return reasons;
}

Map<String, dynamic> _present(Map<String, dynamic> l) => {
  ...l,
  'proc': _proc(l),
  'totals': {...l['totals'] as Map<String, dynamic>, ..._costTotals(l)},
};

/// Số tiền của Chi phí nhập hàng như API `KhoLots::withTotals` (rút gọn): ₫
/// đã trả (hoàn tính âm), "chốt được ngay" = về kho, chưa chốt, có tiền hàng,
/// trả đủ, không khoản dự kiến.
Map<String, Object?> _costTotals(Map<String, dynamic> l) {
  final t = l['totals'] as Map<String, dynamic>;
  final costs = (l['costs'] as List).cast<Map<String, dynamic>>();
  var paid = 0;
  var planned = 0;
  for (final c in costs) {
    final v = (c['vnd'] as num? ?? 0).toInt();
    if (c['status'] == 'paid') {
      paid += c['refund'] == true ? -v : v;
    } else if (c['refund'] != true) {
      planned++;
    }
  }
  final goods = (t['goods_yen'] as num? ?? 0).toInt();
  final due = (t['due_yen'] as num? ?? 0).toInt();
  return {
    if (t.containsKey('goods_yen')) 'paid_vnd': paid,
    'ready_to_close':
        l['status'] == 'received' &&
        l['closed'] != true &&
        goods > 0 &&
        due <= 0 &&
        planned == 0,
  };
}

/// Khoản chia nhiều lô của demo (API `KhoCostSplits`): mỗi phần là một khoản
/// của lô mang `split {id, name, amount, by}`; nhóm đọc lại từ các lô.
List<Map<String, dynamic>> _splitGroups() {
  final groups = <String, Map<String, dynamic>>{};
  for (final l in _lots) {
    for (final c in (l['costs'] as List).cast<Map<String, dynamic>>()) {
      final sp = c['split'];
      if (sp is! Map) continue;
      final id = '${sp['id']}';
      final g = groups[id] ??= {
        'id': id,
        'name': sp['name'],
        'amount': sp['amount'],
        'by': sp['by'],
        'cat': c['cat'],
        'status': c['status'],
        'date': c['date'] ?? c['due_date'],
        'account_id': c['account_id'],
        'lots': <Map<String, dynamic>>[],
      };
      (g['lots'] as List).add({
        'lot_id': l['id'],
        'code': l['code'],
        'closed': l['closed'] == true,
        'cid': c['cid'],
        'amount': c['vnd'],
      });
    }
  }
  for (final g in groups.values) {
    (g['lots'] as List<Map<String, dynamic>>).sort(
      (a, b) => '${a['code']}'.compareTo('${b['code']}'),
    );
  }
  final out = groups.values.toList()
    ..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
  return out;
}

/// Lưu một nhóm chia như API `KhoCostSplits::save` (rút gọn): kiểm ngày, khoá
/// sổ, phí dịch vụ hải quan, chia theo ¥ / số món / tự nhập rồi ghi lại phần
/// của từng lô. Trả lỗi 422 hoặc nhóm đã lưu.
DemoResponse _saveSplit(String? sid, Map<String, dynamic> body) {
  final name = '${body['name'] ?? ''}'.trim();
  final amount = (body['amount'] as num? ?? 0).toInt();
  final date = '${body['date'] ?? ''}';
  final status = body['status'] == 'planned' ? 'planned' : 'paid';
  final by = '${body['by'] ?? 'yen'}';
  if (name.isEmpty) return _fieldError('name', 'Nhập loại chi phí.');
  if (amount < 1) return _fieldError('amount', 'Số tiền phải lớn hơn 0.');
  if (date.length < 10) return _fieldError('date', 'Chọn ngày báo phí.');
  if (status == 'paid') {
    if (date.compareTo(_today()) > 0) {
      return _fieldError(
        'date',
        'Khoản ghi Đã trả nhưng ngày trả chưa tới. Đổi sang Dự kiến, hoặc '
            'sửa ngày trả.',
      );
    }
    if (date.substring(0, 7).compareTo(_lockedThrough) <= 0) {
      return _fieldError('date', _lockedText);
    }
  }
  final picks = [
    for (final x in (body['lots'] as List? ?? const []))
      if (x is Map) x.cast<String, dynamic>(),
  ];
  if (picks.isEmpty) return _fieldError('lots', 'Chọn ít nhất một lô.');
  final lots = <Map<String, dynamic>>[];
  for (final p in picks) {
    final lot = _lots.where((l) => l['id'] == p['lot_id']).firstOrNull;
    if (lot == null) return _fieldError('lots', 'Không tìm thấy lô.');
    lots.add(lot);
  }
  final id = sid ?? 'sp-${_seq++}';
  final parts = <String, int>{};
  if (by == 'manual') {
    for (final p in picks) {
      final v = (p['amount'] as num? ?? 0).toInt();
      if (v > 0) parts['${p['lot_id']}'] = v;
    }
    if (parts.values.fold<int>(0, (a, v) => a + v) != amount) {
      return _fieldError(
        'lots',
        'Tổng phần chia chưa bằng số tiền của khoản chi.',
      );
    }
  } else {
    final base = <String, int>{
      for (final l in lots)
        '${l['id']}': by == 'units'
            ? ((l['totals'] as Map)['units'] as num? ?? 0).toInt()
            : ((l['totals'] as Map)['goods_yen'] as num? ?? 0).toInt(),
    }..removeWhere((_, v) => v <= 0);
    final total = base.values.fold<int>(0, (a, v) => a + v);
    if (total <= 0) {
      return _fieldError(
        'lots',
        'Các lô đã chọn chưa có tiền hàng / số món để chia. Chọn cách chia '
            'Tự nhập.',
      );
    }
    var used = 0;
    final keys = base.keys.toList();
    for (var i = 0; i < keys.length; i++) {
      final v = i == keys.length - 1
          ? amount - used
          : (amount * base[keys[i]]! / total).round();
      used += v;
      if (v > 0) parts[keys[i]] = v;
    }
  }
  if (name.toLowerCase().contains('dịch vụ hải quan')) {
    for (final l in lots) {
      if (!parts.containsKey(l['id'])) continue;
      final has = (l['costs'] as List).cast<Map<String, dynamic>>().any(
        (c) =>
            (c['split'] as Map?)?['id'] != id &&
            (c['bill_id'] != null ||
                '${c['name']}'.toLowerCase().contains('dịch vụ hải quan')),
      );
      if (has) {
        return _fieldError(
          'lots',
          'Lô ${l['code']} đã có phí dịch vụ hải quan. Mỗi lô chỉ ghi một lần.',
        );
      }
    }
  }
  final meta = {'id': id, 'name': name, 'amount': amount, 'by': by};
  for (final l in _lots) {
    final costs = (l['costs'] as List).cast<Map<String, dynamic>>();
    costs.removeWhere((c) => (c['split'] as Map?)?['id'] == id);
    final part = parts[l['id']];
    if (part != null) {
      costs.add({
        ..._cost(
          'c-${_seq++}',
          '$name (chia ${parts.length} lô)',
          vnd: part,
          paid: status == 'paid' ? date : null,
          cat: 'other',
          split: meta,
        ),
        'date': date,
        'account_id': body['account_id'],
      });
      if (l['closed'] == true) {
        l['closed'] = false;
        l['reclose'] = {'reason': 'split', 'at': _today()};
      }
    }
  }
  final saved = _splitGroups().where((g) => g['id'] == id).firstOrNull;
  return sid == null ? created(saved) : ok(saved);
}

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
  Map<String, Object?>? split,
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
  'split': ?split,
};

/// Tháng đã khoá sổ của demo (`/kho/meta` `locked_through`).
const _lockedThrough = '2026-10';

/// 422 có lỗi theo ô như API (`errors.<field>`).
DemoResponse _fieldError(String field, String message) => DemoResponse(422, {
  'success': false,
  'message': message,
  'errors': {
    field: [message],
  },
});

/// Ghi một khoản như API (`KhoLots::cost`, rút gọn): Đã trả phải có ngày,
/// không sau hôm nay (demo 05/12/2026), khoản ¥ đã trả cần số ₫, tháng khoá
/// sổ chỉ xem. Trả lỗi 422 hoặc null.
DemoResponse? _applyCost(Map<String, dynamic> c, Map<String, dynamic> body) {
  final prevDate = c['status'] == 'paid' ? c['date'] as String? : null;
  if (prevDate != null &&
      prevDate.substring(0, 7).compareTo(_lockedThrough) <= 0) {
    return _fieldError('date', 'Sổ đã khóa đến hết tháng 10/2026.');
  }
  for (final k in const [
    'name',
    'jpy',
    'vnd',
    'status',
    'date',
    'due_date',
    'remind_days',
    'account_id',
    'cat',
    'vi',
    'alloc',
    'refund',
    'files',
  ]) {
    if (body.containsKey(k)) c[k] = body[k];
  }
  if (c['status'] == 'paid') {
    final d = c['date'];
    if (d is! String || d.isEmpty) {
      return _fieldError('date', 'Khoản Đã trả cần ngày trả.');
    }
    if (d.compareTo('2026-12-05') > 0) {
      return _fieldError('date', 'Ngày trả chưa tới.');
    }
    if (c['refund'] != true &&
        (c['jpy'] as num? ?? 0) > 0 &&
        (c['vnd'] as num? ?? 0) <= 0) {
      return _fieldError('vnd', 'Khoản tiền Yên đã trả cần ghi số tiền đồng.');
    }
  }
  if ((c['name'] as String? ?? '').trim().isEmpty) {
    return _fieldError('name', 'Nhập tên khoản.');
  }
  return null;
}

/// Mẫu dòng Thanh toán lô (API `ImportRules::payTemplate`).
const _payTemplate = {
  'rows': [
    {'name': 'Tiền hàng theo invoice', 'yen': true, 'cat': 'goods'},
    {'name': 'Tiền hàng thanh toán ngoài · lần 1', 'yen': true, 'cat': 'goods'},
    {'name': 'Tiền hàng thanh toán ngoài · lần 2', 'yen': true, 'cat': 'goods'},
    {
      'name': 'Phí thanh toán tiền hàng theo invoice',
      'yen': false,
      'cat': 'goods',
    },
    {'name': 'Thuế nhập khẩu', 'yen': false, 'cat': 'duty'},
    {'name': 'VAT nhập khẩu', 'yen': false, 'cat': 'vat'},
    {'name': 'Phí LCC', 'yen': false, 'cat': 'other'},
    {'name': 'Phí dịch vụ hải quan', 'yen': false, 'cat': 'service'},
    {'name': 'Chi phí Hải quan', 'yen': false, 'cat': 'customs_fee'},
    {'name': 'Chi phí dỡ hàng', 'yen': false, 'cat': 'other'},
  ],
  'inco_rows': {
    'FOB': [
      {'name': 'Cước biển quốc tế', 'yen': false, 'cat': 'sea'},
      {'name': 'Bảo hiểm hàng hóa', 'yen': false, 'cat': 'other'},
    ],
    'CFR': [
      {'name': 'Bảo hiểm hàng hóa', 'yen': false, 'cat': 'other'},
    ],
  },
  'insert_before': 'Thuế nhập khẩu',
};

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
  r.get(
    '/kho/lots',
    (req) => ok([
      for (final l in _lots)
        if (req.q('supplier_id') == null ||
            l['supplier_id'] == req.q('supplier_id'))
          _present(l),
    ]),
  );
  r.get('/kho/lots/{id}', (req) {
    final lot = _find(req);
    return lot == null ? notFound() : ok(_present(lot));
  });
  r.post('/kho/lots', (req) {
    final body = req.json;
    final code = '${body['code'] ?? ''}'.trim();
    if (code.isEmpty) return _fieldError('code', 'Cần nhập mã lô.');
    if ('${body['supplier_id'] ?? ''}'.isEmpty) {
      return _fieldError('supplier_id', 'Chọn nhà cung cấp.');
    }
    final lot = _lot('nk-new-${_seq++}', code, 'ordered', '', 0);
    lot['supplier_id'] = null;
    final err = _applyHeader(lot, body) ?? _applyItems(lot, body);
    if (err != null) return err;
    _lots.insert(0, lot);
    return created(_present(lot));
  });
  r.put('/kho/lots/{id}', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    final copy = {
      ...lot,
      'totals': {...(lot['totals'] as Map)},
    };
    final err = _applyHeader(copy, req.json) ?? _applyItems(copy, req.json);
    if (err != null) return err;
    lot.addAll(copy);
    return ok(_present(lot));
  });
  r.delete('/kho/lots/{id}', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    final reasons = _deleteBlockers(lot);
    if (reasons.isNotEmpty) {
      return DemoResponse(422, {
        'success': false,
        'message': reasons.first,
        'errors': {'id': reasons},
      });
    }
    _lots.remove(lot);
    return ok({'deleted': true});
  });
  r.get(
    '/kho/catalog',
    (_) => ok([
      {
        'id': 'cat-1',
        'kind_id': 'k-up',
        'brand': 'YAMAHA',
        'model': 'U3H',
        'name': 'YAMAHA U3H',
        'size': '131',
        'pedal': '3',
        'ws': 32000000,
        'rt': 35500000,
      },
      {
        'id': 'cat-2',
        'kind_id': 'k-up',
        'brand': 'KAWAI',
        'model': 'KS-2F',
        'name': 'KAWAI KS-2F',
        'size': '128',
        'pedal': '3',
        'ws': 21000000,
        'rt': 24900000,
      },
    ]),
  );
  r.get('/kho/suppliers', (_) => ok(_suppliers));
  r.get('/kho/suppliers/{id}', (req) {
    final s = _suppliers.where((x) => x['id'] == req.params['id']).firstOrNull;
    return s == null ? notFound() : ok(s);
  });
  r.post('/kho/suppliers', (req) {
    final s = <String, dynamic>{
      'id': 'sp-new-$_seq',
      'type': 'import',
      'currency': 'JPY',
      'accts': <Object>[],
      'off': false,
    };
    _seq++;
    final err = _applySupplier(s, req.json, isNew: true);
    if (err != null) return err;
    _suppliers.add(s);
    return created(s);
  });
  r.put('/kho/suppliers/{id}', (req) {
    final s = _suppliers.where((x) => x['id'] == req.params['id']).firstOrNull;
    if (s == null) return notFound();
    final copy = {...s};
    final err = _applySupplier(copy, req.json, isNew: false);
    if (err != null) return err;
    s.addAll(copy);
    final fields = {
      for (final k in req.json.keys)
        if (k != 'code' || '${req.json[k] ?? ''}'.isNotEmpty) k: 1,
    };
    (_supplierAudit[s['id'] as String] ??= []).insert(0, {
      'id': 'au-${s['id']}-${_seq++}',
      'action': 'updated',
      'target_type': 'kho_supplier',
      'target_id': s['id'],
      'payload': {'fields': fields},
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    return ok(s);
  });
  r.delete('/kho/suppliers/{id}', (req) {
    final id = req.params['id'];
    final n = _lots.where((l) => l['supplier_id'] == id).length;
    if (n > 0) {
      return _fieldError(
        'id',
        'Nhà cung cấp còn $n lô hàng — không xoá được. Chuyển sang Ngừng '
            'giao dịch nếu không dùng nữa.',
      );
    }
    final before = _suppliers.length;
    _suppliers.removeWhere((x) => x['id'] == id);
    return before == _suppliers.length ? notFound() : ok({'deleted': true});
  });
  r.get(
    '/kho/money-accounts',
    (_) => ok([
      {'id': 'ma-vcb', 'name': 'Vietcombank'},
      {'id': 'ma-cash', 'name': 'Tiền mặt'},
    ]),
  );
  // Chia một khoản chi cho nhiều lô (NK-5, `/kho/cost-splits`).
  r.get('/kho/cost-splits', (_) => ok(_splitGroups()));
  r.post('/kho/cost-splits', (req) => _saveSplit(null, req.json));
  r.put('/kho/cost-splits/{sid}', (req) {
    final sid = req.params['sid'];
    if (!_splitGroups().any((g) => g['id'] == sid)) return notFound();
    return _saveSplit(sid, req.json);
  });
  r.delete('/kho/cost-splits/{sid}', (req) {
    final sid = req.params['sid'];
    final g = _splitGroups().where((g) => g['id'] == sid).firstOrNull;
    if (g == null) return notFound();
    if (g['status'] == 'paid' &&
        '${g['date']}'.substring(0, 7).compareTo(_lockedThrough) <= 0) {
      return _fieldError('date', _lockedText);
    }
    for (final l in _lots) {
      (l['costs'] as List).removeWhere(
        (c) => ((c as Map)['split'] as Map?)?['id'] == sid,
      );
    }
    return ok({'deleted': true});
  });
  r.post('/kho/lots/{id}/costs', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    final c = _cost('c-${_seq++}', '');
    final err = _applyCost(c, req.json);
    if (err != null) return err;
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
    if (err != null) return err;
    c.addAll(copy);
    _retotal(lot);
    return ok(_present(lot));
  });
  // Thứ tự khoản + Giá trên invoice (NK-16): `costs` chỉ `cid` = giữ nguyên.
  r.put('/kho/lots/{id}/costs', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    final costs = (lot['costs'] as List).cast<Map<String, dynamic>>();
    final order = [
      for (final x in (req.json['costs'] as List? ?? const []))
        if (x is Map) '${x['cid']}',
    ];
    lot['costs'] = [
      for (final cid in order) ...costs.where((c) => c['cid'] == cid),
      ...costs.where((c) => !order.contains(c['cid'])),
    ];
    if (req.json.containsKey('pay_rows')) {
      lot['pay_rows'] = req.json['pay_rows'];
    }
    if (req.json.containsKey('invoice_yen')) {
      lot['invoice_yen'] = req.json['invoice_yen'];
    }
    return ok(_present(lot));
  });
  r.get(
    '/kho/meta',
    (_) => ok({
      'kinds': _kinds,
      'warehouses': const <Object>[],
      'can': const {'cost': true, 'write': true},
      'locked_through': _lockedThrough,
    }),
  );
  r.get('/nk/reports/fx/payments', (_) {
    final pays = [
      for (final l in _lots)
        for (final c in (l['costs'] as List).cast<Map<String, dynamic>>())
          if (c['status'] == 'paid' &&
              (c['jpy'] as num) > 0 &&
              (c['vnd'] as num) > 0)
            {
              'date': c['date'],
              'lot_code': l['code'],
              'jpy': c['jpy'],
              'vnd': c['vnd'],
              'rate':
                  ((c['vnd'] as num) / (c['jpy'] as num) * 100).round() / 100,
            },
    ]..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
    return ok({
      'summary': {'count': pays.length, 'last': pays.firstOrNull},
      'payments': pays,
    });
  });
  r.get('/audit/logs', (req) {
    if (req.q('target_type') == 'kho_supplier') {
      return ok(_supplierAudit[req.q('target_id')] ?? const <Object>[]);
    }
    final lot = _lots.where((l) => l['id'] == req.q('target_id')).firstOrNull;
    if (lot == null) return ok(const <Object>[]);
    return ok([
      {
        'id': 'au-${lot['id']}-1',
        'action': 'created',
        'target_type': 'kho_lot',
        'target_id': lot['id'],
        'payload': const <String, Object>{},
        'created_at': '2026-10-20T01:28:00Z',
      },
      {
        'id': 'au-${lot['id']}-2',
        'action': 'updated',
        'target_type': 'kho_lot',
        'target_id': lot['id'],
        'payload': const {
          'fields': {'container': 1, 'seal': 1},
        },
        'created_at': '2026-12-01T02:05:00Z',
      },
    ]);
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
  r.get(
    '/nk/settings',
    (_) => ok({
      'vat_into_cost': true,
      'process': _steps,
      'pay_template': _payTemplate,
    }),
  );
  r.get(
    '/nk/forwarders',
    (_) => ok([
      {
        'id': 'fw-saomai',
        'name': 'Sao Mai Logistics',
        'short': 'Sao Mai',
        'stats': {
          'fee_by_lot': {
            'nk-63b': {'vnd': 0, 'status': null},
            'nk-64': {'vnd': 5000000, 'status': 'paid'},
            'nk-65': {'vnd': 0, 'status': null},
          },
        },
      },
      {
        'id': 'fw-vinatrans',
        'name': 'Vinatrans',
        'short': null,
        'stats': {
          'fee_by_lot': {
            'nk-63': {'vnd': 9200000, 'status': 'planned'},
          },
        },
      },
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
      'note',
    ]) {
      if (body.containsKey(k)) ship[k] = body[k];
    }
    for (final k in const ['eta', 'container', 'seal']) {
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

  // ---------------- NK-3: nhận hàng, ngày nhận, chốt, tệp, đặt trước ----------------
  r.post('/kho/lots/{id}/receive', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    final body = req.json;
    final date = '${body['date'] ?? ''}';
    final dateErr = _dateError(date);
    if (dateErr != null) return _fieldError('date', dateErr);
    final extras = [
      for (final x in (body['extras'] as List? ?? const [])) Map.of(x as Map),
    ];
    for (var n = 0; n < extras.length; n++) {
      if ('${extras[n]['model'] ?? ''}'.trim().isEmpty) {
        return _fieldError('extras.$n.model', 'Nhập model cây thừa');
      }
      final yen = extras[n]['yen'];
      if (yen is! num || yen < 1) {
        return _fieldError(
          'extras.$n.yen',
          'Nhập giá yên thoả thuận cho cây thừa',
        );
      }
    }
    final supplementary = lot['status'] == 'received';
    final ticked = {
      for (final t in (body['items'] as List? ?? const []))
        (t as Map)['iid']: t,
    };
    final items = (lot['items'] as List).cast<Map<String, dynamic>>();
    final news = (lot['news'] as List).cast<Map<String, dynamic>>();
    final picked = items.where(
      (i) =>
          (i['status'] == 'pending' || i['status'] == 'missing') &&
          ticked.containsKey(i['iid']),
    );
    final newsLeft = !supplementary && news.any((n) => n['received_qty'] == 0);
    if (picked.isEmpty && extras.isEmpty && !newsLeft) {
      return _fieldError(
        'items',
        'Chưa chọn cây hay hàng mới nào để nhập kho.',
      );
    }
    for (final i in items) {
      if (i['status'] != 'pending' && i['status'] != 'missing') continue;
      final t = ticked[i['iid']];
      if (t == null) {
        if (!supplementary) i['status'] = 'missing';
        continue;
      }
      final model = '${t['model'] ?? ''}'.trim();
      final serial = t.containsKey('serial') ? '${t['serial'] ?? ''}' : null;
      if ((model.isNotEmpty && model != i['model']) ||
          (serial != null && serial != i['serial'])) {
        i['actual'] = {
          'model': model.isNotEmpty ? model : i['model'],
          'serial': serial ?? i['serial'],
        };
      }
      i
        ..['status'] = 'received'
        ..['unit_id'] = 'u-${_seq++}';
    }
    for (final x in extras) {
      items.add({
        ..._item(
          'i-${_seq++}',
          '${x['model']}',
          '${x['serial'] ?? ''}',
          brand: '${x['brand'] ?? ''}',
          kind: '${x['kind_id'] ?? 'k-up'}',
          yen: (x['yen'] as num).toInt(),
        ),
        'status': 'received',
        'extra': true,
        'note': x['note'],
        'unit_id': 'u-${_seq++}',
      });
    }
    if (!supplementary) {
      for (final n in news) {
        n['received_qty'] = n['qty'];
      }
      lot
        ..['status'] = 'received'
        ..['stage'] = 'received'
        ..['received_at'] = date;
      (lot['ship'] as Map)['stage'] = 'received';
    }
    _recount(lot);
    return ok({
      'lot': _present(lot),
      'doc': {'code': 'LO-${2600 + _seq++}'},
      'skipped': const <Object>[],
    });
  });
  r.put('/kho/lots/{id}/received-at', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    final date = '${req.json['date'] ?? ''}';
    final old = '${lot['received_at'] ?? ''}';
    final err =
        _dateError(date) ??
        (old.length >= 7 && old.substring(0, 7).compareTo(_lockedThrough) <= 0
            ? _lockedText
            : null);
    if (err != null) return _fieldError('date', err);
    lot['received_at'] = date;
    return ok(_present(lot));
  });
  r.post('/kho/lots/{id}/unreceive', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    if (lot['status'] != 'received') return unprocessable('Lô chưa về kho.');
    final items = (lot['items'] as List).cast<Map<String, dynamic>>()
      ..removeWhere((i) => i['extra'] == true);
    for (final i in items) {
      i
        ..['status'] = 'pending'
        ..remove('unit_id')
        ..remove('actual');
    }
    for (final n in (lot['news'] as List).cast<Map<String, dynamic>>()) {
      n['received_qty'] = 0;
    }
    lot
      ..['status'] = 'in_transit'
      ..['stage'] = 'clearing'
      ..['received_at'] = null
      ..['closed'] = false
      ..['reclose'] = null;
    (lot['ship'] as Map)['stage'] = 'clearing';
    _recount(lot);
    return ok(_present(lot));
  });
  r.post('/kho/lots/{id}/reopen', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    if (lot['closed'] != true) return unprocessable('Lô chưa chốt giá vốn.');
    lot
      ..['closed'] = false
      ..['reclose'] = {
        'reason': 'manual',
        'note': req.json['note'],
        'at': _today(),
        'closed_rate': lot['closed_rate'],
      };
    return ok(_present(lot));
  });
  r.post('/kho/lots/{id}/close', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    if (lot['status'] != 'received') {
      return _fieldError('rate', 'Lô chưa về kho.');
    }
    final rate = req.json['rate'];
    if (rate is! num || rate <= 0) {
      return _fieldError('rate', 'Nhập tỉ lệ lớn hơn 0.');
    }
    final totals = lot['totals'] as Map<String, dynamic>;
    final due = (totals['due_yen'] as num?) ?? 0;
    final planned = (lot['costs'] as List).where(
      (c) => (c as Map)['status'] != 'paid',
    );
    final reason = '${req.json['override_reason'] ?? ''}'.trim();
    if ((due > 0 || planned.isNotEmpty) && reason.isEmpty) {
      return _fieldError(
        'override_reason',
        'Lô còn nợ NCC hoặc còn khoản chưa trả: bật ghi đè và nhập lý do.',
      );
    }
    lot
      ..['closed'] = true
      ..['closed_rate'] = rate
      ..['reclose'] = null;
    if (reason.isNotEmpty) lot['close_override'] = {'reason': reason};
    return ok({
      'lot': _present(lot),
      'doc': {'code': 'CG-${2600 + _seq++}'},
      'orders': {
        'updated': 0,
        'skipped_locked': const <Object>[],
        'failed': const <Object>[],
      },
    });
  });
  r.put('/kho/lots/{id}/files', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    final files = req.json['files'];
    if (files is! List) return _fieldError('files', 'Thiếu danh sách tệp.');
    if (files.length > 20) {
      return _fieldError('files', 'Mỗi lô kèm tối đa 20 tệp.');
    }
    lot['files'] = [for (final f in files) Map<String, dynamic>.from(f as Map)];
    return ok(_present(lot));
  });
  r.post('/kho/files', (req) {
    final id = 'up-${_seq++}';
    return created(_file(id, 'tep-$id.pdf', 'other', 245760, _today()));
  });
  r.delete('/kho/lots/{id}/items/{iid}/pre', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    _releasePre(lot, req.params['iid']);
    return ok(_present(lot));
  });
  r.get('/orders/{id}', (req) {
    final o = _orders[req.params['id']];
    return o == null ? notFound() : ok(o);
  });
  r.patch('/orders/{id}/lines/{lineId}/price', (req) {
    final o = _orders[req.params['id']];
    final line = (o?['pending_lines'] as List?)
        ?.cast<Map<String, dynamic>>()
        .where((l) => l['line_id'] == req.params['lineId'])
        .firstOrNull;
    if (o == null || line == null) return notFound();
    final price = req.json['unit_price'];
    if (price is! num || price < 1) {
      return _fieldError('unit_price', 'Nhập giá bán lớn hơn 0.');
    }
    final lot = _lots.where((l) => l['id'] == line['lot_id']).firstOrNull;
    final item = (lot?['items'] as List?)
        ?.cast<Map<String, dynamic>>()
        .where((i) => i['iid'] == line['iid'])
        .firstOrNull;
    if (item?['pre'] case final Map<String, dynamic> pre) {
      pre['price'] = price.toInt();
    }
    return ok(o);
  });
  r.delete('/orders/{id}/lines/{lineId}', (req) {
    final o = _orders[req.params['id']];
    final lines = (o?['pending_lines'] as List?)?.cast<Map<String, dynamic>>();
    final line = lines
        ?.where((l) => l['line_id'] == req.params['lineId'])
        .firstOrNull;
    if (o == null || line == null) return notFound();
    lines!.remove(line);
    final lot = _lots.where((l) => l['id'] == line['lot_id']).firstOrNull;
    if (lot != null) _releasePre(lot, line['iid'] as String?);
    return ok(o);
  });
}

/// Hôm nay của máy (demo), `YYYY-MM-DD`.
String _today() {
  final d = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

const _lockedText =
    'Sổ đã khóa đến hết tháng 10/2026. Nhờ admin mở khóa ở Tài chính › Khóa '
    'sổ nếu cần sửa.';

/// Ngày nhận như API (`KhoRules::pastDate` + khoá sổ): có ngày, không sau hôm
/// nay, không trong tháng đã khoá.
String? _dateError(String date) {
  if (date.length < 10) return 'Chọn ngày nhận hàng.';
  if (date.compareTo(_today()) > 0) {
    return 'Ngày nhận hàng không được sau hôm nay.';
  }
  if (date.substring(0, 7).compareTo(_lockedThrough) <= 0) return _lockedText;
  return null;
}

/// Đếm lại cây của lô sau khi nhận / bỏ nhận.
void _recount(Map<String, dynamic> lot) {
  final items = (lot['items'] as List).cast<Map<String, dynamic>>();
  (lot['totals'] as Map<String, dynamic>)
    ..['units'] = items.length
    ..['received'] = items.where((i) => i['status'] == 'received').length
    ..['missing'] = items.where((i) => i['status'] == 'missing').length;
}

/// Gỡ đặt trước của một cây (cây mở bán lại).
void _releasePre(Map<String, dynamic> lot, String? iid) {
  for (final i in (lot['items'] as List).cast<Map<String, dynamic>>()) {
    if (i['iid'] == iid && i['pre'] != null) {
      i['pre'] = null;
      final totals = lot['totals'] as Map<String, dynamic>;
      totals['pre'] = (((totals['pre'] as num?) ?? 1) - 1).clamp(0, 1 << 20);
    }
  }
}
