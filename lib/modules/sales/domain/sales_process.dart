import 'package:flutter/foundation.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/json.dart';

/// Một bước bán hàng công ty viết (`GET /sales/process` → `steps[]`).
@immutable
class SalesProcessStep {
  const SalesProcessStep({
    required this.name,
    this.work = '',
    this.owner = '',
    this.where = '',
    this.deadline = '',
    this.note = '',
  });

  factory SalesProcessStep.fromJson(Map<String, dynamic> j) => SalesProcessStep(
    name: j.str('name') ?? '',
    work: j.str('work') ?? '',
    owner: j.str('owner') ?? '',
    where: j.str('where') ?? '',
    deadline: j.str('deadline') ?? '',
    note: j.str('note') ?? '',
  );

  final String name;
  final String work;
  final String owner;

  /// "Cập nhật trong app": màn / mục nơi ghi bước này.
  final String where;
  final String deadline;
  final String note;
}

/// Mốc ghi công hoa hồng (`settings.sales.count_when`).
enum SalesCountWhen {
  confirm('Đơn đã chốt'),
  deliver('Đơn đã giao'),
  paid('Đơn đã thu đủ tiền');

  const SalesCountWhen(this.label);
  final String label;

  static SalesCountWhen? parse(Object? v) =>
      SalesCountWhen.values.where((w) => w.name == v).firstOrNull;
}

/// `GET /sales/process`: [steps] null = công ty chưa sửa → dùng
/// [defaultSalesSteps]; [countWhen] null = API chưa gửi khoá.
@immutable
class SalesProcess {
  const SalesProcess({this.steps, this.countWhen});

  factory SalesProcess.fromJson(Map<String, dynamic> j) {
    final raw = j['steps'];
    return SalesProcess(
      steps: raw is List
          ? [
              for (final s in raw)
                if (s is Map) SalesProcessStep.fromJson(s.cast()),
            ]
          : null,
      countWhen: SalesCountWhen.parse(j['count_when']),
    );
  }

  final List<SalesProcessStep>? steps;
  final SalesCountWhen? countWhen;

  /// Bước đang dùng: của công ty nếu đã sửa, không thì mẫu mặc định.
  List<SalesProcessStep> get effectiveSteps {
    final s = steps;
    return s != null && s.isNotEmpty ? s : defaultSalesSteps();
  }
}

/// Mẫu 6 bước mặc định — chép `crm.json` `salesProcess.default` của web, từ
/// "đàn / hàng" theo gói ngành ([Vocab.goods]).
List<SalesProcessStep> defaultSalesSteps() {
  final g = Vocab.goods;
  return [
    SalesProcessStep(
      name: 'Tiếp nhận khách',
      work:
          'Hỏi nhu cầu, ngân sách, nơi đặt $g. Lưu tên và số điện thoại khách.',
      owner: 'Sale',
      where: 'Khách hàng hoặc Tiềm năng',
      deadline: 'Trong ngày nhận tin',
      note: 'Không lưu số điện thoại thì không chăm sóc lại được.',
    ),
    SalesProcessStep(
      name: 'Tư vấn, báo giá',
      work: 'Chọn $g còn trong Tồn kho, báo giá lẻ hoặc sỉ theo Bảng giá.',
      owner: 'Sale',
      where: 'Báo giá',
      deadline: 'Trước khi hẹn khách xem $g',
      note:
          'Kiểm tra $g còn hàng và tình trạng ${Vocab.refurb} trước khi báo giá.',
    ),
    const SalesProcessStep(
      name: 'Chốt đơn',
      work: 'Tạo đơn cho khách, thu tiền cọc.',
      owner: 'Sale',
      where: 'Tạo đơn',
      deadline: 'Ngay khi khách đồng ý mua',
      note: 'Đơn phải đúng người bán thì mới được tính hoa hồng.',
    ),
    const SalesProcessStep(
      name: 'Thu tiền',
      work: 'Ghi từng lần khách trả: chuyển khoản, tiền mặt hoặc công nợ.',
      owner: 'Sale',
      where: 'Đơn hàng › Thu tiền',
      deadline: 'Ngay khi nhận tiền',
      note: 'Thiếu lần thu thì đơn không được tính là đã thu đủ.',
    ),
    SalesProcessStep(
      name: 'Chuẩn bị, giao hàng',
      work: 'Kiểm tra $g trước khi giao, hẹn lịch, giao và lắp đặt.',
      owner: 'Sale, kỹ thuật, vận chuyển',
      where: 'Đơn hàng › Giao hàng',
      deadline: 'Theo lịch hẹn với khách',
      note: 'Giao xong phải bấm Đã giao.',
    ),
    const SalesProcessStep(
      name: 'Hậu mãi',
      work: 'Hướng dẫn sử dụng, ghi thông tin bảo hành, xin khách đánh giá.',
      owner: 'Sale',
      where: 'Bảo hành',
      deadline: 'Trong 7 ngày sau khi giao',
    ),
  ];
}

