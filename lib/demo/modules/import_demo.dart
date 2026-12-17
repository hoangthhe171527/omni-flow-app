import '../demo_backend.dart';
import '../../core/utils/fx_money.dart';
import '../../modules/inventory/domain/kho_suppliers.dart' show khoOriginJp;
import 'kho_demo.dart' show khoDemoMultiWarehouse, khoDemoWarehouses;
import 'work_documents_demo.dart' show workDocumentsDemo;

/// Máy chủ demo của **Nhập khẩu** (`GET /kho/lots`, `/nk/*`): dữ liệu khớp
/// artifact NK-2b (VVbw) — EP 63B trễ hẹn ở cảng, EP 64 trên tàu WAN HAI 316…
/// Có trạng thái trong RAM: đổi chặng, ghi ngày, tick việc, ghi / hoàn cược,
/// Lô mới đều đổi dữ liệu. Tiền lô (NK-A): EP 64 trả trước, EP 63B còn trả.

/// Quy trình mẫu 8 bước — chép `ImportRules::defaultProcess` (NK-8).
const _defaultSteps = <Map<String, Object>>[
  {
    'id': 's1',
    'stage': 'ordered',
    'name': 'Đặt hàng',
    'who': 'Admin',
    'days': 3,
    'desc': 'Chốt danh sách hàng, ký hợp đồng với nhà cung cấp.',
    'docs': ['Tạo lô trên phần mềm', 'Nhập danh sách hàng', 'Sale Contract'],
  },
  {
    'id': 's2',
    'stage': 'ordered',
    'name': 'Thanh toán, nhận chứng từ',
    'who': 'Kế toán',
    'days': 5,
    'desc': 'Chuyển tiền hàng, nhận bộ chứng từ từ nhà cung cấp.',
    'docs': [
      'Ghi khoản thanh toán tiền hàng',
      'Commercial Invoice',
      'Packing List',
    ],
  },
  {
    'id': 's3',
    'stage': 'departed',
    'name': 'Xuất cảng Nhật',
    'who': 'Công ty vận chuyển',
    'days': 3,
    'desc': 'Hàng lên tàu tại cảng Nhật.',
    'docs': [
      'Ngày xuất cảng (ETD)',
      'Vận đơn (B/L)',
      'Số container và tên tàu',
    ],
  },
  {
    'id': 's4',
    'stage': 'on_board',
    'name': 'Trên tàu',
    'who': '',
    'days': 7,
    'desc': 'Theo dõi lịch tàu, chuẩn bị hồ sơ khai báo.',
    'docs': ['Ngày dự kiến về (ETA)', 'Gửi bộ chứng từ gốc cho đại lý'],
  },
  {
    'id': 's5',
    'stage': 'at_port',
    'name': 'Về cảng Việt Nam',
    'who': '',
    'days': 2,
    'desc': 'Nhận thông báo hàng đến, lấy lệnh giao hàng.',
    'docs': ['Nhận thông báo hàng đến', 'Đóng cược vỏ container'],
  },
  {
    'id': 's6',
    'stage': 'clearing',
    'name': 'Khai báo và thông quan',
    'who': 'Đại lý hải quan, Kế toán',
    'days': 3,
    'desc': 'Khai tờ khai, nộp thuế, thông quan.',
    'docs': ['Tờ khai hải quan', 'Nộp thuế nhập khẩu và VAT', 'Thông quan'],
  },
  {
    'id': 's7',
    'stage': 'clearing',
    'name': 'Vận chuyển về kho',
    'who': '',
    'days': 1,
    'desc': 'Kéo container về kho, trả vỏ.',
    'docs': ['Kéo container về kho', 'Trả vỏ container'],
  },
  {
    'id': 's8',
    'stage': 'received',
    'name': 'Nhận hàng, nhập kho',
    'who': 'Quản lý xưởng',
    'days': 1,
    'desc': 'Kiểm đếm, nhận hàng vào kho.',
    'docs': ['Nhận hàng vào kho', 'Biên bản kiểm đếm'],
  },
];

List<Map<String, Object>> _copySteps(List<Map<String, Object>> steps) => [
  for (final s in steps) {...s, 'docs': List<String>.from(s['docs']! as List)},
];

/// Quy trình đang dùng của công ty demo — `PUT /nk/settings` đổi (NK-8).
var _steps = _copySteps(_defaultSteps);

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
  if (d.contains('số container')) {
    return lot['container'] != null && ship['vessel'] != null
        ? day(ship['etd']) ?? day(lot['created_at'])
        : '';
  }
  if (d.contains('tờ khai')) {
    final no = (lot['customs'] as Map?)?['no'];
    return no == null ? '' : day(lot['created_at']);
  }
  if (d.contains('đóng cược')) {
    final deps = lot['deposits'] as List;
    return deps.isEmpty ? '' : day((deps.first as Map)['date']);
  }
  if (d.contains('nhận hàng')) {
    return lot['status'] == 'received' ? day(lot['received_at']) ?? '' : '';
  }
  return null;
}

Map<String, dynamic> _proc(Map<String, dynamic> lot) {
  final manual = {
    for (final p in lot['proc_done'] as List) (p as Map)['key']: p['at'],
  };
  final stage = _stages.indexOf(lot['stage'] as String);
  final items = <Map<String, dynamic>>[];
  final missing = <String>[];
  var done = 0;
  String? current;
  String? fallback;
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
        // Như API `procStatus`: việc chưa xong của bước thuộc chặng trước.
        if (si < stage) missing.add(key);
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
    if (fallback == null && si >= stage) fallback = st['id']! as String;
  }
  return {
    'done': done,
    'total': items.length,
    'current_step': current ?? fallback,
    'missing': missing,
    'items': items,
  };
}

/// `PUT /nk/settings` như API (`KhoSetup::saveImportSettings`, rút gọn):
/// `process: null` = về mẫu; bước cần tên; ≤ 30 bước, ≤ 20 việc mỗi bước.
DemoResponse _saveSettings(Map<String, dynamic> body) {
  if (body.containsKey('process')) {
    final raw = body['process'];
    if (raw == null) {
      _steps = _copySteps(_defaultSteps);
    } else if (raw is List) {
      if (raw.length > 30) {
        return _fieldError('process', 'Quy trình tối đa 30 bước.');
      }
      final next = <Map<String, Object>>[];
      for (final (i, s) in raw.indexed) {
        final st = Map<String, dynamic>.from(s as Map);
        final name = (st['name'] as String? ?? '').trim();
        if (name.isEmpty) {
          return _fieldError('process.$i.name', 'Mỗi bước cần có tên.');
        }
        final docs = [
          for (final d in (st['docs'] as List? ?? const []))
            if ('$d'.trim().isNotEmpty) '$d'.trim(),
        ];
        if (docs.length > 20) {
          return _fieldError('process.$i.docs', 'Mỗi bước tối đa 20 việc.');
        }
        next.add({
          'id': (st['id'] as String? ?? '').trim().isEmpty
              ? 's-demo-$i'
              : st['id'] as String,
          'stage': _stages.contains(st['stage'])
              ? st['stage'] as String
              : 'ordered',
          'name': name,
          'who': (st['who'] as String? ?? '').trim(),
          'days': (st['days'] as num? ?? 0).toInt().clamp(0, 365),
          'desc': (st['desc'] as String? ?? '').trim(),
          'docs': docs,
        });
      }
      if (next.isEmpty) {
        return _fieldError('process', 'Quy trình cần ít nhất một bước.');
      }
      _steps = next;
    }
  }
  return ok(_settings());
}

