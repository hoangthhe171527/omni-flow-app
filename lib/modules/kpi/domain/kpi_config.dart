import 'package:flutter/foundation.dart';

import 'kpi_models.dart';

/// Cấu hình KPI dùng cho màn cài đặt của từng ứng dụng (tách hoa hồng/KPI/phụ
/// cấp, artifact duyệt 10/12/2026; API #310). Bản port 1:1 của web
/// `kpi/domain/commission.ts`, `crm/.../sales-rows.ts`, `kpi/domain/
/// workshop-rows.ts` — không thêm dữ liệu mới: nhóm hoa hồng là mẫu KPI tên
/// `Hoa hồng · <tên>`, hoa hồng "x% tối đa C" là một mốc tăng dần.
///
/// Sửa chỉ tiêu luôn gửi lại NGUYÊN cấu hình đang lưu (bản JSON gốc), chỉ thay
/// khoá cần đổi — khoá app chưa biết (`counting`, khoá API mới) không mất.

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

/// Trần của API (`PlanShape::MONEY_MAX` / `VALUE_MAX`).
const kpiMoneyMax = 100000000000;
const kpiValueMax = 10000000000000;

/// Một mốc của thang thưởng: đạt [at] thì tổng thưởng [amount]; [ramp] = tăng
/// đều từ mốc trước.
@immutable
class KpiTierCfg {
  const KpiTierCfg({required this.at, required this.amount, this.ramp = false});

  factory KpiTierCfg.fromJson(Map<String, dynamic> j) => KpiTierCfg(
    at: _d(j['at']),
    amount: _i(j['amount']),
    ramp: j['ramp'] == true,
  );

  final double at;
  final int amount;
  final bool ramp;

  Map<String, dynamic> toJson() => {
    'at': _n(at),
    'amount': amount,
    'ramp': ramp,
  };

  @override
  bool operator ==(Object other) =>
      other is KpiTierCfg &&
      other.at == at &&
      other.amount == amount &&
      other.ramp == ramp;

  @override
  int get hashCode => Object.hash(at, amount, ramp);
}

/// Cấu hình thưởng đang lưu (`reward` của chỉ tiêu / mẫu, `reward_rule` của
/// bảng kỳ).
@immutable
class KpiRewardCfg {
  const KpiRewardCfg({
    this.enabled = false,
    this.mode = 'tiers',
    this.metric,
    this.tiers = const [],
    this.cap,
  });

  static KpiRewardCfg? fromJson(Object? v) {
    if (v is! Map) return null;
    final j = v.cast<String, dynamic>();
    return KpiRewardCfg(
      enabled: j['enabled'] == true,
      mode: _s(j['mode']) ?? 'tiers',
      metric: _s(j['metric']),
      tiers: [for (final t in _l(j['tiers'])) KpiTierCfg.fromJson(t)],
      cap: j['cap'] == null ? null : _i(j['cap']),
    );
  }

  final bool enabled;
  final String mode;
  final String? metric;
  final List<KpiTierCfg> tiers;
  final int? cap;

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'mode': mode,
    'metric': metric,
    'tiers': [for (final t in tiers) t.toJson()],
    'cap': cap,
  };
}

// ── Hoa hồng ─────────────────────────────────────────────────────────────────

/// Quy tắc hoa hồng: không có · x% của chỉ số (tối đa C) · theo mức đạt.
@immutable
sealed class CommissionRule {
  const CommissionRule();
}

final class CommissionNone extends CommissionRule {
  const CommissionNone();

  @override
  bool operator ==(Object other) => other is CommissionNone;

  @override
  int get hashCode => 0;
}

final class CommissionRate extends CommissionRule {
  const CommissionRate({required this.metric, required this.ratePct, this.cap});

  final String metric;
  final double ratePct;

  /// Tối đa mỗi người; `null` = không giới hạn.
  final int? cap;

  @override
  bool operator ==(Object other) =>
      other is CommissionRate &&
      other.metric == metric &&
      other.ratePct == ratePct &&
      other.cap == cap;

  @override
  int get hashCode => Object.hash(metric, ratePct, cap);
}

