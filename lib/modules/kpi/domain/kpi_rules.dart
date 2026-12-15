import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'kpi_config.dart';

/// Luật KPI đội thợ sửa trên app (artifact "App: sửa đủ luật KPI đội thợ",
/// duyệt 10/12/2026): chỉ tiêu, thang thưởng, cách chia trong nhóm, danh mục
/// lỗi, cột đếm cây — đủ như web `/kpi/rules` (`rules-cards.tsx`,
/// `counting-card.tsx`, `domain/config.ts`).
///
/// [KpiRules] bọc NGUYÊN cấu hình đang lưu (bản JSON gốc): mỗi lần sửa chỉ
/// thay khoá cần đổi, khoá app chưa biết giữ nguyên khi gửi lại.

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

/// Loại lỗi của danh mục phạt (`KPI_PENALTY_KINDS`, đúng thứ tự web).
const kpiPenaltyKinds = [
  'customer_defect',
  'rework',
  'late',
  'qc_error',
  'feedback_fail',
];

/// Kiểu chia (`KPI_SPLIT_MODES`) và mức làm tròn (`KPI_ROUNDS`).
const kpiSplitModes = ['percent', 'coefficient', 'squad'];
const kpiRounds = [1, 1000, 10000];

/// Chỉ số được cài cột đếm (`PlanShape::COUNTING_METRIC`).
const kpiCountingMetric = 'work.trees_approved';

// ── Chia trong nhóm ──────────────────────────────────────────────────────────

/// Một người trong danh sách chia (`split.members[]`).
@immutable
class KpiSplitMember {
  const KpiSplitMember({
    required this.membershipId,
    this.squadId,
    this.weight = 0,
    this.overrideK,
    this.raw = const {},
  });

  factory KpiSplitMember.fromJson(Map<String, dynamic> j) => KpiSplitMember(
    membershipId: _s(j['membership_id']) ?? '',
    squadId: _s(j['squad_id']),
    weight: _d(j['weight']),
    overrideK: j['override_k'] == null ? null : _d(j['override_k']),
    raw: j,
  );

  final String membershipId;
  final String? squadId;

  /// % (kiểu `percent`) hoặc hệ số (kiểu `coefficient`).
  final double weight;

  /// Hệ số riêng thay hệ số tổ (kiểu `squad`).
  final double? overrideK;
  final Map<String, dynamic> raw;

  KpiSplitMember withWeight(double w) => KpiSplitMember(
    membershipId: membershipId,
    squadId: squadId,
    weight: w,
    overrideK: overrideK,
    raw: raw,
  );

  KpiSplitMember withSquad(String? id) => KpiSplitMember(
    membershipId: membershipId,
    squadId: id,
    weight: weight,
    overrideK: overrideK,
    raw: raw,
  );

  Map<String, dynamic> toJson() => {
    ...raw,
    'membership_id': membershipId,
    'squad_id': squadId,
    'weight': _n(weight),
    'override_k': overrideK == null ? null : _n(overrideK!),
  };
}

/// Một nhóm chia thưởng tự đặt (`split.squads[]`, API #327): mã giữ nguyên
/// khi đổi tên, hệ số [k] cho mọi người trong nhóm.
@immutable
class KpiSquad {
  const KpiSquad({required this.id, this.name = '', this.k = 1});

  factory KpiSquad.fromJson(Map<String, dynamic> j) =>
      KpiSquad(id: _s(j['id']) ?? '', name: _s(j['name']) ?? '', k: _d(j['k']));

  final String id;
  final String name;
  final double k;

  KpiSquad copyWith({String? name, double? k}) =>
      KpiSquad(id: id, name: name ?? this.name, k: k ?? this.k);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'k': _n(k)};
}

/// Mã mới cho nhóm chia thưởng / mục trừ tự đặt: [prefix] + 8 ký tự thường /
/// số (mục trừ: `c_` khớp `PlanShape::CUSTOM_KIND_PATTERN`).
String kpiNewCode(
  String prefix, {
  math.Random? random,
  Set<String> taken = const {},
}) {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final r = random ?? math.Random();
  while (true) {
    final code =
        prefix +
        String.fromCharCodes(
          List.generate(8, (_) => chars.codeUnitAt(r.nextInt(chars.length))),
        );
    if (!taken.contains(code)) return code;
  }
}

