import '../../core/utils/formatters.dart';
import '../demo_backend.dart';
import '../demo_seed.dart';

/// Dữ liệu mẫu Phiếu dịch vụ + Giao hàng và lắp đặt (VIEC-4, `/kho/services*`,
/// `/kho/deliveries*`, `/kho/delivery-carriers` của `KhoServiceController`):
/// phiếu đủ năm tình trạng (một phiếu Xong chưa thu, một đã thu, một đã xuất
/// vật tư — xoá bị chặn 409 như API), bảng giao có chuyến hôm nay, đơn chưa
/// hẹn trễ hẹn khách, đơn đã giao; danh sách nhà xe. Ghi chỉ sống trong RAM.
///
/// Đăng ký TRƯỚC Kho: `/kho/services/{id}` không bị đường khác bắt.
void registerWorkServicesDemo(DemoRoutes r) => _WorkServicesDemo().register(r);

/// Tháng đã khoá sổ của demo (như `/kho/meta` của import_demo).
const _lockedThrough = '2026-10';

String _ymd(int offset) {
  final d = VnTime.today().add(Duration(days: offset));
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

DemoResponse _field(String field, String message) => DemoResponse(422, {
  'success': false,
  'message': message,
  'errors': {
    field: [message],
  },
});

DemoResponse _conflict(String message) =>
    DemoResponse(409, {'success': false, 'message': message});

bool _locked(String? ymd) =>
    ymd != null &&
    ymd.length >= 7 &&
    ymd.substring(0, 7).compareTo(_lockedThrough) <= 0;

String _lockText() =>
    'Sổ đã khóa đến hết tháng 10/2026. Nhờ admin mở khóa ở Tài chính › '
    'Khóa sổ nếu cần sửa.';

class _WorkServicesDemo {
  int _seq = 42;

  late final _people = [
    {
      'user_id': demoPeople[2].id,
      'name': demoPeople[2].name,
      'team': 'Đội đàn cơ',
    },
    {
      'user_id': demoPeople[3].id,
      'name': demoPeople[3].name,
      'team': 'Đội đàn cơ',
    },
    {
      'user_id': demoPeople[4].id,
      'name': demoPeople[4].name,
      'team': 'Giao lắp',
    },
  ];

  String? _nameOf(String? id) => _people
      .where((p) => p['user_id'] == id)
      .map((p) => p['name'])
      .firstOrNull;

  late final List<Map<String, dynamic>> _tickets = [
    _t(
      'PDV-0044',
      'Nguyễn Hoàng Long',
      'tuning',
      'scheduled',
      date: _ymd(0),
      time: '09:00',
      fee: 500000,
      instrument: 'YAMAHA U1H',
      assignee: demoPeople[2].id,
      address: '45 Trần Phú, Ba Đình',
    ),
    _t(
      'PDV-0045',
      'Trường Mầm non Hoa Sen',
      'repair',
      'in_progress',
      date: _ymd(0),
      time: '14:30',
      fee: 1200000,
      assignee: demoPeople[3].id,
      address: '8 Hoa Sen, Cầu Giấy',
    ),
    _t(
      'PDV-0046',
      'Trần Minh Anh',
      'install',
      'new',
      date: _ymd(2),
      time: '10:00',
      fee: 800000,
      address: '120 Kim Mã, Ba Đình',
      note: 'Chuyển đàn lên tầng 3.',
    ),
    _t('PDV-0047', 'Lê Văn Bình', 'maintenance', 'new', fee: 0),
    _t(
      'PDV-0042',
      'Lê Thu Hà',
      'maintenance',
      'done',
      date: _ymd(-1),
      time: '09:00',
      fee: 850000,
      instrument: 'YAMAHA C3',
      assignee: demoPeople[2].id,
      address: '12 Lý Thường Kiệt, Hoàn Kiếm',
      note: 'Khách báo phím Mi4 dính, kiểm tra luôn.',
      materials: 120000,
    ),
    _t(
      'PDV-0039',
      'Phạm Minh Đức',
      'tuning',
      'done',
      date: _ymd(-3),
      time: '15:00',
      fee: 850000,
      assignee: demoPeople[3].id,
    ),
    _t(
      'PDV-0036',
      'Đỗ Thanh Tâm',
      'repair',
      'done',
      date: _ymd(-6),
      time: '08:30',
      fee: 1500000,
      assignee: demoPeople[2].id,
      paid: {'amount': 1500000, 'date': _ymd(-5), 'account_id': 'ma-cash'},
    ),
    _t(
      'PDV-0031',
      'Vũ Quỳnh',
      'tuning',
      'cancelled',
      date: _ymd(-9),
      fee: 500000,
    ),
  ];

  Map<String, dynamic> _t(
    String code,
    String customer,
    String kind,
    String status, {
    String? date,
    String? time,
    int fee = 0,
    String? instrument,
    String? assignee,
    String? address,
    String? note,
    int materials = 0,
    Map<String, dynamic>? paid,
  }) => {
    'id': 'svc-${code.substring(4)}',
    'code': code,
    'customer_id': null,
    'customer_name': customer,
    'kind': kind,
    'instrument': instrument,
    'date': date,
    'time': time,
    'assignee_id': assignee,
    'status': status,
    'fee': fee,
    'address': address,
    'note': note,
    'paid': paid,
    'done_at': status == 'done' ? date : null,
    '_materials': materials,
  };

  Map<String, dynamic> _present(Map<String, dynamic> t) => {
    for (final e in t.entries)
      if (!e.key.startsWith('_')) e.key: e.value,
    'customer_label': t['customer_name'],
    'assignee_name': _nameOf(t['assignee_id'] as String?),
    'material_cost': t['_materials'] ?? 0,
  };

  Map<String, dynamic> _stats() {
    final month = _ymd(0).substring(0, 7);
    final open = _tickets.where(
      (t) => const ['new', 'scheduled', 'in_progress'].contains(t['status']),
    );
    final doneMonth = _tickets.where(
      (t) => t['status'] == 'done' && '${t['done_at'] ?? ''}'.startsWith(month),
    );
    final unpaid = _tickets.where(
      (t) =>
          t['status'] == 'done' && (t['fee'] as int) > 0 && t['paid'] == null,
    );
    int sum(Iterable<Map<String, dynamic>> xs) =>
        xs.fold(0, (s, t) => s + (t['fee'] as int));
    return {
      'open': open.length,
      'done_month': doneMonth.length,
      'revenue_month': sum(doneMonth),
      'unpaid': unpaid.length,
      'unpaid_amount': sum(unpaid),
      'done': _tickets.where((t) => t['status'] == 'done').length,
      'all': _tickets.length,
    };
  }

  // ---------------- Giao hàng ----------------

  late final List<Map<String, dynamic>> _orders = [
    _o(
      'o-156',
      'DH-2026-0156',
      'Lê Thu Hà',
      ['ROLAND HP704', 'KAWAI CA48A'],
      deliverOn: _ymd(0),
      address: '12 Lý Thường Kiệt, Hoàn Kiếm',
      ship: {
        'date': _ymd(0),
        'time': '14:00',
        'carrier': 'Nhà xe Minh Phát',
        'fare': 1200000,
        'status': 'scheduled',
        'crew': 'Tuấn, Minh',
        'note': 'Tầng 4, không thang máy',
        'expense_id': 'ex-1',
      },
    ),
    _o(
      'o-151',
      'DH-2026-0151',
      'Trường Hoa Sen',
      ['YAMAHA U1', 'Ghế đàn'],
      more: 1,
      deliverOn: _ymd(0),
      ship: {
        'date': _ymd(0),
        'time': '08:30',
        'carrier': 'Đội xe cửa hàng',
        'fare': 0,
        'status': 'shipping',
      },
    ),
    _o(
      'o-139',
      'DH-2026-0139',
      'Phạm Minh Đức',
      ['KAWAI KU-2'],
      deliverOn: _ymd(-3),
      address: '27 Nguyễn Chí Thanh, Đống Đa',
    ),
    _o('o-147', 'DH-2026-0147', 'Nguyễn Hoàng Long', [
      'YAMAHA U3H',
    ], deliverOn: _ymd(4)),
    _o(
      'o-152',
      'DH-2026-0152',
      'Công ty Âm nhạc Sao Mai',
      ['KAWAI K-300'],
      deliverOn: _ymd(2),
      ship: {
        'date': _ymd(2),
        'time': '09:30',
        'carrier': 'Xe tải Minh Long',
        'fare': 900000,
        'status': 'scheduled',
        'expense_id': 'ex-2',
      },
    ),
    _o(
      'o-131',
      'DH-2026-0131',
      'Hoàng Mai Lan',
      ['YAMAHA C3'],
      shipped: true,
      deliveredOn: _ymd(-2),
      ship: {
        'date': _ymd(-2),
        'time': '10:00',
        'carrier': 'Nhà xe Minh Phát',
        'fare': 1500000,
        'status': 'delivered',
        'expense_id': 'ex-3',
      },
    ),
    _o(
      'o-128',
      'DH-2026-0128',
      'Bùi Quang Huy',
      ['CASIO AP-550'],
      shipped: true,
      deliveredOn: _ymd(-6),
      ship: {
        'date': _ymd(-6),
        'carrier': 'Vận tải Hoàng Hà',
        'fare': 700000,
        'status': 'delivered',
        'expense_id': 'ex-4',
      },
    ),
  ];

  final List<String> _carriers = [
    'Nhà xe Minh Phát',
    'Xe tải Minh Long',
    'Vận tải Hoàng Hà',
    'Đội xe cửa hàng',
  ];

  Map<String, dynamic> _o(
    String id,
    String code,
    String customer,
    List<String> items, {
    int more = 0,
    String? deliverOn,
    String? deliveredOn,
    bool shipped = false,
    String? address,
    Map<String, dynamic>? ship,
  }) => {
    'order_id': id,
    'code': code,
    'customer_name': customer,
    'items': items,
    'items_more': more,
    'deliver_on': deliverOn,
    'delivered_on': deliveredOn,
    'shipped': shipped,
    '_address': address,
    '_ship': ship,
  };

  Map<String, dynamic> _row(Map<String, dynamic> o) {
    final ship = o['_ship'] as Map<String, dynamic>?;
    final today = _ymd(0);
    final date = ship?['date'] as String?;
    final due = date ?? o['deliver_on'] as String?;
    return {
      'order_id': o['order_id'],
      'code': o['code'],
      'order_status': 'confirmed',
      'shipped': o['shipped'],
      'customer_name': o['customer_name'],
      'deliver_on': o['deliver_on'],
      'delivered_on': o['delivered_on'],
      'items': o['items'],
      'items_more': o['items_more'],
      'date': date,
      'time': ship?['time'],
      'carrier': ship?['carrier'],
      'fare': ship?['fare'] ?? 0,
      'status': ship?['status'] ?? 'unscheduled',
      'crew': ship?['crew'],
      'address': ship?['address'] ?? o['_address'],
      'note': ship?['note'],
      'expense_recorded': ship?['expense_id'] != null,
      'overdue':
          o['shipped'] != true && due != null && due.compareTo(today) < 0,
    };
  }

  void register(DemoRoutes r) {
    r.get('/kho/services', (req) {
      final tab = req.q('tab') ?? 'open';
      final q = (req.q('q') ?? '').toLowerCase();
      final rows = _tickets.where((t) {
        final st = t['status'];
        if (tab == 'open' &&
            !const ['new', 'scheduled', 'in_progress'].contains(st)) {
          return false;
        }
        if (tab == 'done' && st != 'done') return false;
        if (q.isEmpty) return true;
        return '${t['code']} ${t['customer_name']}'.toLowerCase().contains(q);
      }).toList();
      final page = req.qInt('page', 1);
      final per = req.qInt('per_page', 50);
      final start = (page - 1) * per;
      final slice = start >= rows.length
          ? <Map<String, dynamic>>[]
          : rows.sublist(start, (start + per).clamp(0, rows.length));
      return DemoResponse(200, {
        'data': [for (final t in slice) _present(t)],
        'meta': {
          'page': page,
          'per_page': per,
          'total': rows.length,
          'last_page': rows.isEmpty ? 1 : ((rows.length - 1) ~/ per) + 1,
        },
        'stats': _stats(),
        'people': _people,
        'can': {'write': true, 'manage': true, 'cost': true},
      });
    });

    r.post('/kho/services', (req) {
      final b = req.json;
      final name = '${b['customer_name'] ?? ''}'.trim();
      if (b['customer_id'] == null && name.isEmpty) {
        return _field('customer_id', 'Chọn hoặc ghi tên khách.');
      }
      final code = 'PDV-${(++_seq + 10).toString().padLeft(4, '0')}';
      final t = _t(
        code,
        name.isEmpty ? 'Khách trong danh sách' : name,
        '${b['kind'] ?? 'tuning'}',
        '${b['status'] ?? 'new'}',
        date: b['date'] as String?,
        time: b['time'] as String?,
        fee: (b['fee'] as num?)?.toInt() ?? 0,
        instrument: b['instrument'] as String?,
        assignee: b['assignee_id'] as String?,
        address: b['address'] as String?,
        note: b['note'] as String?,
      );
      if (t['status'] == 'done') t['done_at'] = _ymd(0);
      _tickets.insert(0, t);
      return DemoResponse(201, {'success': true, 'data': _present(t)});
    });

    r.get('/kho/services/{id}', (req) {
      final t = _tickets.where((x) => x['id'] == req.params['id']).firstOrNull;
      return t == null
          ? notFound('Không thấy phiếu dịch vụ.')
          : ok(_present(t));
    });

    r.put('/kho/services/{id}', (req) {
      final t = _tickets.where((x) => x['id'] == req.params['id']).firstOrNull;
      if (t == null) return notFound('Không thấy phiếu dịch vụ.');
      final b = req.json;
      if (t['paid'] != null &&
          ((b.containsKey('status') && b['status'] != t['status']) ||
              (b.containsKey('fee') && b['fee'] != t['fee']))) {
        return _field(
          'status',
          'Phiếu đã thu tiền nên không đổi tình trạng hay số tiền thu khách được.',
        );
      }
      if (b['customer_id'] == null &&
          '${b['customer_name'] ?? ''}'.trim().isEmpty &&
          b.containsKey('customer_name')) {
        return _field('customer_id', 'Chọn hoặc ghi tên khách.');
      }
      for (final k in const [
        'customer_name',
        'kind',
        'instrument',
        'date',
        'time',
        'assignee_id',
        'address',
        'note',
        'status',
        'fee',
      ]) {
        if (b.containsKey(k)) t[k] = b[k];
      }
      t['done_at'] = t['status'] == 'done' ? (t['done_at'] ?? _ymd(0)) : null;
      return ok(_present(t));
    });

    r.post('/kho/services/{id}/collect', (req) {
      final t = _tickets.where((x) => x['id'] == req.params['id']).firstOrNull;
      if (t == null) return notFound('Không thấy phiếu dịch vụ.');
      if (t['paid'] != null) return _field('account_id', 'Phiếu đã thu tiền.');
      if (t['status'] != 'done' || (t['fee'] as int) <= 0) {
        return _field(
          'account_id',
          'Chỉ thu tiền phiếu đã Xong và có tiền thu khách.',
        );
      }
      final date = '${req.json['date'] ?? ''}';
      if (_locked(date)) return _field('date', _lockText());
      t['paid'] = {
        'amount': t['fee'],
        'date': date,
        'account_id': req.json['account_id'],
      };
      return ok(_present(t));
    });

    r.delete('/kho/services/{id}', (req) {
      final t = _tickets.where((x) => x['id'] == req.params['id']).firstOrNull;
      if (t == null) return notFound('Không thấy phiếu dịch vụ.');
      if (t['paid'] != null) {
        return _conflict('Phiếu đã thu tiền, không xóa được.');
      }
      if ((t['_materials'] as int? ?? 0) > 0) {
        return _conflict('Phiếu đã xuất vật tư, không xóa được.');
      }
      _tickets.remove(t);
      return noContent;
    });

    r.get('/kho/deliveries', (req) {
      final tab = req.q('tab') ?? 'pending';
      final today = _ymd(0);
      final pending = _orders.where((o) => o['shipped'] != true).toList();
      final done = _orders.where((o) => o['shipped'] == true).toList()
        ..sort(
          (a, b) => '${b['delivered_on']}'.compareTo('${a['delivered_on']}'),
        );
      final list = tab == 'done' ? done : pending;
      final month = today.substring(0, 7);
      var fareMonth = 0;
      for (final o in _orders) {
        final s = o['_ship'] as Map<String, dynamic>?;
        if (s != null && '${s['date'] ?? ''}'.startsWith(month)) {
          fareMonth += (s['fare'] as num?)?.toInt() ?? 0;
        }
      }
      return DemoResponse(200, {
        'data': [for (final o in list) _row(o)],
        'meta': {
          'page': 1,
          'per_page': 50,
          'total': list.length,
          'last_page': 1,
        },
        'stats': {
          'pending': pending.length,
          'unscheduled': pending
              .where((o) => (o['_ship'] as Map?)?['date'] == null)
              .length,
          'today': pending
              .where((o) => (o['_ship'] as Map?)?['date'] == today)
              .length,
          'fare_month': fareMonth,
          'done': done.length,
        },
        'carriers': _carriers,
        'can': {'write': true, 'manage': true},
      });
    });

    r.put('/kho/deliveries/{orderId}', (req) {
      final o = _orders
          .where((x) => x['order_id'] == req.params['orderId'])
          .firstOrNull;
      if (o == null) return notFound('Không thấy đơn hàng.');
      final b = req.json;
      final cur = (o['_ship'] as Map<String, dynamic>?) ?? <String, dynamic>{};
      final fare = (b['fare'] as num?)?.toInt() ?? (cur['fare'] as int? ?? 0);
      final recorded = cur['expense_id'] != null;
      if (recorded && fare <= 0 && (cur['fare'] as int? ?? 0) > 0) {
        return _field(
          'fare',
          'Cước đã ghi vào Sổ chi phí: nhập số tiền lớn hơn 0, hoặc xóa khoản chi ở Sổ chi phí.',
        );
      }
      final date = b.containsKey('date')
          ? b['date'] as String?
          : cur['date'] as String?;
      if (fare > 0 && _locked(date ?? _ymd(0))) {
        return _field('date', _lockText());
      }
      final next = <String, dynamic>{...cur};
      for (final k in const [
        'date',
        'time',
        'carrier',
        'status',
        'crew',
        'address',
        'note',
      ]) {
        if (b.containsKey(k)) next[k] = b[k];
      }
      next['fare'] = fare;
      next['status'] ??= next['date'] != null ? 'scheduled' : 'unscheduled';
      if (fare > 0 && next['expense_id'] == null) {
        next['expense_id'] = 'ex-${o['order_id']}';
      }
      o['_ship'] = next;
      final carrier = '${next['carrier'] ?? ''}'.trim();
      if (carrier.isNotEmpty &&
          !_carriers.any((c) => c.toLowerCase() == carrier.toLowerCase()) &&
          _carriers.length < 200) {
        _carriers.add(carrier);
      }
      return ok(next);
    });

    r.put('/kho/delivery-carriers', (req) {
      final raw = req.json['carriers'];
      final out = <String>[];
      if (raw is List) {
        for (final x in raw) {
          final n = '$x'.trim();
          if (n.isEmpty || out.any((c) => c.toLowerCase() == n.toLowerCase())) {
            continue;
          }
          out.add(n);
        }
      }
      _carriers
        ..clear()
        ..addAll(out.take(200));
      return ok(_carriers);
    });
  }
}
