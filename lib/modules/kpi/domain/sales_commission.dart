import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Công thức hoa hồng bán hàng trong chỉ tiêu cá nhân (Bán hàng mới, API #316 —
/// khối `commission` + `score_cap` của cấu hình KPI dùng chung). Bản port 1:1
/// của web `kpi/domain/commission.ts`:
///  1–2. % doanh thu / % lợi nhuận theo bậc — `prog` lũy tiến từng phần,
///       `flat` một tỉ lệ cho toàn bộ theo mức đạt;
///  3. thưởng đạt KPI theo mốc điểm — mốc cao nhất (`max`) / cộng các mốc;
///  4. thưởng đạt chỉ tiêu và thưởng dẫn đầu thi đua tháng.
/// Số chính thức do API tính; [previewCommission] chỉ để "Tính thử".
///
/// Công thức đang lưu giữ dạng JSON (`Map`) — gửi lại nguyên vẹn, so sánh bằng
/// JSON chuẩn hoá ([sameCommission]); bản nháp ([CommissionDraft]) để sửa.

const commissionMetrics = ['sales.revenue', 'sales.profit'];

/// "Doanh thu" / "Lợi nhuận".
String commissionMetricLabel(String m) =>
    m == 'sales.revenue' ? 'Doanh thu' : 'Lợi nhuận';

/// "% Doanh thu" / "% Lợi nhuận".
String commissionLineLabel(String m) => '% ${commissionMetricLabel(m)}';

const commissionModeLabels = {
  'prog': 'Lũy tiến từng phần',
  'flat': 'Một tỉ lệ cho toàn bộ theo mức đạt được',
};

const scoreModeLabels = {
  'max': 'Hưởng mốc cao nhất đạt được',
  'sum': 'Cộng tất cả các mốc đã đạt',
};

double _d(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

double? _dn(Object? v) => v == null ? null : _d(v);

List<Map<String, dynamic>> _l(Object? v) => v is List
    ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
    : const [];

Map<String, dynamic>? _mn(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : null;

/// Số gửi API: số nguyên thì gửi `int` (không "12.0").
num _n(num v) => v == v.roundToDouble() ? v.round() : v;

// ── Công thức đang lưu ───────────────────────────────────────────────────────

/// Một bậc: [from] → [to] (`null` = trở lên), [rate] %.
typedef CommissionTier = ({double from, double? to, double rate});

List<CommissionTier> tiersOf(Map<String, dynamic> line) => [
  for (final t in _l(line['tiers']))
    (from: _d(t['from']), to: _dn(t['to']), rate: _d(t['rate'])),
];

/// Các dòng % của công thức.
List<Map<String, dynamic>> commissionLines(Map<String, dynamic>? c) =>
    _l(c?['lines']);

Object? _canon(Object? v) {
  if (v is num) return _n(v.toDouble());
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) k: _canon(v[k])};
  }
  if (v is List) return [for (final x in v) _canon(x)];
  return v;
}

/// Hai công thức giống nhau (gắn "theo nhóm" / "riêng"): cùng `commission`
/// (JSON chuẩn hoá — thứ tự khoá, 3 vs 3.0) và cùng `score_cap`.
bool sameCommission(
  Map<String, dynamic>? a,
  double? capA,
  Map<String, dynamic>? b,
  double? capB,
) =>
    jsonEncode(_canon(a)) == jsonEncode(_canon(b)) &&
    (capA == null ? null : _n(capA)) == (capB == null ? null : _n(capB));

/// Thưởng đạt chỉ tiêu chỉ giữ chỉ số có mục tiêu (đúng chỉ số hoặc ô khách
/// mới / cũ `<chỉ số>_*`) — API trả 422 nếu thưởng một chỉ tiêu không giao.
Map<String, dynamic>? fitTargets(
  Map<String, dynamic>? c,
  List<Map<String, dynamic>> goals,
) {
  if (c == null) return null;
  bool has(String m) => goals.any((g) {
    final gm = '${g['metric']}';
    return gm == m || gm.startsWith('${m}_');
  });
  return {
    ...c,
    'target_bonus': [
      for (final x in _l(c['target_bonus']))
        if (has('${x['metric']}')) x,
    ],
  };
}

// ── Bản nháp để sửa ──────────────────────────────────────────────────────────

class TierDraft {
  TierDraft({this.from, this.to, this.rate});

  double? from;
  double? to;
  double? rate;

  TierDraft copy() => TierDraft(from: from, to: to, rate: rate);
}

class LineDraft {
  LineDraft({required this.on, this.mode = 'prog', required this.tiers});

  bool on;
  String mode;
  List<TierDraft> tiers;

  LineDraft copy() =>
      LineDraft(on: on, mode: mode, tiers: [for (final t in tiers) t.copy()]);
}