/// Cách chia quỹ đội (`split`). Nhóm (`squads`) là danh sách tự đặt: thêm,
/// đổi tên, đổi hệ số, xoá (API #327).
@immutable
class KpiSplitCfg {
  const KpiSplitCfg({
    this.mode = 'percent',
    this.workday = false,
    this.stdDays = 26,
    this.round = 1000,
    this.squads = const [],
    this.members = const [],
    this.raw = const {},
  });

  factory KpiSplitCfg.fromJson(Map<String, dynamic> j) => KpiSplitCfg(
    mode: kpiSplitModes.contains(j['mode']) ? j['mode'] as String : 'percent',
    workday: j['workday'] == true,
    stdDays: j['std_days'] == null ? 26 : _d(j['std_days']),
    round: j['round'] == null ? 1000 : _i(j['round']),
    squads: [
      for (final s in _l(j['squads']))
        if (_s(s['id']) != null) KpiSquad.fromJson(s),
    ],
    members: [for (final m in _l(j['members'])) KpiSplitMember.fromJson(m)],
    raw: j,
  );

  final String mode;
  final bool workday;
  final double stdDays;
  final int round;

  /// Nhóm chia thưởng, đúng thứ tự người dùng đặt.
  final List<KpiSquad> squads;
  final List<KpiSplitMember> members;
  final Map<String, dynamic> raw;

  /// Mã nhóm → hệ số nhóm.
  Map<String, double> get squadK => {for (final s in squads) s.id: s.k};

  bool get hasSquads => squads.isNotEmpty;

  /// Kiểu chia hiện cho người chọn: cả ba kiểu — "Theo nhóm" tự thêm nhóm
  /// (danh sách tự đặt, 15/12/2026).
  List<String> get modes => kpiSplitModes;

  /// Tổng % của kiểu `percent` (phải đúng 100 mới chốt được).
  double get percentSum => members.fold(0, (s, m) => s + m.weight);

  KpiSplitCfg copyWith({
    String? mode,
    bool? workday,
    double? stdDays,
    int? round,
    List<KpiSquad>? squads,
    List<KpiSplitMember>? members,
  }) => KpiSplitCfg(
    mode: mode ?? this.mode,
    workday: workday ?? this.workday,
    stdDays: stdDays ?? this.stdDays,
    round: round ?? this.round,
    squads: squads ?? this.squads,
    members: members ?? this.members,
    raw: raw,
  );

  KpiSplitCfg withWeight(String membershipId, double weight) => copyWith(
    members: [
      for (final m in members)
        m.membershipId == membershipId ? m.withWeight(weight) : m,
    ],
  );

  /// Thêm nhóm mới (mã tự sinh, không trùng).
  KpiSplitCfg addSquad(String name, double k, {math.Random? random}) {
    final id = kpiNewCode(
      'sq_',
      random: random,
      taken: {for (final s in squads) s.id},
    );
    return copyWith(
      squads: [
        ...squads,
        KpiSquad(id: id, name: name, k: k),
      ],
    );
  }

  /// Đổi tên / hệ số một nhóm — giữ nguyên mã.
  KpiSplitCfg updateSquad(String id, {String? name, double? k}) => copyWith(
    squads: [
      for (final s in squads) s.id == id ? s.copyWith(name: name, k: k) : s,
    ],
  );

  /// Xoá nhóm: người trong nhóm về "chưa có nhóm" (API báo sai nếu còn trỏ
  /// tới nhóm đã xoá).
  KpiSplitCfg removeSquad(String id) => copyWith(
    squads: [
      for (final s in squads)
        if (s.id != id) s,
    ],
    members: [for (final m in members) m.squadId == id ? m.withSquad(null) : m],
  );

  /// Đưa một người vào nhóm [squadId] (null = bỏ khỏi nhóm). Người chưa có
  /// trong danh sách chia thì thêm.
  KpiSplitCfg withMemberSquad(String membershipId, String? squadId) {
    final has = members.any((m) => m.membershipId == membershipId);
    return copyWith(
      members: [
        for (final m in members)
          m.membershipId == membershipId ? m.withSquad(squadId) : m,
        if (!has) KpiSplitMember(membershipId: membershipId, squadId: squadId),
      ],
    );
  }