Map<String, dynamic> _settings() => {
  'vat_into_cost': true,
  'process': _steps,
  'pay_template': _payTemplate,
};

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
  Map<String, Object?> customsData = const {},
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
  'customs': {'status': ?customs, ...customsData},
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
        account: 'ma-vcb',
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
      // NK-6: phí dịch vụ hải quan ước tính — bảng kê Sao Mai sẽ thay.
      _cost(
        'c63b-dv',
        'Phí dịch vụ hải quan',
        vnd: 5000000,
        due: '2026-12-15',
        cat: 'service',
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
    // NK-7: tờ khai đã khai, chưa đưa vào chi phí lô (chỉ khoản thuế NK có
    // sẵn). Trị giá = 2.000.000 ¥ × 163 + bảo hiểm 2.860.000 (FOB) — khớp.
    customsData: const {
      'no': '105893117402',
      'date': '2026-11-28',
      'fx': 163.0,
      'duty_rate': 4.32,
      'vat_rate': 10,
      'value': 328860000,
      'duty': 14200000,
      'vat': 34306000,
      'fee': 2350000,
      'co_form': 'VJ',
      'co_no': '26JP0418823',
      'due': '2026-12-08',
      'cost_added': false,
    },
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
        account: 'ma-cash',
      ),
      _cost(
        'c64-2',
        'Đợt 2',
        jpy: 3560000,
        vnd: 580636000,
        paid: '2026-11-26',
        cat: 'goods',
        account: 'ma-vcb',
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
        'Phí dịch vụ hải quan BK-1188',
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
    // NK-7: đã thông quan, C/O VJ thuế 0%, chưa đưa vào chi phí lô.
    customs: 'cleared',
    customsData: const {
      'no': '105882431220',
      'date': '2026-11-24',
      'fx': 186.0,
      'duty_rate': 0,
      'vat_rate': 10,
      'value': 104904000,
      'duty': 0,
      'vat': 10490000,
      'fee': 1200000,
      'co_form': 'VJ',
      'co_no': '26JP0377120',
      'pay_no': 'GNT-112408',
      'pay_date': '2026-11-25',
      'due': '2026-11-25',
      'cost_added': false,
    },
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
    // NK-7: đã thông quan, đã đưa vào chi phí; VAT lệch so với trị giá.
    customs: 'cleared',
    customsData: const {
      'no': '105871002211',
      'date': '2026-11-19',
      'fx': 197.6,
      'vat_rate': 10,
      'value': 296400000,
      'duty': 24800000,
      'vat': 32500000,
      'co_form': 'OTHER',
      'cost_added': true,
    },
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
        account: 'ma-vcb',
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
    // NK-7: lô đã chốt, tờ khai đã vào chi phí — ô tiền khoá, "Mở chốt lô".
    customs: 'cleared',
    customsData: const {
      'no': '105790118833',
      'date': '2026-09-15',
      'fx': 205.4,
      'vat_rate': 10,
      'duty': 12000000,
      'vat': 70000000,
      'fee': 1500000,
      'co_form': 'AJ',
      'cost_added': true,
    },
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
  // Đa ngành Đợt 4 (artifact da-nganh-ui B, C): một NCC mua bằng USD — form
  // lô hiện dòng Ngoại tệ, báo cáo Tỉ giá có hàng viên JPY / USD.
  {
    'id': 'sp-guangzhou',
    'code': 'NCC006',
    'name': 'NCC Quảng Châu',
    'type': 'import',
    'currency': 'USD',
    'country': 'Trung Quốc',
    'rate0': 25350.0,
    'inco0': 'FOB',
    'iplace0': 'Quảng Châu',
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

Iterable<Map<String, dynamic>> _rowsOf(Map<String, dynamic> lot, String key) =>
    (lot[key] as List).cast<Map<String, dynamic>>();

/// Lô còn mở bán trước.
bool _presaleOpen(Map<String, dynamic> lot) =>
    lot['status'] != 'received' && lot['presale_mode'] != 'none';

/// Cây hoặc hàng mới chờ lô của một dòng giỏ (`order_draft_demo`).
Map<String, dynamic>? demoLotGoods(Map<String, dynamic> line) {
  final lot = _lots.where((l) => l['id'] == line['lot_id']).firstOrNull;
  if (lot == null) return null;
  final head = {
    'kind': 'lot',
    'lot': {'id': lot['id'], 'code': lot['code'], 'eta': lot['eta']},
  };
  final open = _presaleOpen(lot);
  final item = _rowsOf(
    lot,
    'items',
  ).where((i) => i['iid'] == line['iid']).firstOrNull;
  if (item != null) {
    return {
      ...head,
      'state': !open ? 'lot_closed' : (item['pre'] == null ? 'ok' : 'held'),
      'name': '${item['brand']} ${item['model']}',
      'serial': item['serial'],
      'ws': item['ws'],
      'rt': item['rt'],
    };
  }
  final news = _rowsOf(
    lot,
    'news',
  ).where((n) => n['nid'] == line['nid']).firstOrNull;
  if (news == null) return null;
  final free = _newsOpen(news);
  return {
    ...head,
    'state': !open
        ? 'lot_closed'
        : (free >= (line['qty'] as int? ?? 1) ? 'ok' : 'short'),
    'available': free,
    'name': '${news['brand']} ${news['model']}',
    'ws': news['ws'],
    'rt': news['rt'],
  };
}

int _newsOpen(Map<String, dynamic> n) =>
    (n['qty'] as int) - (n['pre_qty'] as int? ?? 0);

/// `GET /sales/preorders`: hàng của lô chưa về còn bán trước được.
Map<String, dynamic> _preorders() {
  Map<String, dynamic> row(Map<String, dynamic> lot, Map<String, dynamic> x) =>
      {
        'lot_id': lot['id'],
        'lot_code': lot['code'],
        'eta': lot['eta'],
        for (final k in ['brand', 'model', 'serial', 'ws', 'rt']) k: x[k],
      };
  final lots = _lots.where(_presaleOpen);
  return {
    'orders': const <Object>[],
    'presale': [
      for (final l in lots)
        for (final i in _rowsOf(l, 'items'))
          if (i['pre'] == null) {...row(l, i), 'iid': i['iid']},
    ],
    'presale_items': [
      for (final l in lots)
        for (final n in _rowsOf(l, 'news'))
          {...row(l, n), 'nid': n['nid'], 'open_qty': _newsOpen(n)},
    ],
  };
}

/// Các dòng của [order] vừa tạo từ giỏ: cây và hàng của lô đã có khách đặt.
void demoLotHold(Map<String, dynamic> order, List<Map<String, dynamic>> lines) {
  for (final l in lines) {
    final lot = _lots.where((x) => x['id'] == l['lot_id']).firstOrNull;
    if (lot == null) continue;
    for (final i in _rowsOf(lot, 'items')) {
      if (i['iid'] != l['iid']) continue;
      i['pre'] = {
        'order_id': order['id'],
        'customer_id': order['customer_id'],
        'price': l['price'],
      };
    }
    for (final n in _rowsOf(lot, 'news')) {
      if (n['nid'] != l['nid']) continue;
      n['pre_qty'] = (n['pre_qty'] as int? ?? 0) + (l['qty'] as int? ?? 1);
    }
  }
}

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

/// Đơn vừa tạo từ giỏ cũng vào đây để mở được chi tiết.
void demoPutOrder(Map<String, dynamic> order) =>
    _orders['${order['id']}'] = order;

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

Map<String, dynamic> _present(Map<String, dynamic> l) => _fxOut({
  ...l,
  'proc': _proc(l),
  'totals': {...l['totals'] as Map<String, dynamic>, ..._costTotals(l)},
});

/// Đa ngành Đợt 4, bước contract: demo lưu số ngoại tệ ở khoá ¥ (bản nội bộ)
/// nhưng trả như API — chỉ khoá chung `fx*` (`invoice_fx`, `items[].fx`,
/// `news[].fx`, `costs[].fx`, `pay_rows[].fx`, `totals.*_fx`, `fx_currency`,
/// `fx_exponent`). `alloc` của khoản giữ giá trị `yen` như API trả.
Map<String, dynamic> _fxOut(Map<String, dynamic> l) {
  final cur = (l['fx_currency'] as String?) ?? FxMoney.legacy;
  Map<String, dynamic> row(Object? x, [String yenKey = 'yen']) => {
    for (final MapEntry(:key, :value) in (x as Map).entries)
      switch (key) {
        'invoice_yen' => 'invoice_fx',
        _ when key == yenKey => 'fx',
        _ => key as String,
      }: value,
  };
  List<Map<String, dynamic>>? rows(Object? v, [String yenKey = 'yen']) =>
      v is List ? [for (final x in v) row(x, yenKey)] : null;
  final t = l['totals'] as Map<String, dynamic>;
  return {
    for (final MapEntry(:key, :value) in l.entries)
      if (key != 'invoice_yen') key: value,
    'invoice_fx': l['invoice_yen'],
    'fx_currency': cur,
    'items': ?rows(l['items']),
    'news': ?rows(l['news']),
    'costs': ?rows(l['costs'], 'jpy'),
    'pay_rows': ?rows(l['pay_rows']),
    'totals': {
      for (final MapEntry(:key, :value) in t.entries)
        switch (key) {
          'yen_without_vnd' => 'fx_without_vnd',
          _ when key.endsWith('_yen') =>
            '${key.substring(0, key.length - 4)}_fx',
          _ => key,
        }: value,
      'fx_currency': cur,
      'fx_exponent': FxMoney.exponent(cur),
    },
  };
}

/// Thân ghi của app (chỉ khoá chung `fx*`) → bản lưu nội bộ của demo (khoá
/// ¥). [cost]: thân một khoản chi (`fx` → `jpy`, `alloc: fx` → `yen`).
Map<String, dynamic> _fxIn(Map<String, dynamic> b, {bool cost = false}) {
  Map<String, dynamic> row(Map<dynamic, dynamic> x) => {
    for (final MapEntry(:key, :value) in x.entries)
      switch (key) {
        'fx' => 'yen',
        'invoice_fx' => 'invoice_yen',
        _ => key as String,
      }: value,
  };
  return {
    for (final MapEntry(:key, :value) in b.entries)
      switch (key) {
        'invoice_fx' => 'invoice_yen',
        'fx' when cost => 'jpy',
        _ => key,
      }: switch (value) {
        final List l
            when const ['items', 'news', 'pay_rows', 'extras'].contains(key) =>
          [for (final x in l) x is Map ? row(x) : x],
        'fx' when cost && key == 'alloc' => 'yen',
        _ => value,
      },
  };
}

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
  final invoice = (l['invoice_yen'] as num? ?? 0).toInt();
  int paidGoods({required bool outside}) => costs
      .where(
        (c) =>
            c['status'] == 'paid' &&
            c['refund'] != true &&
            ((c['jpy'] as num?) ?? 0) > 0 &&
            '${c['name']}'.toLowerCase().contains('ngoài') == outside,
      )
      .fold(0, (s, c) => s + (c['jpy'] as num).toInt());
  return {
    if (t.containsKey('goods_yen')) ...{
      'paid_vnd': paid,
      // Tách tiền hàng đã trả theo invoice / ngoài (API `goodsKind`: tên có
      // chữ "ngoài"), mỗi phần so với mức cần trả của nó.
      'paid_invoice_yen': paidGoods(outside: false),
      'paid_outside_yen': paidGoods(outside: true),
      'invoice_target_yen': invoice,
      'outside_target_yen': goods > invoice ? goods - invoice : 0,
    },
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
  String? account,
}) => {
  'cid': cid,
  'name': name,
  'jpy': jpy,
  'vnd': vnd,
  'status': paid == null ? 'planned' : 'paid',
  'date': paid,
  'due_date': due,
  'account_id': account,
  'refund': false,
  'cat': cat,
  'files': const <Object>[],
  'src': ?src,
  'dep_id': ?dep,
  'bill_id': ?bill,
  'split': ?split,
};

const _customsFields = [
  'no',
  'date',
  'status',
  'value',
  'duty',
  'vat',
  'fee',
  'fx',
  'duty_rate',
  'vat_rate',
  'co_form',
  'co_no',
  'pay_no',
  'pay_date',
  'due',
];

/// Lưu tờ khai như API `KhoImport::saveCustoms` (rút gọn): kiểm độ dài / thuế
/// suất như `NkCustomsRequest`; `add_to_costs` hoặc sửa số của tờ khai đã vào
/// chi phí → khoản thuế NK, VAT NK, chi phí hải quan (`src customs:*`) thêm
/// mới hoặc nhận số mới; lô đã chốt → 422 như API.
DemoResponse _saveCustoms(Map<String, dynamic>? lot, Map<String, dynamic> b) {
  if (lot == null) return notFound();
  for (final (k, max) in const [('no', 40), ('co_no', 60), ('pay_no', 60)]) {
    if (b[k] is String && (b[k] as String).length > max) {
      return _fieldError(k, 'Không quá $max ký tự.');
    }
  }
  for (final k in const ['duty_rate', 'vat_rate']) {
    if (b[k] is num && ((b[k] as num) < 0 || (b[k] as num) > 100)) {
      return _fieldError(k, 'Thuế suất từ 0 đến 100.');
    }
  }
  final old = Map<String, dynamic>.from(lot['customs'] as Map? ?? const {});
  final c = {...old};
  for (final k in _customsFields) {
    if (!b.containsKey(k)) continue;
    final v = b[k];
    c[k] = v is String && v.trim().isEmpty ? null : v;
  }
  int n(Object? v) => (v as num? ?? 0).round();
  final changed = [
    for (final k in const ['duty', 'vat', 'fee'])
      if (n(old[k]) != n(c[k])) k,
  ];
  final add = b['add_to_costs'] == true;
  final notes = <String>[];
  if (add || (old['cost_added'] == true && changed.isNotEmpty)) {
    if (lot['closed'] == true) {
      return add
          ? _fieldError(
              'add_to_costs',
              'Lô đã chốt giá vốn. Mở chốt lô trước rồi mới thêm khoản chi.',
            )
          : _fieldError(
              changed.first,
              'Tờ khai đã đưa vào khoản chi và lô đã chốt giá vốn. Mở chốt '
              'lô trước rồi mới sửa số thuế, phí.',
            );
    }
    final costs = (lot['costs'] as List).cast<Map<String, dynamic>>();
    for (final (src, name, cat, key) in const [
      ('customs:duty', 'Thuế nhập khẩu', 'duty', 'duty'),
      ('customs:vat', 'VAT nhập khẩu', 'vat', 'vat'),
      ('customs:fee', 'Chi phí hải quan', 'customs_fee', 'fee'),
    ]) {
      final vnd = n(c[key]);
      final have = costs.where((x) => x['src'] == src).firstOrNull;
      if (have != null) {
        if (n(have['vnd']) != vnd) {
          have['vnd'] = vnd;
          notes.add('Đã sửa khoản “${have['name']}” theo số mới của tờ khai.');
        } else {
          notes.add('Lô đã có khoản $name, không thêm lại.');
        }
      } else if (vnd > 0) {
        costs.add({
          ..._cost('cus-${_seq++}', name, vnd: vnd, cat: cat, src: src),
          'date': c['date'],
        });
      }
    }
    c['cost_added'] = true;
  }
  lot['customs'] = c;
  return DemoResponse(200, {
    'success': true,
    'data': _present(lot),
    'notes': notes,
  });
}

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

const _incoRows = {
  'FOB': [
    {'name': 'Cước biển quốc tế', 'yen': false, 'cat': 'sea'},
    {'name': 'Bảo hiểm hàng hóa', 'yen': false, 'cat': 'other'},
  ],
  'CFR': [
    {'name': 'Bảo hiểm hàng hóa', 'yen': false, 'cat': 'other'},
  ],
};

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
  'inco_rows': _incoRows,
  // API PR #294: bản bỏ chữ "Nhật" cho lô `origin_jp == false` — mẫu demo
  // không có chữ "Nhật" nên giống hệt `inco_rows` (như API).
  'inco_rows_neutral': _incoRows,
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
  r.get('/sales/preorders', (_) => ok(_preorders()));
  r.get('/kho/lots/{id}', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    // API PR #294: chi tiết lô có `origin_jp` (quốc gia NCC, không có thì
    // ngoại tệ của lô).
    final sup = _suppliers
        .where((s) => s['id'] == lot['supplier_id'])
        .firstOrNull;
    return ok({
      ..._present(lot),
      'origin_jp': khoOriginJp(
        country: sup?['country'] as String?,
        currency: lot['fx_currency'] as String?,
      ),
    });
  });
  r.post('/kho/lots', (req) {
    final body = _fxIn(req.json);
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
    final body = _fxIn(req.json);
    final err = _applyHeader(copy, body) ?? _applyItems(copy, body);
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
    final err = _applyCost(c, _fxIn(req.json, cost: true));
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
    final err = _applyCost(copy, _fxIn(req.json, cost: true));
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
    final body = _fxIn(req.json);
    if (body.containsKey('pay_rows')) lot['pay_rows'] = body['pay_rows'];
    if (body.containsKey('invoice_yen')) {
      lot['invoice_yen'] = body['invoice_yen'];
    }
    return ok(_present(lot));
  });
  // Hai kho để Tồn kho (KHO-1) có Chuyển kho + cột Kho.
  r.get(
    '/kho/meta',
    (_) => ok({
      'kinds': _kinds,
      // KHO-7: cùng danh sách sửa được ở Danh sách kho.
      'warehouses': khoDemoWarehouses,
      'multi_warehouse': khoDemoMultiWarehouse(),
      'can': const {
        'read': true,
        'cost': true,
        'write': true,
        'adjust': true,
        // KHO-5: vai demo duyệt được phiếu điều chỉnh.
        'adjust.approve': true,
        'close': true,
        'settings': true,
      },
      'locked_through': _lockedThrough,
    }),
  );
  // Báo cáo Nhập khẩu (NK-9) — tính từ lô demo như `KhoImportReports`.
  r.get('/nk/reports/fx/payments', (req) {
    final usd = req.q('currency') == 'USD';
    return ok({
      ...(usd ? _fxPaymentsUsd() : _fxPayments()),
      'currencies': const ['JPY', 'USD'],
    });
  });
  r.get(
    '/nk/reports/fx',
    (req) => DemoResponse(200, {
      'success': true,
      'data': req.q('currency') == 'USD' ? _fxMonthsUsd : _fxMonths(),
      'meta': {
        'currencies': const ['JPY', 'USD'],
      },
    }),
  );
  r.get('/nk/reports/shipping', (_) => ok(_shippingReport()));
  r.get('/nk/reports/suppliers', (req) {
    final y = req.q('year');
    final year = y == null || y.isEmpty ? null : int.tryParse(y);
    if (y != null && y.isNotEmpty && (year == null || year < 2000)) {
      return unprocessable('Năm không hợp lệ.');
    }
    return ok(_supplierReport(year));
  });
  r.get('/audit/logs', (req) {
    // Lịch sử tài liệu (VIEC-7).
    if (req.q('target_type') == 'business_document') {
      return ok(workDocumentsDemo.audit(req.q('target_id')));
    }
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
  // Cược vỏ của mọi lô (API #326): đang giữ trước, cũ nhất trước; > 60 ngày
  // là "lâu".
  r.get('/nk/deposits', (_) {
    final today = DateTime.now();
    final rows = <Map<String, dynamic>>[];
    for (final l in _lots) {
      final ship = l['ship'] as Map;
      for (final d in (l['deposits'] as List).cast<Map<String, dynamic>>()) {
        final held = d['status'] == 'held';
        final on = DateTime.tryParse('${d['date'] ?? ''}');
        final days = on == null ? 0 : today.difference(on).inDays;
        final amount = d['amount'] as int;
        final back = (d['returned'] as int?) ?? 0;
        rows.add({
          'id': d['id'],
          'lot_id': l['id'],
          'lot_code': l['code'],
          'supplier_name': l['supplier_name'],
          'forwarder_id': ship['forwarder_id'],
          'forwarder': ship['forwarder_name'],
          'holder': d['holder'],
          'amount': amount,
          'date': d['date'],
          'status': d['status'],
          'days': days,
          'long': held && days > 60,
          'returned': back,
          'returned_at': d['returned_at'],
          'cut': held ? 0 : amount - back,
          'reason': d['reason'],
          'note': d['note'],
        });
      }
    }
    rows.sort((a, b) {
      final h =
          (a['status'] == 'held' ? 0 : 1) - (b['status'] == 'held' ? 0 : 1);
      return h != 0 ? h : '${a['date']}'.compareTo('${b['date']}');
    });
    final held = rows.where((r) => r['status'] == 'held');
    return DemoResponse(200, {
      'data': rows,
      'summary': {
        'held_count': held.length,
        'held_amount': held.fold<int>(0, (s, r) => s + (r['amount'] as int)),
        'long_count': held.where((r) => r['long'] == true).length,
        'returned_count': rows.length - held.length,
        'cut_amount': rows.fold<int>(0, (s, r) => s + (r['cut'] as int)),
      },
      'meta': {
        'page': 1,
        'per_page': 100,
        'total': rows.length,
        'last_page': 1,
      },
    });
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
  r.get('/nk/settings', (_) => ok(_settings()));
  r.put('/nk/settings', (req) => _saveSettings(req.json));
  _registerForwarders(r);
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
  r.put('/nk/lots/{id}/customs', (req) => _saveCustoms(_find(req), req.json));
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
    final body = _fxIn(req.json);
    final date = '${body['date'] ?? ''}';
    final dateErr = _dateError(date);
    if (dateErr != null) return _fieldError('date', dateErr);
    // Bản Chính (API #326): lô chưa về chỉ nhập kho từ "Đang thông quan".
    if (lot['status'] != 'received' &&
        (lot['ship'] as Map)['stage'] != 'clearing') {
      return unprocessable(
        'Lô chưa tới chặng Đang thông quan, chưa nhập kho được.',
      );
    }
    // Bản Chính đợt 5 (API #346): nhập đủ cả lô — gửi `items` thì phải đủ
    // mọi cây còn mở; không gửi = nhận tất cả.
    final supplementary = lot['status'] == 'received';
    final items = (lot['items'] as List).cast<Map<String, dynamic>>();
    final news = (lot['news'] as List).cast<Map<String, dynamic>>();
    bool isOpen(Map<String, dynamic> i) =>
        i['status'] == 'pending' || i['status'] == 'missing';
    final open = items.where(isOpen).toList();
    final sent = body['items'] is List;
    final ticked = {
      for (final t in (body['items'] as List? ?? const []))
        (t as Map)['iid']: t,
    };
    if (sent) {
      final left = [
        for (final i in open)
          if (!ticked.containsKey(i['iid'])) i,
      ];
      if (left.isNotEmpty) {
        return _fieldError(
          'items',
          'Nhập kho phải đủ cả lô. Còn ${left.length} cây: '
              '${left.map((i) => i['model']).join(', ')}. Cây không về thì bỏ '
              'khỏi lô trước.',
        );
      }
    }
    final newsLeft = !supplementary && news.any((n) => n['received_qty'] == 0);
    if (open.isEmpty && !newsLeft) {
      return _fieldError('items', 'Lô không còn gì để nhập kho.');
    }
    for (final i in open) {
      final t = ticked[i['iid']] ?? const <String, Object?>{};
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
  r.post('/kho/lots/{id}/drop', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    final ids = {...(req.json['items'] as List? ?? const [])};
    (lot['items'] as List).removeWhere(
      (i) => ids.contains((i as Map)['iid']) && i['status'] != 'received',
    );
    _recount(lot);
    return ok(_present(lot));
  });
  r.post('/kho/lots/{id}/report-missing', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    return ok({'ok': true});
  });
  r.get('/kho/lots/{id}/close-preview', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    if (lot['status'] != 'received') {
      return _fieldError('rate', 'Lô chưa về kho.');
    }
    final totals = lot['totals'] as Map<String, dynamic>;
    final base =
        ((lot['closed_rate'] ?? lot['applied_rate'] ?? lot['rate']) as num?)
            ?.toDouble() ??
        0;
    final sug = (totals['suggested_rate'] as num?)?.toDouble() ?? base;
    final rate = double.tryParse(req.q('rate') ?? '') ?? sug;
    final yen = (totals['received_yen'] as num?)?.toDouble() ?? 0;
    final due = (totals['due_yen'] as num?) ?? 0;
    final planned = (lot['costs'] as List)
        .where((c) => (c as Map)['status'] != 'paid')
        .length;
    final pct = base > 0 ? ((rate - base) / base * 1000).round() / 10 : null;
    return ok({
      'rate': rate,
      'suggested_rate': sug,
      'base_rate': base > 0 ? base : null,
      'rate_change_pct': pct,
      'needs_confirm': pct != null && pct.abs() >= 5,
      'conditions': [
        {'key': 'due', 'ok': due == 0, 'n': due, 'text': 'còn nợ NCC'},
        {
          'key': 'planned',
          'ok': planned == 0,
          'n': planned,
          'text': 'còn $planned khoản chưa trả',
        },
      ],
      'total_before': (yen * base).round(),
      'total_after': (yen * rate).round(),
      'orders': const <Object>[],
    });
  });
  r.post('/kho/lots/{id}/reopen', (req) {
    final lot = _find(req);
    if (lot == null) return notFound();
    if (lot['closed'] != true) return unprocessable('Lô chưa chốt giá vốn.');
    final reason = '${req.json['reason'] ?? 'manual'}';
    if (reason == 'manual' && '${req.json['note'] ?? ''}'.trim().isEmpty) {
      return _fieldError('note', 'Ghi rõ lý do mở chốt.');
    }
    lot
      ..['closed'] = false
      ..['reclose'] = {
        'reason': reason,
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
    final base =
        ((lot['closed_rate'] ?? lot['applied_rate'] ?? lot['rate']) as num?)
            ?.toDouble() ??
        0;
    if (base > 0 &&
        ((rate - base) / base).abs() >= 0.05 &&
        req.json['confirm_rate_change'] != true) {
      return _fieldError(
        'rate',
        'Tỉ lệ lệch từ 5% so với tỉ lệ đang dùng. Xác nhận đã kiểm lại.',
      );
    }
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

// ---------------- Đại lý hải quan + bảng kê (NK-6) ----------------

/// Đại lý demo (`GET /nk/forwarders`, API `KhoForwarders`): Sao Mai đủ hồ sơ
/// (nhân sự, tài khoản, hai báo giá, một bảng kê đã trả cho EP 64), Vinatrans
/// gán EP 63, Hải An chưa có lô (xoá được), Phương Linh ngừng dùng.
final _forwarders = <Map<String, dynamic>>[
  {
    'id': 'fw-saomai',
    'name': 'Công ty TNHH Sao Mai Logistics',
    'short': 'Sao Mai',
    'tax': '0312456789',
    'contact': 'Chị Lan',
    'phone': '028 3740 2211',
    'email': 'ops@saomai.vn',
    'ports': 'Cát Lái, Hiệp Phước',
    'address': 'Q.2, TP Thủ Đức',
    'accts': [
      {
        'kind': 'company',
        'no': '0071001234567',
        'owner': 'CTY TNHH SAO MAI LOGISTICS',
        'bank': 'Vietcombank',
        'swift': null,
      },
    ],
    'staff': 25,
    'biz': 'Khai báo hải quan hàng nhập, kéo container cảng Cát Lái, xin C/O',
    'services': ['hq', 'cont'],
    'note': 'Thanh toán trong 7 ngày sau bảng kê',
    'people': [
      {
        'name': 'Nguyễn Thị Lan',
        'role': 'Chứng từ, khai báo',
        'phone': '0903 412 778',
        'email': '',
        'zalo': '0903412778',
        'note': '',
      },
      {
        'name': 'Trần Văn Hậu',
        'role': 'Điều xe kéo cont',
        'phone': '0918 220 615',
        'email': '',
        'zalo': '',
        'note': '',
      },
    ],
    'quotes': [
      {
        'id': 'q-sm-2026',
        'title': 'Báo giá dịch vụ 2026',
        'date': '2026-01-01',
        'valid': '2026-12-31',
        'note': '',
        'lines': [
          {
            'name': 'Phí khai báo hải quan',
            'unit': 'tờ khai',
            'price': 1200000,
            'note': null,
          },
          {
            'name': 'Kéo container về kho',
            'unit': "cont 40'",
            'price': 3800000,
            'note': 'nội thành',
          },
        ],
        'files': [
          {
            'id': 'fq-1',
            'name': 'BaoGia-SaoMai-2026.pdf',
            'url': 'https://example.com/BaoGia-SaoMai-2026.pdf',
            'mime_type': 'application/pdf',
            'size': 317440,
          },
        ],
      },
      {
        'id': 'q-sm-2025',
        'title': 'Báo giá 2025',
        'date': '2025-01-02',
        'valid': '2025-12-31',
        'note': '',
        'lines': [
          {
            'name': 'Phí khai báo hải quan',
            'unit': 'tờ khai',
            'price': 1100000,
            'note': null,
          },
        ],
        'files': <Object>[],
      },
    ],
    'bills': [
      {
        'id': 'bk-1',
        'no': 'BK-1188',
        'date': '2026-11-28',
        'amount': 5000000,
        'status': 'paid',
        'paid_at': '2026-12-02',
        'pays': [
          {'account_id': 'ma-vcb', 'amount': 5000000},
        ],
        'account_id': 'ma-vcb',
        'split_by': 'manual',
        'split': [
          {'lot_id': 'nk-64', 'amount': 5000000},
        ],
      },
    ],
    'off': false,
  },
  {
    'id': 'fw-vinatrans',
    'name': 'Vinatrans',
    'short': null,
    'contact': 'Anh Hùng',
    'phone': '0909 118 226',
    'ports': 'Cát Lái',
    'accts': <Object>[],
    'services': ['hq'],
    'people': <Object>[],
    'quotes': <Object>[],
    'bills': <Object>[],
    'off': false,
  },
  {
    'id': 'fw-haian',
    'name': 'Hải An Express',
    'short': null,
    'contact': 'Chị Mai',
    'phone': '0225 3835 110',
    'ports': 'Hải Phòng',
    'accts': <Object>[],
    'services': ['hq', 'sea'],
    'people': <Object>[],
    'quotes': [
      {
        'id': 'q-ha-1',
        'title': 'Báo giá tháng 11',
        'date': '2026-11-01',
        'valid': '2026-11-30',
        'note': '',
        'lines': [
          {
            'name': 'Phí khai báo hải quan',
            'unit': 'tờ khai',
            'price': 1000000,
            'note': null,
          },
        ],
        'files': <Object>[],
      },
    ],
    'bills': <Object>[],
    'off': false,
  },
  {
    'id': 'fw-phuonglinh',
    'name': 'Công ty Phương Linh',
    'short': 'Phương Linh',
    'accts': <Object>[],
    'services': ['hq'],
    'people': <Object>[],
    'quotes': <Object>[],
    'bills': <Object>[],
    'off': true,
  },
];

const _shippingCats = {'sea', 'truck', 'port', 'customs_fee', 'service'};

String? _fwdOf(Map<String, dynamic> lot) =>
    (lot['ship'] as Map<String, dynamic>)['forwarder_id'] as String?;

List<Map<String, dynamic>> _costsOf(Map<String, dynamic> lot) =>
    (lot['costs'] as List).cast<Map<String, dynamic>>();

/// Chi phí logistics của lô (nhóm vận chuyển, khoản hoàn âm).
int _logistics(Map<String, dynamic> lot) {
  var sum = 0;
  for (final c in _costsOf(lot)) {
    if (_shippingCats.contains(c['cat'])) {
      sum += (c['refund'] == true ? -1 : 1) * (c['vnd'] as num? ?? 0).toInt();
    }
  }
  return sum;
}

/// Phí dịch vụ hải quan của lô (API `serviceFee`).
Map<String, Object?> _serviceFee(Map<String, dynamic> lot) {
  var vnd = 0;
  var estimate = 0;
  var billed = false;
  var unpaid = false;
  for (final c in _costsOf(lot)) {
    if (c['bill_id'] != null) {
      billed = true;
      vnd += (c['vnd'] as num? ?? 0).toInt();
      unpaid = unpaid || c['status'] != 'paid';
    } else if (_isServiceEstimate(c)) {
      estimate += (c['vnd'] as num? ?? 0).toInt();
    }
  }
  return {
    'vnd': vnd,
    'status': billed ? (unpaid ? 'planned' : 'paid') : null,
    'estimate': estimate,
  };
}

bool _isServiceEstimate(Map<String, dynamic> c) =>
    c['bill_id'] == null &&
    c['split'] == null &&
    c['status'] != 'paid' &&
    '${c['name']}'.toLowerCase().contains('dịch vụ hải quan');

/// Đại lý kèm `stats`, `unpaid`, `lots` như API `KhoForwarders::list`.
Map<String, dynamic> _presentForwarder(Map<String, dynamic> f) {
  final mine = _lots.where((l) => _fwdOf(l) == f['id']).toList();
  final byLot = {for (final l in mine) l['id'] as String: _logistics(l)};
  final fees = {for (final l in mine) l['id'] as String: _serviceFee(l)};
  final cost = byLot.values.fold<int>(0, (a, v) => a + v);
  final received = mine.where((l) => l['status'] == 'received').length;
  return {
    ...f,
    'lots': mine.length,
    'unpaid': [
      for (final b in (f['bills'] as List).cast<Map<String, dynamic>>())
        if (b['status'] != 'paid') (b['amount'] as num).toInt(),
    ].fold<int>(0, (a, v) => a + v),
    'stats': {
      'lots': mine.length,
      'active': mine.length - received,
      'received': received,
      'cost_vnd': cost,
      'per_lot': mine.isEmpty ? null : (cost / mine.length).round(),
      'by_lot': byLot,
      'fee_by_lot': fees,
      'waiting_codes': [
        for (final l in mine)
          if (fees[l['id']]!['status'] == null) l['code'],
      ],
    },
  };
}

Map<String, Object?> _forwarderSummary() {
  final year = DateTime.now().year;
  final active = <String>[];
  final loose = <String>[];
  var cost = 0;
  for (final l in _lots) {
    final f = _fwdOf(l);
    final received = l['status'] == 'received';
    if (f != null && !received) active.add(l['code'] as String);
    if (f == null && !received && l['stage'] != 'ordered') {
      loose.add(l['code'] as String);
    }
    final day = '${l['eta'] ?? l['received_at'] ?? l['ordered_at'] ?? ''}';
    if (f != null && day.startsWith('$year')) cost += _logistics(l);
  }
  return {
    'active_lots': active.length,
    'active_codes': active.take(3).toList(),
    'year': year,
    'year_cost_vnd': cost,
    'unassigned_lots': loose.length,
    'unassigned_codes': loose.take(3).toList(),
  };
}

Map<String, dynamic>? _findForwarder(String? id) =>
    _forwarders.where((f) => f['id'] == id).firstOrNull;

/// Ghi đại lý như API (`NkForwarderRequest` + `KhoForwarders::attrs`, rút
/// gọn): tên bắt buộc, không trùng; nhân sự bỏ dòng trống; báo giá có id.
DemoResponse? _applyForwarder(
  Map<String, dynamic> f,
  Map<String, dynamic> body,
) {
  final name = '${body['name'] ?? f['name'] ?? ''}'.trim();
  if (name.isEmpty) return _fieldError('name', 'Nhập tên đơn vị.');
  final taken = _forwarders.any(
    (x) =>
        x['id'] != f['id'] &&
        '${x['name']}'.toLowerCase() == name.toLowerCase(),
  );
  if (taken) return _fieldError('name', 'Đã có đơn vị tên này.');
  final email = '${body['email'] ?? ''}'.trim();
  if (email.isNotEmpty && !email.contains('@')) {
    return _fieldError(
      'email',
      'Trường email phải là một địa chỉ email hợp lệ.',
    );
  }
  for (final k in const [
    'short',
    'tax',
    'contact',
    'phone',
    'email',
    'ports',
    'address',
    'accts',
    'staff',
    'biz',
    'services',
    'note',
    'off',
  ]) {
    if (body.containsKey(k)) f[k] = body[k];
  }
  f['name'] = name;
  if (body['people'] case final List people) {
    f['people'] = [
      for (final p in people.cast<Map<String, dynamic>>())
        if ('${p['name'] ?? ''}${p['phone'] ?? ''}${p['email'] ?? ''}'
            .trim()
            .isNotEmpty)
          p,
    ];
  }
  if (body['quotes'] case final List quotes) {
    f['quotes'] = [
      for (final q in quotes.cast<Map<String, dynamic>>())
        {...q, 'id': q['id'] ?? 'q-${_seq++}'},
    ];
  }
  return null;
}

/// Ghi bảng kê như API `KhoForwarders::saveBill` (rút gọn): tổng chia = tổng
/// phí; lô mới phải gán đại lý này; mỗi lô một bảng kê; thay khoản "dịch vụ
/// hải quan" ước tính; Đã trả cần ngày ≤ hôm nay, ngoài tháng khoá sổ, tổng
/// tài khoản = bảng kê.
DemoResponse _saveBill(Map<String, dynamic> f, Map<String, dynamic> body) {
  final bills = (f['bills'] as List).cast<Map<String, dynamic>>();
  final id = body['id'] as String? ?? 'bk-${_seq++}';
  final prev = bills.where((b) => b['id'] == id).firstOrNull;
  if (body['id'] != null && prev == null) return notFound();
  final amount = (body['amount'] as num? ?? 0).toInt();
  if (amount < 1) return _fieldError('amount', 'Nhập tổng phí.');
  final split = <String, int>{};
  for (final s in (body['split'] as List? ?? const []).cast<Map>()) {
    final a = (s['amount'] as num? ?? 0).toInt();
    if (a > 0) split['${s['lot_id']}'] = (split['${s['lot_id']}'] ?? 0) + a;
  }
  if (split.values.fold<int>(0, (a, v) => a + v) != amount) {
    return _fieldError('split', 'Tổng phần chia phải bằng tổng tiền bảng kê.');
  }
  final status = '${body['status'] ?? 'planned'}';
  String? paidAt;
  var pays = <Map<String, Object?>>[];
  if (status == 'paid') {
    paidAt = '${body['paid_at'] ?? body['date']}';
    if (paidAt.compareTo(_today()) > 0) {
      return _fieldError('paid_at', 'Ngày trả chưa tới. Ghi khi đã trả thật.');
    }
    if (paidAt.substring(0, 7).compareTo(_lockedThrough) <= 0) {
      return _fieldError('date', _lockedText);
    }
    pays = [
      for (final p in (body['pays'] as List? ?? const []).cast<Map>())
        if ((p['amount'] as num? ?? 0) > 0)
          {
            'account_id': p['account_id'],
            'amount': (p['amount'] as num).toInt(),
          },
    ];
    if (pays.isEmpty) {
      pays = [
        {'account_id': body['account_id'], 'amount': amount},
      ];
    }
    final sum = pays.fold<int>(0, (a, p) => a + (p['amount']! as int));
    if (sum != amount) {
      return _fieldError(
        'pays',
        'Tổng các tài khoản phải bằng ${_dots(amount)} ₫.',
      );
    }
  }
  final prevLots = [
    for (final s in (prev?['split'] as List? ?? const []).cast<Map>())
      '${s['lot_id']}',
  ];
  final touch = {...prevLots, ...split.keys};
  for (final lid in split.keys) {
    final lot = _lots.where((l) => l['id'] == lid).firstOrNull;
    if (lot == null) return _fieldError('split', 'Không tìm thấy.');
    if (!prevLots.contains(lid) && _fwdOf(lot) != f['id']) {
      return _fieldError(
        'split',
        'Lô ${lot['code']} chưa gán đại lý này. Gán đại lý ở Theo dõi lô '
            'trước.',
      );
    }
    if (_costsOf(lot).any((c) => c['bill_id'] != null && c['bill_id'] != id)) {
      return _fieldError(
        'split',
        'Lô ${lot['code']} đã có bảng kê phí. Mỗi lô chỉ chia một lần.',
      );
    }
  }
  // Khoản đã trả của bảng kê cũ trong tháng khoá sổ: không bỏ được.
  for (final lid in touch) {
    final lot = _lots.where((l) => l['id'] == lid).firstOrNull;
    for (final c
        in lot == null ? const <Map<String, dynamic>>[] : _costsOf(lot)) {
      if (c['bill_id'] == id &&
          c['status'] == 'paid' &&
          '${c['date']}'.substring(0, 7).compareTo(_lockedThrough) <= 0) {
        return _fieldError('date', _lockedText);
      }
    }
  }
  final no = '${body['no'] ?? ''}'.trim();
  final bill = <String, dynamic>{
    'id': id,
    'no': no,
    'date': body['date'],
    'amount': amount,
    'status': status,
    'paid_at': paidAt,
    'pays': pays,
    'account_id': pays.firstOrNull?['account_id'],
    'split_by': body['split_by'] ?? 'manual',
    'split': [
      for (final e in split.entries) {'lot_id': e.key, 'amount': e.value},
    ],
  };
  final queue = pays.isEmpty
      ? [
          {'account_id': null, 'amount': amount},
        ]
      : [for (final p in pays) Map<String, Object?>.of(p)];
  for (final lid in touch) {
    final lot = _lots.firstWhere((l) => l['id'] == lid);
    final costs = _unfillBill(_costsOf(lot), id);
    final segs = <Map<String, Object?>>[];
    var need = split[lid] ?? 0;
    while (need > 0 && queue.isNotEmpty) {
      final k = need < (queue.first['amount']! as int)
          ? need
          : queue.first['amount']! as int;
      segs.add({'account_id': queue.first['account_id'], 'amount': k});
      queue.first['amount'] = (queue.first['amount']! as int) - k;
      need -= k;
      if (queue.first['amount'] == 0) queue.removeAt(0);
    }
    lot['costs'] = _fillBill(costs, segs, bill);
  }
  // Danh sách mới (danh sách mẫu có kiểu phần tử hẹp hơn, không thêm vào được).
  f['bills'] = prev == null
      ? [...bills, bill]
      : [for (final b in bills) identical(b, prev) ? bill : b];
  return ok(_presentForwarder(f));
}

/// Bỏ khoản của bảng kê [billId]; khoản ước tính bị thay được trả lại.
List<Map<String, dynamic>> _unfillBill(
  List<Map<String, dynamic>> costs,
  String billId,
) {
  final out = <Map<String, dynamic>>[];
  var restored = false;
  for (final c in costs) {
    if (c['bill_id'] != billId) {
      out.add(c);
    } else if (!restored && c['bill_prev'] is Map) {
      restored = true;
      out.add(Map<String, dynamic>.from(c['bill_prev'] as Map));
    }
  }
  return out;
}

/// Ghi phần bảng kê của lô: thay khoản ước tính đầu tiên, không có thì thêm.
List<Map<String, dynamic>> _fillBill(
  List<Map<String, dynamic>> costs,
  List<Map<String, Object?>> segs,
  Map<String, dynamic> bill,
) {
  if (segs.isEmpty) return costs;
  final est = costs.indexWhere(_isServiceEstimate);
  final paid = bill['status'] == 'paid';
  final rows = [
    for (var n = 0; n < segs.length; n++)
      {
        ..._cost(
          'c-${_seq++}',
          'Phí dịch vụ hải quan ${bill['no']}'.trim(),
          vnd: segs[n]['amount']! as int,
          paid: paid ? bill['paid_at'] as String : null,
          cat: 'service',
          bill: bill['id'] as String,
        ),
        'date': paid ? bill['paid_at'] : bill['date'],
        'account_id': segs[n]['account_id'],
        if (n == 0 && est >= 0) 'bill_prev': costs[est],
      },
  ];
  if (est < 0) return [...costs, ...rows];
  return [...costs]
    ..removeAt(est)
    ..insertAll(est, rows);
}

String _dots(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

void _registerForwarders(DemoRoutes r) {
  r.get(
    '/nk/forwarders',
    (_) => DemoResponse(200, {
      'success': true,
      'data': [for (final f in _forwarders) _presentForwarder(f)],
      'meta': {'summary': _forwarderSummary()},
    }),
  );
  r.post('/nk/forwarders', (req) {
    final f = <String, dynamic>{
      'id': 'fw-new-${_seq++}',
      'accts': <Object>[],
      'services': <Object>[],
      'people': <Object>[],
      'quotes': <Object>[],
      'bills': <Object>[],
      'off': false,
    };
    final err = _applyForwarder(f, req.json);
    if (err != null) return err;
    _forwarders.add(f);
    return created(_presentForwarder(f));
  });
  r.put('/nk/forwarders/{id}', (req) {
    final f = _findForwarder(req.params['id']);
    if (f == null) return notFound();
    final copy = {...f};
    final err = _applyForwarder(copy, req.json);
    if (err != null) return err;
    f.addAll(copy);
    return ok(_presentForwarder(f));
  });
  r.delete('/nk/forwarders/{id}', (req) {
    final f = _findForwarder(req.params['id']);
    if (f == null) return notFound();
    final n = _lots.where((l) => _fwdOf(l) == f['id']).length;
    if (n > 0) {
      return _fieldError(
        'id',
        'Đơn vị đã gắn với $n lô nên không xóa được. Hãy tích “Ngừng dùng”.',
      );
    }
    if ((f['bills'] as List).isNotEmpty) {
      return _fieldError(
        'id',
        'Đơn vị đã có bảng kê phí nên không xóa được. Hãy tích “Ngừng dùng”.',
      );
    }
    _forwarders.remove(f);
    return ok({'deleted': true});
  });
  r.put('/nk/forwarders/{id}/bills', (req) {
    final f = _findForwarder(req.params['id']);
    return f == null ? notFound() : _saveBill(f, req.json);
  });
  r.post('/nk/forwarders/{id}/bills/{bill}/pay', (req) {
    final f = _findForwarder(req.params['id']);
    final b = (f?['bills'] as List?)
        ?.cast<Map<String, dynamic>>()
        .where((b) => b['id'] == req.params['bill'])
        .firstOrNull;
    if (f == null || b == null) return notFound();
    final paidAt = '${req.json['paid_at'] ?? ''}';
    if (paidAt.isEmpty) return _fieldError('paid_at', 'Chọn ngày trả.');
    final pays = req.json['pays'];
    if (pays is! List || pays.isEmpty || pays.length > 10) {
      return _fieldError('pays', 'Nhập từ 1 đến 10 tài khoản.');
    }
    return _saveBill(f, {
      ...b,
      'status': 'paid',
      'paid_at': paidAt,
      'pays': pays,
    });
  });
  r.delete('/nk/forwarders/{id}/bills/{bill}', (req) {
    final f = _findForwarder(req.params['id']);
    final bills = (f?['bills'] as List?)?.cast<Map<String, dynamic>>();
    final b = bills?.where((b) => b['id'] == req.params['bill']).firstOrNull;
    if (f == null || b == null) return notFound();
    for (final s in (b['split'] as List).cast<Map>()) {
      final lot = _lots.where((l) => l['id'] == s['lot_id']).firstOrNull;
      if (lot == null) continue;
      for (final c in _costsOf(lot)) {
        if (c['bill_id'] == b['id'] &&
            c['status'] == 'paid' &&
            '${c['date']}'.substring(0, 7).compareTo(_lockedThrough) <= 0) {
          return _fieldError('date', _lockedText);
        }
      }
      lot['costs'] = _unfillBill(_costsOf(lot), b['id'] as String);
    }
    f['bills'] = [
      for (final x in bills!)
        if (!identical(x, b)) x,
    ];
    return ok(_presentForwarder(f));
  });
}

// ---------------- Báo cáo Nhập khẩu (NK-9) ----------------
// Chép rút gọn `KhoImportReports` của API: tính thẳng từ lô demo nên số khớp
// mọi màn khác (Thanh toán lô, Chi phí nhập hàng, Đại lý hải quan).

/// Thứ tự nhóm phí vận chuyển (`ImportRules::SHIPPING_CATS`).
const _shipCatOrder = ['sea', 'truck', 'port', 'customs_fee', 'service'];

/// Cây có sự cố ở xưởng (demo cho cột "Cây lỗi").
const _defectUnits = {'u-63-2'};

/// Số món của lô demo: cây + hàng mới (API `unitCount`); lô demo chưa kê cây
/// lấy số cây ở `totals.units`.
int _unitsOf(Map<String, dynamic> lot) {
  final items = (lot['items'] as List).length;
  final news = [
    for (final n in (lot['news'] as List).cast<Map>())
      (n['qty'] as num).toInt(),
  ].fold<int>(0, (s, n) => s + n);
  final units = items > 0
      ? items
      : ((lot['totals'] as Map)['units'] as num? ?? 0).toInt();
  return units + news;
}

int? _avg(int sum, int n) => n > 0 ? (sum / n).round() : null;

Map<String, dynamic> _shippingReport() {
  final names = {
    for (final f in _forwarders) f['id'] as String: f['name'] as String,
  };
  final lots = <Map<String, dynamic>>[];
  final by = <String, Map<String, dynamic>>{};
  for (final l in _lots) {
    if (l['stage'] == 'ordered' && l['status'] != 'received') continue;
    final sum = {for (final c in _shipCatOrder) c: 0};
    for (final c in _costsOf(l)) {
      final cat = c['cat'];
      if (sum.containsKey(cat)) {
        sum[cat as String] =
            sum[cat]! +
            (c['refund'] == true ? -1 : 1) * (c['vnd'] as num? ?? 0).toInt();
      }
    }
    final fid = _fwdOf(l);
    final units = _unitsOf(l);
    final total = sum.values.fold<int>(0, (s, v) => s + v);
    final row = <String, dynamic>{
      'lot_id': l['id'],
      'code': l['code'],
      'forwarder_id': fid,
      'forwarder': fid == null ? null : names[fid],
      'eta': l['eta'],
      'containers': '${l['container'] ?? ''}'.trim().isEmpty ? 0 : 1,
      'units': units,
      'by_cat': sum,
      'total': total,
      'per_unit': _avg(total, units),
    };
    lots.add(row);
    final f = by.putIfAbsent(
      fid ?? '',
      () => {
        'forwarder_id': fid,
        'forwarder': row['forwarder'],
        'lots': 0,
        'units': 0,
        'containers': 0,
        'by_cat': {for (final c in _shipCatOrder) c: 0},
        'total': 0,
      },
    );
    f['lots'] = (f['lots'] as int) + 1;
    f['units'] = (f['units'] as int) + units;
    f['containers'] = (f['containers'] as int) + (row['containers'] as int);
    final fc = f['by_cat'] as Map<String, int>;
    sum.forEach((k, v) => fc[k] = fc[k]! + v);
    f['total'] = (f['total'] as int) + total;
  }
  final out = [
    for (final f in by.values)
      {
        ...f,
        'per_lot': _avg(f['total'] as int, f['lots'] as int),
        'per_unit': _avg(f['total'] as int, f['units'] as int),
        'per_container': _avg(f['total'] as int, f['containers'] as int),
      },
  ];
  out.sort((a, b) {
    final na = a['forwarder_id'] == null ? 1 : 0;
    final nb = b['forwarder_id'] == null ? 1 : 0;
    return na != nb
        ? na - nb
        : (b['total'] as int).compareTo(a['total'] as int);
  });
  lots.sort((a, b) => '${b['eta'] ?? ''}'.compareTo('${a['eta'] ?? ''}'));
  return {'forwarders': out, 'lots': lots};
}

/// Khoản đã trả có cả ¥ và ₫ (không tính khoản hoàn), mới nhất trước.
List<Map<String, dynamic>> _yenPays() {
  final rows = [
    for (final l in _lots)
      for (final c in _costsOf(l))
        if (c['status'] == 'paid' &&
            c['refund'] != true &&
            (c['jpy'] as num? ?? 0) > 0 &&
            (c['vnd'] as num? ?? 0) > 0 &&
            c['date'] != null)
          <String, dynamic>{
            'date': c['date'],
            'lot_id': l['id'],
            'lot_code': l['code'],
            'cost_id': c['cid'],
            'name': c['name'],
            'fx': (c['jpy'] as num).toInt(),
            'fx_currency': 'JPY',
            'vnd': (c['vnd'] as num).toInt(),
            'rate': ((c['vnd'] as num) / (c['jpy'] as num) * 100).round() / 100,
            'account_id': c['account_id'],
          },
  ];
  rows.sort((a, b) {
    final d = '${b['date']}'.compareTo('${a['date']}');
    return d != 0 ? d : '${b['lot_code']}'.compareTo('${a['lot_code']}');
  });
  return rows;
}

Map<String, dynamic> _fxPayments() {
  final rows = _yenPays();
  final jpy = rows.fold<int>(0, (s, r) => s + (r['fx'] as int));
  final vnd = rows.fold<int>(0, (s, r) => s + (r['vnd'] as int));
  return {
    'summary': {
      'count': rows.length,
      'fx': jpy,
      'fx_currency': 'JPY',
      'vnd': vnd,
      'average': jpy > 0 ? (vnd / jpy * 100).round() / 100 : null,
      'last': rows.firstOrNull,
    },
    'payments': rows.take(200).toList(),
  };
}

/// Tỉ giá USD demo (`?currency=USD`): hai tháng, số đơn vị nhỏ (cent).
const _fxMonthsUsd = <Map<String, dynamic>>[
  {
    'month': '2026-12',
    'count': 2,
    'fx': 2460000,
    'fx_currency': 'USD',
    'vnd': 625146000,
    'rate': 25412.5,
    'change': 0.3,
  },
  {
    'month': '2026-11',
    'count': 3,
    'fx': 3690000,
    'fx_currency': 'USD',
    'vnd': 934893000,
    'rate': 25336.0,
    'change': null,
  },
];

Map<String, dynamic> _fxPaymentsUsd() {
  const last = {
    'date': '2026-12-02',
    'lot_id': 'nk-65',
    'lot_code': 'NK2612-03',
    'fx': 1230000,
    'fx_currency': 'USD',
    'vnd': 312573750,
    'rate': 25412.5,
    'account_id': 'ma-vcb',
  };
  return {
    'summary': {
      'count': 5,
      'average': 25380.2,
      'fx_currency': 'USD',
      'last': last,
    },
    'payments': const [last],
  };
}

List<Map<String, dynamic>> _fxMonths() {
  final m = <String, Map<String, dynamic>>{};
  for (final r in _yenPays()) {
    final k = '${r['date']}'.substring(0, 7);
    final x = m.putIfAbsent(
      k,
      () => {'month': k, 'count': 0, 'fx': 0, 'fx_currency': 'JPY', 'vnd': 0},
    );
    x['count'] = (x['count'] as int) + 1;
    x['fx'] = (x['fx'] as int) + (r['fx'] as int);
    x['vnd'] = (x['vnd'] as int) + (r['vnd'] as int);
  }
  final keys = m.keys.toList()..sort();
  final out = <Map<String, dynamic>>[];
  double? prev;
  for (final k in keys) {
    final x = m[k]!;
    final rate = ((x['vnd'] as int) / (x['fx'] as int) * 100).round() / 100;
    out.add({
      ...x,
      'rate': rate,
      'change': prev == null
          ? null
          : ((rate - prev) / prev * 1000).round() / 10,
    });
    prev = rate;
  }
  return out.reversed.toList();
}

List<Map<String, dynamic>> _supplierReport(int? year) {
  bool inYear(Map<String, dynamic> l) {
    if (year == null) return true;
    final day = l['status'] == 'received'
        ? '${l['received_at'] ?? ''}'
        : '${l['ordered_at'] ?? l['created_at'] ?? ''}';
    return day.length >= 4 && int.tryParse(day.substring(0, 4)) == year;
  }

  final by = <String, Map<String, dynamic>>{};
  for (final l in _lots.where(inYear)) {
    final sid = '${l['supplier_id'] ?? ''}';
    final s = by.putIfAbsent(
      sid,
      () => {
        'supplier_id': sid,
        'supplier': l['supplier_name'],
        'lots': 0,
        'units': 0,
        'received': 0,
        'missing': 0,
        'yen': 0,
        'cost_sum': 0,
        'cost_n': 0,
        'bad': 0,
        'news_qty': 0,
        'news_yen': 0,
        'days': <int>[],
        'models': <String, List<int>>{},
      },
    );
    s['lots'] = (s['lots'] as int) + 1;
    final totals = l['totals'] as Map;
    final received = (totals['received'] as num? ?? 0).toInt();
    final perUnit = received > 0
        ? ((totals['cost_basis_vnd'] as num? ?? 0) / received).round()
        : 0;
    for (final r in (l['items'] as List).cast<Map<String, dynamic>>()) {
      s['units'] = (s['units'] as int) + 1;
      final yen = (r['yen'] as num? ?? 0).toInt();
      s['yen'] = (s['yen'] as int) + yen;
      final mk = '${r['brand'] ?? ''} ${r['model'] ?? ''}'.trim();
      if (mk.isNotEmpty) {
        final m = (s['models'] as Map<String, List<int>>).putIfAbsent(
          mk,
          () => [0, 0],
        );
        m[0]++;
        m[1] += yen;
      }
      if (r['status'] == 'received') s['received'] = (s['received'] as int) + 1;
      if (r['status'] == 'missing') s['missing'] = (s['missing'] as int) + 1;
      final uid = r['unit_id'];
      if (uid != null && perUnit > 0) {
        s['cost_sum'] = (s['cost_sum'] as int) + perUnit;
        s['cost_n'] = (s['cost_n'] as int) + 1;
        if (_defectUnits.contains(uid)) s['bad'] = (s['bad'] as int) + 1;
      }
    }
    for (final n in (l['news'] as List).cast<Map>()) {
      final q = (n['qty'] as num? ?? 0).toInt();
      s['news_qty'] = (s['news_qty'] as int) + q;
      s['news_yen'] =
          (s['news_yen'] as int) + q * (n['yen'] as num? ?? 0).toInt();
    }
    final from = DateTime.tryParse('${l['ordered_at'] ?? ''}');
    final to = DateTime.tryParse('${l['received_at'] ?? ''}');
    if (from != null && to != null) {
      (s['days'] as List<int>).add(to.difference(from).inDays);
    }
  }
  final out = [
    for (final s in by.values)
      () {
        final models = (s['models'] as Map<String, List<int>>).entries.toList()
          ..sort((a, b) => b.value[0].compareTo(a.value[0]));
        final top = [
          for (final e in models.take(3))
            {
              'model': e.key,
              'count': e.value[0],
              'avg_yen': (e.value[1] / e.value[0]).round(),
            },
        ];
        final units = s['units'] as int;
        final costN = s['cost_n'] as int;
        final all = (s['received'] as int) + (s['missing'] as int);
        final days = s['days'] as List<int>;
        return <String, dynamic>{
          'supplier_id': s['supplier_id'],
          'supplier': s['supplier'],
          'lots': s['lots'],
          'units': units,
          'received': s['received'],
          'missing': s['missing'],
          'avg_yen': _avg(s['yen'] as int, units),
          'avg_cost': _avg(s['cost_sum'] as int, costN),
          'bad': s['bad'],
          'bad_pct': costN > 0
              ? ((s['bad'] as int) / costN * 1000).round() / 10
              : null,
          'news_qty': s['news_qty'],
          'news_yen': s['news_yen'],
          'avg_rate': null,
          'missing_pct': all > 0
              ? ((s['missing'] as int) / all * 1000).round() / 10
              : null,
          'lead_days': days.isEmpty
              ? null
              : (days.fold<int>(0, (a, b) => a + b) / days.length).round(),
          'top_models': top,
          'top_model': top.isEmpty
              ? null
              : {'model': top.first['model'], 'count': top.first['count']},
        };
      }(),
  ]..sort((a, b) => (b['units'] as int).compareTo(a['units'] as int));
  return out;
}