final class CommissionTiers extends CommissionRule {
  const CommissionTiers({required this.metric, required this.tiers});

  final String metric;
  final List<KpiTierCfg> tiers;

  @override
  bool operator ==(Object other) =>
      other is CommissionTiers &&
      other.metric == metric &&
      listEquals(other.tiers, tiers);

  @override
  int get hashCode => Object.hash(metric, Object.hashAll(tiers));
}

double _round4(double n) => (n * 10000).roundToDouble() / 10000;

/// Mốc "không giới hạn" của một tỉ lệ (để nhận ra lại khi đọc).
double uncappedAt(double ratePct) {
  final v = (kpiMoneyMax * 100 / ratePct).floorToDouble();
  return v < kpiValueMax ? v : kpiValueMax.toDouble();
}

KpiRewardCfg rewardOfCommission(CommissionRule rule) => switch (rule) {
  CommissionNone() => const KpiRewardCfg(),
  CommissionTiers(:final metric, :final tiers) => KpiRewardCfg(
    enabled: true,
    metric: metric,
    tiers: tiers,
  ),
  CommissionRate(:final metric, :final ratePct, :final cap) => () {
    final at = cap == null ? uncappedAt(ratePct) : _round4(cap * 100 / ratePct);
    final amount = cap ?? (at * ratePct / 100).round();
    return KpiRewardCfg(
      enabled: true,
      metric: metric,
      tiers: [KpiTierCfg(at: at, amount: amount, ramp: true)],
    );
  }(),
};

/// Đọc lại quy tắc từ cấu hình thưởng đang lưu.
CommissionRule commissionOfReward(KpiRewardCfg? r) {
  if (r == null || !r.enabled || r.mode != 'tiers' || r.metric == null) {
    return const CommissionNone();
  }
  final one = r.tiers.length == 1 ? r.tiers.first : null;
  if (one != null && one.ramp && one.at > 0 && one.amount > 0) {
    final rate = _round4(one.amount * 100 / one.at);
    return CommissionRate(
      metric: r.metric!,
      ratePct: rate,
      cap: one.at >= uncappedAt(rate) ? null : one.amount,
    );
  }
  return CommissionTiers(metric: r.metric!, tiers: r.tiers);
}

/// Hoa hồng tạm tính cho một giá trị (xem trước; số thật do API tính).
int commissionFor(CommissionRule rule, double value) {
  if (value <= 0) return 0;
  switch (rule) {
    case CommissionNone():
      return 0;
    case CommissionRate(:final ratePct, :final cap):
      final raw = (value * ratePct / 100).round();
      return cap == null || raw < cap ? raw : cap;
    case CommissionTiers(:final tiers):
      var prevAt = 0.0;
      var prevAmount = 0;
      var got = 0;
      for (final t in tiers) {
        if (value >= t.at) {
          got = t.amount;
        } else if (t.ramp && value > prevAt) {
          got =
              (prevAmount +
                      (t.amount - prevAmount) *
                          (value - prevAt) /
                          (t.at - prevAt))
                  .round();
          break;
        } else {
          break;
        }
        prevAt = t.at;
        prevAmount = t.amount;
      }
      return got;
  }
}

// ── Mẫu, cấu hình chỉ tiêu ───────────────────────────────────────────────────

/// Mẫu KPI (`/kpi/templates`). [raw] giữ nguyên để gửi lại khi sửa.
@immutable
class KpiTemplate {
  const KpiTemplate({
    required this.id,
    required this.name,
    required this.subjectType,
    required this.version,
    this.autoNext = false,
    this.reward,
    this.goals = const [],
    this.raw = const {},
  });

  factory KpiTemplate.fromJson(Map<String, dynamic> j) => KpiTemplate(
    id: _s(j['id']) ?? '',
    name: _s(j['name']) ?? '',
    subjectType: _s(j['subject_type']) == 'team' ? 'team' : 'person',
    version: _i(j['version']),
    autoNext: j['auto_next'] == true,
    reward: KpiRewardCfg.fromJson(j['reward']),
    goals: _l(j['goals']),
    raw: j,
  );