  /// Lỗi của danh sách nhóm (luật `PlanShape::problems`); null = gửi được.
  String? get problem {
    if (mode == 'squad' && squads.isEmpty) {
      return 'Chia theo nhóm cần ít nhất một nhóm.';
    }
    if (squads.any((s) => s.name.trim().isEmpty)) {
      return 'Mỗi nhóm chia thưởng cần tên.';
    }
    final names = [for (final s in squads) s.name.trim().toLowerCase()];
    if (names.toSet().length != names.length) {
      return 'Tên nhóm chia thưởng bị trùng.';
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    ...raw,
    'mode': mode,
    'workday': workday,
    'std_days': _n(stdDays),
    'round': round,
    'squads': [for (final s in squads) s.toJson()],
    'members': [for (final m in members) m.toJson()],
  };
}

/// Phần một người khi xem trước chia quỹ.
@immutable
class KpiShareRow {
  const KpiShareRow({
    required this.membershipId,
    required this.base,
    required this.workdays,
    required this.weight,
    required this.share,
    required this.amount,
  });

  final String membershipId;

  /// %, hệ số người hoặc hệ số tổ (theo kiểu chia).
  final double base;
  final double workdays;

  /// [base] × hệ số ngày công.
  final double weight;

  /// Phần trăm quỹ (0–100).
  final double share;
  final int amount;
}

/// Xem trước chia [pool] cho từng người theo [split] (chưa lưu). Bản Dart của
/// `shares` (web `hr/domain/team-bonus.ts` ↔ API `TeamBonusCalculator`), cùng
/// bộ vector `kpi-team-vectors.json`: làm tròn xuống theo `round`, phần dư cho
/// người có phần dự kiến lớn nhất. [workdays] thiếu người nào thì người đó
/// đủ công chuẩn. Số chốt vẫn là số API trả sau khi lưu.
({double total, List<KpiShareRow> rows}) kpiSplitPreview(
  KpiSplitCfg split,
  int pool,
  Map<String, double> workdays,
) {
  final std = split.stdDays < 1 ? 1.0 : split.stdDays;
  final round = split.round < 1 ? 1 : split.round;
  final base = <double>[];
  final days = <double>[];
  final weight = <double>[];
  for (final m in split.members) {
    final b = split.mode == 'squad'
        ? (m.overrideK ?? split.squadK[m.squadId ?? ''] ?? 0)
        : m.weight;
    final d = workdays[m.membershipId] ?? std;
    final factor = split.workday ? (d / std).clamp(0.0, 1.0) : 1.0;
    base.add(b);
    days.add(d);
    weight.add(b * factor);
  }
  final total = weight.fold<double>(0, (s, w) => s + w);
  final amounts = List<int>.filled(weight.length, 0);
  if (total > 0 && weight.isNotEmpty) {
    var best = 0;
    final expected = [for (final w in weight) pool * w / total];
    for (var i = 0; i < weight.length; i++) {
      amounts[i] = (expected[i] / round).floor() * round;
      if (expected[i] > expected[best]) best = i;
    }
    amounts[best] += pool - amounts.fold<int>(0, (s, a) => s + a);
  }
  return (
    total: total,
    rows: [
      for (var i = 0; i < split.members.length; i++)
        KpiShareRow(
          membershipId: split.members[i].membershipId,
          base: base[i],
          workdays: days[i],
          weight: weight[i],
          share: total > 0 ? weight[i] / total * 100 : 0,
          amount: amounts[i],
        ),
    ],
  );
}

// ── Danh mục lỗi ─────────────────────────────────────────────────────────────

/// Cách tính một mục trừ (`penalties.rules[].per`, API #327).
const kpiPenaltyPers = ['error', 'tree', 'time', 'pct'];

/// Một mục trừ chất lượng (`penalties.rules[]`): loại có sẵn
/// ([kpiPenaltyKinds]) hoặc mã tự đặt `c_…` kèm [name]. [per] = `error` |
/// `tree` | `time` (tiền mỗi lỗi / cây / lần) hoặc `pct` (% thưởng đội,
/// [amount] ≤ 100).
@immutable
class KpiPenaltyRuleCfg {
  const KpiPenaltyRuleCfg({
    required this.kind,
    required this.amount,
    this.name,
    this.per = 'error',
  });

