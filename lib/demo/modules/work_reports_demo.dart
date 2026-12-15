import '../../core/utils/formatters.dart';
import '../demo_backend.dart';
import '../demo_seed.dart';

/// Dữ liệu mẫu hai báo cáo của xưởng: `/kho/workshop/productivity` (6 tháng,
/// tháng cũ ở trên) và `/kho/workshop/allocation*` (kiem-dinh C5: YAMAHA U1
/// 2210457, KAWAI KU-1 1093312; tháng trước đã chốt). Ghi chỉ sống trong RAM.
/// Đăng ký TRƯỚC Công việc và Kho.
void registerWorkReportsDemo(DemoRoutes r) => _WorkReportsDemo().register(r);

String _ym(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

DemoResponse _field(String field, String message) => DemoResponse(422, {
  'success': false,
  'message': message,
  'errors': {
    field: [message],
  },
});

class _WorkReportsDemo {
  /// Tháng đã chốt phân bổ → bản ghi chốt.
  final _locked = <String, Map<String, dynamic>>{};

  Map<String, dynamic> _opt = {
    'co': 'pts',
    'cats': ['eg-dien', 'eg-thue'],
  };

  static const _groups = [
    {'id': 'eg-dien', 'name': 'Điện nước xưởng'},
    {'id': 'eg-thue', 'name': 'Thuê mặt bằng xưởng'},
    {'id': 'eg-vc', 'name': 'Vận chuyển'},
  ];

  String get _current => _ym(VnTime.today());

  void register(DemoRoutes r) {
    r.get('/kho/workshop/productivity', (_) => ok(_productivity()));
    r.get(
      '/kho/workshop/allocation',
      (req) => ok(_alloc(req.q('month') ?? _current)),
    );
    r.put('/kho/workshop/allocation/options', _saveOptions);
    r.post('/kho/workshop/allocation/{month}/lock', (req) {
      final m = req.params['month']!;
      if (_locked.containsKey(m)) {
        return DemoResponse(409, {
          'success': false,
          'message': 'Tháng này đã chốt phân bổ.',
        });
      }
      _locked[m] = {
        'at': DateTime.now().toUtc().toIso8601String(),
        'by': demoMe.id,
        'by_name': demoMe.name,
      };
      return ok(_alloc(m));
    });
    r.post('/kho/workshop/allocation/{month}/unlock', (req) {
      final m = req.params['month']!;
      _locked.remove(m);
      return ok(_alloc(m));
    });
  }

  // ------------------------------------------------------------- Năng suất

  Map<String, dynamic> _productivity() {
    final today = VnTime.today();
    const rows = [
      // đàn cơ, ngày TB, chi phí TB, đàn điện, ngày TB, chi phí TB
      (6, 15.3, 3260000, 12, 2.4, 610000),
      (10, 12.1, 2940000, 19, 2.2, 580000),
      (7, 14.0, 3010000, 16, 2.3, 600000),
      (8, 13.2, 3380000, 18, 2.0, 640000),
      (9, 12.8, 3150000, 21, 2.1, 590000),
      (6, 11.5, 3420000, 14, 2.1, 620000),
    ];
    final months = <Map<String, dynamic>>[];
    for (var i = 0; i < rows.length; i++) {
      final d = DateTime(today.year, today.month - (rows.length - 1 - i));
      final r = rows[i];
      months.add({
        'month': _ym(d),
        'acoustic': {'done': r.$1, 'avg_days': r.$2, 'avg_cost': r.$3},
        'electric': {'done': r.$4, 'avg_days': r.$5, 'avg_cost': r.$6},
      });
    }
    // API trả tháng MỚI trước — app tự xếp tháng cũ lên trên.
    return {
      'months': months.reversed.toList(),
      'current': months.last,
      'waiting': 11,
    };
  }

  // -------------------------------------------------------------- Phân bổ

  Map<String, dynamic> _alloc(String month) {
    if (!_locked.containsKey(month) && month.compareTo(_current) < 0) {
      // Tháng trước đã chốt sẵn để thấy "Mở chốt".
      _locked[month] = {
        'at': '$month-28T10:00:00Z',
        'by': demoMe.id,
        'by_name': demoMe.name,
      };
    }
    final future = month.compareTo(_current) > 0;
    Map<String, dynamic> item(
      String id,
      String name,
      String serial,
      int day,
      int? points,
      int share,
      int cost,
    ) => {
      'unit_id': id,
      'name': name,
      'serial': serial,
      'finished_at': '$month-${day.toString().padLeft(2, '0')}T03:00:00Z',
      'points': points,
      'share': share,
      'cost': cost,
    };
    final acoustic = future
        ? const <Map<String, dynamic>>[]
        : [
            item('ku-u1', 'YAMAHA U1', '2210457', 24, 6, 7840000, 9120000),
            item('ku-1', 'KAWAI KU-1', '1093312', 27, 4, 5230000, 6010000),
          ];
    final electric = future
        ? const <Map<String, dynamic>>[]
        : [
            item(
              'ep-1',
              'ROLAND HP704',
              'Z0391177',
              12,
              null,
              1540000,
              2310000,
            ),
            item(
              'ep-2',
              'YAMAHA CLP-735',
              'BCZX02134',
              19,
              null,
              1540000,
              1980000,
            ),
          ];
    Map<String, dynamic> side(List<Map<String, dynamic>> items, int pool) => {
      'n': items.length,
      'pool': items.isEmpty ? 0 : pool,
      'avg': items.isEmpty
          ? null
          : (items.fold<int>(0, (s, i) => s + (i['share'] as int)) /
                    items.length)
                .round(),
      'items': items,
    };
    final pool = {
      'labor': {'acoustic': 44800000, 'electric': 27200000},
      'mat': {'acoustic': 1900000, 'electric': 1100000},
      'exp': {'acoustic': 5600000, 'electric': 4000000},
      'people': {'acoustic': 5, 'electric': 3},
    };
    final locked = _locked[month];
    return {
      'month': month,
      'locked': locked,
      'opt': _opt,
      'groups': _groups,
      'pool': future
          ? {
              for (final k in pool.keys) k: {'acoustic': 0, 'electric': 0},
            }
          : pool,
      'total': future ? 0 : 84600000,
      'acoustic': side(acoustic, 52300000),
      'electric': side(electric, 32300000),
      'warnings': [
        if (locked == null && !future) {'code': 'payroll_draft'},
      ],
    };
  }

  DemoResponse _saveOptions(DemoRequest req) {
    final co = req.json['co'];
    if (co != 'pts' && co != 'eq') {
      return _field('co', 'Cách chia không hợp lệ.');
    }
    final cats = req.json['cats'];
    if (cats is! List) return _field('cats', 'Thiếu nhóm chi phí.');
    final ids = {for (final g in _groups) g['id']};
    if (cats.any((c) => !ids.contains(c))) {
      return _field('cats', 'Có nhóm chi phí không còn trong Sổ chi phí.');
    }
    _opt = {
      'co': co,
      'cats': [for (final c in cats) '$c'],
    };
    return ok(_opt);
  }
}