  final String id;
  final String name;
  final String subjectType;
  final int version;
  final bool autoNext;
  final KpiRewardCfg? reward;
  final List<Map<String, dynamic>> goals;
  final Map<String, dynamic> raw;
}

/// Khoá cấu hình gửi khi sửa chỉ tiêu / mẫu (`PlanShape::CONFIG_KEYS`).
const kpiConfigKeys = [
  'title',
  'goals',
  'reward',
  'penalties',
  'split',
  'show',
  'counting',
];

/// Cấu hình đang lưu của chỉ tiêu (khoá `plan` của `GET /kpi/plans/{id}`):
/// đúng các khoá cấu hình, giữ nguyên giá trị; `counting` chỉ khi có.
Map<String, dynamic> kpiConfigOf(Map<String, dynamic> plan) => {
  for (final k in kpiConfigKeys)
    if (plan.containsKey(k)) k: plan[k],
};

/// Thân tạo mẫu mới (web `newTemplateInput`).
Map<String, dynamic> newTemplateInput({
  required String name,
  required String subjectType,
  required List<Map<String, dynamic>> goals,
  required bool autoNext,
}) => {
  'name': name,
  'subject_type': subjectType,
  'auto_next': autoNext,
  'title': null,
  'goals': goals,
  'reward': const KpiRewardCfg().toJson()
    ..['metric'] = goals.isEmpty ? null : goals.first['metric'],
  'penalties': {
    'rules': const <Object>[],
    'pct_on': false,
    'pct': const <Object>[],
    'cap_pct': 30,
  },
  'split': null,
  'show': {'mine': true, 'rank_names': false},
};

/// Chỉ tiêu đang lưu (`GET /kpi/plans/{id}`) để sửa: cấu hình (`plan`) +
/// ngữ cảnh của đội để xem trước phần chia (người, ngày công, quỹ).
@immutable
class KpiPlanConfig {
  const KpiPlanConfig({
    required this.id,
    required this.version,
    required this.config,
    this.subject,
    this.period = '',
    this.closed = false,
    this.members = const [],
    this.workdays = const {},
    this.gross = 0,
    this.deducted = 0,
    this.bonus = 0,
    this.pool = 0,
  });

  factory KpiPlanConfig.fromJson(Map<String, dynamic> j) {
    final plan = _m(j['plan']);
    final subject = _m(plan['subject']);
    final result = _m(j['result']);
    // Ngày công đang dùng: bảng chia của API (tay > chấm công > công chuẩn),
    // không có thì số nhập tay; người thiếu = đủ công chuẩn.
    final days = <String, double>{
      for (final w in _l(plan['workdays']))
        ?_s(w['membership_id']): _d(w['days']),
      for (final p in _l(result['payouts']))
        if (p['workdays'] is num) ?_s(p['membership_id']): _d(p['workdays']),
    };
    return KpiPlanConfig(
      id: _s(plan['id']) ?? '',
      version: _i(plan['version']),
      config: kpiConfigOf(plan),
      subject: KpiSubject(
        type: _s(subject['type']) ?? 'person',
        id: _s(subject['id']) ?? '',
        name: _s(plan['subject_name']) ?? '',
      ),
      period: _s(plan['period']) ?? '',
      closed: j['closed'] is Map,
      members: [
        for (final m in _l(j['members']))
          (id: _s(m['membership_id']) ?? '', name: _s(m['name']) ?? ''),
      ],
      workdays: days,
      gross: _i(_m(result['reward'])['gross']),
      deducted: _i(_m(result['deductions'])['deducted']),
      bonus: _i(result['bonus']),
      pool: _i(result['pool']),
    );
  }

  final String id;
  final int version;
  final Map<String, dynamic> config;
  final KpiSubject? subject;
  final String period;
  final bool closed;

  /// Người của đội (mã thành viên, tên).
  final List<({String id, String name})> members;

  /// Mã thành viên → ngày công đang dùng.
  final Map<String, double> workdays;
  final int gross;
  final int deducted;
  final int bonus;
  final int pool;

  KpiRewardCfg get reward =>
      KpiRewardCfg.fromJson(config['reward']) ?? const KpiRewardCfg();

