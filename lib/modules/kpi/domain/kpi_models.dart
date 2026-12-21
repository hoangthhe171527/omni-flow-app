import 'package:flutter/foundation.dart';

import 'kpi_config.dart';

// Mô hình KPI dùng chung, đọc an toàn: khoá thiếu / sai kiểu không làm vỡ màn.
// Hợp đồng ở omni-flow-api `modules/Kpi` — KpiOverviewService::my/overview,
// KpiPlanService::present/evidence/addAdjustment, KpiResultCalculator.

double _d(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

int _i(Object? v) => v is num ? v.round() : int.tryParse('${v ?? ''}') ?? 0;

int? _iOrNull(Object? v) =>
    v == null ? null : (v is num ? v.round() : int.tryParse('$v'));

double? _dOrNull(Object? v) =>
    v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));

String? _s(Object? v) {
  if (v == null) return null;
  final s = v is String ? v : '$v';
  return s.isEmpty ? null : s;
}

bool _b(Object? v) => v == true || v == 1 || v == '1' || v == 'true';

Map<String, dynamic> _m(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const <String, dynamic>{};

List<Map<String, dynamic>> _l(Object? v) => v is List
    ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
    : const [];

DateTime? _t(Object? v) {
  final s = _s(v);
  return s == null ? null : DateTime.tryParse(s);
}

/// Một chỉ số trong danh mục (`GET /kpi/metrics`).
@immutable
class KpiMetric {
  const KpiMetric({
    required this.key,
    required this.label,
    this.unit = 'count',
    this.direction = 'up',
    this.source,
  });

  factory KpiMetric.fromJson(Map<String, dynamic> j) => KpiMetric(
    key: _s(j['key']) ?? '',
    label: _s(j['label']) ?? _s(j['key']) ?? '',
    unit: _s(j['unit']) ?? 'count',
    direction: _s(j['direction']) ?? 'up',
    source: _s(j['source']),
  );

  final String key;
  final String label;

  /// `count` | `money` | `points` | `percent`.
  final String unit;

  /// `up` | `down` (giảm là tốt).
  final String direction;

  /// Ứng dụng sinh số (`crm`, `tasks`…; `KpiPlanSource`).
  final String? source;
}

/// Đối tượng của chỉ tiêu: một người (`person`, id = membership) hoặc đội.
@immutable
class KpiSubject {
  const KpiSubject({required this.type, required this.id, this.name = ''});

  factory KpiSubject.fromJson(Map<String, dynamic> j) => KpiSubject(
    type: _s(j['type']) ?? 'person',
    id: _s(j['id']) ?? '',
    name: _s(j['name']) ?? '',
  );

  final String type;
  final String id;
  final String name;

  bool get isTeam => type == 'team';
}

/// Một mục tiêu đã tính: giá trị đo được, chỉ tiêu, % hoàn thành.
@immutable
class KpiGoal {
  const KpiGoal({
    required this.metric,
    required this.target,
    required this.weight,
    required this.value,
    required this.pct,
  });

  factory KpiGoal.fromJson(Map<String, dynamic> j) => KpiGoal(
    metric: _s(j['metric']) ?? '',
    target: _d(j['target']),
    weight: _d(j['weight']),
    value: _d(j['value']),
    pct: _d(j['pct']),
  );

  final String metric;
  final double target;
  final double weight;
  final double value;

  /// % hoàn thành (có thể > 100).
  final double pct;
}

/// Mốc kế (`next` / `next_tier` của BonusMath::next): thêm [need] đơn vị để
/// tới mốc [at], thưởng tăng [gain].
@immutable
class KpiStep {
  const KpiStep({required this.at, required this.need, required this.gain});

  static KpiStep? fromJson(Object? v) {
    if (v is! Map) return null;
    final j = v.cast<String, dynamic>();
    return KpiStep(at: _d(j['at']), need: _d(j['need']), gain: _i(j['gain']));
  }

  final double at;
  final double need;
  final int gain;
}

/// Một mốc thưởng của cấu hình: đạt [at] thì TỔNG thưởng là [amount].
@immutable
class KpiTier {
  const KpiTier({required this.at, required this.amount});

  factory KpiTier.fromJson(Map<String, dynamic> j) =>
      KpiTier(at: _d(j['at']), amount: _i(j['amount']));

  final double at;
  final int amount;
}

/// Phần thưởng theo mốc của kỳ.
@immutable
class KpiReward {
  const KpiReward({
    this.enabled = false,
    this.mode = 'percent',
    this.metric,
    this.n = 0,
    this.grossN = 0,
    this.pointsDeducted = 0,
    this.goldBonus = 0,
    this.gross = 0,
    this.next,
    this.nextTier,
    this.tiers = const [],
  });

  /// [config] là `plan.reward` (có `metric`, `tiers{at,amount}`); [result]
  /// là `result.reward` (`n`, `gross`, `next`, `next_tier`). `/kpi/my` gộp hai
  /// thứ vào một khối — truyền cùng một map cho cả hai.
  factory KpiReward.fromJson(
    Map<String, dynamic> result, [
    Map<String, dynamic>? config,
  ]) {
    final c = config ?? result;
    return KpiReward(
      enabled: _b(result['enabled'] ?? c['enabled']),
      mode: _s(result['mode']) ?? _s(c['mode']) ?? 'percent',
      metric: _s(c['metric']),
      n: _d(result['n']),
      grossN: result['gross_n'] == null
          ? _d(result['n'])
          : _d(result['gross_n']),
      pointsDeducted: _d(result['points_deducted']),
      goldBonus: _i(result['gold_bonus']),
      gross: _i(result['gross']),
      next: KpiStep.fromJson(result['next']),
      nextTier: KpiStep.fromJson(result['next_tier']),
      tiers: [for (final t in _l(c['tiers'])) KpiTier.fromJson(t)]
        ..sort((a, b) => a.at.compareTo(b.at)),
    );
  }

  final bool enabled;

  /// `percent` (mốc trên % hoàn thành) | `tiers` (mốc trên một chỉ số).
  final String mode;

  /// Chỉ số của chế độ `tiers`.
  final String? metric;

  /// Giá trị đang so với mốc (% hoặc số của [metric]).
  final double n;
  final double grossN;
  final double pointsDeducted;
  final int goldBonus;
  final int gross;
  final KpiStep? next;
  final KpiStep? nextTier;
  final List<KpiTier> tiers;

  bool get byPercent => mode != 'tiers';

  /// Mốc cao nhất đã đạt.
  KpiTier? get reached {
    KpiTier? hit;
    for (final t in tiers) {
      if (n >= t.at) hit = t;
    }
    return hit;
  }
}

/// Phần của tôi trong một chỉ tiêu (`/kpi/my` → `mine`).
@immutable
class KpiMine {
  const KpiMine({
    required this.amount,
    this.expected = 0,
    this.weight = 1,
    this.workdays,
  });

  static KpiMine? fromJson(Object? v) {
    if (v is! Map) return null;
    final j = v.cast<String, dynamic>();
    return KpiMine(
      amount: _i(j['amount']),
      expected: _d(j['expected']),
      weight: _d(j['weight']),
      workdays: _dOrNull(j['workdays']),
    );
  }

  final int amount;
  final double expected;
  final double weight;
  final double? workdays;
}

/// Một chỉ tiêu có tôi (của tôi hoặc của đội tôi thuộc) — `/kpi/my`.
@immutable
class KpiItem {
  const KpiItem({
    required this.planId,
    required this.subject,
    required this.goals,
    required this.score,
    required this.reward,
    this.title,
    this.closed = false,
    this.closedAt,
    this.deducted = 0,
    this.pool = 0,
    this.mine,
    this.rank,
    this.commissionRule,
    this.scoreCap,
  });

  factory KpiItem.fromJson(Map<String, dynamic> j) {
    final reward = _m(j['reward']);
    return KpiItem(
      planId: _s(j['plan_id']) ?? '',
      subject: KpiSubject.fromJson(_m(j['subject'])),
      title: _s(j['title']),
      closed: _b(j['closed']),
      closedAt: _t(j['closed_at']),
      goals: [for (final g in _l(j['goals'])) KpiGoal.fromJson(g)],
      score: _d(j['score']),
      reward: KpiReward.fromJson(reward),
      deducted: _i(j['deducted']),
      pool: _i(j['pool']),
      mine: KpiMine.fromJson(j['mine']),
      rank: KpiRank.fromJson(j['rank']),
      commissionRule: j['commission_rule'] is Map
          ? _m(j['commission_rule'])
          : null,
      scoreCap: _dOrNull(j['score_cap']),
    );
  }

  /// Công thức hoa hồng đã lưu của chỉ tiêu cá nhân (`commission_rule`, API
  /// #316) — Quy trình bán hàng đọc để hiện "Quy định lương". Null = không có.
  final Map<String, dynamic>? commissionRule;

  /// Trần % mức đạt mỗi chỉ tiêu (`score_cap`); null = không trần.
  final double? scoreCap;

  final String planId;
  final KpiSubject subject;
  final String? title;
  final bool closed;

  /// Lúc chốt kỳ (`closed_at`); null khi chưa chốt hoặc API cũ.
  final DateTime? closedAt;
  final List<KpiGoal> goals;
  final double score;
  final KpiReward reward;
  final int deducted;
  final int pool;

  /// Null khi chỉ tiêu đội tắt `show.mine` hoặc tôi không có phần.
  final KpiMine? mine;

  /// Hạng của tôi trong đội; null với chỉ tiêu cá nhân, chỉ số đo theo đội
  /// (không biết ai làm), bản chốt cũ, hoặc API cũ → màn ẩn khối hạng.
  final KpiRank? rank;

  bool get isTeam => subject.isTeam;
}

/// Một đội tôi đang thuộc (`/kpi/my` → `teams`, đội chính đầu).
@immutable
class KpiTeamRef {
  const KpiTeamRef({required this.id, this.name = ''});

  factory KpiTeamRef.fromJson(Map<String, dynamic> j) =>
      KpiTeamRef(id: _s(j['id']) ?? '', name: _s(j['name']) ?? '');

  final String id;
  final String name;
}

/// `GET /kpi/my?period=`.
@immutable
class KpiMy {
  const KpiMy({
    required this.period,
    required this.items,
    this.teams = const [],
  });

  factory KpiMy.fromJson(Map<String, dynamic> j, String fallbackPeriod) =>
      KpiMy(
        period: _s(j['period']) ?? fallbackPeriod,
        items: [for (final i in _l(j['items'])) KpiItem.fromJson(i)],
        teams: [
          for (final t in _l(j['teams']))
            if (_s(t['id']) != null) KpiTeamRef.fromJson(t),
        ],
      );

  final String period;
  final List<KpiItem> items;

  /// MỌI đội tôi đang thuộc, kể cả đội chưa giao chỉ tiêu kỳ này. Rỗng với
  /// API cũ.
  final List<KpiTeamRef> teams;

  /// Chỉ tiêu dẫn đầu màn: chỉ tiêu cá nhân trước, không có thì đội đầu tiên.
  KpiItem? get primary {
    for (final i in items) {
      if (!i.isTeam) return i;
    }
    return items.isEmpty ? null : items.first;
  }

  /// Chỉ tiêu đội (trừ chỉ tiêu dẫn đầu).
  List<KpiItem> get teamItems => [
    for (final i in items)
      if (i.isTeam && !identical(i, primary)) i,
  ];

  /// Cả kỳ đã chốt (mọi chỉ tiêu có tôi đều đã chốt).
  bool get closed => items.isNotEmpty && items.every((i) => i.closed);

  /// Lúc chốt muộn nhất của kỳ (khi cả kỳ đã chốt); null nếu chưa chốt hoặc
  /// API không trả `closed_at`.
  DateTime? get closedAt {
    if (!closed) return null;
    DateTime? last;
    for (final i in items) {
      final at = i.closedAt;
      if (at != null && (last == null || at.isAfter(last))) last = at;
    }
    return last;
  }
}

/// Một dòng của bảng kỳ (`GET /kpi/overview`).
@immutable
class KpiOverviewRow {
  const KpiOverviewRow({
    required this.planId,
    required this.subject,
    required this.score,
    this.goals = const [],
    this.reward = 0,
    this.deducted = 0,
    this.pool = 0,
    this.closed = false,
    this.closedAt,
    this.source,
    this.rewardRule,
    this.splitMode,
    this.templateId,
    this.commissionRule,
    this.scoreCap,
  });

  factory KpiOverviewRow.fromJson(Map<String, dynamic> j) => KpiOverviewRow(
    planId: _s(j['plan_id']) ?? '',
    subject: KpiSubject.fromJson(_m(j['subject'])),
    score: _d(j['score']),
    goals: [for (final g in _l(j['goals'])) KpiGoal.fromJson(g)],
    reward: _i(j['reward']),
    deducted: _i(j['deducted']),
    pool: _i(j['pool']),
    closed: _b(j['closed']),
    closedAt: _t(j['closed_at']),
    source: _s(j['source']),
    rewardRule: KpiRewardCfg.fromJson(j['reward_rule']),
    splitMode: _s(j['split_mode']),
    templateId: _s(j['template_id']),
    commissionRule: j['commission_rule'] is Map
        ? _m(j['commission_rule'])
        : null,
    scoreCap: _dOrNull(j['score_cap']),
  );

  /// Như [KpiItem.commissionRule].
  final Map<String, dynamic>? commissionRule;
  final double? scoreCap;

  /// Nguồn của mục tiêu (`crm` / `tasks` / … / `mixed`, API #310) — màn cài
  /// đặt của mỗi ứng dụng lọc phần của mình. API cũ: `null`.
  final String? source;

  /// Cấu hình thưởng đang lưu (API #310).
  final KpiRewardCfg? rewardRule;

  /// Kiểu chia của chỉ tiêu đội (`percent` / `coefficient` / `squad`).
  final String? splitMode;

  /// Mẫu đã giao chỉ tiêu này (K5b).
  final String? templateId;

  final String planId;
  final KpiSubject subject;
  final double score;
  final List<KpiGoal> goals;
  final int reward;
  final int deducted;
  final int pool;
  final bool closed;
  final DateTime? closedAt;
}

@immutable
class KpiOverview {
  const KpiOverview({required this.period, required this.rows});

  factory KpiOverview.fromJson(Map<String, dynamic> j, String fallback) =>
      KpiOverview(
        period: _s(j['period']) ?? fallback,
        rows: [for (final r in _l(j['rows'])) KpiOverviewRow.fromJson(r)],
      );

  final String period;
  final List<KpiOverviewRow> rows;

  List<KpiOverviewRow> get teams => [
    for (final r in rows)
      if (r.subject.isTeam) r,
  ];

  KpiOverviewRow? teamRow(String teamId) {
    for (final r in rows) {
      if (r.subject.isTeam && r.subject.id == teamId) return r;
    }
    return null;
  }
}

/// Phần của một người trong quỹ đội (`result.payouts`).
@immutable
class KpiPayout {
  const KpiPayout({
    required this.membershipId,
    required this.amount,
    this.name = '',
    this.weight = 0,
    this.factor = 1,
    this.workdays,
  });

  factory KpiPayout.fromJson(Map<String, dynamic> j) => KpiPayout(
    membershipId: _s(j['membership_id']) ?? '',
    amount: _i(j['amount']),
    name: _s(j['name']) ?? '',
    weight: _d(j['weight']),
    factor: _d(j['factor'] ?? 1),
    workdays: _dOrNull(j['workdays']),
  );

  final String membershipId;
  final int amount;
  final String name;

  /// Trọng số gốc: % (chia theo %) hoặc hệ số người.
  final double weight;

  /// Hệ số tổ (chia theo tổ).
  final double factor;
  final double? workdays;
}

/// Một lần thưởng / phạt (`kpi_adjustments`).
@immutable
class KpiAdjustment {
  const KpiAdjustment({
    required this.id,
    required this.planId,
    required this.kind,
    this.amount,
    this.points,
    this.note,
    this.occurredAt,
    this.refType,
    this.refId,
    this.refLabel,
    this.routedFrom,
  });

  factory KpiAdjustment.fromJson(Map<String, dynamic> j) => KpiAdjustment(
    id: _s(j['id']) ?? '',
    planId: _s(j['plan_id']) ?? '',
    kind: _s(j['kind']) ?? 'penalty',
    amount: _iOrNull(j['amount']),
    points: j['points'] is num ? (j['points'] as num).toDouble() : null,
    note: _s(j['note']),
    occurredAt: _t(j['occurred_at']),
    refType: _s(j['ref_type']),
    refId: _s(j['ref_id']),
    refLabel: _s(j['ref_label']),
    routedFrom: _s(j['routed_from']),
  );

  final String id;
  final String planId;

  /// `bonus` | `penalty` | loại lỗi (`customer_defect`, `rework`, `late`…).
  final String kind;

  /// Null = theo danh mục phạt của chỉ tiêu.
  final int? amount;
  final double? points;
  final String? note;
  final DateTime? occurredAt;
  final String? refType;
  final String? refId;
  final String? refLabel;
  final String? routedFrom;

  bool get isBonus => kind == 'bonus';
}

/// Một mục trừ của danh mục (`plan.penalties.rules`): loại có sẵn hoặc mã tự
/// đặt `c_…` có [name]; [per] = `error` | `tree` | `time` | `pct` (API #327).
@immutable
class KpiPenaltyRule {
  const KpiPenaltyRule({
    required this.kind,
    required this.amount,
    this.name,
    this.per = 'error',
  });

  factory KpiPenaltyRule.fromJson(Map<String, dynamic> j) => KpiPenaltyRule(
    kind: _s(j['kind']) ?? '',
    amount: _i(j['amount']),
    name: _s(j['name']),
    per: _s(j['per']) ?? 'error',
  );

  final String kind;

  /// Tiền mỗi lần, hoặc % thưởng đội khi [per] là `pct`.
  final int amount;
  final String? name;
  final String per;
}

/// `GET /kpi/plans/{id}` — chỉ tiêu + kết quả + thưởng/phạt + người của đội.
@immutable
class KpiPlanDetail {
  const KpiPlanDetail({
    required this.id,
    required this.period,
    required this.subject,
    required this.goals,
    required this.score,
    required this.reward,
    this.title,
    this.closedAt,
    this.closed = false,
    this.deducted = 0,
    this.pointsDeducted = 0,
    this.bonus = 0,
    this.pool = 0,
    this.payouts = const [],
    this.adjustments = const [],
    this.rules = const [],
    this.memberIds = const [],
    this.splitMode,
    this.splitWorkday = false,
    this.stdDays = 26,
  });

  factory KpiPlanDetail.fromJson(Map<String, dynamic> j) {
    final plan = _m(j['plan']);
    final result = _m(j['result']);
    final closed = j['closed'];
    final split = _m(plan['split']);
    final subject = _m(plan['subject']);
    return KpiPlanDetail(
      id: _s(plan['id']) ?? '',
      period: _s(plan['period']) ?? '',
      subject: KpiSubject(
        type: _s(subject['type']) ?? 'person',
        id: _s(subject['id']) ?? '',
        name: _s(plan['subject_name']) ?? '',
      ),
      title: _s(plan['title']),
      closed: closed is Map,
      closedAt: closed is Map ? _t(closed['closed_at']) : null,
      goals: [for (final g in _l(result['goals'])) KpiGoal.fromJson(g)],
      score: _d(result['score']),
      reward: KpiReward.fromJson(_m(result['reward']), _m(plan['reward'])),
      deducted: _i(_m(result['deductions'])['deducted']),
      pointsDeducted: _d(_m(result['deductions'])['points_deducted']),
      bonus: _i(result['bonus']),
      pool: _i(result['pool']),
      payouts: [for (final p in _l(result['payouts'])) KpiPayout.fromJson(p)],
      adjustments: [
        for (final a in _l(j['adjustments'])) KpiAdjustment.fromJson(a),
      ],
      rules: [
        for (final r in _l(_m(plan['penalties'])['rules']))
          KpiPenaltyRule.fromJson(r),
      ],
      memberIds: [for (final m in _l(j['members'])) ?_s(m['membership_id'])],
      splitMode: _s(split['mode']),
      splitWorkday: _b(split['workday']),
      stdDays: split['std_days'] == null ? 26 : _d(split['std_days']),
    );
  }

  final String id;
  final String period;
  final KpiSubject subject;
  final String? title;
  final bool closed;
  final DateTime? closedAt;
  final List<KpiGoal> goals;
  final double score;
  final KpiReward reward;
  final int deducted;
  final double pointsDeducted;
  final int bonus;
  final int pool;
  final List<KpiPayout> payouts;
  final List<KpiAdjustment> adjustments;
  final List<KpiPenaltyRule> rules;

  /// Membership của người trong đội (chỉ tiêu đội).
  final List<String> memberIds;

  int get memberCount => memberIds.length;

  /// `percent` | `coefficient` | `squad` (chỉ đội).
  final String? splitMode;
  final bool splitWorkday;
  final double stdDays;

  /// Tiền mỗi lần của loại lỗi [kind] theo danh mục (0 = chưa đặt, hoặc mục
  /// trừ theo % thưởng đội — số tiền do API tính).
  int ruleAmount(String kind) {
    for (final r in rules) {
      if (r.kind == kind) return r.per == 'pct' ? 0 : r.amount;
    }
    return 0;
  }

  /// Tên hiện của loại lỗi [kind]: tên mục tự đặt, không thì nhãn có sẵn.
  String? ruleName(String kind) {
    for (final r in rules) {
      if (r.kind == kind && (r.name ?? '').trim().isNotEmpty) return r.name;
    }
    return null;
  }

  /// Mục tự đặt ghi theo lần được (không gồm mục % thưởng đội).
  List<KpiPenaltyRule> get customRules => [
    for (final r in rules)
      if (r.kind.startsWith('c_') && r.per != 'pct') r,
  ];

  /// Mục tiêu dẫn đầu: chỉ số của mốc thưởng (chế độ `tiers`), không thì
  /// mục tiêu đầu.
  KpiGoal? get lead {
    if (!reward.byPercent) {
      for (final g in goals) {
        if (g.metric == reward.metric) return g;
      }
    }
    return goals.isEmpty ? null : goals.first;
  }

  KpiGoal? goal(String metric) {
    for (final g in goals) {
      if (g.metric == metric) return g;
    }
    return null;
  }
}

/// Một dòng bằng chứng (`/kpi/plans/{id}/entries` → `items`).
@immutable
class KpiRef {
  const KpiRef({
    required this.entryId,
    required this.metric,
    required this.value,
    this.type,
    this.id,
    this.kind = 'record',
    this.label,
    this.occurredAt,
  });

  factory KpiRef.fromJson(Map<String, dynamic> j) => KpiRef(
    entryId: _s(j['entry_id']) ?? '',
    metric: _s(j['metric']) ?? '',
    type: _s(j['type']),
    id: _s(j['id']),
    kind: _s(j['kind']) ?? 'record',
    value: _d(j['value']),
    label: _s(j['label']),
    occurredAt: _t(j['occurred_at']),
  );

  final String entryId;
  final String metric;

  /// Loại nguồn (`task`, `order`, `payment`…) và id của nguồn.
  final String? type;
  final String? id;

  /// `record` (dòng gốc) | `reversal` (dòng đảo, giá trị âm).
  final String kind;
  final double value;
  final String? label;
  final DateTime? occurredAt;

  bool get isReversal => kind == 'reversal' || value < 0;
}

@immutable
class KpiEvidence {
  const KpiEvidence({
    required this.planId,
    required this.items,
    this.closed = false,
  });

  factory KpiEvidence.fromJson(Map<String, dynamic> j) => KpiEvidence(
    planId: _s(j['plan_id']) ?? '',
    closed: _b(j['closed']),
    items: [for (final i in _l(j['items'])) KpiRef.fromJson(i)],
  );

  final String planId;
  final bool closed;
  final List<KpiRef> items;
}

/// Kết quả ghi thưởng / phạt: kỳ đã chốt thì API chuyển sang kỳ đang mở —
/// hoàn tác phải gọi đúng [planId] trả về, không phải chỉ tiêu đã mở sheet.
@immutable
class KpiAdjustResult {
  const KpiAdjustResult({
    required this.adjustment,
    required this.planId,
    required this.period,
    this.routedFrom,
  });

  factory KpiAdjustResult.fromJson(Map<String, dynamic> j) {
    final a = KpiAdjustment.fromJson(_m(j['adjustment']));
    return KpiAdjustResult(
      adjustment: a,
      planId: _s(j['plan_id']) ?? a.planId,
      period: _s(j['period']) ?? '',
      routedFrom: _s(j['routed_from']),
    );
  }

  final KpiAdjustment adjustment;
  final String planId;
  final String period;
  final String? routedFrom;
}

/// Một người trong bảng hạng của đội (`rank.board`). Tên người khác chỉ có
/// khi chỉ tiêu bật `show.rank_names` (K0 §8: mặc định ẩn).
@immutable
class KpiRankRow {
  const KpiRankRow({
    required this.position,
    required this.score,
    required this.me,
    this.name,
  });

  factory KpiRankRow.fromJson(Map<String, dynamic> j) => KpiRankRow(
    position: _i(j['position']),
    score: _d(j['score']),
    me: _b(j['me']),
    name: _s(j['name']),
  );

  /// Hạng kiểu thi đấu: bằng điểm thì cùng hạng (1, 1, 3).
  final int position;

  /// % phần góp có trọng số.
  final double score;
  final bool me;
  final String? name;
}

/// Hạng của tôi trong chỉ tiêu đội (`/kpi/my` → `rank`).
@immutable
class KpiRank {
  const KpiRank({required this.size, required this.board, this.position});

  /// Null khi `rank` null / sai kiểu / bảng rỗng — màn ẩn khối hạng.
  static KpiRank? fromJson(Object? v) {
    if (v is! Map) return null;
    final j = v.cast<String, dynamic>();
    final board = [for (final r in _l(j['board'])) KpiRankRow.fromJson(r)];
    if (board.isEmpty) return null;
    final size = _i(j['size']);
    return KpiRank(
      position: _iOrNull(j['position']),
      size: size > 0 ? size : board.length,
      board: board,
    );
  }

  /// Hạng của tôi; null khi tôi không có phần góp.
  final int? position;
  final int size;
  final List<KpiRankRow> board;
}
