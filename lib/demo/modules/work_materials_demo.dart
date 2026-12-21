import '../../core/utils/formatters.dart';
import '../demo_backend.dart';
import '../demo_seed.dart';
import 'kho_demo.dart' show khoDemoUnitLabel;

/// Dữ liệu mẫu Vật tư xưởng (VIEC-5, `/kho/materials*` của
/// `KhoMaterialController`): tám loại vật tư (ba loại sắp hết, một loại hết
/// hàng), lượt nhập / xuất gần đây đủ ba kiểu dùng (cây trong kho, phiếu dịch
/// vụ PDV-0042, việc khác của xưởng), 60 phiếu dịch vụ để chọn khi xuất. Ghi
/// chỉ sống trong RAM; tháng 10/2026 đã khoá sổ như `/kho/meta`.
///
/// Mở trên web demo: `?shell=1` → Công việc › Vật tư (`/work/materials`).
/// Đăng ký TRƯỚC Kho để `/kho/materials/{id}` không bị đường khác bắt.
void registerWorkMaterialsDemo(DemoRoutes r) =>
    _WorkMaterialsDemo().register(r);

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

class _WorkMaterialsDemo {
  int _seq = 100;

  final _materials = <Map<String, dynamic>>[
    _m('mt-1', 'Dây đàn số 14', 'cuộn', min: 10, qty: 4, avg: 85000),
    _m('mt-2', 'Nỉ búa Đức', 'tấm', min: 5, qty: 12, avg: 210000),
    _m('mt-3', 'Vecni bóng PU', 'lít', min: 4, qty: 2, avg: 450000),
    _m('mt-4', 'Chốt chỉnh dây', 'cái', min: 50, qty: 180, avg: 6000),
    _m('mt-5', 'Búa đàn Abel quãng cao', 'bộ', min: 2, qty: 0, avg: 1250000),
    _m('mt-6', 'Keo dán gỗ Titebond', 'chai', min: 3, qty: 5, avg: 180000),
    _m('mt-7', 'Phím ngà giả (bộ 88 phím)', 'bộ', min: 1, qty: 2, avg: 2400000),
    _m('mt-8', 'Giấy nhám P400', 'tờ', min: 50, qty: 120, avg: 4000),
  ];

  late final _moves = <Map<String, dynamic>>[
    _mv('mv-6', 'mt-2', 'in', 6, 210000, _ymd(0), place: 'Nhạc cụ Tiến Đạt'),
    _mv('mv-5', 'mt-2', 'out', 2, 210000, _ymd(0), use: 'unit', unit: 'ku-2'),
    _mv(
      'mv-4',
      'mt-4',
      'out',
      20,
      6000,
      _ymd(-3),
      use: 'service',
      service: 'svc-0042',
    ),
    _mv(
      'mv-3',
      'mt-4',
      'out',
      3,
      6000,
      _ymd(-3),
      use: 'other',
      note: 'Thay chốt cây trưng bày',
    ),
    _mv(
      'mv-3b',
      'mt-6',
      'out',
      1,
      180000,
      _ymd(-2),
      use: 'warranty',
      note: 'Bảo hành keo dán thùng đàn',
    ),
    _mv(
      'mv-2',
      'mt-1',
      'in',
      10,
      85000,
      _ymd(-6),
      place: 'Nhạc cụ Sài Gòn',
      account: 'ma-cash',
    ),
    _mv('mv-1', 'mt-1', 'out', 6, 85000, _ymd(-6), use: 'unit', unit: 'ku-1'),
  ];

  /// Phiếu dịch vụ để chọn khi xuất (`KhoServiceTickets::options`).
  static const _services = [
    {'id': 'svc-0044', 'label': 'PDV-0044 · Nguyễn Hoàng Long'},
    {'id': 'svc-0045', 'label': 'PDV-0045 · Trường Mầm non Hoa Sen'},
    {'id': 'svc-0046', 'label': 'PDV-0046 · Trần Minh Anh'},
    {'id': 'svc-0042', 'label': 'PDV-0042 · Lê Thu Hà'},
    {'id': 'svc-0039', 'label': 'PDV-0039 · Phạm Minh Đức'},
  ];

