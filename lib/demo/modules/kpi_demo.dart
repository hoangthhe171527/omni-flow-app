import '../../core/utils/formatters.dart';
import '../demo_backend.dart';
import '../demo_seed.dart';

/// Máy chủ demo của **KPI dùng chung** (`/kpi/my`, `/kpi/overview`,
/// `/kpi/plans/*`, `/kpi/metrics`): số khớp artifact K0 `kpi-app.html` —
/// doanh thu 412.500.000đ / 450.000.000đ, thưởng tạm tính 6.500.000đ, đội
/// Bán hàng hạng 2/4, đội Đàn điện 43 / 50 cây. Tháng trước đã chốt; trước
/// nữa chưa có chỉ tiêu. Thưởng / phạt ghi và hoàn tác được trong phiên.
///
/// Tên người, đội, mã đơn đều là mẫu.

/// Hoa hồng "x% lợi nhuận, không giới hạn" (một mốc tăng dần ở trần).
/// Thưởng theo bậc như máy chủ: đạt mốc nhận đủ, bậc `ramp` nội suy từ mốc trước.
int _rewardOf(Map<String, dynamic>? rule, num value) {
  if (rule == null || rule['enabled'] != true || value <= 0) return 0;
  var prevAt = 0.0;
  var prevAmount = 0;
  var got = 0;
  for (final t in (rule['tiers'] as List? ?? const []).cast<Map>()) {
    final at = (t['at'] as num).toDouble();
    final amount = (t['amount'] as num).toInt();
    if (value >= at) {
      got = amount;
    } else {
      if (t['ramp'] == true && value > prevAt) {
        got =
            (prevAmount +
                    (amount - prevAmount) * (value - prevAt) / (at - prevAt))
                .round();
      }
      break;
    }
    prevAt = at;
    prevAmount = amount;
  }
  final cap = rule['cap'] as num?;
  return cap != null && got > cap ? cap.toInt() : got;
}

/// Hoa hồng % lợi nhuận của công thức (như API `tierCommission`, chỉ dòng
/// lợi nhuận — đủ cho số "tạm tính" của danh sách).
int _commissionOf(Map<String, dynamic>? c, num profit) {
  var total = 0;
  for (final l in (c?['lines'] as List? ?? const [])) {
    final line = (l as Map).cast<String, dynamic>();
    if (line['metric'] != 'sales.profit') continue;
    final tiers = [
      for (final t in (line['tiers'] as List? ?? const []))
        (t as Map).cast<String, dynamic>(),
    ].where((t) => (t['rate'] as num) > 0).toList();
    for (final t in tiers) {
      final from = t['from'] as num;
      final to = t['to'] as num?;
      final rate = t['rate'] as num;
      if (line['mode'] == 'flat') {
        if (profit >= from && (to == null || profit <= to)) {
          total += (profit * rate / 100).round();
        }
        continue;
      }
      final part = (to == null || profit < to ? profit : to) - from;
      if (part > 0) total += (part * rate / 100).round();
    }
  }
  return total;
}

const _salesTeam = 'team-ban-hang';
const _pianoTeam = 'team-dan-dien';
const _careTeam = 'team-cskh';

const _salesMembers = [
  demoMembershipId,
  '01900000-0000-7000-8000-00000000d102',
  '01900000-0000-7000-8000-00000000d103',
  '01900000-0000-7000-8000-00000000d104',
];

/// % hoàn thành tháng này của từng người trong đội Bán hàng (người demo 97%).
const _salesScores = [97.0, 104.0, 81.0, 69.0];

const _piano = [
  ('m-nam', 'Lê Hoàng Nam', 1.2, 26.0, 1715000),
  ('m-hung', 'Đặng Văn Hùng', 1.0, 26.0, 1427000),
  ('m-bao', 'Bùi Quốc Bảo', 1.0, 24.0, 1317000),
  ('m-mai', 'Hồ Thị Mai', 0.8, 26.0, 1141000),
];

const _metrics = [
  {
    'key': 'sales.revenue',
    'label': 'Doanh thu',
    'unit': 'money',
    'scope': 'person',
    'direction': 'up',
    'source': 'crm',
  },
  {
    'key': 'sales.profit',
    'label': 'Lợi nhuận',
    'unit': 'money',
    'scope': 'person',
    'direction': 'up',
    'source': 'crm',
  },
  {
    'key': 'work.trees_approved',
    'label': 'Cây duyệt',
    'unit': 'count',
    'scope': 'team',
    'direction': 'up',
    'source': 'tasks',
  },
];

const _percentTiers = [
  {'at': 90, 'amount': 5000000, 'ramp': false},
  {'at': 95, 'amount': 6500000, 'ramp': false},
  {'at': 100, 'amount': 8000000, 'ramp': false},
  {'at': 110, 'amount': 10000000, 'ramp': false},
];

const _treeTiers = [
  {'at': 30, 'amount': 3500000, 'ramp': false},
  {'at': 40, 'amount': 5900000, 'ramp': false},
  {'at': 50, 'amount': 8000000, 'ramp': false},
];

String _ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

String _shift(String ym, int delta) {
  final p = ym.split('-');
  return _ym(DateTime(int.parse(p[0]), int.parse(p[1]) + delta));
}

/// Giờ VN `dd`, `HH:mm` của tháng [ym] → ISO UTC, KHÔNG bao giờ ở tương lai.
///
/// Số liệu mẫu viết cho cả tháng (ngày 28, 26…). Ở tháng đang chạy, ngày được
/// co theo hôm nay (`dd × hôm nay / 31`, giữ thứ tự) rồi chặn ≤ bây giờ —
/// để ngày 01/12 không hiện dòng sổ "28/12" (K6 follow-up). [now] để test ghim.
String _at(String ym, int day, String hm, [DateTime? now]) {
  final p = ym.split('-');
  final t = hm.split(':');
  final vnNow = VnTime.now(now);
  final y = int.parse(p[0]), m = int.parse(p[1]);
  final current = y == vnNow.year && m == vnNow.month;
  final d = current ? ((day * vnNow.day) / 31).ceil().clamp(1, vnNow.day) : day;
  final at = DateTime.utc(y, m, d, int.parse(t[0]) - 7, int.parse(t[1]));
  final cap = (now ?? DateTime.now()).toUtc();
  // Cùng ngày mà giờ chưa tới: lùi về trước bây giờ, ngày lớn hơn vẫn mới hơn.
  return (at.isAfter(cap) ? cap.subtract(Duration(minutes: 32 - day)) : at)
      .toIso8601String();
}

