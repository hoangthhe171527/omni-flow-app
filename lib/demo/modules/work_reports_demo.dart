import '../../core/utils/formatters.dart';
import '../demo_backend.dart';
import '../demo_seed.dart';

/// Dữ liệu mẫu nhóm Báo cáo + Cài đặt của Công việc (VIEC-8):
/// `/tasks/points/report` + `/tasks/points/targets` (KPI điểm — kiem-dinh C6,
/// C7: 86 / 80 điểm = 108%), `/kho/workshop/productivity` (6 tháng, tháng cũ
/// ở trên), `/kho/workshop/allocation*` (kiem-dinh C5: YAMAHA U1 2210457,
/// KAWAI KU-1 1093312; tháng trước đã chốt), `/tenant/settings` (bảng mốc
/// thưởng bằng ĐỒNG — D3). Ghi chỉ sống trong RAM.
///
/// Mở trên web demo: `?shell=1` → Công việc › Báo cáo / Cài đặt công việc.
/// KPI điểm + Mốc thưởng chỉ hiện khi công ty CHƯA bật KPI đội: thêm
/// `&kpidoi=tat` vào đường dẫn. Đăng ký TRƯỚC Công việc và Kho.
void registerWorkReportsDemo(DemoRoutes r) => _WorkReportsDemo().register(r);

/// Bảng mốc thưởng (đồng) của công ty mẫu — `/tasks/kpi` của Công việc đọc
/// cùng bảng này để thẻ KPI khớp màn Mốc thưởng.
final Map<String, Object?> _settings = {
  'workshop': {
    'bonus_tiers_vnd': <String, int>{
      '20': 2000000,
      '35': 5000000,
      '50': 8000000,
    },
  },
};

/// Bảng mốc `[số việc → đồng]`, xếp tăng theo số việc.
Map<String, int> workDemoBonusTiersVnd() {
  final workshop = _settings['workshop'];
  final raw = workshop is Map ? workshop['bonus_tiers_vnd'] : null;
  if (raw is! Map) return const {};
  final keys = [
    for (final k in raw.keys)
      if ((int.tryParse('$k') ?? 0) > 0 && raw[k] is num) '$k',
  ]..sort((a, b) => int.parse(a).compareTo(int.parse(b)));
  return {for (final k in keys) k: (raw[k] as num).toInt()};
}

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
  /// Chỉ tiêu theo `tháng → người → điểm`.
  final _targets = <String, Map<String, int>>{};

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
    r.get('/tasks/points/report', (req) => ok(_points(req.q('month'))));
    r.put('/tasks/points/targets', _setTargets);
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
    r.get('/tenant/settings', (_) => ok(_tenant()));
    r.patch('/tenant/settings', _patchSettings);
  }

  // ------------------------------------------------------------ KPI điểm

  Map<String, dynamic> _points(String? asked) {
    final month = asked ?? _current;
    final a = demoPeople[1], b = demoPeople[2], c = demoPeople[3];
    final targets = _targets.putIfAbsent(
      month,
      () => month == _current ? {a.id: 40, b.id: 40} : <String, int>{},
    );
    Map<String, dynamic> task(
      String id,
      String title,
      num points, {
      int people = 1,
    }) => {
      'task_id': id,
      'title': title,
      'project_id': 'p-acoustic',
      'project_name': 'Đàn cơ',
      'entered_at': '$month-05T03:00:00Z',
      'points': points,
      'assignee_count': people,
      'share': ((points / people) * 10).round() / 10,
    };
    // Tháng cũ: ít điểm hơn; tháng sau tháng này: trống.
    if (month.compareTo(_current) > 0) {
      return {
        'month': month,
        'scope': 'all',
        'people': const [],
        'totals': {'points': 0, 'target_points': null},
      };
    }
    final people = <Map<String, dynamic>>[
      {
        'user_id': a.id,
        'name': a.name,
        'points': 34,
        'tasks_count': 12,
        'tasks': [
          task('pt-1', 'KAWAI KU-1 · 1093312 — lên dây', 4),
          task('pt-2', 'YAMAHA UX3 · 3561208 — vệ sinh', 3),
        ],
      },
      {
        'user_id': b.id,
        'name': b.name,
        'points': 40,
        'tasks_count': 15,
        'tasks': [
          task('pt-3', 'YAMAHA U1 · 2210457', 3, people: 2),
          task('pt-4', 'KAWAI KU-1 · 1093312 — sơn', 6),
        ],
      },
      {
        'user_id': c.id,
        'name': c.name,
        'points': 12,
        'tasks_count': 5,
        'tasks': [task('pt-5', 'Thay búa nốt La3', 2)],
      },
    ];
    for (final p in people) {
      p['target_points'] = targets[p['user_id']];
    }
    for (final id in targets.keys) {
      if (people.any((p) => p['user_id'] == id)) continue;
      people.add({
        'user_id': id,
        'name': demoPersonById(id)?.name,
        'points': 0,
        'target_points': targets[id],
        'tasks_count': 0,
        'tasks': const [],
      });
    }
    final withTarget = [
      for (final p in people)
        if (p['target_points'] is num) p['target_points'] as num,
    ];
    return {
      'month': month,
      'scope': 'all',
      'people': people,
      'totals': {
        'points': people.fold<num>(0, (s, p) => s + (p['points'] as num)),
        'target_points': withTarget.isEmpty
            ? null
            : withTarget.fold<num>(0, (s, v) => s + v),
      },
    };
  }

  DemoResponse _setTargets(DemoRequest req) {
    final month = '${req.json['period_month'] ?? ''}';
    if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(month)) {
      return _field('period_month', 'Tháng không hợp lệ.');
    }
    final items = req.json['items'];
    if (items is! List) return _field('items', 'Thiếu danh sách chỉ tiêu.');
    final targets = _targets.putIfAbsent(month, () => {});
    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      if (it is! Map) continue;
      final id = '${it['user_id']}';
      final v = it['target_points'];
      if (v == null) {
        targets.remove(id);
      } else if (v is! int || v < 0 || v > 1000000) {
        return _field(
          'items.$i.target_points',
          'Chỉ tiêu phải là số nguyên từ 0 đến 1.000.000.',
        );
      } else {
        targets[id] = v;
      }
    }
    return ok({'month': month});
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

  // ----------------------------------------------------------- Mốc thưởng

  Map<String, dynamic> _tenant() => {
    'tenant': {'id': demoTenantId, 'code': 'demo', 'name': demoTenantName},
    'settings': _settings,
  };

  DemoResponse _patchSettings(DemoRequest req) {
    final settings = req.json['settings'];
    if (settings is! Map) return ok(_tenant());
    final workshop = settings['workshop'];
    if (workshop is Map) {
      final tiers = workshop['bonus_tiers_vnd'];
      if (tiers is Map) {
        for (final e in tiers.entries) {
          final v = e.value;
          if (v is! int || v < 0 || v > 100000000000) {
            return _field(
              'settings.workshop.bonus_tiers_vnd.${e.key}',
              'Tiền thưởng phải là số nguyên từ 0 đồng.',
            );
          }
        }
      }
      // `mergeSettings` thay cả khoá cấp một (`workshop`), như API.
      _settings['workshop'] = {
        for (final e in workshop.entries) '${e.key}': e.value,
      };
    }
    return ok(_tenant());
  }
}