  static Map<String, dynamic> _m(
    String id,
    String name,
    String unit, {
    required int min,
    required int qty,
    required int avg,
  }) => {
    'id': id,
    'name': name,
    'unit': unit,
    'min': min,
    'qty': qty,
    'avg': avg,
  };

  Map<String, dynamic> _mv(
    String id,
    String materialId,
    String kind,
    int qty,
    int price,
    String date, {
    String? place,
    String? account,
    String? use,
    String? unit,
    String? service,
    String? note,
  }) {
    final m = _materials.firstWhere((x) => x['id'] == materialId);
    return {
      'id': id,
      'material_id': materialId,
      'name': m['name'],
      'unit': m['unit'],
      'kind': kind,
      'qty': qty,
      'price': price,
      'value': qty * price,
      'date': date,
      'place': place,
      'account_id': account,
      'use': use,
      'unit_id': unit,
      'service_id': service,
      'note': note,
      'by': demoPeople[2].id,
    };
  }

  Map<String, dynamic> _presentMaterial(Map<String, dynamic> m) => {
    ...m,
    'value': (m['qty'] as int) * (m['avg'] as int),
    'low': (m['qty'] as int) <= (m['min'] as int? ?? 0),
  };

  Map<String, dynamic> _presentMove(Map<String, dynamic> mv) => {
    ...mv,
    'unit_label': mv['unit_id'] == null
        ? null
        : khoDemoUnitLabel('${mv['unit_id']}'),
    'service_label': _services
        .where((s) => s['id'] == mv['service_id'])
        .map((s) => s['label'])
        .firstOrNull,
    'by_name': demoPeople
        .where((p) => p.id == mv['by'])
        .map((p) => p.name)
        .firstOrNull,
  };

  Map<String, dynamic> _index() {
    final month = _ymd(0).substring(0, 7);
    final mats = _materials.map(_presentMaterial).toList();
    return {
      'materials': mats,
      'moves': _moves.take(40).map(_presentMove).toList(),
      'stats': {
        'count': mats.length,
        'value': mats.fold<int>(0, (a, m) => a + (m['value'] as int)),
        'low': mats.where((m) => m['low'] == true).length,
        'used_month': _moves
            .where(
              (mv) => mv['kind'] == 'out' && '${mv['date']}'.startsWith(month),
            )
            .fold<int>(0, (a, mv) => a + (mv['value'] as int)),
      },
      'services': _services,
    };
  }

  DemoResponse? _dateLocked(Object? date) {
    final d = '${date ?? ''}';
    if (d.length >= 7 && d.substring(0, 7).compareTo(_lockedThrough) <= 0) {
      return _field(
        'date',
        'Sổ đã khóa đến hết tháng 10/2026. Nhờ admin mở khóa ở Tài chính › '
            'Khóa sổ nếu cần sửa.',
      );
    }
    return null;
  }