/// Mốc của dữ liệu mẫu với giờ ghim [now] — cho bài kiểm "không ngày tương
/// lai".
String kpiDemoAt(String ym, int day, String hm, DateTime now) =>
    _at(ym, day, hm, now);

double _round2(double v) => (v * 100).round() / 100;

class _KpiDemoStore {
  // Cài đặt của từng ứng dụng (tách hoa hồng/KPI 10/12/2026): mẫu KPI, chỉ
  // tiêu đã gắn mẫu, cấu hình đã sửa trong phiên.
  final templates = <String, Map<String, dynamic>>{
    'tpl-hh-ban-hang': {
      'id': 'tpl-hh-ban-hang',
      'name': 'Hoa hồng · Đội Bán hàng',
      'subject_type': 'person',
      'auto_next': true,
      'version': 1,
      'title': null,
      // Bảng KPI chi tiết (mẫu đề xuất) + công thức hoa hồng ở `commission`
      // (Bán hàng mới: thưởng cũ `reward` tắt, không cộng hai lần).
      'goals': [
        {'metric': 'sales.revenue', 'target': 150000000, 'weight': 35},
        {'metric': 'sales.profit', 'target': 35000000, 'weight': 25},
        {'metric': 'sales.first_buyers_dealer', 'target': 2, 'weight': 10},
        {'metric': 'sales.first_buyers_retail', 'target': 5, 'weight': 10},
        {'metric': 'sales.first_buyers_ctv', 'target': 1, 'weight': 5},
        {'metric': 'sales.repeat_buyers', 'target': 2, 'weight': 5},
        {'metric': 'sales.collect_rate', 'target': 90, 'weight': 5},
        {'metric': 'sales.contacted_old', 'target': 10, 'weight': 5},
        {'metric': 'sales.below_floor', 'target': 0, 'weight': 0},
        {'metric': 'sales.hold_overdue', 'target': 0, 'weight': 0},
      ],
      'reward': {
        'enabled': false,
        'mode': 'tiers',
        'metric': 'sales.revenue',
        'tiers': const [],
        'cap': null,
      },
      'commission': _demoCommission,
      'score_cap': 120,
      'penalties': {
        'rules': const [],
        'pct_on': false,
        'pct': const [],
        'cap_pct': 30,
      },
      'split': null,
      'show': {'mine': true, 'rank_names': false},
    },
    'tpl-dan-dien': {
      'id': 'tpl-dan-dien',
      'name': 'Đội đàn điện · cây duyệt',
      'subject_type': 'team',
      'auto_next': true,
      'version': 1,
      'title': null,
      'goals': [
        {'metric': 'work.trees_approved', 'target': 50, 'weight': 100},
      ],
      'reward': {
        'enabled': true,
        'mode': 'tiers',
        'metric': 'work.trees_approved',
        'tiers': const [],
        'cap': null,
      },
      'penalties': {
        'rules': const [],
        'pct_on': false,
        'pct': const [],
        'cap_pct': 30,
      },
      'split': null,
      'show': {'mine': true, 'rank_names': false},
    },
  };

  /// Chỉ tiêu → mẫu đã giao (người 0–2 thuộc nhóm hoa hồng).
  final templateOf = <String, String>{};

  /// Chỉ tiêu → cấu hình đã sửa trong phiên (đè lên bản gốc).
  final patched = <String, Map<String, dynamic>>{};

  /// Ngày công nhập tay của đội đàn điện (`PUT …/workdays/{id}`).
  final pianoDays = <String, Map<String, dynamic>>{
    'm-bao': {'membership_id': 'm-bao', 'days': 24, 'reason': 'Nghỉ phép'},
  };

  /// Công thức hoa hồng của dòng bảng kỳ (`commission_rule`): bản đã sửa,
  /// nếu không thì của mẫu, không mẫu thì công thức mẫu chung.
  Map<String, dynamic>? commissionOf(String planId) {
    final p = patched[planId];
    if (p != null && p.containsKey('commission')) {
      return (p['commission'] as Map?)?.cast<String, dynamic>();
    }
    final t = templates[templateOf[planId] ?? ''];
    if (t != null) return (t['commission'] as Map?)?.cast<String, dynamic>();
    return Map<String, dynamic>.from(_demoCommission);
  }

  /// Trần mức đạt (`score_cap`) như [commissionOf].
  Object? scoreCapOf(String planId) {
    final p = patched[planId];
    if (p != null && p.containsKey('score_cap')) return p['score_cap'];
    final t = templates[templateOf[planId] ?? ''];
    return t == null ? 120 : t['score_cap'];
  }

  /// Thưởng đang lưu của dòng bảng kỳ: bản đã sửa, nếu không thì của mẫu.
  Map<String, dynamic>? rewardRuleOf(String planId) {
    final p = patched[planId]?['reward'];
    if (p is Map) return p.cast<String, dynamic>();
    final t = templates[templateOf[planId] ?? ''];
    return t == null ? null : (t['reward'] as Map).cast<String, dynamic>();
  }

  String get month => _ym(VnTime.today());
  String get prev => _shift(month, -1);

  /// Thưởng / phạt còn hiệu lực theo chỉ tiêu.
  final adjustments = <String, List<Map<String, dynamic>>>{};
  var _seq = 0;
  bool _seeded = false;

