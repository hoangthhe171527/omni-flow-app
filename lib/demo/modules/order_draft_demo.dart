import '../demo_backend.dart';
import '../demo_seed.dart';
import 'import_demo.dart';
import 'kho_demo.dart';

/// Giỏ của bản demo, hàng lấy ở Kho và Nhập khẩu. Đứng trước `/orders/{id}`.
void registerOrderDraftDemo(DemoRoutes r, DemoLinks links) => DemoOrderDraft(
  goods: (line, {dealer = false}) => line['lot_id'] != null
      ? demoLotGoods(line)
      : demoKhoGoods(line, dealer: dealer),
  customer: (id) => links.customer?.call(id),
  quote: (id) => links.quote?.call(id),
  onPlaced: (order, lines) {
    demoKhoHold(order, lines);
    demoLotHold(order, lines);
    demoPutOrder(order);
    if (order['quote_id'] case final String q) {
      links.quoteOrdered?.call(q, order);
    }
  },
).register(r);

/// Món của giỏ tra ở kho: `{state, available, kind, name, serial, lot, ws, rt,
/// floor, cost, category, refurb_tpl}`; null = không còn.
typedef DemoGoods =
    Map<String, dynamic>? Function(Map<String, dynamic> line, {bool dealer});

/// Đơn đang soạn (Bản Chính đợt 4A) cho bản demo: một giỏ trong bộ nhớ, tính
/// như `OrderDraftPricing` của máy chủ (tách đơn theo lô, VAT, cọc, hạn mức),
/// có `rev` và 409. Test của giỏ dùng lại đúng máy chủ này.
class DemoOrderDraft {
  DemoOrderDraft({
    required this.goods,
    required this.customer,
    this.quote,
    this.onPlaced,
  });

  final DemoGoods goods;

  /// `{id, name, price_tier, discount_pct, debt, credit_limit}`.
  final Map<String, dynamic>? Function(String id) customer;

  /// `GET /quotes/{id}` dạng thô.
  final Map<String, dynamic>? Function(String id)? quote;

  /// Vừa tạo một đơn; [lines] là các dòng của đơn đó.
  final void Function(
    Map<String, dynamic> order,
    List<Map<String, dynamic>> lines,
  )?
  onPlaced;

  static const _blank = <String, dynamic>{
    'customer_id': null,
    'price_mode': null,
    'vat_mode': 'none',
    'vat_amount': null,
    'deliver_on': null,
    'hold_until': null,
    'note': null,
    'quote_id': null,
    'sales_opportunity_id': null,
    'deposit': null,
    'lines': <Map<String, dynamic>>[],
  };

  int rev = 1;
  bool placing = false;
  Map<String, dynamic> fields = {..._blank};

  /// Đơn tạo từ giỏ ở từng `rev`.
  final placedAt = <int, List<Map<String, dynamic>>>{};
  int _seq = 151;

  void register(DemoRoutes r) {
    r.get('/order-draft', (_) => ok(view()));
    r.put('/order-draft', (req) => _save(req.json));
    r.delete('/order-draft', (_) {
      _set({..._blank});
      return ok(view());
    });
    r.post('/order-draft/place', (req) => _place(req.json['rev']));
    r.post('/quotes/{id}/to-draft', _fromQuote);
  }

  /// Máy khác vừa ghi vào giỏ.
  void change(Map<String, dynamic> patch) => _set({...fields, ...patch});

  void _set(Map<String, dynamic> next) {
    fields = next;
    rev++;
  }

  DemoResponse _save(Map<String, dynamic> body) {
    if (body['rev'] != rev || placing) return _moved(body['rev']);
    _set({for (final k in _blank.keys) k: body[k] ?? _blank[k]});
    return ok(view());
  }

  DemoResponse _moved(Object? at) {
    final orders = placedAt[at] ?? const <Map<String, dynamic>>[];
    return _conflict(
      orders.isEmpty ? 'ORDER_DRAFT_MOVED' : 'ORDER_DRAFT_PLACED',
      'Đơn đang soạn vừa đổi ở máy khác.',
      orders,
    );
  }

  DemoResponse _conflict(
    String code,
    String message, [
    List<Map<String, dynamic>> orders = const [],
  ]) => DemoResponse(409, {
    'success': false,
    'message': message,
    'code': code,
    'data': view(),
    'orders': orders,
  });

