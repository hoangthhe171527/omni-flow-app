import '../demo_backend.dart';

/// Máy chủ demo của **Nhập khẩu** (`GET /kho/lots`, `/nk/*`): dữ liệu khớp
/// artifact NK-2b (VVbw) — EP 63B trễ hẹn ở cảng, EP 64 trên tàu WAN HAI 316…
/// Có trạng thái trong RAM: đổi chặng, ghi ngày, tick việc đều đổi dữ liệu.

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
  'totals': {'units': units},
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

void registerImportDemo(DemoRoutes r) {
  r.get('/kho/lots', (_) => ok([for (final l in _lots) _present(l)]));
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