// ── Quy định lương ──────────────────────────────────────────────────────────

/// Họ chỉ số của một dòng: lợi nhuận hay doanh thu.
enum SalesFamily {
  profit('lợi nhuận'),
  revenue('doanh thu');

  const SalesFamily(this.noun);
  final String noun;

  static SalesFamily of(String metric) =>
      metric.startsWith('sales.profit') ? profit : revenue;
}

/// Một bậc hoa hồng: từ [from] tới [to] (null = trở lên) được [rate]%.
typedef SalesTier = ({double from, double? to, double rate});

/// Một dòng hoa hồng: lũy tiến từng phần (`prog`) hay cả phần một mức
/// (`flat`).
typedef SalesCommissionLine = ({
  SalesFamily family,
  bool progressive,
  List<SalesTier> tiers,
});

/// Một mục tiêu như [KpiGoal] (sales không phụ thuộc kiểu của KPI ở tầng
/// miền: màn chuyển đổi khi đọc).
typedef SalesGoal = ({
  String metric,
  double target,
  double value,
  double weight,
});

/// Quy định lương của một chỉ tiêu cá nhân (dòng bảng kỳ hoặc mục `/kpi/my`)
/// — bản Dart của web `salaryRules` (`crm/application/sales-process.ts`).
/// Không tự đặt số: mọi con số lấy từ công thức đã lưu (`commission_rule`) và
/// mục tiêu của chỉ tiêu.
@immutable
class SalaryRules {
  const SalaryRules({
    required this.lines,
    required this.revenueTarget,
    required this.profitTarget,
    required this.score,
    required this.scoreCap,
    required this.marks,
    required this.marksSum,
    required this.marksAllZero,
    required this.targetBonus,
    required this.lead,
  });

  static final _salesFamily = RegExp(r'^sales\.(revenue|profit)(_(new|old))?$');