  DemoResponse _place(Object? at) {
    if (at != rev || placing) return _moved(at);
    final v = view();
    final lines = (v['lines'] as List).cast<Map<String, dynamic>>();
    if (v['customer'] == null || lines.isEmpty) {
      return unprocessable('Chọn khách và thêm hàng trước khi tạo đơn.');
    }
    if (lines.any((l) => l['state'] != 'ok')) {
      return unprocessable('Có món không còn bán được.');
    }
    final orders = <Map<String, dynamic>>[];
    for (final g in (v['groups'] as List).cast<Map<String, dynamic>>()) {
      final mine = [
        for (final l in lines)
          if ((g['keys'] as List).contains(l['key'])) l,
      ];
      final n = _seq++;
      final order = <String, dynamic>{
        'id': 'dh-$n',
        'code': 'DH-0$n',
        'status': 'new',
        'value': g['total'],
        'paid': g['deposit'],
        'customer_id': fields['customer_id'],
        'customer_name': (v['customer'] as Map)['name'],
        'product': [for (final l in mine) l['label']].join(', '),
        'price_mode': fields['price_mode'] ?? v['price_level'],
        'vat_mode': fields['vat_mode'],
        'deliver_on': fields['deliver_on'],
        'quote_id': fields['quote_id'],
        'created_at': DateTime.now().toUtc().toIso8601String(),
      };
      orders.add(order);
      onPlaced?.call(order, mine);
    }
    placedAt[rev] = orders;
    _set({..._blank});
    return DemoResponse(201, {
      'success': true,
      'data': orders.first,
      'orders': orders,
    });
  }

  DemoResponse _fromQuote(DemoRequest req) {
    final q = quote?.call(req.params['id']!);
    if (q == null) return notFound('Không tìm thấy báo giá.');
    final busy = (fields['lines'] as List).isNotEmpty;
    if (busy && req.json['replace'] != true) {
      return _conflict('ORDER_DRAFT_IN_USE', 'Bạn đang soạn một đơn khác.');
    }
    var n = 0;
    _set({
      ..._blank,
      'customer_id': q['customer_id'],
      'price_mode': q['price_mode'],
      'vat_mode': q['vat_mode'] ?? 'none',
      'vat_amount': q['vat_mode'] == 'custom' ? q['vat_amount'] : null,
      'note': q['note'],
      'quote_id': q['id'],
      'sales_opportunity_id': q['sales_opportunity_id'],
      'lines': <Map<String, dynamic>>[
        for (final l in (q['line_items'] as List).cast<Map<String, dynamic>>())
          {
            'key': '${q['id']}-${n++}',
            ..._sourceOf((l['item_ref'] as Map?) ?? const {}, l),
            'unit_price': l['unit_price'],
          },
      ],
    });
    return ok(view());
  }

  static Map<String, dynamic> _sourceOf(Map ref, Map<String, dynamic> line) {
    final id = '${ref['id']}';
    final at = id.indexOf(':');
    return switch (ref['kind']) {
      'unit' => {'unit_id': id},
      'sku' => {'item_id': id, 'qty': line['qty']},
      'lot' => {'lot_id': id.substring(0, at), 'iid': id.substring(at + 1)},
      'lot_item' => {
        'lot_id': id.substring(0, at),
        'nid': id.substring(at + 1),
        'qty': line['qty'],
      },
      _ => {'name': line['name'], 'qty': line['qty']},
    };
  }

