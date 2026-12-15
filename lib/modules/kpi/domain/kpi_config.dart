import 'package:flutter/foundation.dart';

import 'kpi_format.dart';
import 'kpi_models.dart';
import 'sales_commission.dart';

/// Cấu hình KPI dùng cho màn cài đặt của từng ứng dụng (tách hoa hồng/KPI/phụ
/// cấp, artifact duyệt 10/12/2026; API #310). Bản port 1:1 của web
/// `kpi/domain/commission.ts`, `crm/.../sales-rows.ts`, `kpi/domain/
/// workshop-rows.ts` — không thêm dữ liệu mới: nhóm hoa hồng là mẫu KPI tên
/// `Hoa hồng · <tên>`; công thức hoa hồng nằm ở khoá `commission` +
/// `score_cap` (xem `sales_commission.dart`), không ở `reward`.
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

  /// Công thức hoa hồng đang lưu (`commission`).
  Map<String, dynamic>? get commission => raw['commission'] is Map
      ? (raw['commission'] as Map).cast<String, dynamic>()
      : null;

  /// Trần mức đạt mỗi chỉ tiêu (`score_cap`, %).
  double? get scoreCap =>
      raw['score_cap'] is num ? (raw['score_cap'] as num).toDouble() : null;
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
  'commission',
  'score_cap',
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

/// Nguồn chép của chỉ tiêu tháng (`plan.carried_from`, API #327): tháng mới
/// tự dùng cài đặt của [period]; [same] = chưa sửa riêng tháng này.
@immutable
class KpiCarried {
  const KpiCarried({
    required this.planId,
    required this.period,
    this.same = true,
  });

  static KpiCarried? fromJson(Object? v) {
    if (v is! Map) return null;
    final j = v.cast<String, dynamic>();
    return KpiCarried(
      planId: _s(j['plan_id']) ?? '',
      period: _s(j['period']) ?? '',
      same: j['same'] == true,
    );
  }

  final String planId;
  final String period;
  final bool same;

  /// Nhãn đầu trang KPI của tổ: "Giống tháng 11" / "Đã sửa cho tháng 12"
  /// ([current] = kỳ của chỉ tiêu đang xem).
  String label(String current) => same
      ? 'Giống ${KpiFormat.monthWord(period)}'
      : 'Đã sửa cho ${KpiFormat.monthWord(current)}';
}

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
    this.carriedFrom,
    this.achieved,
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
      carriedFrom: KpiCarried.fromJson(plan['carried_from']),
      achieved: _l(result['goals']).firstOrNull?['value'] is num
          ? (_l(result['goals']).first['value'] as num).toDouble()
          : null,
    );
  }

  /// Số đạt của mục tiêu đầu tháng này (`result.goals[0].value`); null = chưa
  /// có kết quả.
  final double? achieved;

  /// Đơn vị đếm của cột đếm (`counting.unit`): `points` → "điểm", còn lại
  /// "cây"; null = chỉ tiêu không đếm cây.
  String? get countUnit {
    final c = config['counting'];
    if (c is! Map) return null;
    return c['unit'] == 'points' ? 'điểm' : 'cây';
  }

  /// Tháng này tự chép từ tháng trước (null = giao tay / API cũ).
  final KpiCarried? carriedFrom;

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

/// Công thức hoa hồng của một nhóm / người: `commission` + `score_cap`.
@immutable
class SalesFormula {
  const SalesFormula(this.commission, this.scoreCap);

  final Map<String, dynamic>? commission;
  final double? scoreCap;

  bool same(SalesFormula o) =>
      sameCommission(commission, scoreCap, o.commission, o.scoreCap);
}

@immutable
class SalesMember {
  const SalesMember(this.row, this.formula, {required this.own});

  final KpiOverviewRow row;
  final SalesFormula formula;

  /// Riêng: công thức khác của nhóm (sửa riêng trên chỉ tiêu người đó).
  final bool own;
}

@immutable
sealed class SalesEntry {
  const SalesEntry();

  String get key;
  List<KpiOverviewRow> get rows;
}

final class SalesGroup extends SalesEntry {
  const SalesGroup(this.template, this.formula, this.members);

  final KpiTemplate template;
  final SalesFormula formula;
  final List<SalesMember> members;

  @override
  String get key => 'g:${template.id}';

  @override
  List<KpiOverviewRow> get rows => [for (final m in members) m.row];
}

final class SalesPerson extends SalesEntry {
  const SalesPerson(this.row, this.formula);

  final KpiOverviewRow row;
  final SalesFormula formula;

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

SalesFormula formulaOfRow(KpiOverviewRow r) =>
    SalesFormula(r.commissionRule, r.scoreCap);

/// Gom chỉ tiêu nguồn `crm` của tháng thành nhóm (mẫu hoa hồng) và người lẻ
/// (web `sales-rows.ts`).
List<SalesEntry> salesEntries(
  List<KpiOverviewRow> rows,
  List<KpiTemplate> templates,
) {
  final sales = rows.where((r) => r.source == salesSource).toList();
  final used = <String>{};
  final out = <SalesEntry>[];
  for (final tpl in templates.where(isCommissionTemplate)) {
    final formula = SalesFormula(tpl.commission, tpl.scoreCap);
    final members = [
      for (final r in sales)
        if (r.subject.type == 'person' && r.templateId == tpl.id)
          () {
            final mine = formulaOfRow(r);
            return SalesMember(r, mine, own: !mine.same(formula));
          }(),
    ];
    if (members.isEmpty) continue;
    used.addAll(members.map((m) => m.row.planId));
    out.add(SalesGroup(tpl, formula, members));
  }
  for (final r in sales) {
    if (used.contains(r.planId)) continue;
    out.add(
      r.subject.type == 'team' ? SalesTeam(r) : SalesPerson(r, formulaOfRow(r)),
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
  'squad': 'Hệ số theo nhóm',
};

/// Nhãn ngắn cho ô chọn kiểu chia ở khổ 390 (như web `rules.split.modes`).
const splitModeShort = {
  'percent': '% cố định',
  'coefficient': 'Hệ số',
  'squad': 'Theo nhóm',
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