class MarkDraft {
  MarkDraft({this.at, this.amount});

  double? at;
  int? amount;

  MarkDraft copy() => MarkDraft(at: at, amount: amount);
}

/// Bản nháp công thức (web `CommissionDraft`). Trang Giao và các màn con dùng
/// chung một bản: màn con sửa qua [edit], trang Giao nghe để đánh dấu "đã sửa".
class CommissionDraft extends ChangeNotifier {
  CommissionDraft._({
    required this.lines,
    required this.scoreOn,
    required this.scoreMode,
    required this.marks,
    required this.targetOn,
    required this.targetAmount,
    required this.leadOn,
    required this.leadBy,
    required this.leadAmount,
    required this.leadNeedTarget,
    required this.scoreCap,
  });

  /// Bậc lợi nhuận mặc định của artifact: 0–30tr 3%, 30–60 4%, 60–90 5%,
  /// 90–130 6%, 130–180 7%, 180–230 8%.
  static const defaultProfitTiers = <(double, double?, double)>[
    (0, 30000000, 3),
    (30000000, 60000000, 4),
    (60000000, 90000000, 5),
    (90000000, 130000000, 6),
    (130000000, 180000000, 7),
    (180000000, 230000000, 8),
  ];

  /// Bản nháp từ công thức đang lưu; chưa có công thức → mặc định của artifact
  /// (hoa hồng lợi nhuận lũy tiến đang bật).
  factory CommissionDraft.of(Map<String, dynamic>? c, double? scoreCap) {
    LineDraft line(String m) {
      final l = commissionLines(c).where((x) => x['metric'] == m).firstOrNull;
      if (l != null) {
        return LineDraft(
          on: true,
          mode: l['mode'] == 'flat' ? 'flat' : 'prog',
          tiers: [
            for (final t in tiersOf(l))
              TierDraft(from: t.from, to: t.to, rate: t.rate),
          ],
        );
      }
      return LineDraft(
        on: c == null && m == 'sales.profit',
        tiers: m == 'sales.profit'
            ? [
                for (final (f, t, r) in defaultProfitTiers)
                  TierDraft(from: f, to: t, rate: r),
              ]
            : [TierDraft(from: 0, rate: 0)],
      );
    }

    final score = _mn(c?['score_bonus']);
    final lead = _mn(c?['lead_bonus']);
    final targets = _l(c?['target_bonus']);
    int? tb(String m) {
      final a = targets.where((x) => x['metric'] == m).firstOrNull?['amount'];
      return a is num ? a.round() : null;
    }

    return CommissionDraft._(
      lines: {for (final m in commissionMetrics) m: line(m)},
      scoreOn: score != null,
      scoreMode: score?['mode'] == 'sum' ? 'sum' : 'max',
      marks: score != null
          ? [
              for (final m in _l(score['marks']))
                MarkDraft(at: _d(m['at']), amount: _d(m['amount']).round()),
            ]
          : [MarkDraft(at: 100), MarkDraft(at: 120)],
      targetOn: targets.isNotEmpty,
      targetAmount: {for (final m in commissionMetrics) m: tb(m)},
      leadOn: lead != null,
      leadBy: lead?['by'] == 'sales.revenue' ? 'sales.revenue' : 'sales.profit',
      leadAmount: lead == null ? null : _d(lead['amount']).round(),
      leadNeedTarget: lead == null || lead['need_target'] != false,
      scoreCap: scoreCap,
    );
  }

  final Map<String, LineDraft> lines;
  bool scoreOn;
  String scoreMode;
  List<MarkDraft> marks;
  bool targetOn;
  final Map<String, int?> targetAmount;
  bool leadOn;
  String leadBy;
  int? leadAmount;
  bool leadNeedTarget;

  /// Trần mức đạt mỗi chỉ tiêu khi tính điểm KPI (%); `null` = không giới hạn.
  double? scoreCap;

  /// Sửa rồi báo người nghe.
  void edit(VoidCallback f) {
    f();
    notifyListeners();
  }

  /// Bản nháp → `commission` + `score_cap` (cùng luật 422 của API).
  CommissionResult result() => commissionOfDraft(this);
}

/// Kết quả đổi bản nháp: [problem] khác `null` = chưa lưu được (câu cho người
/// dùng); không thì [commission] (`null` = không bật mục nào) + [scoreCap].
typedef CommissionResult = ({
  String? problem,
  Map<String, dynamic>? commission,
  double? scoreCap,
});

/// Câu lỗi của bậc (web `badTiers`).
String badTiersText(String metric) =>
    'Kiểm lại bậc ${commissionMetricLabel(metric)}: tăng dần, không chồng '
    'nhau, tỉ lệ 0–100%, chỉ mức cuối được để trống “Đến”.';

