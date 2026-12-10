import '../demo_backend.dart';
import '../demo_seed.dart';

/// Máy chủ demo của Nhân sự › Phụ cấp & khoản lương (`/hr/payroll-items*`,
/// tách hoa hồng/KPI/phụ cấp 10/12/2026): khoản có sẵn + khoản tự thêm, "Giao
/// cho" bảng lương / nhóm / người, mức riêng trong hồ sơ, tính thử tháng.
/// Lưu và xoá có hiệu lực trong phiên. Tên người, số tiền là mẫu.

const _sales = '01900000-0000-7000-8000-00000000c001';
const _tech = '01900000-0000-7000-8000-00000000c002';

class _PayItemsDemoStore {
  var _next = 10;
  final items = <Map<String, dynamic>>[
    _item(
      'pi-1',
      'U',
      'Chuyên cần',
      'cong',
      'pct_base',
      5,
      templates: ['nvsx', 'nvbh', 'kt'],
      system: true,
      cond: 'late_max',
      condN: 2,
    ),
    _item(
      'pi-2',
      'P1',
      'Phụ cấp điện thoại',
      'cong',
      'fixed',
      300000,
      units: [_sales],
    ),
    _item(
      'pi-3',
      'P2',
      'Phụ cấp xăng giao lắp',
      'cong',
      'fixed',
      500000,
      units: [_tech],
      people: [
        {'membership_id': demoPeople[4].membershipId, 'value': 750000},
      ],
    ),
    _item(
      'pi-4',
      'AA',
      'Trừ đi muộn',
      'tru',
      'per_late',
      50000,
      templates: ['nvsx', 'nvbh', 'kt'],
      system: true,
    ),
  ];

  static Map<String, dynamic> _item(
    String id,
    String code,
    String name,
    String kind,
    String calc,
    num value, {
    List<String> templates = const [],
    List<String> units = const [],
    List<Map<String, dynamic>> people = const [],
    bool system = false,
    String cond = 'none',
    num condN = 0,
  }) => {
    'id': id,
    'code': code,
    'name': name,
    'kind': kind,
    'calc': calc,
    'value': value,
    'cond': cond,
    'cond_n': condN,
    'templates': templates,
    'enabled': true,
    'system': system,
    'assign': {'org_unit_ids': units, 'people': people},
  };

  List<Map<String, dynamic>> get people => [
    for (final (i, p) in demoPeople.indexed)
      {
        'membership_id': p.membershipId,
        'name': p.name,
        'org_unit_id': i == 4 ? _tech : _sales,
        'org_unit_name': i == 4 ? 'Kỹ thuật – giao lắp' : 'Kinh doanh & CSKH',
        'responsibility_allowance': i == 0 ? 1000000 : 0,
        'fuel_allowance': i == 4 ? 400000 : 0,
      },
  ];

  /// Tổng nhận tháng mẫu: 8.000.000đ mỗi người + khoản cố định áp cho người.
  Map<String, dynamic> preview(List<Map<String, dynamic>> list) {
    var total = 0;
    for (final p in people) {
      total += 8000000;
      for (final it in list) {
        if (it['enabled'] == false || it['calc'] != 'fixed') continue;
        final a = (it['assign'] as Map?) ?? const {};
        final own = [
          for (final x in (a['people'] as List? ?? const []))
            if ((x as Map)['membership_id'] == p['membership_id']) x,
        ];
        final inUnit = (a['org_unit_ids'] as List? ?? const []).contains(
          p['org_unit_id'],
        );
        if (own.isEmpty && !inUnit) continue;
        final v = own.isNotEmpty && own.first['value'] != null
            ? own.first['value'] as num
            : it['value'] as num;
        total += (it['kind'] == 'tru' ? -v : v).round();
      }
    }
    return {
      'period': '2026-12',
      'people': people.length,
      'total': total,
      'samples': const [],
    };
  }

  Map<String, dynamic> save(String? id, Map<String, dynamic> body) {
    if (id == null) {
      final it = {
        ...body,
        'id': 'pi-${_next++}',
        'code': 'P$_next',
        'system': false,
      };
      items.add(it);
      return it;
    }
    final i = items.indexWhere((x) => x['id'] == id);
    final it = {...items[i], ...body, 'id': id};
    items[i] = it;
    return it;
  }
}

DemoResponse _invalid(String field, String message) => DemoResponse(422, {
  'success': false,
  'message': message,
  'errors': {
    field: [message],
  },
});

void registerPayItemsDemo(DemoRoutes r) {
  final s = _PayItemsDemoStore();
  r.get('/hr/payroll-items', (_) => ok(s.items));
  r.get(
    '/hr/payroll-items/allowances',
    (_) => ok({'period': _period(), 'truncated': false, 'people': s.people}),
  );
  r.post('/hr/payroll-items/preview', (req) {
    final list = req.json['items'];
    return ok(
      s.preview(
        list is List
            ? [for (final x in list) (x as Map).cast<String, dynamic>()]
            : s.items,
      ),
    );
  });
  DemoResponse save(DemoRequest req, String? id) {
    final body = req.json;
    if ('${body['name'] ?? ''}'.trim().isEmpty) {
      return _invalid('name', 'Nhập tên khoản.');
    }
    if (id != null && !s.items.any((x) => x['id'] == id)) {
      return notFound('Không tìm thấy khoản.');
    }
    final it = s.save(id, body);
    return id == null ? created(it) : ok(it);
  }

  r.post('/hr/payroll-items', (req) => save(req, null));
  r.put('/hr/payroll-items/{id}', (req) => save(req, req.params['id']));
  r.delete('/hr/payroll-items/{id}', (req) {
    final i = s.items.indexWhere((x) => x['id'] == req.params['id']);
    if (i < 0) return notFound('Không tìm thấy khoản.');
    if (s.items[i]['system'] == true) {
      return _invalid('id', 'Khoản có sẵn không xoá được.');
    }
    s.items.removeAt(i);
    return ok(const {'deleted': true});
  });
}

String _period() {
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}';
}
