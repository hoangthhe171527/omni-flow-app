import '../demo_backend.dart';
import '../demo_seed.dart';

/// Bán hàng mới Đợt 3 cho bản demo: `GET /sales/todo` (bốn nhóm đơn, lọc
/// `user_id`), `GET /sales/process` (bước mặc định — `steps: null`) và duyệt
/// đơn `PATCH /orders/{id}/status` (đơn rời nhóm Chờ duyệt, sang Giao hàng).
void registerSalesDemo(DemoRoutes r) {
  final store = _SalesTodoStore();

  r.get('/sales/todo', (req) => ok(store.todo(req.q('user_id'))));
  r.get('/sales/process', (_) => ok({'steps': null, 'count_when': 'deliver'}));
  r.patch('/orders/{id}/status', (req) {
    final id = req.params['id'];
    final o = store.wait.where((o) => o['id'] == id).firstOrNull;
    if (o == null) {
      return DemoResponse(422, {
        'success': false,
        'message': 'Đơn không còn chờ duyệt.',
      });
    }
    store.wait.remove(o);
    store.ship.insert(0, {...o, 'status': 'processing'});
    return ok({'id': id, 'status': 'processing'});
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
}
