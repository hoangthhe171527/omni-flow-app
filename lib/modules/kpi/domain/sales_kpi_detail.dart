/// Bảng KPI chi tiết của sale (Bán hàng mới Đợt 2b, API #317). Bảng = bộ
/// `goals` của chỉ tiêu cá nhân: mỗi dòng bật là một mục tiêu {chỉ số, chỉ
/// tiêu, trọng số}. Bản port 1:1 của web `crm/application/sales-kpi-detail.ts`:
///  - Doanh thu / Lợi nhuận lấy chỉ tiêu ở mục "Chỉ tiêu tháng" (ô Mới / Cũ
///    riêng của người giữ nguyên khi áp nhóm);
///  - trọng số các dòng bật cộng đủ 100 (khi > 1 mục tiêu);
///  - chỉ tiêu 0 chỉ cho chỉ số "càng ít càng tốt".
library;

typedef DetailGroup = ({String key, String label, List<String> metrics});

const detailGroups = <DetailGroup>[
  (
    key: 'result',
    label: 'Kết quả kinh doanh',
    metrics: [
      'sales.revenue',
      'sales.profit',
      'sales.margin',
      'sales.orders',
      'sales.aov',
    ],
  ),
  (
    key: 'customers',
    label: 'Phát triển khách hàng',
    metrics: [
      'sales.first_buyers_dealer',
      'sales.first_buyers_retail',
      'sales.first_buyers_ctv',
      'sales.repeat_buyers',
    ],
  ),
  (key: 'collect', label: 'Thu tiền', metrics: ['sales.collect_rate']),
  (
    key: 'activity',
    label: 'Hoạt động bán hàng',
    metrics: [
      'sales.leads',
      'sales.quotes',
      'sales.quote_rate',
      'sales.contacted_old',
    ],
  ),
  (
    key: 'discipline',
    label: 'Kỷ luật bán hàng',
    metrics: ['sales.below_floor', 'sales.hold_overdue'],
  ),
];

final detailMetrics = [for (final g in detailGroups) ...g.metrics];

const detailLabels = {
  'sales.revenue': 'Doanh thu',
  'sales.profit': 'Lợi nhuận gộp',
  'sales.margin': 'Biên lợi nhuận',
  'sales.orders': 'Số đơn hàng',
  'sales.aov': 'Giá trị trung bình mỗi đơn',
  'sales.first_buyers_dealer': 'Khách mới có đơn · Đại lý',
  'sales.first_buyers_retail': 'Khách mới có đơn · Khách lẻ',
  'sales.first_buyers_ctv': 'Khách mới có đơn · Giáo viên, CTV',
  'sales.repeat_buyers': 'Khách cũ mua lại',
  'sales.collect_rate': 'Tỉ lệ thu tiền đơn đã giao',
  'sales.leads': 'Tiềm năng mới',
  'sales.quotes': 'Báo giá đã lập',
  'sales.quote_rate': 'Tỉ lệ chốt báo giá',
  'sales.contacted_old': 'Lượt chăm sóc sau bán',
  'sales.below_floor': 'Đơn bán dưới giá sàn',
  'sales.hold_overdue': 'Đơn giữ hàng quá hạn chưa cọc',
};

const _firstBuyerHint = 'Đơn đầu tiên của khách do sale này bán trong tháng';

const detailHints = {
  'sales.revenue': 'Theo chỉ tiêu doanh thu ở trên',
  'sales.profit': 'Theo chỉ tiêu lợi nhuận ở trên',
  'sales.margin': 'Lợi nhuận ÷ doanh thu',
  'sales.first_buyers_dealer': _firstBuyerHint,
  'sales.first_buyers_retail': _firstBuyerHint,
  'sales.first_buyers_ctv': _firstBuyerHint,
  'sales.repeat_buyers': 'Khách đã mua từ tháng trước, tháng này mua tiếp',
  'sales.collect_rate': 'Tiền đã thu ÷ giá trị các đơn giao trong tháng',
  'sales.quote_rate': 'Báo giá khách đồng ý ÷ báo giá đã lập',
  'sales.contacted_old':
      'Gọi, nhắn, gặp khách đã mua (mỗi khách mỗi ngày một lượt)',
  'sales.below_floor': 'Càng ít càng tốt',
  'sales.hold_overdue': 'Càng ít càng tốt',
};

/// Đơn vị của dòng: `money` / `percent` / `count`.
String detailUnit(String m) => switch (m) {
  'sales.revenue' || 'sales.profit' || 'sales.aov' => 'money',
  'sales.margin' || 'sales.collect_rate' || 'sales.quote_rate' => 'percent',
  _ => 'count',
};