  void _seed() {
    if (_seeded) return;
    _seeded = true;
    // Nhóm hoa hồng: người 0–2 theo mẫu; người 1 có công thức riêng
    // (lợi nhuận một tỉ lệ 4%).
    for (final period in [month, _shift(month, -1)]) {
      for (var i = 0; i < 3; i++) {
        templateOf[i == 0 ? 'kpi-me-$period' : 'kpi-p$i-$period'] =
            'tpl-hh-ban-hang';
      }
      patched['kpi-p1-$period'] = {
        'commission': {
          'lines': [
            {
              'metric': 'sales.profit',
              'mode': 'flat',
              'tiers': [
                {'from': 0, 'to': null, 'rate': 4},
              ],
            },
          ],
          'score_bonus': null,
          'target_bonus': <Object>[],
          'lead_bonus': null,
        },
        'score_cap': 120,
      };
    }
    adjustments['kpi-dan-dien-$month'] = [
      {
        'id': 'adj-seed-1',
        'plan_id': 'kpi-dan-dien-$month',
        'period': month,
        'kind': 'customer_defect',
        'amount': null,
        'note': 'Roland HP-305 · ZK11870',
        'occurred_at': _at(month, 18, '09:30'),
        'ref_type': null,
        'ref_id': null,
        'routed_from': null,
      },
    ];
  }

  bool closed(String period) => period == prev;
  bool has(String period) => period == month || period == prev;

  // ---- Chỉ tiêu cá nhân của người demo ----

  Map<String, dynamic> _mePlan(String period) {
    final open = period == month;
    final rev = open ? 412500000 : 405000000;
    final profit = open ? 98200000 : 90100000;
    final pRev = _round2(rev / 450000000 * 100);
    final pProfit = _round2(profit / 90000000 * 100);
    final score = _round2(pRev * .7 + pProfit * .3);
    final gross = open ? 6500000 : 5000000;
    return {
      'plan_id': 'kpi-me-$period',
      'subject': {
        'type': 'person',
        'id': demoMembershipId,
        'name': demoMe.name,
      },
      'title': 'Bán hàng – nhân viên',
      'closed': closed(period),
      'closed_at': closed(period) ? _at(month, 1, '08:00') : null,
      'goals': [
        {
          'metric': 'sales.revenue',
          'target': 450000000,
          'weight': 70,
          'value': rev,
          'pct': pRev,
        },
        {
          'metric': 'sales.profit',
          'target': 90000000,
          'weight': 30,
          'value': profit,
          'pct': pProfit,
        },
      ],
      'score': score,
      'rank': null,
      'reward': {
        'enabled': true,
        'mode': 'percent',
        'n': score,
        'gross': gross,
        'next': null,
        'next_tier': open
            ? {'at': 100, 'need': 3, 'gain': 1500000}
            : {'at': 95, 'need': 2, 'gain': 1500000},
        'tiers': _percentTiers,
      },
      'deducted': 0,
      'pool': gross,
      'mine': {
        'amount': gross,
        'expected': gross,
        'weight': 1,
        'workdays': null,
      },
    };
  }

  Map<String, dynamic> _salesPlan(String period) {
    final value = period == month ? 1526500000 : 1610000000;
    final pct = _round2(value / 1800000000 * 100);
    return {
      'plan_id': 'kpi-ban-hang-$period',
      'subject': {'type': 'team', 'id': _salesTeam, 'name': 'Đội Bán hàng'},
      'title': 'Bán hàng – đội',
      'closed': closed(period),
      'closed_at': closed(period) ? _at(month, 1, '08:00') : null,
      'goals': [
        {
          'metric': 'sales.revenue',
          'target': 1800000000,
          'weight': 100,
          'value': value,
          'pct': pct,
        },
      ],
      'score': pct,
      'rank': _rank(period),
      'reward': {
        'enabled': false,
        'mode': 'percent',
        'n': pct,
        'gross': 0,
        'next': null,
        'next_tier': null,
        'tiers': const [],
      },
      'deducted': 0,
      'pool': 0,
      'mine': null,
    };
  }

  /// Hạng ẩn danh trong đội Bán hàng (`KpiOverviewService::rank`): cao xuống
  /// thấp, bằng điểm cùng hạng, `name` null (chỉ tiêu không bật `rank_names`).
  Map<String, dynamic> _rank(String period) {
    final rows = [
      for (var i = 0; i < _salesMembers.length; i++)
        (
          me: i == 0,
          score: period == month ? _salesScores[i] : _salesScores[i] - 4,
        ),
    ]..sort((a, b) => b.score.compareTo(a.score));
    final board = <Map<String, dynamic>>[];
    int? mine;
    for (var i = 0; i < rows.length; i++) {
      final same = i > 0 && rows[i].score == rows[i - 1].score;
      final position = same ? board[i - 1]['position'] as int : i + 1;
      if (rows[i].me) mine = position;
      board.add({
        'position': position,
        'score': rows[i].score,
        'me': rows[i].me,
        'name': null,
      });
    }
    return {'position': mine, 'size': board.length, 'board': board};
  }

  Map<String, dynamic> my(String period) => {
    'period': period,
    // Người demo thuộc hai đội: Bán hàng (có chỉ tiêu) và Chăm sóc khách
    // (kỳ này chưa giao chỉ tiêu đội).
    'teams': const [
      {'id': _salesTeam, 'name': 'Đội Bán hàng'},
      {'id': _careTeam, 'name': 'Đội Chăm sóc khách'},
    ],
    'items': has(period) ? [_mePlan(period), _salesPlan(period)] : const [],
  };

  // ---- Đội Đàn điện (trưởng đội xem) ----

  int _ruleOf(String kind) => switch (kind) {
    'customer_defect' => 300000,
    'rework' => 200000,
    'late' => 100000,
    _ => 0,
  };