  factory KpiPenaltyRuleCfg.fromJson(Map<String, dynamic> j) =>
      KpiPenaltyRuleCfg(
        kind: _s(j['kind']) ?? '',
        amount: _i(j['amount']),
        name: _s(j['name'])?.trim(),
        per: kpiPenaltyPers.contains(j['per']) ? j['per'] as String : 'error',
      );

  final String kind;
  final int amount;
  final String? name;
  final String per;

  /// Mã tự đặt (`c_[a-z0-9]{4,24}`).
  bool get custom => kpiIsCustomKind(kind);

  KpiPenaltyRuleCfg copyWith({int? amount, String? name, String? per}) =>
      KpiPenaltyRuleCfg(
        kind: kind,
        amount: amount ?? this.amount,
        name: name ?? this.name,
        per: per ?? this.per,
      );

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'amount': amount,
    if (name != null && name!.trim().isNotEmpty) 'name': name!.trim(),
    'per': per,
  };
}

/// Mã mục trừ tự đặt hợp lệ (`PlanShape::CUSTOM_KIND_PATTERN`).
bool kpiIsCustomKind(String kind) =>
    RegExp(r'^c_[a-z0-9]{4,24}$').hasMatch(kind);

/// Danh mục trừ chất lượng (`penalties`): danh sách mục tự đặt + trần trừ.
@immutable
class KpiPenaltiesCfg {
  const KpiPenaltiesCfg({
    this.rules = const [],
    this.capPct = 30,
    this.raw = const {},
  });

  factory KpiPenaltiesCfg.fromJson(Map<String, dynamic> j) => KpiPenaltiesCfg(
    rules: [
      for (final r in _l(j['rules']))
        if (kpiPenaltyKinds.contains(r['kind']) ||
            kpiIsCustomKind('${r['kind']}'))
          KpiPenaltyRuleCfg.fromJson(r),
    ],
    capPct: j['cap_pct'] == null ? 30 : _d(j['cap_pct']),
    raw: j,
  );

  /// Mục trừ, đúng thứ tự người dùng đặt.
  final List<KpiPenaltyRuleCfg> rules;
  final double capPct;
  final Map<String, dynamic> raw;

  /// Mã → tiền / % mỗi lần của mục đang có.
  Map<String, int> get amounts => {for (final r in rules) r.kind: r.amount};

  /// Đặt tiền cho loại có sẵn [kind] (null = bỏ loại đó).
  KpiPenaltiesCfg withRule(String kind, int? amount) {
    final has = rules.any((r) => r.kind == kind);
    return withRules([
      for (final r in rules)
        if (r.kind != kind)
          r
        else if (amount != null)
          r.copyWith(amount: amount),
      if (!has && amount != null) KpiPenaltyRuleCfg(kind: kind, amount: amount),
    ]);
  }

  KpiPenaltiesCfg withRules(List<KpiPenaltyRuleCfg> next) =>
      KpiPenaltiesCfg(rules: next, capPct: capPct, raw: raw);

  /// Thêm mục tự đặt (mã `c_…` tự sinh, không trùng).
  KpiPenaltiesCfg addCustom(
    String name,
    int amount,
    String per, {
    math.Random? random,
  }) => withRules([
    ...rules,
    KpiPenaltyRuleCfg(
      kind: kpiNewCode(
        'c_',
        random: random,
        taken: {for (final r in rules) r.kind},
      ),
      amount: amount,
      name: name.trim(),
      per: per,
    ),
  ]);

  /// Sửa một mục — giữ nguyên mã.
  KpiPenaltiesCfg update(KpiPenaltyRuleCfg rule) =>
      withRules([for (final r in rules) r.kind == rule.kind ? rule : r]);

  KpiPenaltiesCfg remove(String kind) => withRules([
    for (final r in rules)
      if (r.kind != kind) r,
  ]);

  KpiPenaltiesCfg withCap(double pct) =>
      KpiPenaltiesCfg(rules: rules, capPct: pct, raw: raw);