/// Chữ đơn vị của chỉ tiêu đếm ("khách", "đơn", "lượt").
String detailCountUnit(String m) => switch (m) {
  'sales.first_buyers_dealer' ||
  'sales.first_buyers_retail' ||
  'sales.first_buyers_ctv' ||
  'sales.repeat_buyers' => 'khách',
  'sales.contacted_old' => 'lượt',
  'sales.leads' => 'tiềm năng',
  'sales.quotes' => 'báo giá',
  _ => 'đơn',
};

/// Chỉ số "càng ít càng tốt": chỉ tiêu được đặt 0.
const detailDown = {'sales.below_floor', 'sales.hold_overdue'};

/// Dòng lấy chỉ tiêu ở mục "Chỉ tiêu tháng".
const targetFromAbove = {'sales.revenue', 'sales.profit'};

/// Dòng cần lợi nhuận (ẩn khi công ty chưa bật lợi nhuận).
const needsProfit = {'sales.profit', 'sales.margin'};

class DetailRow {
  DetailRow({this.on = true, this.target, this.weight});

  bool on;
  double? target;
  double? weight;

  DetailRow copy() => DetailRow(on: on, target: target, weight: weight);
}

/// Bản nháp bảng (web `DetailDraft`).
class DetailDraft {
  DetailDraft({this.on = false, Map<String, DetailRow>? rows})
    : rows = rows ?? {};

  bool on;
  final Map<String, DetailRow> rows;

  DetailDraft copy() => DetailDraft(
    on: on,
    rows: {for (final e in rows.entries) e.key: e.value.copy()},
  );

  /// Số dòng đang dùng.
  int get count => rows.values.where((r) => r.on).length;
}

typedef Goal = ({String metric, double target, double weight});

double _round2(double n) => (n * 100).roundToDouble() / 100;

/// Dòng bảng của một mục tiêu: đúng khoá, hoặc họ của ô Mới / Cũ
/// (`sales.revenue_new` → `sales.revenue`).
String? rowOf(String metric) {
  if (detailMetrics.contains(metric)) return metric;
  final family = metric.replaceFirst(RegExp(r'_(new|old)$'), '');
  return family != metric && detailMetrics.contains(family) ? family : null;
}

/// Bảng từ bộ mục tiêu đang lưu: bật khi có dòng ngoài Doanh thu / Lợi nhuận.
DetailDraft detailOfGoals(List<Goal> goals) {
  final rows = <String, DetailRow>{};
  for (final g in goals) {
    final k = rowOf(g.metric);
    if (k == null) continue;
    final cur = rows[k];
    rows[k] = DetailRow(
      target: _round2((cur?.target ?? 0) + g.target),
      weight: _round2((cur?.weight ?? 0) + g.weight),
    );
  }
  return DetailDraft(
    on: rows.keys.any((k) => !targetFromAbove.contains(k)),
    rows: rows,
  );
}

/// Mẫu đề xuất của artifact, cộng đủ 100.
DetailDraft suggestedDetail({required bool withProfit}) {
  DetailRow r(double? target, double weight) =>
      DetailRow(target: target, weight: weight);
  return DetailDraft(
    on: true,
    rows: {
      if (withProfit) ...{
        'sales.revenue': r(null, 35),
        'sales.profit': r(null, 25),
      } else
        'sales.revenue': r(null, 60),
      'sales.first_buyers_dealer': r(2, 10),
      'sales.first_buyers_retail': r(5, 10),
      'sales.first_buyers_ctv': r(1, 5),
      'sales.repeat_buyers': r(2, 5),
      'sales.collect_rate': r(90, 5),
      'sales.contacted_old': r(10, 5),
      'sales.below_floor': r(0, 0),
      'sales.hold_overdue': r(0, 0),
    },
  );
}

/// Tổng trọng số các dòng đang bật.
double weightSum(DetailDraft d) => _round2(
  detailMetrics.fold<double>(0, (s, m) {
    final r = d.rows[m];
    return s + (r != null && r.on ? r.weight ?? 0 : 0);
  }),
);

/// Câu lỗi tổng trọng số (web `bad_weights`).
String badWeightsText(double sum) =>
    'Tổng trọng số các chỉ tiêu đang dùng phải bằng 100% '
    '(đang ${_num(sum)}%).';

String _num(double v) => v == v.roundToDouble()
    ? '${v.round()}'
    : v
          .toStringAsFixed(2)
          .replaceFirst(RegExp(r'0+$'), '')
          .replaceAll('.', ',');

/// Kết quả đổi bảng: [problem] khác `null` = chưa lưu được.
typedef DetailResult = ({String? problem, List<Goal> goals});