  Map<String, dynamic> _pianoResult(String period) {
    final open = period == month;
    final adj = open
        ? (adjustments['kpi-dan-dien-$period'] ?? const [])
        : const <Map<String, dynamic>>[];
    var deducted = 0;
    var bonus = 0;
    for (final a in adj) {
      final amount = (a['amount'] as int?) ?? _ruleOf(a['kind'] as String);
      if (a['kind'] == 'bonus') {
        bonus += amount;
      } else {
        deducted += amount;
      }
    }
    final n = open ? 43 : 41;
    const gross = 5900000;
    final cut = deducted > gross * .3 ? (gross * .3).round() : deducted;
    final pool = gross - cut + bonus;
    // Chia theo phần đã chốt của artifact, dồn chênh vào người đầu.
    final base = _piano.fold<int>(0, (s, p) => s + p.$5);
    final rows = [
      for (final p in _piano)
        {
          'membership_id': p.$1,
          'squad_id': null,
          'weight': p.$3,
          'factor': 1,
          'share_weight': p.$3,
          'workdays': pianoDays[p.$1]?['days'] ?? p.$4,
          'expected': p.$5 * pool / base,
          'amount': (p.$5 * pool / base / 1000).round() * 1000,
          'name': p.$2,
        },
    ];
    final sum = rows.fold<int>(0, (s, r) => s + (r['amount'] as int));
    rows.first['amount'] = (rows.first['amount'] as int) + pool - sum;
    return {
      'goals': [
        {
          'metric': 'work.trees_approved',
          'target': 50,
          'weight': 100,
          'value': n,
          'pct': _round2(n / 50 * 100),
        },
      ],
      'score': _round2(n / 50 * 100),
      'reward': {
        'enabled': true,
        'mode': 'tiers',
        'n': n,
        'lines': const [],
        'tier_gross': gross,
        'gross': gross,
        'capped': false,
        'next': {'at': 50, 'need': 50 - n, 'gain': 2100000},
        'next_tier': {'at': 50, 'need': 50 - n, 'gain': 2100000},
      },
      'deductions': {'deducted': cut},
      'bonus': bonus,
      'pool': pool,
      'payouts': rows,
      'problems': const [],
    };
  }

  Map<String, dynamic> _pianoDetail(String period) => {
    'plan': {
      'id': 'kpi-dan-dien-$period',
      'subject': {'type': 'team', 'id': _pianoTeam},
      'subject_name': 'Đội đàn điện',
      'period': period,
      'title': 'Đội đàn điện',
      'version': 3,
      'goals': [
        {'metric': 'work.trees_approved', 'target': 50, 'weight': 100},
      ],
      'reward': {
        'enabled': true,
        'mode': 'tiers',
        'metric': 'work.trees_approved',
        'tiers': _treeTiers,
        'cap': null,
      },
      // Tháng mới tự chép tháng trước (API #327); Đàn điện đã sửa riêng.
      'carried_from': {
        'plan_id': 'kpi-dan-dien-${_shift(period, -1)}',
        'period': _shift(period, -1),
        'same': false,
      },
      'penalties': {
        'rules': [
          {'kind': 'customer_defect', 'amount': 300000, 'per': 'tree'},
          {'kind': 'rework', 'amount': 200000, 'per': 'error'},
          {'kind': 'late', 'amount': 100000, 'per': 'time'},
        ],
        'pct_on': false,
        'pct': const [],
        'cap_pct': 30,
      },
      'split': {
        'mode': 'coefficient',
        'workday': true,
        'std_days': 26,
        'round': 1000,
        'squads': const [],
        'members': [
          for (final p in _piano)
            {
              'membership_id': p.$1,
              'squad_id': null,
              'weight': p.$3,
              'override_k': null,
            },
        ],
      },
      'show': {'mine': true, 'rank_names': false},
      'workdays': pianoDays.values.toList(),
    },
    'closed': closed(period)
        ? {
            'id': 'close-$period',
            'closed_at': _at(month, 1, '08:00'),
            'closed_by': demoMeId,
            'plan_version': 3,
          }
        : null,
    'result': _pianoResult(period),
    'adjustments': period == month
        ? (adjustments['kpi-dan-dien-$period'] ?? const [])
        : const [],
    'members': [
      for (final p in _piano)
        {'membership_id': p.$1, 'user_id': 'u-${p.$1}', 'name': p.$2},
    ],
  };

  Map<String, dynamic> _personDetail(Map<String, dynamic> item) => {
    'plan': {
      'id': item['plan_id'],
      'subject': {'type': item['subject']['type'], 'id': item['subject']['id']},
      'subject_name': item['subject']['name'],
      'period': (item['plan_id'] as String).substring(
        (item['plan_id'] as String).length - 7,
      ),
      'title': item['title'],
      'version': 1,
      'goals': [
        for (final g in (item['goals'] as List? ?? const []))
          {
            'metric': (g as Map)['metric'],
            'target': g['target'],
            'weight': g['weight'],
          },
      ],
      'reward': {...(item['reward'] as Map<String, dynamic>), 'metric': null},
      'penalties': {'rules': const [], 'cap_pct': 30},
      'split': null,
    },
    'closed': item['closed'] == true
        ? {'id': 'c', 'closed_at': _at(month, 1, '08:00')}
        : null,
    'result': {
      'goals': item['goals'],
      'score': item['score'],
      'reward': item['reward'],
      'deductions': {'deducted': item['deducted']},
      'bonus': 0,
      'pool': item['pool'],
      'payouts': const [],
    },
    'adjustments': const [],
    'members': item['subject']['type'] == 'team'
        ? [
            for (final m in _salesMembers)
              {'membership_id': m, 'user_id': m, 'name': ''},
          ]
        : const [],
  };

  Map<String, dynamic>? plan(String id) {
    final base = _plan(id);
    final patch = patched[id];
    if (base == null || patch == null) return base;
    final p = (base['plan'] as Map).cast<String, dynamic>();
    return {
      ...base,
      'plan': {...p, ...patch, 'version': (p['version'] as int? ?? 1) + 1},
    };
  }