  /// Lỗi trước khi gửi (luật `PlanShape::problems`); null = gửi được.
  String? get problem {
    final seen = <String>{};
    for (final r in rules) {
      if (!seen.add(r.kind)) return 'Mục trừ bị lặp.';
      if (r.custom && (r.name ?? '').trim().isEmpty) {
        return 'Mục trừ tự đặt cần tên.';
      }
      if (r.per == 'pct' && r.amount > 100) {
        return 'Trừ theo % thưởng đội không quá 100.';
      }
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'pct_on': false,
    'pct': const <Object>[],
    ...raw,
    'rules': [for (final r in rules) r.toJson()],
    'cap_pct': _n(capPct),
  };
}

// ── Cột đếm cây ──────────────────────────────────────────────────────────────

/// Kế hoạch (rút gọn từ `/projects`) để chọn cột đếm. Module KPI không import
/// `plans` (vòng phụ thuộc) nên tự đọc.
@immutable
class KpiProject {
  const KpiProject({
    required this.id,
    required this.name,
    this.archived = false,
    this.sections = const [],
  });

  factory KpiProject.fromJson(Map<String, dynamic> j) {
    final sections = _l(j['sections']);
    if (sections.isNotEmpty && sections.every((s) => s['order'] is num)) {
      sections.sort((a, b) => _i(a['order']).compareTo(_i(b['order'])));
    }
    return KpiProject(
      id: _s(j['id']) ?? '',
      name: _s(j['name']) ?? '—',
      archived: j['status'] == 'archived',
      sections: [
        for (final s in sections)
          (
            id: _s(s['id']) ?? '',
            name: _s(s['name']) ?? '—',
            approval: s['approval'] == true,
          ),
      ],
    );
  }

  /// `kind` của ba bảng hệ thống (API `SystemProjects`): chỉ chúng được
  /// chọn làm bảng đếm cây.
  static const systemKinds = {'ap_refurb', 'ep_refurb', 'loose_tasks'};

  final String id;
  final String name;
  final bool archived;

  /// Giai đoạn; [approval] = giai đoạn duyệt của kế hoạch (chọn theo cờ,
  /// không theo tên).
  final List<({String id, String name, bool approval})> sections;
}

/// "Cây được tính" (`counting`): kế hoạch + cột + ai duyệt thì tính.
@immutable
class KpiCountingCfg {
  const KpiCountingCfg({
    this.projectIds = const [],
    this.sectionIds = const [],
    this.admin = true,
    this.qc = true,
    this.worker = false,
    this.raw = const {},
  });

  static KpiCountingCfg? fromJson(Object? v) {
    if (v is! Map) return null;
    final j = v.cast<String, dynamic>();
    final c = _m(j['confirmers']);
    return KpiCountingCfg(
      projectIds: [
        for (final x in (j['project_ids'] as List? ?? const [])) '$x',
      ],
      sectionIds: [
        for (final x in (j['section_ids'] as List? ?? const [])) '$x',
      ],
      admin: c['admin'] == true,
      qc: c['qc'] == true,
      worker: c['worker'] == true,
      raw: j,
    );
  }

  final List<String> projectIds;
  final List<String> sectionIds;
  final bool admin;
  final bool qc;
  final bool worker;
  final Map<String, dynamic> raw;

  KpiCountingCfg copyWith({
    List<String>? projectIds,
    List<String>? sectionIds,
    bool? admin,
    bool? qc,
    bool? worker,
  }) => KpiCountingCfg(
    projectIds: projectIds ?? this.projectIds,
    sectionIds: sectionIds ?? this.sectionIds,
    admin: admin ?? this.admin,
    qc: qc ?? this.qc,
    worker: worker ?? this.worker,
    raw: raw,
  );

  /// Thêm kế hoạch thì chọn sẵn giai đoạn duyệt của nó (cờ `approval`, không
  /// đoán theo tên — 15/12/2026); bỏ thì bỏ cột của nó.
  KpiCountingCfg toggleProject(KpiProject p) {
    final own = {for (final s in p.sections) s.id};
    if (projectIds.contains(p.id)) {
      return copyWith(
        projectIds: [
          for (final x in projectIds)
            if (x != p.id) x,
        ],
        sectionIds: [
          for (final s in sectionIds)
            if (!own.contains(s)) s,
        ],
      );
    }
    return copyWith(
      projectIds: [...projectIds, p.id],
      sectionIds: {
        ...sectionIds,
        for (final s in p.sections)
          if (s.approval) s.id,
      }.toList(),
    );
  }

  KpiCountingCfg toggleSection(String id) => copyWith(
    sectionIds: sectionIds.contains(id)
        ? [
            for (final s in sectionIds)
              if (s != id) s,
          ]
        : [...sectionIds, id],
  );

