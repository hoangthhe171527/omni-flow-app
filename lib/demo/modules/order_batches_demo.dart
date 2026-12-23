import 'dart:math' as math;

import '../demo_backend.dart';
import '../demo_seed.dart';

/// Đơn `DH-1210-022` chia ba đợt giao (Bản Chính đợt 3) cho bản demo: chi tiết
/// đơn, chia lại đợt, giao / bỏ giao một đợt, ghi thu, đếm lượt in chứng từ.
/// Đứng trước `/orders/{id}` của Nhập khẩu.
void registerOrderBatchesDemo(DemoRoutes r) {
  final o = _BatchOrder();
  const path = '/orders/so-022';

  r.get(path, (_) => ok(o.view()));
  r.get('$path/units', (_) => ok(o.units()));
  r.put('$path/batches', (req) {
    o.save((req.json['batches'] as List? ?? const []).cast<Map>());
    return ok(o.view());
  });
  r.post('$path/batches/{no}/deliver', (req) {
    o.deliver(int.parse(req.params['no']!), '${req.json['delivered_at']}');
    return ok(o.view());
  });
  r.post('$path/batches/{no}/undeliver', (req) {
    o.deliver(int.parse(req.params['no']!), null);
    return ok(o.view());
  });
  r.post('$path/payments', (req) {
    o.pay(req.json);
    return ok(o.view());
  });
  r.post('$path/prints/{type}', (req) {
    final p = o.prints[req.params['type']!] ??= {'count': 0};
    p['count'] = (p['count']! as int) + 1;
    p['last_at'] = '2026-12-12T03:00:00Z';
    p['last_by_name'] = 'Trần Minh';
    return ok({'prints': o.prints});
  });
}

class _BatchOrder {
  static const _vat = 16280000;

  List<Map<String, dynamic>> lines = [
    {
      'id': 'l1',
      'name': 'YAMAHA U1H',
      'kind': 'unit',
      'quantity': 1,
      'serial': '3156821',
      'unit_id': 'bu-1',
      'specs': demoSpecs('Đen bóng', 121),
      'unit_price': 64500000,
      'batch_no': 1,
      'delivered_on': '2026-12-10',
      'warranty_months': 12,
      'warranty_until': '2027-12-10',
    },
    {
      'id': 'l2',
      'name': 'YAMAHA U3H',
      'kind': 'unit',
      'quantity': 1,
      'serial': '2871140',
      'unit_id': 'bu-2',
      'specs': demoSpecs('Đen bóng', 131),
      'unit_price': 58000000,
      'batch_no': 2,
      'warranty_months': 12,
    },
    {
      'id': 'l3',
      'name': 'Ghế đàn da',
      'kind': 'sku',
      'quantity': 3,
      'unit_price': 1000000,
      'batch_no': 2,
      'warranty_months': 0,
    },
    {
      'id': 'l4',
      'name': 'KAWAI K-300',
      'kind': 'lot',
      'quantity': 1,
      'unit_price': 78000000,
      'batch_no': 3,
      'warranty_months': 12,
    },
  ];
  List<Map<String, dynamic>> batches = [
    {
      'no': 1,
      'due_on': '2026-12-10',
      'delivered_on': '2026-12-10',
      'doc_code': 'XK-0098',
    },
    {'no': 2, 'due_on': '2026-12-11', 'delivered_on': null},
    {'no': 3, 'due_on': '2026-12-26', 'delivered_on': null},
  ];
  final payments = <Map<String, dynamic>>[
    {
      'id': 'p1',
      'amount': 100000000,
      'paid_at': '2026-12-10',
      'method': 'transfer',
    },
  ];
  final prints = <String, Map<String, Object?>>{
    'delivery': {
      'count': 1,
      'last_at': '2026-12-10T02:30:00Z',
      'last_by_name': 'Trần Minh',
    },
  };

  int _goods(Iterable<Map<String, dynamic>> rows) => rows.fold(
    0,
    (n, l) => n + ((l['quantity'] as num) * (l['unit_price'] as num)).round(),
  );

  int get _paid => payments.fold(0, (n, p) => n + (p['amount'] as num).round());

  bool _waiting(Map<String, dynamic> l) => l['kind'] == 'lot';