  Map<String, dynamic>? _plan(String id) {
    final period = id.length > 7 ? id.substring(id.length - 7) : '';
    if (!has(period)) return null;
    if (id.startsWith('kpi-dan-dien-')) return _pianoDetail(period);
    if (id.startsWith('kpi-me-')) return _personDetail(_mePlan(period));
    if (id.startsWith('kpi-ban-hang-')) {
      return _personDetail(_salesPlan(period));
    }
    // Người 1–3 của đội Bán hàng (cài đặt hoa hồng sửa thưởng từng người).
    final i = int.tryParse(id.startsWith('kpi-p') ? id.substring(5, 6) : '');
    if (i != null && i > 0 && i < _salesMembers.length) {
      final row = (overview(period)['rows'] as List)[i] as Map<String, dynamic>;
      return _personDetail({
        ...row,
        'reward': {...?rewardRuleOf(id), 'n': 0, 'gross': 0},
      });
    }
    return null;
  }

  Map<String, dynamic> overview(String period) {
    if (!has(period)) {
      return {'period': period, 'summary': const {}, 'rows': const []};
    }
    final piano = _pianoResult(period);
    Map<String, dynamic> person(int i) => {
      'plan_id': i == 0 ? 'kpi-me-$period' : 'kpi-p$i-$period',
      'subject': {
        'type': 'person',
        'id': _salesMembers[i],
        'name': demoPeople[i].name,
      },
      'title': 'Bán hàng – nhân viên',
      'version': 1,
      'score': period == month ? _salesScores[i] : _salesScores[i] - 4,
      'goals': [
        {
          'metric': 'sales.profit',
          'target': 150000000,
          'weight': 100,
          'value': (_salesScores[i] * 1500000).round(),
          'pct': _salesScores[i],
        },
      ],
      'source': 'crm',
      // Công thức hoa hồng (Bán hàng mới Đợt 2a) cho màn Quy trình bán hàng.
      'commission_rule': commissionOf(
        i == 0 ? 'kpi-me-$period' : 'kpi-p$i-$period',
      ),
      'score_cap': scoreCapOf(i == 0 ? 'kpi-me-$period' : 'kpi-p$i-$period'),
      'template_id': templateOf[i == 0 ? 'kpi-me-$period' : 'kpi-p$i-$period'],
      'reward_rule': rewardRuleOf(
        i == 0 ? 'kpi-me-$period' : 'kpi-p$i-$period',
      ),
      // Thưởng cũ (`reward`) + hoa hồng (`commission`), như API.
      'reward':
          _rewardOf(
            rewardRuleOf(i == 0 ? 'kpi-me-$period' : 'kpi-p$i-$period'),
            _salesScores[i] * 1500000,
          ) +
          _commissionOf(
            commissionOf(i == 0 ? 'kpi-me-$period' : 'kpi-p$i-$period'),
            _salesScores[i] * 1500000,
          ),
      'deducted': 0,
      'bonus': 0,
      'pool': 0,
      'problems': const [],
      'closed': closed(period),
      'closed_at': null,
    };
    return {
      'period': period,
      'rows': [
        for (var i = 0; i < _salesMembers.length; i++) person(i),
        {
          ..._salesPlan(period),
          'source': 'crm',
          'version': 1,
          'reward': 0,
          'bonus': 0,
          'problems': const [],
          'closed_at': null,
        },
        {
          'plan_id': 'kpi-dan-dien-$period',
          'subject': {'type': 'team', 'id': _pianoTeam, 'name': 'Đội đàn điện'},
          'title': 'Đội đàn điện',
          'source': 'tasks',
          'split_mode':
              ((patched['kpi-dan-dien-$period']?['split'] as Map?)?['mode'] ??
                      'coefficient')
                  as String,
          'reward_rule':
              rewardRuleOf('kpi-dan-dien-$period') ??
              (_pianoDetail(period)['plan'] as Map)['reward'],
          'version': 3,
          'score': piano['score'],
          'goals': piano['goals'],
          'reward': 5900000,
          'deducted': (piano['deductions'] as Map)['deducted'],
          'bonus': piano['bonus'],
          'pool': piano['pool'],
          'problems': const [],
          'closed': closed(period),
          'closed_at': null,
        },
      ],
    };
  }

  /// Dòng sổ của chỉ tiêu (bằng chứng).
  Map<String, dynamic> entries(String id) {
    final period = id.length > 7 ? id.substring(id.length - 7) : month;
    final items = <Map<String, dynamic>>[];
    Map<String, dynamic> row(
      String metric,
      String type,
      String sid,
      num value,
      String label,
      int day,
      String hm, {
      bool reversal = false,
    }) => {
      'entry_id': 'e-$metric-$sid-$day',
      'metric': metric,
      'type': type,
      'id': sid,
      'kind': reversal ? 'reversal' : 'record',
      'value': value,
      'label': label,
      'occurred_at': _at(period, day, hm),
    };
    if (id.startsWith('kpi-me-')) {
      items.addAll([
        row(
          'sales.revenue',
          'payment',
          'pm-1187-2',
          12500000,
          'DH-1187 · thu đợt 2',
          28,
          '14:20',
        ),
        row(
          'sales.revenue',
          'payment',
          'pm-1179',
          38900000,
          'DH-1179 · thu đủ',
          26,
          '10:05',
        ),
        row(
          'sales.revenue',
          'payment',
          'pm-1162',
          -8900000,
          'DH-1162 · đơn huỷ',
          24,
          '11:30',
          reversal: true,
        ),
        row(
          'sales.revenue',
          'payment',
          'pm-1155-1',
          25000000,
          'DH-1155 · thu đợt 1',
          21,
          '16:42',
        ),
      ]);
      // Mười dòng thu đầu tháng — tổng đúng 412.500.000đ.
      const early = [
        42000000,
        36500000,
        31000000,
        28500000,
        39000000,
        33000000,
        30500000,
        41000000,
        35000000,
        28500000,
      ];
      for (var i = 0; i < early.length; i++) {
        items.add(
          row(
            'sales.revenue',
            'payment',
            'pm-${1100 + i}',
            early[i],
            'DH-${1100 + i * 5} · thu đủ',
            18 - i,
            '10:${10 + i}',
          ),
        );
      }
      items.addAll([
        row(
          'sales.profit',
          'payment',
          'pf-1187',
          22400000,
          'DH-1187 · lãi gộp',
          28,
          '14:20',
        ),
        row(
          'sales.profit',
          'payment',
          'pf-1179',
          75800000,
          'DH-1179 · lãi gộp',
          26,
          '10:05',
        ),
      ]);
    } else if (id.startsWith('kpi-dan-dien-')) {
      for (var i = 0; i < 6; i++) {
        items.add(
          row(
            'work.trees_approved',
            'task',
            '01900000-0000-7000-8000-00000000e00${i + 1}',
            1,
            'Roland HP-30${i % 5} · ZK120${30 + i}',
            28 - i,
            '15:0$i',
          ),
        );
      }
    }
    return {'plan_id': id, 'closed': closed(period), 'items': items};
  }

