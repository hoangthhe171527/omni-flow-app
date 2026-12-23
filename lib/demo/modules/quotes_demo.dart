import '../demo_backend.dart';
import '../demo_seed.dart';

/// Báo giá cho bản demo: đủ năm trạng thái, một báo giá có cây đã có người mua.
void registerQuotesDemo(DemoRoutes r, DemoLinks links) {
  final store = _QuoteStore();
  Map<String, dynamic>? byId(String id) =>
      store.rows.where((q) => q['id'] == id).firstOrNull;
  links.quote = (id) => switch (byId(id)) {
    final q? => store.out(q),
    null => null,
  };
  links.quoteOrdered = (id, order) => byId(id)?.addAll({
    'quote_status': 'accepted',
    'order_id': order['id'],
    'order_code': order['code'],
  });

  r.get('/quotes', (req) => paged(req, store.list(req)));
  r.get('/quotes/{id}', (req) => store.one(req, (q) => q));
  r.post('/quotes', (req) => created(store.out(store.add(req.json))));
  r.put(
    '/quotes/{id}',
    (req) => store.one(req, (q) {
      for (final e in req.json.entries) {
        q[e.key == 'status' ? 'quote_status' : e.key] = e.value;
      }
      return q;
    }),
  );
  r.post(
    '/quotes/{id}/approve',
    (req) => store.one(req, (q) => q..['quote_status'] = 'accepted'),
  );
  r.post(
    '/quotes/{id}/reject',
    (req) => store.one(
      req,
      (q) => q
        ..['quote_status'] = 'rejected'
        ..['rejected_reason'] = req.json['reason'],
    ),
  );
  r.delete('/quotes/{id}', (req) {
    store.rows.remove(store.find(req));
    return ok(null);
  });
}

class _QuoteStore {
  _QuoteStore() {
    _seed('Nguyễn Thị Lan', 'sent', 5, [
      _unit('ku-2', 'U3H', '2076942', 35500000),
    ]);
    _seed(
      'Đại lý Phím Vàng',
      'sent',
      0,
      [
        _unit('ku-5', 'U1A', '4021188', 27500000, gone: true),
        _unit('ku-3', 'U3H', '5310288', 32500000),
      ],
      mode: 'wholesale',
      vat: '8',
    );
    _seed('Trường nhạc Hoà Âm', 'draft', 7, [
      _unit('ku-2', 'U3H', '2076942', 35500000),
      {
        'item_ref': {'kind': 'sku', 'id': 'ki-1'},
        'name': 'Ghế đàn piano',
        'qty': 3,
        'unit_price': 1200000,
        'availability': {'state': 'ok', 'available': 8},
      },
    ]);
    _seed('Trần Văn Hùng', 'accepted', 3, [
      _unit('ku-1', 'U1H', '4410023', 28900000),
    ], order: 'DH-0148');
    _seed('Lê Thu Hà', 'sent', -2, [_unit('ku-3', 'U3H', '5310288', 36000000)]);
    _seed('Phạm Minh', 'rejected', 1, [
      _unit('ku-2', 'U3H', '2076942', 35500000),
    ], reason: 'Giá cao');
  }

  final rows = <Map<String, dynamic>>[];
  int _seq = 30;

  /// Khách trùng tên ở `crm_demo`.
  static const _customers = {
    'Nguyễn Thị Lan': '01900000-0000-7000-8000-0000000c0001',
    'Trần Văn Hùng': '01900000-0000-7000-8000-0000000c0002',
    'Đại lý Phím Vàng': '01900000-0000-7000-8000-0000000c0016',
  };

  static Map<String, dynamic> _unit(
    String id,
    String model,
    String serial,
    int price, {
    bool gone = false,
  }) => {
    'item_ref': {'kind': 'unit', 'id': id},
    'name': 'YAMAHA $model',
    'serial': serial,
    'specs': demoSpecs('Đen bóng', 121),
    'qty': 1,
    'unit_price': price,
    'availability': {'state': gone ? 'sold' : 'ok'},
  };

  static String _day(int offset) => DateTime.now()
      .add(Duration(days: offset))
      .toIso8601String()
      .substring(0, 10);

  void _seed(
    String customer,
    String status,
    int days,
    List<Map<String, dynamic>> lines, {
    String mode = 'retail',
    String vat = 'none',
    String? order,
    String? reason,
  }) => rows.add(
    add({
      'customer_id': _customers[customer],
      'customer_name': customer,
      'line_items': lines,
      'price_mode': mode,
      'vat_mode': vat,
    })..addAll({
      'quote_status': status,
      'valid_until': _day(days),
      'order_id': order == null ? null : 'dh-148',
      'order_code': order,
      'rejected_reason': reason,
    }),
  );

  Map<String, dynamic> add(Map<String, dynamic> body) {
    final id = 'bg-${++_seq}';
    final q = <String, dynamic>{
      'quote_status': 'draft',
      'valid_until': _day(7),
      ...body,
      'id': id,
      'quote_no': 'BG-00$_seq',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (body['customer_name'] == null) rows.insert(0, q);
    return q;
  }

  Map<String, dynamic>? find(DemoRequest req) =>
      rows.where((q) => q['id'] == req.params['id']).firstOrNull;

  DemoResponse one(
    DemoRequest req,
    Map<String, dynamic> Function(Map<String, dynamic>) edit,
  ) {
    final q = find(req);
    return q == null ? notFound('Không tìm thấy báo giá.') : ok(out(edit(q)));
  }

  /// Như `QuoteResource`: trạng thái suy từ hạn, tổng tính từ dòng hàng.
  Map<String, dynamic> out(Map<String, dynamic> q) {
    final lines = (q['line_items'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final goods = lines.fold<num>(
      0,
      (a, l) =>
          a + ((l['qty'] as num?) ?? 1) * ((l['unit_price'] as num?) ?? 0),
    );
    final vat = switch (q['vat_mode']) {
      '8' => (goods * .08).round(),
      'custom' => (q['vat_amount'] as num?) ?? 0,
      _ => 0,
    };
    final stored = q['quote_status'] as String;
    final late = '${q['valid_until']}'.compareTo(_day(0)) < 0;
    return {
      ...q,
      'status': late && (stored == 'draft' || stored == 'sent')
          ? 'expired'
          : stored,
      'vat_amount': vat,
      'total_amount': goods + vat,
      'unavailable_count': lines
          .where((l) => ((l['availability'] as Map?)?['state'] ?? 'ok') != 'ok')
          .length,
    };
  }

  List<Map<String, dynamic>> list(DemoRequest req) {
    final status = req.q('status');
    final text = req.q('search')?.toLowerCase();
    return [
      for (final q in rows.map(out))
        if ((status == null || q['status'] == status) &&
            (text == null || '$q'.toLowerCase().contains(text)))
          q,
    ];
  }
}