  /// Bản cấu hình đổi [reward] — khoá còn lại giữ nguyên.
  Map<String, dynamic> copyWith({KpiRewardCfg? reward}) => {
    ...config,
    if (reward != null) 'reward': reward.toJson(),
  };
}

/// Kết quả áp mẫu: chỉ tiêu theo người / đội đã tạo hoặc đè thưởng.
@immutable
class KpiApplyResult {
  const KpiApplyResult({this.planOf = const {}, this.skipped = 0});

  factory KpiApplyResult.fromJson(Map<String, dynamic> j) => KpiApplyResult(
    planOf: {
      for (final x in [..._l(j['created']), ..._l(j['updated'])])
        ?_s(_m(x['subject'])['id']): ?_s(x['id']),
    },
    skipped: _l(j['skipped']).length,
  );

  /// Mã đối tượng → mã chỉ tiêu.
  final Map<String, String> planOf;
  final int skipped;
}

// ── Bán hàng › Chỉ tiêu & hoa hồng ──────────────────────────────────────────

const commissionPrefix = 'Hoa hồng · ';
const salesSource = 'crm';
const workshopSource = 'tasks';

/// Chỉ số tính hoa hồng (lợi nhuận chỉ khi API có `crm.kpi_profit`).
const salesMetrics = {
  'sales.profit': 'Lợi nhuận',
  'sales.revenue': 'Doanh thu',
};

bool isCommissionTemplate(KpiTemplate t) =>
    t.subjectType == 'person' && t.name.startsWith(commissionPrefix);

String groupNameOf(KpiTemplate t) => t.name.substring(commissionPrefix.length);

@immutable
class SalesMember {
  const SalesMember(this.row, this.rule, {required this.own});

  final KpiOverviewRow row;
  final CommissionRule rule;

  /// Mức riêng: khác quy tắc của nhóm.
  final bool own;
}

@immutable
sealed class SalesEntry {
  const SalesEntry();

  String get key;
  List<KpiOverviewRow> get rows;
}

final class SalesGroup extends SalesEntry {
  const SalesGroup(this.template, this.rule, this.members);

  final KpiTemplate template;
  final CommissionRule rule;
  final List<SalesMember> members;

  @override
  String get key => 'g:${template.id}';

  @override
  List<KpiOverviewRow> get rows => [for (final m in members) m.row];
}

final class SalesPerson extends SalesEntry {
  const SalesPerson(this.row, this.rule);

  final KpiOverviewRow row;
  final CommissionRule rule;

  @override
  String get key => 'p:${row.planId}';

  @override
  List<KpiOverviewRow> get rows => [row];
}

final class SalesTeam extends SalesEntry {
  const SalesTeam(this.row);

  final KpiOverviewRow row;

  @override
  String get key => 't:${row.planId}';

  @override
  List<KpiOverviewRow> get rows => [row];
}

/// Gom chỉ tiêu nguồn `crm` của tháng thành nhóm (mẫu hoa hồng) và người lẻ.
List<SalesEntry> salesEntries(
  List<KpiOverviewRow> rows,
  List<KpiTemplate> templates,
) {
  final sales = rows.where((r) => r.source == salesSource).toList();
  final used = <String>{};
  final out = <SalesEntry>[];
  for (final tpl in templates.where(isCommissionTemplate)) {
    final rule = commissionOfReward(tpl.reward);
    final members = [
      for (final r in sales)
        if (r.subject.type == 'person' && r.templateId == tpl.id)
          () {
            final mine = commissionOfReward(r.rewardRule);
            return SalesMember(r, mine, own: mine != rule);
          }(),
    ];
    if (members.isEmpty) continue;
    used.addAll(members.map((m) => m.row.planId));
    out.add(SalesGroup(tpl, rule, members));
  }
  for (final r in sales) {
    if (used.contains(r.planId)) continue;
    out.add(
      r.subject.type == 'team'
          ? SalesTeam(r)
          : SalesPerson(r, commissionOfReward(r.rewardRule)),
    );
  }
  return out;
}