  Map<String, dynamic> view() {
    final goods = _goods(lines);
    final total = goods + _vat;
    var left = _paid;
    var vatLeft = _vat;
    final done = batches.where((b) => b['delivered_on'] != null).length;
    final full = batches.isNotEmpty && done == batches.length;
    return {
      'id': 'so-022',
      'code': 'DH-1210-022',
      'customer_name': 'Phạm Minh Đức',
      'customer_phone': '0912345678',
      'owner_name': 'Trần Bảo',
      'status': full
          ? (_paid >= total ? 'completed' : 'delivered')
          : 'processing',
      'value': goods,
      'vat_mode': '8',
      'vat_amount': _vat,
      'total': total,
      'paid': _paid,
      'pay_status': _paid >= total ? 'paid' : 'partial',
      'payments': payments,
      'created_at': '2026-12-05T02:00:00Z',
      'deliver_on': batches
          .where((b) => b['delivered_on'] == null)
          .firstOrNull?['due_on'],
      'delivered_on': full ? batches.last['delivered_on'] : null,
      'lines': lines,
      'pending_lines': [
        for (final l in lines)
          if (_waiting(l))
            {'line_id': l['id'], 'kind': 'lot', 'name': l['name'], 'qty': 1},
      ],
      'prints': prints,
      'cost_changes': [
        {
          'at': '2026-12-14T03:00:00Z',
          'lot_id': 'nk-61',
          'lot_code': 'EP 61',
          'profit_before': 52400000,
          'profit_after': 49100000,
        },
      ],
      'batches': [
        for (final (i, b) in batches.indexed)
          () {
            final own = lines.where((l) => l['batch_no'] == b['no']);
            final sum = _goods(own);
            final vat = i == batches.length - 1
                ? vatLeft
                : (_vat * sum / goods).round();
            vatLeft -= vat;
            final paid = math.min(left, sum + vat);
            left -= paid;
            final delivered = b['delivered_on'] != null;
            final waiting = own.any(_waiting);
            return {
              ...b,
              'total': sum + vat,
              'paid': paid,
              'due': sum + vat - paid,
              'can_deliver': !delivered && !waiting,
              'blocked_reason': delivered
                  ? 'delivered'
                  : waiting
                  ? 'lines_pending'
                  : null,
            };
          }(),
      ],
    };
  }

  Map<String, dynamic> units() => {
    'summary': {'total': 2, 'in_shop': 0},
    'units': [
      for (final l in lines)
        if (l['kind'] == 'unit')
          {
            'id': l['unit_id'],
            'label': l['name'],
            'serial': l['serial'],
            'price': l['unit_price'],
            'bucket': l['delivered_on'] == null ? 'ready' : 'delivered',
            'delivered_at': l['delivered_on'],
            'location': 'Kho chính',
          },
    ],
  };

  void save(List<Map> next) {
    final source = {for (final l in lines) '${l['id']}'.split('~').first: l};
    final open = [
      for (final b in next)
        if (!batches.any((x) => x['no'] == b['no'] && _done(x))) b,
    ];
    final kept = batches.where(_done).toList();
    if (next.isEmpty) {
      batches = [];
      lines = [
        for (final l in lines) {...l, 'batch_no': null},
      ];
      return;
    }
    final taken = {for (final b in kept) b['no']! as int};
    final out = [
      for (final l in lines)
        if (l['delivered_on'] != null) l,
    ];
    final fresh = <Map<String, dynamic>>[];
    for (final b in open) {
      var no = 1;
      while (taken.contains(no)) {
        no++;
      }
      taken.add(no);
      fresh.add({'no': no, 'due_on': b['due_on'], 'delivered_on': null});
      for (final x in (b['lines'] as List).cast<Map>()) {
        final id = '${x['line_id']}'.split('~').first;
        final first = !out.any((l) => l['id'] == id);
        out.add({
          ...source[id]!,
          'id': first ? id : '$id~$no',
          'quantity': x['qty'] ?? source[id]!['quantity'],
          'batch_no': no,
        });
      }
    }
    batches = [...kept, ...fresh]
      ..sort((a, b) => (a['no']! as int).compareTo(b['no']! as int));
    lines = out;
  }

  static bool _done(Map<String, dynamic> b) => b['delivered_on'] != null;

  void deliver(int no, String? on) {
    for (final b in batches.where((b) => b['no'] == no)) {
      b['delivered_on'] = on;
      b['doc_code'] = on == null
          ? null
          : 'XK-${(97 + no).toString().padLeft(4, '0')}';
    }
    for (final l in lines.where((l) => l['batch_no'] == no)) {
      l['delivered_on'] = on;
      final months = l['warranty_months'] as int? ?? 0;
      final day = on == null ? null : DateTime.tryParse(on);
      l['warranty_until'] = day == null || months == 0
          ? null
          : DateTime(
              day.year,
              day.month + months,
              day.day,
            ).toIso8601String().substring(0, 10);
    }
  }

  void pay(Map<String, dynamic> j) => payments.add({
    'id': 'p${payments.length + 1}',
    'amount': j['amount'],
    'paid_at': j['paid_at'],
    'method': j['method'],
    'note': j['note'],
  });
}