/// Bậc của một dòng có hợp lệ không (null = hợp lệ).
List<CommissionTier>? validTiers(LineDraft l) {
  final out = <CommissionTier>[];
  var prevTo = 0.0;
  for (var i = 0; i < l.tiers.length; i++) {
    final t = l.tiers[i];
    final from = t.from ?? 0;
    final to = t.to;
    final rate = t.rate ?? 0;
    final last = i == l.tiers.length - 1;
    if (from < prevTo ||
        rate < 0 ||
        rate > 100 ||
        (to != null && to <= from) ||
        (to == null && !last)) {
      return null;
    }
    out.add((from: from, to: to, rate: rate));
    prevTo = to ?? from;
  }
  return out.isEmpty ? null : out;
}

CommissionResult commissionOfDraft(CommissionDraft d) {
  CommissionResult fail(String p) =>
      (problem: p, commission: null, scoreCap: null);
  final lines = <Map<String, dynamic>>[];
  for (final metric in commissionMetrics) {
    final l = d.lines[metric]!;
    if (!l.on) continue;
    final tiers = validTiers(l);
    if (tiers == null) return fail(badTiersText(metric));
    lines.add({
      'metric': metric,
      'mode': l.mode,
      'tiers': [
        for (final t in tiers)
          {
            'from': _n(t.from),
            'to': t.to == null ? null : _n(t.to!),
            'rate': _n(t.rate),
          },
      ],
    });
  }
  Map<String, dynamic>? score;
  if (d.scoreOn) {
    final marks = [
      for (final m in d.marks) (at: m.at ?? 0, amount: m.amount ?? 0),
    ];
    for (var i = 0; i < marks.length; i++) {
      final m = marks[i];
      if (m.amount < 0 || m.at <= (i == 0 ? 0 : marks[i - 1].at)) {
        return fail('Mốc điểm KPI phải tăng dần, không trùng.');
      }
    }
    score = {
      'mode': d.scoreMode,
      'marks': [
        for (final m in marks) {'at': _n(m.at), 'amount': m.amount},
      ],
    };
  }
  final target = <Map<String, dynamic>>[];
  if (d.targetOn) {
    for (final metric in commissionMetrics) {
      final amount = d.targetAmount[metric] ?? 0;
      if (amount < 0) {
        return fail('Số tiền thưởng phải là số nguyên không âm.');
      }
      if (amount > 0) target.add({'metric': metric, 'amount': amount});
    }
  }
  Map<String, dynamic>? lead;
  if (d.leadOn) {
    final amount = d.leadAmount ?? 0;
    if (amount < 0) return fail('Số tiền thưởng phải là số nguyên không âm.');
    lead = {'by': d.leadBy, 'amount': amount, 'need_target': d.leadNeedTarget};
  }
  final cap = d.scoreCap;
  if (cap != null && (cap < 100 || cap > 1000)) {
    return fail('Mức đạt tối đa phải từ 100 đến 1000%.');
  }
  final empty =
      lines.isEmpty && score == null && target.isEmpty && lead == null;
  return (
    problem: null,
    commission: empty
        ? null
        : {
            'lines': lines,
            'score_bonus': score,
            'target_bonus': target,
            'lead_bonus': lead,
          },
    scoreCap: cap,
  );
}

/// Phần vượt chưa có mức (mức cuối có "Đến"): trả mốc "Đến" đó, không thì
/// `null` (web `uncovered`).
double? uncoveredAbove(LineDraft l) {
  if (l.tiers.isEmpty) return null;
  return l.tiers.last.to;
}

// ── Tính ─────────────────────────────────────────────────────────────────────

typedef TierStep = ({int tier, double part, double rate, int amount});

/// Hoa hồng theo bậc — như API `KpiResultCalculator::tierCommission` (bậc tỉ
/// lệ 0 bị bỏ).
({int amount, List<TierStep> steps}) tierCommission(
  String mode,
  List<CommissionTier> tiers,
  double base,
) {
  final steps = <TierStep>[];
  if (base <= 0) return (amount: 0, steps: steps);
  final ts = tiers.where((t) => t.rate > 0).toList();
  if (mode == 'flat') {
    final i = ts.indexWhere(
      (t) => base >= t.from && (t.to == null || base <= t.to!),
    );
    if (i < 0) return (amount: 0, steps: steps);
    final amount = (base * ts[i].rate / 100).round();
    return (
      amount: amount,
      steps: [(tier: i + 1, part: base, rate: ts[i].rate, amount: amount)],
    );
  }
  var amount = 0;
  for (var i = 0; i < ts.length; i++) {
    final t = ts[i];
    final top = t.to == null || base < t.to! ? base : t.to!;
    final part = top - t.from;
    if (part > 0) {
      final a = (part * t.rate / 100).round();
      amount += a;
      steps.add((tier: i + 1, part: part, rate: t.rate, amount: a));
    }
  }
  return (amount: amount, steps: steps);
}

