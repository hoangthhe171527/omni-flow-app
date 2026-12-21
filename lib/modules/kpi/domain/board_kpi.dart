import 'package:flutter/foundation.dart';

import 'kpi_rules.dart' show kpiCountingMetric;

/// KPI bảng (15/12/2026, artifact Nc9dy1vNvmgpSBH4QvL4Gk đã duyệt; web
/// `kpi/domain/board.ts`): một bảng việc bất kỳ (Đàn cơ, Đàn điện hay mặt hàng
/// khác) gắn với MỘT chỉ tiêu đội của lõi KPI qua cấu hình đếm
/// (`counting.project_ids` chứa bảng). Không tên bảng, tên đội hay loại hàng
/// nào viết cứng ở đây — luật và toán vẫn ở API (`PlanShape`, `KpiResults`).

double _d(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

int _i(Object? v) => v is num ? v.round() : int.tryParse('${v ?? ''}') ?? 0;

String? _s(Object? v) {
  if (v == null) return null;
  final s = v is String ? v : '$v';
  return s.isEmpty ? null : s;
}

Map<String, dynamic> _m(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};

List<Map<String, dynamic>> _l(Object? v) => v is List
    ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
    : const [];

/// Số gửi API: số nguyên thì gửi `int` (không "12.0").
num _n(double v) => v == v.roundToDouble() ? v.round() : v;

/// Đơn vị đếm của bảng (`counting.unit`).
enum BoardUnit {
  trees('cây', 'Theo cây'),
  points('điểm', 'Theo điểm');

  const BoardUnit(this.short, this.label);
  final String short;
  final String label;

  static BoardUnit of(Object? v) => v == 'points' ? points : trees;
}

/// Trừ tối đa mặc định (% thưởng) — `PlanShape` `cap_pct`.
const boardDefaultCapPct = 30.0;

/// Người xác nhận mặc định của cột đếm (`PlanShape::COUNTING_CONFIRMERS`).
const boardDefaultConfirmers = {'admin': true, 'qc': true, 'worker': false};

/// Thanh KPI tháng của một bảng (`GET /projects/{id}/kpi?month=`).
@immutable
class BoardKpi {
  const BoardKpi({
    required this.period,
    this.planId,
    this.version,
    this.teamId,
    this.teamName,
    this.unit = BoardUnit.trees,
    this.achieved = 0,
    this.grossAchieved = 0,
    this.pointsDeducted = 0,
    this.goldBonus = 0,
    this.today = 0,
    this.target = 0,
    this.closed = false,
    this.tiers = const [],
    this.tier,
    this.nextTier,
    this.gross,
    this.deducted,
    this.pool,
    this.mine,
    this.canManage = false,
  });

  factory BoardKpi.fromJson(Map<String, dynamic> j) {
    final team = j['team'] is Map ? _m(j['team']) : null;
    final tier = j['tier'] is Map ? _m(j['tier']) : null;
    final next = j['next_tier'] is Map ? _m(j['next_tier']) : null;
    int? money(Object? v) => v == null ? null : _i(v);
    return BoardKpi(
      period: _s(j['period']) ?? '',
      planId: _s(j['plan_id']),
      version: j['version'] == null ? null : _i(j['version']),
      teamId: team == null ? null : _s(team['id']),
      teamName: team == null ? null : _s(team['name']),
      unit: BoardUnit.of(j['unit']),
      achieved: _d(j['achieved']),
      grossAchieved: j['gross_achieved'] == null
          ? _d(j['achieved'])
          : _d(j['gross_achieved']),
      pointsDeducted: _d(j['points_deducted']),
      goldBonus: _i(j['gold_bonus']),
      today: _d(j['today']),
      target: _d(j['target']),
      closed: j['closed'] == true,
      tiers: [
        for (final t in _l(j['tiers']))
          (at: _d(t['at']), amount: _i(t['amount'])),
      ],
      tier: tier == null
          ? null
          : (at: _d(tier['at']), amount: _i(tier['amount'])),
      nextTier: next == null
          ? null
          : (
              at: _d(next['at']),
              need: _d(next['need']),
              gain: _i(next['gain']),
            ),
      gross: money(j['gross']),
      deducted: money(j['deducted']),
      pool: money(j['pool']),
      mine: money(j['mine']),
      canManage: j['can_manage'] == true,
    );
  }

  final String period;

  /// null = bảng chưa được giao KPI tháng này.
  final String? planId;
  final int? version;
  final String? teamId;
  final String? teamName;
  final BoardUnit unit;
  final double achieved;
  final double grossAchieved;
  final double pointsDeducted;
  final int goldBonus;
  final double today;
  final double target;
  final bool closed;
  final List<({double at, int amount})> tiers;

  /// Mốc đã đạt cao nhất (null = chưa đạt mốc nào).
  final ({double at, int amount})? tier;

  /// Mốc kế: còn [need] nữa thì thêm [gain].
  final ({double at, double need, int gain})? nextTier;

  /// Tiền: null khi người xem không có quyền xem tiền.
  final int? gross;
  final int? deducted;
  final int? pool;

  /// Phần tạm của chính người xem (null = không thuộc đội / không có quyền).
  final int? mine;

  /// Người xem giao / sửa KPI được (`kpi.manage`).
  final bool canManage;

  bool get assigned => planId != null;
}

/// Một mốc trong nháp: đạt [at] thì tổng thưởng đội [amount]; [ramp] = tăng
/// đều từ mốc trước.
typedef BoardTierDraft = ({double at, int amount, bool ramp});

/// Một loại hàng và số điểm mỗi cây (`counting.kinds[]`).
typedef BoardKind = ({String name, double points});

/// Lỗi thấy được trước khi gửi (API vẫn kiểm lại).
enum BoardDraftProblem {
  team('Chọn đội nhận.'),
  stage('Chọn giai đoạn tính KPI.'),
  target('Nhập mục tiêu lớn hơn 0.'),
  tiers('Mốc sau phải cao hơn mốc trước, thưởng không giảm.'),
  kinds('Mỗi loại hàng cần tên riêng và điểm từ 0.'),
  otherGoals('Đội này đã có chỉ tiêu tháng với mục tiêu khác — sửa ở KPI.');

  const BoardDraftProblem(this.text);
  final String text;
}

/// Nháp của mặt "Giao KPI".
@immutable
class BoardDraft {
  const BoardDraft({
    this.teamId = '',
    this.stageId = '',
    this.unit = BoardUnit.trees,
    this.kinds = const [],
    this.defaultPoints,
    this.target = 0,
    this.tiers = const [],
    this.splitMode = 'percent',
    this.workday = false,
    this.qc = 0,
    this.defect = 0,
    this.capPct = boardDefaultCapPct,
  });

  /// Nháp từ chỉ tiêu đội đang có (`plan` của `GET /kpi/plans/{id}` hoặc cấu
  /// hình của nó). Giai đoạn: cột của bảng này nằm trong
  /// `counting.section_ids`, không có thì [fallbackStage].
  factory BoardDraft.of(
    Map<String, dynamic> config, {
    String? teamId,
    required List<String> boardStageIds,
    required String fallbackStage,
  }) {
    final c = config['counting'] is Map ? _m(config['counting']) : null;
    final goal = _l(
      config['goals'],
    ).where((g) => g['metric'] == kpiCountingMetric).firstOrNull;
    final penalties = _m(config['penalties']);
    int amountOf(String kind) => _i(
      _l(
        penalties['rules'],
      ).where((r) => r['kind'] == kind).firstOrNull?['amount'],
    );
    final split = _m(config['split']);
    final sections = [
      for (final x in (c?['section_ids'] as List? ?? const [])) '$x',
    ];
    return BoardDraft(
      teamId: teamId ?? '',
      stageId:
          sections.where(boardStageIds.contains).firstOrNull ?? fallbackStage,
      unit: BoardUnit.of(c?['unit']),
      kinds: [
        for (final k in _l(c?['kinds']))
          (name: _s(k['name']) ?? '', points: _d(k['points'])),
      ],
      defaultPoints: c?['default_points'] == null
          ? null
          : _d(c!['default_points']),
      target: goal == null ? 0 : _d(goal['target']),
      tiers: [
        for (final t in _l(_m(config['reward'])['tiers']))
          (at: _d(t['at']), amount: _i(t['amount']), ramp: t['ramp'] == true),
      ],
      splitMode: _s(split['mode']) ?? 'percent',
      workday: split['workday'] == true,
      qc: amountOf('qc_error'),
      defect: amountOf('customer_defect'),
      capPct: penalties['cap_pct'] is num
          ? (penalties['cap_pct'] as num).toDouble()
          : boardDefaultCapPct,
    );
  }

  final String teamId;

  /// Giai đoạn (cột) của bảng này mà cây vào thì tính.
  final String stageId;
  final BoardUnit unit;
  final List<BoardKind> kinds;

  /// Điểm cho loại hàng không có trong [kinds] (null = 0).
  final double? defaultPoints;
  final double target;
  final List<BoardTierDraft> tiers;

  /// `percent` | `coefficient` | `squad`.
  final String splitMode;
  final bool workday;

  /// Trừ mỗi lỗi QC (₫); 0 = không trừ.
  final int qc;

  /// Trừ mỗi cây khách báo lỗi (₫); 0 = không trừ.
  final int defect;
  final double capPct;

  BoardDraft copyWith({
    String? teamId,
    String? stageId,
    BoardUnit? unit,
    List<BoardKind>? kinds,
    double? defaultPoints,
    bool clearDefaultPoints = false,
    double? target,
    List<BoardTierDraft>? tiers,
    String? splitMode,
    bool? workday,
    int? qc,
    int? defect,
    double? capPct,
  }) => BoardDraft(
    teamId: teamId ?? this.teamId,
    stageId: stageId ?? this.stageId,
    unit: unit ?? this.unit,
    kinds: kinds ?? this.kinds,
    defaultPoints: clearDefaultPoints
        ? null
        : defaultPoints ?? this.defaultPoints,
    target: target ?? this.target,
    tiers: tiers ?? this.tiers,
    splitMode: splitMode ?? this.splitMode,
    workday: workday ?? this.workday,
    qc: qc ?? this.qc,
    defect: defect ?? this.defect,
    capPct: capPct ?? this.capPct,
  );

  static List<BoardTierDraft> _sorted(List<BoardTierDraft> t) =>
      [...t]..sort((a, b) => a.at.compareTo(b.at));

  /// Lỗi trước khi gửi. [base] = cấu hình chỉ tiêu đội đang sửa, nếu có.
  List<BoardDraftProblem> problems([Map<String, dynamic>? base]) {
    final out = <BoardDraftProblem>[];
    if (teamId.isEmpty) out.add(BoardDraftProblem.team);
    if (stageId.isEmpty) out.add(BoardDraftProblem.stage);
    if (!(target > 0)) out.add(BoardDraftProblem.target);
    final t = _sorted(tiers);
    for (var i = 0; i < t.length; i++) {
      final bad =
          !(t[i].at > 0) ||
          t[i].amount < 0 ||
          (i > 0 && (t[i].at <= t[i - 1].at || t[i].amount < t[i - 1].amount));
      if (bad) {
        out.add(BoardDraftProblem.tiers);
        break;
      }
    }
    if (unit == BoardUnit.points) {
      final names = [for (final k in kinds) k.name.trim().toLowerCase()];
      final dup = names.toSet().length != names.length;
      if (dup ||
          names.any((n) => n.isEmpty) ||
          kinds.any((k) => !(k.points >= 0))) {
        out.add(BoardDraftProblem.kinds);
      }
    }
    final goals = _l(base?['goals']);
    if (goals.isNotEmpty &&
        !goals.any((g) => g['metric'] == kpiCountingMetric)) {
      out.add(BoardDraftProblem.otherGoals);
    }
    return out;
  }

  /// TRỌN cấu hình gửi `POST /kpi/plans` ([base] null) hoặc `PUT
  /// /kpi/plans/{id}`. Giữ nguyên phần mặt này không sửa: mục tiêu khác,
  /// người và tổ của chia thưởng, khoản phạt khác, cột đếm của bảng khác.
  Map<String, dynamic> configFor(
    Map<String, dynamic>? base, {
    required String projectId,
    required List<String> boardStageIds,
  }) {
    final next = <String, dynamic>{
      if (base != null)
        ...base
      else ...{
        'title': null,
        'goals': const <Object>[],
        'reward': {
          'enabled': false,
          'mode': 'tiers',
          'metric': kpiCountingMetric,
          'tiers': const <Object>[],
          'cap': null,
        },
        'penalties': {
          'rules': const <Object>[],
          'pct_on': false,
          'pct': const <Object>[],
          'cap_pct': boardDefaultCapPct.round(),
        },
        'split': null,
        'show': {'mine': true, 'rank_names': false},
      },
    };

    final goals = _l(next['goals']);
    next['goals'] = goals.any((g) => g['metric'] == kpiCountingMetric)
        ? [
            for (final g in goals)
              g['metric'] == kpiCountingMetric
                  ? {...g, 'target': _n(target)}
                  : g,
          ]
        : [
            {'metric': kpiCountingMetric, 'target': _n(target), 'weight': 100},
          ];

    final t = [
      for (final x in _sorted(tiers))
        {'at': _n(x.at), 'amount': x.amount, 'ramp': x.ramp},
    ];
    next['reward'] = {
      ..._m(next['reward']),
      'enabled': t.isNotEmpty,
      'mode': 'tiers',
      'metric': kpiCountingMetric,
      'tiers': t,
    };

    final penalties = _m(next['penalties']);
    final rules = _l(penalties['rules']);
    // Giữ tên / cách tính (`name`, `per` — API #327) của mục đang có, chỉ đổi
    // tiền: thiếu khoá là API về mặc định `per: error` (lượt ghi bị nuốt).
    Map<String, dynamic> keep(String kind, int amount) => {
      ...?rules.where((r) => r['kind'] == kind).firstOrNull,
      'kind': kind,
      'amount': amount,
    };
    next['penalties'] = {
      ...penalties,
      'rules': [
        for (final r in rules)
          if (r['kind'] != 'qc_error' && r['kind'] != 'customer_defect') r,
        if (qc > 0) keep('qc_error', qc),
        if (defect > 0) keep('customer_defect', defect),
      ],
      'cap_pct': _n(capPct),
    };

    final split =
        <String, dynamic>{
            'std_days': 26,
            'round': 1000,
            'squads': const <Object>[],
            'members': const <Object>[],
            ..._m(next['split']),
          }
          ..['mode'] = splitMode
          ..['workday'] = workday;
    // "Hệ số theo tổ" mà chưa có tổ nào → API báo sai; giữ % tới khi đặt tổ
    // ở trình sửa đầy đủ.
    if (split['mode'] == 'squad' && _l(split['squads']).isEmpty) {
      split['mode'] = 'percent';
    }
    next['split'] = split;

    final prev = next['counting'] is Map ? _m(next['counting']) : null;
    final prevSections = [
      for (final x in (prev?['section_ids'] as List? ?? const [])) '$x',
    ];
    final prevProjects = [
      for (final x in (prev?['project_ids'] as List? ?? const [])) '$x',
    ];
    next['counting'] = {
      'project_ids': {...prevProjects, projectId}.toList(),
      'section_ids': [
        for (final s in prevSections)
          if (!boardStageIds.contains(s)) s,
        stageId,
      ],
      'confirmers': prev?['confirmers'] ?? {...boardDefaultConfirmers},
      'unit': unit.name,
      'kinds': unit == BoardUnit.points
          ? [
              for (final k in kinds)
                {'name': k.name.trim(), 'points': _n(k.points)},
            ]
          : (prev?['kinds'] ?? const <Object>[]),
      'default_points': unit == BoardUnit.points
          ? (defaultPoints == null ? null : _n(defaultPoints!))
          : prev?['default_points'],
    };
    return next;
  }
}