/// Bộ mục tiêu từ bảng. [above] = chỉ tiêu Doanh thu / Lợi nhuận ở mục trên
/// (hoặc của mẫu / chỉ tiêu đang có). Lỗi đầu tiên gặp được trả về.
DetailResult goalsOfDetail(DetailDraft d, Map<String, double?> above) {
  DetailResult fail(String p) => (problem: p, goals: const []);
  final goals = <Goal>[];
  for (final m in detailMetrics) {
    final row = d.rows[m];
    if (row == null || !row.on) continue;
    final weight = row.weight ?? 0;
    final label = detailLabels[m] ?? m;
    double target;
    if (targetFromAbove.contains(m)) {
      final a = above[m];
      if (a == null || !(a > 0)) {
        return fail(
          '“$label” lấy chỉ tiêu ở mục Chỉ tiêu tháng: nhập chỉ tiêu ở đó '
          'hoặc bỏ dòng này.',
        );
      }
      target = a;
    } else {
      final t = row.target;
      final ok = t != null && (t > 0 || (t == 0 && detailDown.contains(m)));
      if (!ok) {
        return fail(
          'Nhập mục tiêu cho “$label” (chỉ chỉ tiêu “càng ít càng tốt” mới '
          'đặt được 0).',
        );
      }
      target = t;
    }
    if (weight < 0 || weight > 100) return fail(badWeightsText(weightSum(d)));
    goals.add((metric: m, target: target, weight: _round2(weight)));
  }
  if (goals.isEmpty) return fail('Bật ít nhất một chỉ tiêu.');
  final sum = _round2(goals.fold<double>(0, (s, g) => s + g.weight));
  if (goals.length > 1 && (sum - 100).abs() > 0.01) {
    return fail(badWeightsText(sum));
  }
  if (goals.length == 1) {
    goals[0] = (metric: goals[0].metric, target: goals[0].target, weight: 100);
  }
  return (problem: null, goals: goals);
}

/// Như `PlanShape::mergeGoals` của API (áp mẫu `on_exists=goals`): giữ ô Mới /
/// Cũ riêng của người (`<chỉ số>_new|_old`) cùng chỉ tiêu, chia đều trọng số
/// (phần lẻ vào ô đầu); mục tiêu không có trong bảng bị bỏ.
List<Goal> mergeGoals(List<Goal> table, List<Goal> plan) {
  final out = <Goal>[];
  for (final tg in table) {
    final re = RegExp('^${RegExp.escape(tg.metric)}_(new|old)\$');
    final cells = plan.where((g) => re.hasMatch(g.metric)).toList();
    if (cells.isEmpty) {
      out.add(tg);
      continue;
    }
    final each = (tg.weight * 100 / cells.length).floorToDouble() / 100;
    for (var i = 0; i < cells.length; i++) {
      final w = i == 0 ? _round2(tg.weight - each * (cells.length - 1)) : each;
      out.add((metric: cells[i].metric, target: cells[i].target, weight: w));
    }
  }
  return out;
}

/// Tắt bảng: chỉ còn Doanh thu / Lợi nhuận, trọng số chia đều.
List<Goal> basicGoals(Map<String, double?> above) {
  final ms = [
    for (final m in const ['sales.revenue', 'sales.profit'])
      if ((above[m] ?? 0) > 0) m,
  ];
  return [
    for (final m in ms) (metric: m, target: above[m]!, weight: 100 / ms.length),
  ];
}

/// Tổng chỉ tiêu của một họ chỉ số trong bộ mục tiêu (gộp ô Mới / Cũ);
/// `null` = không có.
double? familyTarget(List<Goal> goals, String m) {
  final gs = goals.where(
    (g) =>
        g.metric == m ||
        (RegExp(r'^.+_(new|old)$').hasMatch(g.metric) &&
            g.metric.replaceFirst(RegExp(r'_(new|old)$'), '') == m),
  );
  return gs.isEmpty ? null : gs.fold<double>(0, (s, g) => s + g.target);
}

/// Mục tiêu từ JSON (`goals` của mẫu / chỉ tiêu).
List<Goal> goalsOfJson(List<Map<String, dynamic>> raw) => [
  for (final g in raw)
    (
      metric: '${g['metric'] ?? ''}',
      target: g['target'] is num ? (g['target'] as num).toDouble() : 0,
      weight: g['weight'] is num ? (g['weight'] as num).toDouble() : 0,
    ),
];

num _n(double v) => v == v.roundToDouble() ? v.round() : v;

/// Mục tiêu → JSON gửi API.
List<Map<String, dynamic>> goalsToJson(List<Goal> goals) => [
  for (final g in goals)
    {'metric': g.metric, 'target': _n(g.target), 'weight': _n(g.weight)},
];

/// Số chỉ tiêu chi tiết của một bộ mục tiêu (danh sách: "10 chỉ tiêu chi
/// tiết"); 0 khi bảng không bật.
int detailCountOf(List<Goal> goals) {
  final d = detailOfGoals(goals);
  return d.on ? d.count : 0;
}