/// Tổng chỉ tiêu theo chỉ số của các dòng (nhóm: cộng từng người).
List<(String, double)> targetTotals(List<KpiOverviewRow> rows) {
  final sum = <String, double>{};
  for (final r in rows) {
    for (final g in r.goals) {
      sum[g.metric] = (sum[g.metric] ?? 0) + g.target;
    }
  }
  return [for (final e in sum.entries) (e.key, e.value)];
}

/// Mức đạt chung (trung bình điểm) của các dòng.
double avgScore(List<KpiOverviewRow> rows) => rows.isEmpty
    ? 0
    : rows.fold<double>(0, (s, r) => s + r.score) / rows.length;

/// Công việc › KPI đội thợ: chỉ tiêu có mục tiêu nguồn `tasks`; đội trước.
List<KpiOverviewRow> workshopRows(List<KpiOverviewRow> rows) =>
    rows.where((r) => r.source == workshopSource).toList()..sort(
      (a, b) => a.subject.type == b.subject.type
          ? a.subject.name.compareTo(b.subject.name)
          : a.subject.type == 'team'
          ? -1
          : 1,
    );

/// Kiểu chia thưởng trong nhóm (`split.mode`).
const splitModeLabels = {
  'percent': 'Tỉ lệ tự đặt',
  'coefficient': 'Hệ số × ngày công',
  'squad': 'Theo tổ',
};

/// Nhãn ngắn cho ô chọn kiểu chia ở khổ 390 (như web `rules.split.modes`).
const splitModeShort = {
  'percent': '% cố định',
  'coefficient': 'Hệ số',
  'squad': 'Theo tổ',
};

// ── Chỉ tiêu tháng của Bán hàng (`/crm/kpi-targets`) ─────────────────────────

/// Chỉ tiêu CRM của một người trong một tháng. `null` = chưa giao.
@immutable
class CrmTarget {
  const CrmTarget(this.raw);

  final Map<String, dynamic> raw;

  String get userId => _s(raw['owner_user_id']) ?? '';
  String get period => _s(raw['period_month']) ?? '';
  num? operator [](String k) => raw[k] is num ? raw[k] as num : null;
}

/// Hai ô chỉ tiêu (khách mới / cũ); không tách thì chỉ [n].
typedef TargetPair = ({int? n, int? o});

/// Dòng ghi chỉ tiêu CRM: chỉ đổi Doanh thu / Lợi nhuận, giữ Liên hệ / Báo
/// giá đang có; ô để trống = giữ số đang có (web `itemOf`).
Map<String, dynamic> crmTargetItem({
  required String userId,
  required CrmTarget? current,
  required bool split,
  required TargetPair revenue,
  required TargetPair profit,
  required bool withProfit,
}) {
  (num?, num?) pair(TargetPair v, String key) {
    final n = v.n;
    final o = split ? v.o : null;
    if (n == null && o == null) {
      return (current?['${key}_new'], current?['${key}_old']);
    }
    return (n, o);
  }

  final (rn, ro) = pair(revenue, 'target_revenue');
  return {
    'owner_user_id': userId,
    'target_contacted_new': current?['target_contacted_new'],
    'target_contacted_old': current?['target_contacted_old'],
    'target_quotes_new': current?['target_quotes_new'],
    'target_quotes_old': current?['target_quotes_old'],
    'target_revenue_new': rn,
    'target_revenue_old': ro,
    if (withProfit)
      ...() {
        final (pn, po) = pair(profit, 'target_profit');
        return {'target_profit_new': pn, 'target_profit_old': po};
      }(),
  };
}

/// Bộ phận (rút gọn từ `/org-units`): chọn nhóm bán hàng. [memberIds] là
/// user id (đổi sang thành viên qua danh bạ).
@immutable
class KpiUnit {
  const KpiUnit({
    required this.id,
    required this.name,
    this.memberIds = const [],
  });

  factory KpiUnit.fromJson(Map<String, dynamic> j) => KpiUnit(
    id: _s(j['id']) ?? '',
    name: _s(j['name']) ?? '—',
    memberIds: [for (final u in (j['member_ids'] as List? ?? const [])) '$u'],
  );

  final String id;
  final String name;
  final List<String> memberIds;
}