  Map<String, dynamic> view() {
    final who = fields['customer_id'] == null
        ? null
        : customer(fields['customer_id'] as String);
    final dealer = who?['price_tier'] == 'dealer';
    final own = dealer ? 'wholesale' : 'retail';
    final mode = fields['price_mode'] as String?;
    final level = mode == 'wholesale' || mode == 'retail' ? mode! : own;
    final incl = fields['vat_mode'] == 'incl';
    int net(num p) => incl ? (p * 100 / 108).round() : p.round();

    final lines = [
      for (final l in (fields['lines'] as List).cast<Map<String, dynamic>>())
        _line(
          l,
          level,
          dealer,
          dealer ? (who?['discount_pct'] as num? ?? 0) : 0,
        ),
    ];

    // Tách đơn: hàng có sẵn một đơn, mỗi lô chưa về một đơn; dòng khác theo
    // đơn đầu.
    final byLot = <String?, List<Map<String, dynamic>>>{};
    for (final l in lines) {
      if (l['kind'] == 'free') continue;
      byLot.putIfAbsent(l['lot_id'] as String?, () => []).add(l);
    }
    for (final l in lines) {
      if (l['kind'] != 'free') continue;
      if (byLot.isEmpty) byLot[null] = [];
      byLot.values.first.add(l);
    }
    num sum(List<Map<String, dynamic>> rows, num Function(num price) of) => rows
        .where((l) => l['state'] == 'ok')
        .fold(0, (a, l) => a + of(l['price'] as num) * (l['qty'] ?? 1));
    final goodsAll = byLot.values.fold<num>(0, (a, g) => a + sum(g, net));
    final deposit = (fields['deposit'] as Map?)?['amount'] as num? ?? 0;
    final typedVat = fields['vat_amount'] as num? ?? 0;
    final groups = <Map<String, dynamic>>[];
    for (final MapEntry(key: lotId, value: rows) in byLot.entries) {
      final goods = sum(rows, net);
      final vat = switch (fields['vat_mode']) {
        '8' => (goods * .08).round(),
        'incl' => sum(rows, (p) => p) - goods,
        'custom' => goodsAll == 0 ? 0 : (typedVat * goods / goodsAll).round(),
        _ => 0,
      };
      groups.add({
        'lot': lotId == null ? null : rows.first['lot'],
        'keys': [for (final l in rows) l['key']],
        'goods': goods,
        'vat': vat,
        'total': goods + vat,
        'deposit': 0,
      });
    }
    final vat = groups.fold<num>(0, (a, g) => a + (g['vat'] as num));
    final total = goodsAll + vat;
    var rest = deposit;
    for (final g in groups) {
      final part = rest < (g['total'] as num) ? rest : g['total'] as num;
      g['deposit'] = part;
      rest -= part;
    }
    final debt = who?['debt'] as num? ?? 0;
    final limit = who?['credit_limit'] as num?;
    final due = total > deposit ? total - deposit : 0;
    final cost = _sumOf(lines, 'cost');
    return {
      ...fields,
      'rev': rev,
      'placing': placing,
      'customer': who == null
          ? null
          : {
              for (final k in ['id', 'name', 'price_tier', 'discount_pct'])
                k: who[k],
            },
      'price_level': level,
      'lines': lines,
      'groups': groups,
      'totals': {
        'goods': goodsAll,
        'vat': vat,
        'total': total,
        'deposit': deposit,
        'deposit_over': deposit > total,
        'due': due,
        'profit': goodsAll - cost,
      },
      'credit': who == null
          ? null
          : {'limit': limit, 'debt': debt, 'after': debt + due},
      'warnings': [
        if (who != null && lines.isNotEmpty && mode != null && level != own)
          {'code': 'price_tier_mismatch'},
        if (limit != null && limit > 0 && debt + due > limit)
          {'code': 'over_credit'},
      ],
    };
  }

  static num _sumOf(List<Map<String, dynamic>> rows, String key) => rows
      .where((l) => l['state'] == 'ok')
      .fold(0, (a, l) => a + (l[key] as num? ?? 0) * (l['qty'] as num? ?? 1));

  Map<String, dynamic> _line(
    Map<String, dynamic> l,
    String level,
    bool dealer,
    num discount,
  ) {
    final free =
        l['unit_id'] == null && l['item_id'] == null && l['lot_id'] == null;
    final g = free
        ? <String, dynamic>{
            'kind': 'free',
            'name': l['name'],
            'cost': l['unit_cost'],
          }
        : goods(l, dealer: dealer) ??
              <String, dynamic>{
                'kind': l['lot_id'] != null
                    ? 'lot'
                    : (l['unit_id'] != null ? 'unit' : 'item'),
                'state': l['lot_id'] != null ? 'lot_closed' : 'sold',
                'name': '',
              };
    final ws = g['ws'] as num?;
    final suggested = level != 'wholesale' || ws == null
        ? g['rt'] as num?
        : (discount > 0 ? (ws * (100 - discount) / 100000).round() * 1000 : ws);
    final price = l['unit_price'] as num? ?? suggested ?? 0;
    final floor = g['floor'] as num?;
    return {
      ...l,
      'available': ?g['available'],
      'state': g['state'] ?? 'ok',
      'kind': g['kind'],
      'label': g['name'],
      'serial': g['serial'],
      'lot': g['lot'],
      'category': g['category'],
      'refurb_tpl': g['refurb_tpl'],
      'wholesale_price': ws,
      'retail_price': g['rt'],
      'suggested_price': suggested,
      'price': price,
      'below_floor': floor != null && price < floor,
      'floor_price': floor,
      'cost': g['cost'],
    };
  }
}