  /// Thiếu kế hoạch / cột / người duyệt → câu báo; đủ → null.
  String? get problem {
    if (projectIds.isEmpty || sectionIds.isEmpty) {
      return 'Chọn cả kế hoạch và cột đếm.';
    }
    if (!admin && !qc && !worker) return 'Chọn ít nhất một người được duyệt.';
    return null;
  }

  Map<String, dynamic> toJson() => {
    ...raw,
    'project_ids': projectIds,
    'section_ids': sectionIds,
    'confirmers': {'admin': admin, 'qc': qc, 'worker': worker},
  };

  /// Hai cột đếm giống nhau (bỏ qua thứ tự) — khác thì API đếm lại cả kỳ.
  static bool same(KpiCountingCfg? a, KpiCountingCfg? b) {
    String norm(KpiCountingCfg? c) => c == null
        ? 'null'
        : '${[...c.projectIds]..sort()}|${[...c.sectionIds]..sort()}|'
              '${c.admin}${c.qc}${c.worker}';
    return norm(a) == norm(b);
  }
}

// ── Cả bộ luật ───────────────────────────────────────────────────────────────

/// Bộ luật đang sửa của một chỉ tiêu / mẫu đội thợ.
@immutable
class KpiRules {
  const KpiRules(this.config, {required this.subjectType});

  /// Cấu hình đầy đủ (khoá `PlanShape::CONFIG_KEYS`) — gửi lại nguyên bản.
  final Map<String, dynamic> config;

  /// `team` | `person`.
  final String subjectType;

  List<Map<String, dynamic>> get goals => _l(config['goals']);

  String? get firstMetric => goals.isEmpty ? null : _s(goals.first['metric']);

  double? get target => goals.isEmpty || goals.first['target'] is! num
      ? null
      : _d(goals.first['target']);

  KpiRewardCfg get reward =>
      KpiRewardCfg.fromJson(config['reward']) ?? const KpiRewardCfg();

  KpiSplitCfg? get split =>
      config['split'] is Map ? KpiSplitCfg.fromJson(_m(config['split'])) : null;

  KpiPenaltiesCfg get penalties =>
      KpiPenaltiesCfg.fromJson(_m(config['penalties']));

  KpiCountingCfg? get counting => KpiCountingCfg.fromJson(config['counting']);

  /// Cột đếm chỉ cho chỉ tiêu đội có mục tiêu "Cây duyệt" (web `canCount`).
  bool get canCount =>
      subjectType == 'team' &&
      goals.any((g) => g['metric'] == kpiCountingMetric);

  KpiRules _with(String key, Object? value) =>
      KpiRules({...config, key: value}, subjectType: subjectType);

  KpiRules withTarget(double target) {
    final next = [
      for (final g in goals) {...g},
    ];
    if (next.isEmpty) return this;
    next.first['target'] = _n(target);
    return _with('goals', next);
  }

  KpiRules withReward(KpiRewardCfg r) => _with('reward', r.toJson());

  KpiRules withSplit(KpiSplitCfg s) => _with('split', s.toJson());

  KpiRules withPenalties(KpiPenaltiesCfg p) => _with('penalties', p.toJson());

  KpiRules withCounting(KpiCountingCfg? c) => _with('counting', c?.toJson());

  /// Lỗi dễ thấy trước khi gửi (luật `PlanShape::problems`); null = gửi được.
  String? get problem {
    final t = target;
    if (t != null && t <= 0) return 'Chỉ tiêu phải lớn hơn 0.';
    final r = reward;
    for (var i = 1; i < r.tiers.length; i++) {
      if (r.tiers[i].at <= r.tiers[i - 1].at) {
        return 'Mức đạt phải tăng dần.';
      }
      if (r.tiers[i].amount < r.tiers[i - 1].amount) {
        return 'Tiền thưởng mức sau không được nhỏ hơn mức trước.';
      }
    }
    if (r.enabled && r.tiers.isEmpty) return 'Thêm ít nhất một mức thưởng.';
    final cap = penalties.capPct;
    if (cap < 0 || cap > 100) return 'Trừ tối đa từ 0 đến 100%.';
    if (penalties.problem case final p?) return p;
    if (split?.problem case final p?) return p;
    if (canCount) return counting?.problem;
    return null;
  }
}