  Map<String, dynamic> addAdjustment(String planId, Map<String, dynamic> b) {
    final row = {
      'id': 'adj-${++_seq}',
      'plan_id': planId,
      'period': month,
      'kind': b['kind'],
      'amount': b['amount'],
      'note': b['note'],
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
      'ref_type': b['ref_type'],
      'ref_id': b['ref_id'],
      'routed_from': null,
    };
    (adjustments[planId] ??= []).add(row);
    return {
      'adjustment': row,
      'plan_id': planId,
      'period': month,
      'routed_from': null,
    };
  }

  bool voidAdjustment(String planId, String id) {
    final list = adjustments[planId];
    if (list == null) return false;
    final before = list.length;
    list.removeWhere((a) => a['id'] == id);
    return list.length < before;
  }
}

void registerKpiDemo(DemoRoutes r) {
  final s = _KpiDemoStore();
  String period(DemoRequest req) {
    s._seed();
    return req.q('period') ?? s.month;
  }

  final board = _BoardKpiDemo(() => s.month);
  // KPI bảng (15/12/2026): thanh KPI tháng của bảng việc + Giao KPI. Đăng ký
  // trước `/kpi/plans/{id}` để chỉ tiêu của bảng đọc được.
  r.get('/projects/{id}/kpi', (req) {
    final month = req.q('month') ?? s.month;
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(month)) {
      return DemoResponse(422, {
        'success': false,
        'message': 'Tháng không hợp lệ.',
        'code': 'VALIDATION',
      });
    }
    return ok(board.show(req.params['id']!, month));
  });
  r.post('/kpi/plans', (req) {
    final res = board.create(req.json);
    return res == null
        ? DemoResponse(409, {
            'success': false,
            'message': 'Đội đã có chỉ tiêu tháng này.',
            'code': 'EXISTS',
          })
        : created(res);
  });

  r.get('/kpi/metrics', (_) => ok(_metrics));
  r.get('/kpi/my', (req) => ok(s.my(period(req))));
  r.get('/kpi/overview', (req) {
    final p = period(req);
    final o = s.overview(p);
    return ok({
      ...o,
      'rows': [...(o['rows'] as List), ...board.overviewRows(p)],
    });
  });
  r.get('/kpi/plans/{id}', (req) {
    s._seed();
    if (board.plan(req.params['id']!) case final p?) return ok(p);
    final p = s.plan(req.params['id']!);
    return p == null ? notFound('Không tìm thấy chỉ tiêu.') : ok(p);
  });
  r.get('/kpi/plans/{id}/entries', (req) {
    s._seed();
    return ok(s.entries(req.params['id']!));
  });
  r.post('/kpi/plans/{id}/adjustments', (req) {
    s._seed();
    return created(s.addAdjustment(req.params['id']!, req.json));
  });
  // Cài đặt của từng ứng dụng (tách hoa hồng/KPI/phụ cấp 10/12/2026).
  r.get('/kpi/templates', (_) => ok(s.templates.values.toList()));
  r.post('/kpi/templates', (req) {
    final id = 'tpl-${s.templates.length + 1}';
    final t = {...req.json, 'id': id, 'version': 1};
    s.templates[id] = t;
    return created(t);
  });
  r.put('/kpi/templates/{id}', (req) {
    final cur = s.templates[req.params['id']];
    if (cur == null) return notFound('Không tìm thấy mẫu.');
    if (req.json['version'] != cur['version']) {
      return DemoResponse(409, {
        'success': false,
        'message': 'Mẫu vừa được người khác sửa.',
        'code': 'VERSION',
      });
    }
    final t = {
      ...cur,
      ...req.json,
      'id': cur['id'],
      'version': (cur['version'] as int) + 1,
    };
    s.templates[cur['id'] as String] = t;
    return ok(t);
  });
  r.post('/kpi/templates/{id}/apply', (req) {
    s._seed();
    final tid = req.params['id']!;
    final period =
        ((req.json['periods'] as List?) ?? [s.month]).first as String;
    final updated = <Map<String, dynamic>>[];
    final skipped = <Map<String, dynamic>>[];
    for (final x in (req.json['subjects'] as List? ?? const [])) {
      final sub = (x as Map).cast<String, dynamic>();
      final i = _salesMembers.indexOf(sub['id'] as String);
      if (i < 0) {
        skipped.add({'subject': sub, 'period': period, 'reason': 'exists'});
        continue;
      }
      final planId = i == 0 ? 'kpi-me-$period' : 'kpi-p$i-$period';
      s.templateOf[planId] = tid;
      s.patched.remove(planId);
      updated.add({'id': planId, 'subject': sub, 'period': period});
    }
    return ok({'created': const [], 'updated': updated, 'skipped': skipped});
  });
  r.put('/kpi/plans/{id}', (req) {
    s._seed();
    final id = req.params['id']!;
    if (board.update(id, req.json) case final p?) return ok(p);
    if (s.plan(id) == null) return notFound('Không tìm thấy chỉ tiêu.');
    s.patched[id] = {...req.json}..remove('version');
    return ok(s.plan(id));
  });
  r.get('/crm/kpi-targets', (_) => ok(const []));
  r.put('/crm/kpi-targets', (_) => ok(const []));
  r.put('/kpi/plans/{id}/workdays/{mid}', (req) {
    s._seed();
    final id = req.params['id']!;
    final mid = req.params['mid']!;
    if (s.plan(id) == null) return notFound('Không tìm thấy chỉ tiêu.');
    if (!_piano.any((p) => p.$1 == mid)) {
      return DemoResponse(422, {
        'success': false,
        'message': 'Người này không có trong danh sách chia thưởng của đội.',
      });
    }
    s.pianoDays[mid] = {
      'membership_id': mid,
      'days': req.json['workdays'],
      'reason': req.json['reason'],
    };
    return ok({...s.plan(id)!, 'routed_from': null});
  });
  r.delete('/kpi/plans/{id}/adjustments/{aid}', (req) {
    final done = s.voidAdjustment(req.params['id']!, req.params['aid']!);
    return done
        ? ok(const {'voided': true})
        : notFound('Không tìm thấy thưởng/phạt còn hiệu lực.');
  });
}