  void register(DemoRoutes r) {
    r.get('/kho/materials', (_) => ok(_index()));

    r.post('/kho/materials/in', (req) {
      final b = req.json;
      final qty = (b['qty'] as num?)?.toInt() ?? 0;
      if (qty <= 0) return _field('qty', 'Nhập số lượng.');
      final locked = _dateLocked(b['date']);
      if (locked != null) return locked;
      final account = b['account_id'] as String?;
      if (account != null && !const ['ma-vcb', 'ma-cash'].contains(account)) {
        return _field(
          'account_id',
          'Tài khoản tiền không có hoặc đã lưu trữ — chọn tài khoản khác ở '
              'danh sách.',
        );
      }
      Map<String, dynamic>? m;
      final id = b['material_id'] as String?;
      if (id != null) {
        m = _materials.where((x) => x['id'] == id).firstOrNull;
        if (m == null) return notFound('Không thấy vật tư.');
      } else {
        final name = '${b['name'] ?? ''}'.trim();
        if (name.isEmpty) return _field('name', 'Ghi tên vật tư.');
        m = _materials
            .where((x) => '${x['name']}'.toLowerCase() == name.toLowerCase())
            .firstOrNull;
        if (m == null) {
          final unit = '${b['unit'] ?? ''}'.trim();
          m = _m(
            'mt-${++_seq}',
            name,
            unit.isEmpty ? 'cái' : unit,
            min: (b['min'] as num?)?.toInt() ?? 0,
            qty: 0,
            avg: 0,
          );
          _materials.add(m);
        }
      }
      final price = (b['price'] as num?)?.toInt() ?? 0;
      final before = m['qty'] as int;
      final avg = m['avg'] as int;
      m['qty'] = before + qty;
      m['avg'] = ((before * avg + qty * price) / (before + qty)).round();
      final mv = _mv(
        'mv-${++_seq}',
        '${m['id']}',
        'in',
        qty,
        price,
        '${b['date']}',
        place: b['place'] as String?,
        account: account,
        note: b['note'] as String?,
      );
      _moves.insert(0, mv);
      return DemoResponse(201, {'success': true, 'data': _presentMove(mv)});
    });

    r.post('/kho/materials/out', (req) {
      final b = req.json;
      final m = _materials
          .where((x) => x['id'] == b['material_id'])
          .firstOrNull;
      if (m == null) return notFound('Không thấy vật tư.');
      final qty = (b['qty'] as num?)?.toInt() ?? 0;
      if (qty <= 0) return _field('qty', 'Nhập số lượng.');
      final locked = _dateLocked(b['date']);
      if (locked != null) return locked;
      final use = '${b['use'] ?? ''}';
      final unitId = b['unit_id'] as String?;
      if (use == 'unit' && (unitId == null || unitId.isEmpty)) {
        return _field('unit_id', 'Chọn cây đàn trong kho.');
      }
      final serviceId = b['service_id'] as String?;
      if (use == 'service' && !_services.any((s) => s['id'] == serviceId)) {
        return _field('service_id', 'Chọn phiếu dịch vụ.');
      }
      final have = m['qty'] as int;
      if (qty > have) {
        return _field('qty', '${m['name']} chỉ còn $have ${m['unit']}.');
      }
      m['qty'] = have - qty;
      final mv = _mv(
        'mv-${++_seq}',
        '${m['id']}',
        'out',
        qty,
        m['avg'] as int,
        '${b['date']}',
        use: use,
        unit: use == 'unit' ? unitId : null,
        service: use == 'service' ? serviceId : null,
        note: b['note'] as String?,
      );
      _moves.insert(0, mv);
      return DemoResponse(201, {'success': true, 'data': _presentMove(mv)});
    });

    r.put('/kho/materials/{id}', (req) {
      final m = _materials
          .where((x) => x['id'] == req.params['id'])
          .firstOrNull;
      if (m == null) return notFound('Không thấy vật tư.');
      final b = req.json;
      if (b.containsKey('name')) {
        final name = '${b['name'] ?? ''}'.trim();
        if (name.isEmpty) return _field('name', 'Ghi tên vật tư.');
        final dup = _materials.any(
          (x) =>
              x['id'] != m['id'] &&
              '${x['name']}'.toLowerCase() == name.toLowerCase(),
        );
        if (dup) return _field('name', 'Đã có vật tư tên này.');
        m['name'] = name;
      }
      if (b.containsKey('unit')) {
        final unit = '${b['unit'] ?? ''}'.trim();
        m['unit'] = unit.isEmpty ? 'cái' : unit;
      }
      if (b.containsKey('min')) m['min'] = (b['min'] as num?)?.toInt() ?? 0;
      return ok(_presentMaterial(m));
    });
  }
}