/// Bậc đang đứng — như API `tierLevel`.
({int tier, int of, double rate})? tierLevel(
  List<CommissionTier> tiers,
  double base,
) {
  final ts = tiers.where((t) => t.rate > 0).toList();
  if (ts.isEmpty) return null;
  var i = ts.indexWhere((t) => t.to != null && t.to! > base);
  if (i < 0) i = ts.length - 1;
  return (tier: i + 1, of: ts.length, rate: ts[i].rate);
}

/// Một phần của "Tính thử".
typedef PreviewPart = ({String title, String detail, int amount});

/// "Tính thử": hoa hồng + thưởng cho một bộ số tự nhập. Thưởng dẫn đầu cần so
/// với cả đội nên không tính ở đây.
({int total, List<PreviewPart> parts}) previewCommission(
  Map<String, dynamic>? c, {
  required Map<String, double> values,
  required double score,
  Map<String, double> targets = const {},
}) {
  if (c == null) return (total: 0, parts: const []);
  final parts = <PreviewPart>[];
  for (final l in commissionLines(c)) {
    final metric = '${l['metric']}';
    final tiers = tiersOf(l);
    final base = values[metric] ?? 0;
    final r = tierCommission('${l['mode']}', tiers, base);
    final lv = tierLevel(tiers, base);
    parts.add((
      title: commissionLineLabel(metric),
      detail: lv == null ? '' : 'Mức ${lv.tier} · ${_pct(lv.rate)}%',
      amount: r.amount,
    ));
  }
  final sb = _mn(c['score_bonus']);
  if (sb != null) {
    final marks = [
      for (final m in _l(sb['marks']))
        (at: _d(m['at']), amount: _d(m['amount']).round()),
    ].where((m) => m.at > 0).toList()..sort((a, b) => a.at.compareTo(b.at));
    final hit = marks.where((m) => score >= m.at).toList();
    final amount = hit.isEmpty
        ? 0
        : sb['mode'] == 'sum'
        ? hit.fold<int>(0, (s, m) => s + m.amount)
        : hit.last.amount;
    parts.add((
      title: 'Thưởng đạt KPI',
      detail: hit.isEmpty
          ? 'Chưa tới mốc ${_pct(marks.firstOrNull?.at ?? 0)} điểm'
          : 'Mốc ${_pct(hit.last.at)} điểm',
      amount: amount,
    ));
  }
  for (final t in _l(c['target_bonus'])) {
    final metric = '${t['metric']}';
    final target = targets[metric] ?? 0;
    final hit = target > 0 && (values[metric] ?? 0) >= target;
    parts.add((
      title: 'Đạt chỉ tiêu ${commissionMetricLabel(metric).toLowerCase()}',
      detail: target > 0 ? '' : 'Chưa có chỉ tiêu',
      amount: hit ? _d(t['amount']).round() : 0,
    ));
  }
  return (total: parts.fold(0, (s, p) => s + p.amount), parts: parts);
}

String _pct(double v) {
  final s = v == v.roundToDouble()
      ? '${v.round()}'
      : v.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  return s.replaceAll('.', ',');
}

// ── Chữ tóm tắt ──────────────────────────────────────────────────────────────

/// "3 mức, 3% – 7%" của một dòng %.
String tiersSummary(List<CommissionTier> tiers) {
  final rates = [
    for (final t in tiers)
      if (t.rate > 0) t.rate,
  ];
  if (rates.isEmpty) return 'Chưa có mức';
  final lo = rates.reduce((a, b) => a < b ? a : b);
  final hi = rates.reduce((a, b) => a > b ? a : b);
  final pct = lo == hi ? '${_pct(lo)}%' : '${_pct(lo)}% – ${_pct(hi)}%';
  return '${rates.length} mức, $pct';
}

/// Dòng tóm tắt công thức trong danh sách (artifact màn `ds`): "% Lợi nhuận
/// lũy tiến 3 mức · thưởng đạt KPI · thưởng dẫn đầu". `null` = không có.
String? commissionSummary(Map<String, dynamic>? c) {
  if (c == null) return null;
  final parts = <String>[
    for (final l in commissionLines(c))
      () {
        final n = tiersOf(l).where((t) => t.rate > 0).length;
        final mode = l['mode'] == 'flat' ? 'theo mức đạt' : 'lũy tiến';
        return '${commissionLineLabel('${l['metric']}')} $mode $n mức';
      }(),
    if (c['score_bonus'] is Map) 'thưởng đạt KPI',
    if (_l(c['target_bonus']).isNotEmpty) 'thưởng đạt chỉ tiêu',
    if (c['lead_bonus'] is Map) 'thưởng dẫn đầu',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