  factory SalaryRules.of({
    required List<SalesGoal> goals,
    Map<String, dynamic>? rule,
    double? scoreCap,
  }) {
    final lines = <SalesCommissionLine>[
      for (final l in rule?.mapList('lines') ?? const <Map<String, dynamic>>[])
        (
          family: SalesFamily.of(l.str('metric') ?? ''),
          progressive: l.str('mode') != 'flat',
          tiers: [
            for (final t in l.mapList('tiers'))
              if ((t.dbl('rate') ?? 0) > 0)
                (
                  from: t.dbl('from') ?? 0,
                  to: t.dbl('to'),
                  rate: t.dbl('rate')!,
                ),
          ],
        ),
    ]..sort((a, b) => a.family.index.compareTo(b.family.index));

    final real = goals
        .where((g) => g.target > 0 && !g.metric.endsWith('_gross'))
        .toList();
    final other = real.any((g) => !_salesFamily.hasMatch(g.metric));
    double weightOf(SalesFamily f) => real
        .where(
          (g) =>
              SalesFamily.of(g.metric) == f && _salesFamily.hasMatch(g.metric),
        )
        .fold(0.0, (s, g) => s + g.weight);
    final wRev = weightOf(SalesFamily.revenue);
    final wProf = weightOf(SalesFamily.profit);
    final wSum = wRev + wProf;
    final revPct = wSum > 0 ? (wRev / wSum * 100).round() : 0;
    final SalesScore? score = real.isEmpty
        ? null
        : other
        ? const SalesScore.table()
        : wSum > 0
        ? SalesScore.weights(revenue: revPct, profit: 100 - revPct)
        : null;

    final bonus = rule?['score_bonus'];
    final marksRaw = bonus is Map
        ? bonus.cast<String, dynamic>().mapList('marks')
        : const <Map<String, dynamic>>[];
    final lead = rule?['lead_bonus'];
    final leadMap = lead is Map ? lead.cast<String, dynamic>() : null;
    final leadAmount = leadMap?.intOr('amount') ?? 0;

    return SalaryRules(
      lines: lines,
      revenueTarget: goalTarget(goals, SalesFamily.revenue),
      profitTarget: goalTarget(goals, SalesFamily.profit),
      score: score,
      scoreCap: scoreCap,
      marks: [
        for (final m in marksRaw)
          if ((m.dbl('at') ?? 0) > 0)
            (at: m.dbl('at')!, amount: m.intOr('amount')),
      ],
      marksSum: bonus is Map && bonus['mode'] == 'sum',
      marksAllZero:
          marksRaw.isNotEmpty && marksRaw.every((m) => m.intOr('amount') == 0),
      targetBonus: [
        for (final b
            in rule?.mapList('target_bonus') ?? const <Map<String, dynamic>>[])
          if (b.intOr('amount') > 0)
            (
              family: SalesFamily.of(b.str('metric') ?? ''),
              amount: b.intOr('amount'),
            ),
      ],
      lead: leadMap != null && leadAmount > 0
          ? (
              family: SalesFamily.of(leadMap.str('by') ?? ''),
              amount: leadAmount,
              needTarget: leadMap.flag('need_target'),
            )
          : null,
    );
  }

  /// Bậc hoa hồng, lợi nhuận trước doanh thu; rỗng = chỉ tiêu không có công
  /// thức hoa hồng.
  final List<SalesCommissionLine> lines;
  final double? revenueTarget;
  final double? profitTarget;
  final SalesScore? score;
  final double? scoreCap;
  final List<({double at, int amount})> marks;

  /// `sum` = cộng tất cả mốc đạt; không thì lấy mốc cao nhất.
  final bool marksSum;

  /// Mọi mốc thưởng đang 0 đ.
  final bool marksAllZero;
  final List<({SalesFamily family, int amount})> targetBonus;
  final ({SalesFamily family, int amount, bool needTarget})? lead;
}

/// Điểm KPI: theo bảng chỉ tiêu KPI, hoặc % doanh thu + % lợi nhuận.
@immutable
class SalesScore {
  const SalesScore.table() : table = true, revenue = 0, profit = 0;
  const SalesScore.weights({required this.revenue, required this.profit})
    : table = false;

  final bool table;
  final int revenue;
  final int profit;
}

/// Tổng chỉ tiêu của một họ (bỏ `_gross`), như web `goalProgress().target`;
/// null khi không có hoặc ≤ 0.
double? goalTarget(List<SalesGoal> goals, SalesFamily family) {
  final prefix = 'sales.${family.name}';
  final mine = goals.where(
    (g) =>
        (g.metric == prefix || g.metric.startsWith('${prefix}_')) &&
        !g.metric.endsWith('_gross'),
  );
  final target = mine.fold(0.0, (s, g) => s + g.target);
  return mine.isEmpty || target <= 0 ? null : target;
}