/// Công thức hoa hồng mẫu: lợi nhuận lũy tiến 3% / 5%, thưởng mốc 80% / 100%,
/// dẫn đầu theo doanh thu (`commission_rule`, API #316).
const _demoCommission = {
  'lines': [
    {
      'metric': 'sales.profit',
      'mode': 'prog',
      'tiers': [
        {'from': 0, 'to': 50000000, 'rate': 3},
        {'from': 50000000, 'to': null, 'rate': 5},
      ],
    },
  ],
  'score_bonus': {
    'mode': 'max',
    'marks': [
      {'at': 80, 'amount': 1000000},
      {'at': 100, 'amount': 3000000},
    ],
  },
  'target_bonus': <Object>[],
  'lead_bonus': {'by': 'sales.revenue', 'amount': 2000000, 'need_target': true},
};

/// Bảng Đàn cơ của demo (work_demo `_pAcoustic`) và đội nhận (`_teamTech`).
const _demoAcoustic = '01900000-0000-7000-8000-00000000b005';
const _demoTeamTech = '01900000-0000-7000-8000-00000000c002';
const _demoTeamName = 'Tổ đàn cơ';

/// KPI bảng của demo: chỉ tiêu đội có `counting.project_ids` chứa bảng. Số
/// đạt cố định theo bảng (Đàn cơ 34 điểm); tháng này của Đàn cơ đã giao sẵn,
/// Đàn điện (`p-ep`) chưa giao để thấy nút "Giao KPI".
class _BoardKpiDemo {
  _BoardKpiDemo(this._month);

  final String Function() _month;
  final _plans = <String, Map<String, dynamic>>{};
  bool _seeded = false;

  void _seed() {
    if (_seeded) return;
    _seeded = true;
    final m = _month();
    _plans['kpi-board-ac-$m'] = {
      'id': 'kpi-board-ac-$m',
      'version': 3,
      'period': m,
      'subject': {'type': 'team', 'id': _demoTeamTech},
      'subject_name': _demoTeamName,
      'title': null,
      'goals': [
        {'metric': 'work.trees_approved', 'target': 60, 'weight': 100},
      ],
      'reward': {
        'enabled': true,
        'mode': 'tiers',
        'metric': 'work.trees_approved',
        'tiers': [
          {'at': 20, 'amount': 2000000, 'ramp': false},
          {'at': 40, 'amount': 4500000, 'ramp': false},
          {'at': 60, 'amount': 7000000, 'ramp': true},
        ],
        'cap': null,
      },
      // Tháng này tự dùng cài đặt tháng trước, chưa sửa riêng (API #327).
      'carried_from': {
        'plan_id': 'kpi-board-ac-${_shift(m, -1)}',
        'period': _shift(m, -1),
        'same': true,
      },
      // Mục trừ tự đặt: tên + mức + cách tính (`per`).
      'penalties': {
        'rules': [
          {
            'kind': 'qc_error',
            'amount': 500000,
            'name': 'Lỗi QC sau hoàn thiện',
            'per': 'error',
          },
          {
            'kind': 'customer_defect',
            'amount': 1000000,
            'name': 'Khách báo lỗi sau giao',
            'per': 'tree',
          },
          {
            'kind': 'c_phanhoi1',
            'amount': 5,
            'name': 'Khách chê',
            'per': 'pct',
          },
        ],
        'pct_on': false,
        'pct': <Object>[],
        'cap_pct': 30,
      },
      // Nhóm chia thưởng tự đặt (`split.squads`).
      'split': {
        'mode': 'squad',
        'workday': true,
        'std_days': 26,
        'round': 1000,
        'squads': [
          {'id': 'sq_totruong', 'name': 'Tổ trưởng', 'k': 1.5},
          {'id': 'sq_thochinh', 'name': 'Thợ chính', 'k': 1.2},
          {'id': 'sq_hocviec', 'name': 'Thợ học việc', 'k': 0.8},
        ],
        'members': [
          for (final (i, p) in _piano.indexed)
            {
              'membership_id': p.$1,
              'squad_id': i == 0
                  ? 'sq_totruong'
                  : i == 3
                  ? 'sq_hocviec'
                  : 'sq_thochinh',
              'weight': 0,
              'override_k': null,
            },
        ],
      },
      'show': {'mine': true, 'rank_names': false},
      'counting': {
        'project_ids': [_demoAcoustic],
        'section_ids': ['s5'],
        'confirmers': {'admin': true, 'qc': true, 'worker': false},
        'unit': 'points',
        'kinds': [
          {'name': 'Piano upright', 'points': 10},
          {'name': 'Piano grand', 'points': 20},
        ],
        'default_points': 20,
      },
    };
  }

  Map<String, dynamic>? _planOf(String projectId, String month) {
    _seed();
    for (final p in _plans.values) {
      final ids =
          ((p['counting'] as Map?)?['project_ids'] as List?) ?? const [];
      if (p['period'] == month && ids.contains(projectId)) return p;
    }
    return null;
  }

  /// Người của đội (chia thưởng theo nhóm).
  static final _members = [
    for (final p in _piano)
      {'membership_id': p.$1, 'user_id': 'u-${p.$1}', 'name': p.$2},
  ];

  Map<String, dynamic>? plan(String id) {
    _seed();
    final p = _plans[id];
    return p == null ? null : _detail(p);
  }

  Map<String, dynamic> _detail(Map<String, dynamic> p) {
    final achieved = _achieved(p);
    final goal = (p['goals'] as List).cast<Map>().first;
    return {
      'plan': p,
      'members': _members,
      'result': {
        'goals': [
          {
            'metric': goal['metric'],
            'target': goal['target'],
            'weight': 100,
            'value': achieved,
            'pct': (goal['target'] as num) > 0
                ? achieved * 100 / (goal['target'] as num)
                : 0,
          },
        ],
        'reward': {'gross': achieved >= 20 ? 2000000 : 0},
        'deductions': {'deducted': achieved > 0 ? 500000 : 0},
        'bonus': 0,
        'pool': achieved >= 20 ? 1500000 : 0,
        'payouts': const <Object>[],
      },
    };
  }

  num _achieved(Map<String, dynamic> p) {
    final ids = ((p['counting'] as Map?)?['project_ids'] as List?) ?? const [];
    return ids.contains(_demoAcoustic) && p['period'] == _month() ? 34 : 0;
  }

  /// Dòng của bảng kỳ (`/kpi/overview`) cho chỉ tiêu đội của bảng — để
  /// Công việc › Cài đặt › KPI đội thợ thấy tổ của bảng.
  List<Map<String, dynamic>> overviewRows(String period) {
    _seed();
    return [
      for (final p in _plans.values)
        if (p['period'] == period)
          {
            'plan_id': p['id'],
            'subject': {...(p['subject'] as Map), 'name': p['subject_name']},
            'title': p['title'],
            'source': 'tasks',
            'version': p['version'],
            'score': 0,
            'goals': (_detail(p)['result'] as Map)['goals'],
            'reward': 2000000,
            'deducted': 500000,
            'bonus': 0,
            'pool': 1500000,
            'problems': const <Object>[],
            'closed': false,
            'closed_at': null,
            'reward_rule': p['reward'],
            'split_mode': (p['split'] as Map?)?['mode'],
          },
    ];
  }

  Map<String, dynamic> show(String projectId, String month) {
    final p = _planOf(projectId, month);
    final unit = ((p?['counting'] as Map?)?['unit'] as String?) ?? 'trees';
    if (p == null) {
      return {
        'period': month,
        'plan_id': null,
        'version': null,
        'team': null,
        'unit': unit,
        'achieved': 0,
        'today': 0,
        'target': 0,
        'closed': false,
        'tiers': const <Object>[],
        'tier': null,
        'next_tier': null,
        'gross': null,
        'deducted': null,
        'pool': null,
        'mine': null,
        'can_manage': true,
      };
    }
    final achieved = projectId == _demoAcoustic && month == _month() ? 34 : 0;
    final goal = (p['goals'] as List).cast<Map>().firstWhere(
      (g) => g['metric'] == 'work.trees_approved',
      orElse: () => const {'target': 0},
    );
    final tiers = [
      for (final t in ((p['reward'] as Map)['tiers'] as List).cast<Map>())
        {'at': t['at'], 'amount': t['amount']},
    ]..sort((a, b) => (a['at'] as num).compareTo(b['at'] as num));
    final reached = tiers.where((t) => (t['at'] as num) <= achieved).lastOrNull;
    final next = tiers.where((t) => (t['at'] as num) > achieved).firstOrNull;
    final gross = (reached?['amount'] as int?) ?? 0;
    final deducted = achieved > 0 ? 500000 : 0;
    return {
      'period': month,
      'plan_id': p['id'],
      'version': p['version'],
      'team': {'id': _demoTeamTech, 'name': p['subject_name']},
      'unit': unit,
      'achieved': achieved,
      'today': achieved > 0 ? 3 : 0,
      'target': goal['target'],
      'closed': false,
      'tiers': tiers,
      'tier': reached,
      'next_tier': next == null
          ? null
          : {
              'at': next['at'],
              'need': (next['at'] as num) - achieved,
              'gain': (next['amount'] as int) - gross,
            },
      'gross': gross,
      'deducted': deducted,
      'pool': gross - deducted,
      'mine': achieved > 0 ? 412000 : null,
      'can_manage': true,
    };
  }

  Map<String, dynamic>? create(Map<String, dynamic> body) {
    _seed();
    final period = '${body['period']}';
    final subject = (body['subject'] as Map).cast<String, dynamic>();
    final taken = _plans.values.any(
      (p) =>
          p['period'] == period && (p['subject'] as Map)['id'] == subject['id'],
    );
    if (taken) return null;
    final id = 'kpi-board-${_plans.length + 1}-$period';
    _plans[id] = {
      ...body,
      'id': id,
      'version': 1,
      'subject_name': subject['id'] == _demoTeamTech ? _demoTeamName : 'Đội',
    }..remove('template_id');
    return _plans[id];
  }

  Map<String, dynamic>? update(String id, Map<String, dynamic> body) {
    _seed();
    final cur = _plans[id];
    if (cur == null) return null;
    _plans[id] = {
      ...cur,
      ...body,
      'id': id,
      'subject': cur['subject'],
      'period': cur['period'],
      'subject_name': cur['subject_name'],
      'version': (cur['version'] as int) + 1,
      // Sửa tay tháng đã tự chép → hết "giống tháng trước" (như API).
      if (cur['carried_from'] is Map)
        'carried_from': {...(cur['carried_from'] as Map), 'same': false},
    };
    return _detail(_plans[id]!);
  }
}
