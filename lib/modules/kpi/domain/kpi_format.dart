import 'package:intl/intl.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/formatters.dart';
import 'kpi_models.dart';

/// Định dạng KPI: tiền luôn đủ số (`12.500.000đ`, D14), kỳ `YYYY-MM`, nhãn
/// chỉ số, loại thưởng / phạt.
abstract final class KpiFormat {
  static final _number = NumberFormat.decimalPattern('vi_VN');

  /// Dấu trừ thật (U+2212) như artifact — không nhầm với gạch nối.
  static const minus = '−';

  /// `6500000` → `6.500.000đ`.
  static String money(num amount) => '${_number.format(amount.round())}đ';

  /// `+300.000đ` / `−300.000đ`.
  static String signedMoney(num amount) =>
      amount < 0 ? '$minus${money(-amount)}' : '+${money(amount)}';

  /// Số đếm / điểm: nguyên thì không phần lẻ, lẻ thì một chữ số (`12,5`).
  static String number(num v) {
    final d = v.toDouble();
    if (d == d.roundToDouble()) return _number.format(d.round());
    return NumberFormat('#,##0.#', 'vi_VN').format(d);
  }

  /// Giá trị theo đơn vị chỉ số.
  static String value(num v, String unit) => switch (unit) {
    'money' => money(v),
    'percent' => '${number(v)}%',
    _ => number(v),
  };

  /// Có dấu, theo đơn vị (dòng bằng chứng).
  static String signedValue(num v, String unit) =>
      v < 0 ? '$minus${value(-v, unit)}' : '+${value(v, unit)}';

  /// % hoàn thành làm tròn (`97%`).
  static String pct(num v) => '${v.round()}%';

  // ---- Kỳ ----

  static String ym(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}';

  static String shift(String ym, int delta) {
    final p = ym.split('-');
    final y = int.tryParse(p.first) ?? 2026;
    final m = int.tryParse(p.length > 1 ? p[1] : '') ?? 1;
    return KpiFormat.ym(DateTime(y, m + delta));
  }

  /// `2026-11` → `11/2026`.
  static String monthShort(String ym) {
    final p = ym.split('-');
    return p.length < 2 ? ym : '${p[1]}/${p[0]}';
  }

  /// `2026-11` → `Tháng 11/2026`.
  static String monthLabel(String ym) => 'Tháng ${monthShort(ym)}';

  /// `2026-11` → `tháng 11`.
  static String monthWord(String ym) {
    final p = ym.split('-');
    return p.length < 2 ? ym : 'tháng ${int.tryParse(p[1]) ?? p[1]}';
  }

  static String dayMonth(DateTime t) => Formatters.dayMonth(t);

  static String time(DateTime t) => Formatters.time(t);

  // ---- Chỉ số ----

  /// Tên dự phòng khi chưa đọc được danh mục (`/kpi/metrics`).
  static Map<String, String> get _labels => {
    'sales.revenue': 'Doanh thu',
    'sales.revenue_new': 'Doanh thu khách mới',
    'sales.revenue_old': 'Doanh thu khách cũ',
    'sales.profit': 'Lợi nhuận',
    'sales.profit_new': 'Lợi nhuận khách mới',
    'sales.profit_old': 'Lợi nhuận khách cũ',
    'sales.contacted': 'Khách tiếp cận',
    'sales.quotes': 'Báo giá',
    'work.points': 'Điểm việc',
    'work.delivered': '${Vocab.unitCap} giao',
    'work.trees_approved': '${Vocab.unitCap} duyệt',
    'work.refurb_approved': '${Vocab.unitCap} ${Vocab.refurb} duyệt',
  };

  /// Danh từ đơn vị đếm ("43 / 50 cây").
  static Map<String, String> get _nouns => {
    'work.trees_approved': Vocab.unit,
    'work.refurb_approved': Vocab.unit,
    'work.delivered': Vocab.unit,
    'work.points': 'điểm',
    'sales.contacted': 'khách',
    'sales.quotes': 'báo giá',
  };

  static KpiMetric metric(String key, Map<String, KpiMetric> catalog) =>
      catalog[key] ??
      KpiMetric(
        key: key,
        label: _labels[key] ?? key,
        unit: key.startsWith('sales.revenue') || key.startsWith('sales.profit')
            ? 'money'
            : 'count',
      );

  static String noun(String metric) => _nouns[metric] ?? '';

  /// `43 / 50 cây`, `412.500.000đ / 450.000.000đ`.
  static String withNoun(num v, KpiMetric m) {
    final n = noun(m.key);
    return n.isEmpty ? value(v, m.unit) : '${value(v, m.unit)} $n';
  }

  // ---- Mốc thưởng ----

  /// `Mốc 95%` (theo %), `Mốc 40 cây` (theo chỉ số).
  static String tier(num at, KpiReward r) {
    if (r.byPercent) return 'Mốc ${number(at)}%';
    final n = noun(r.metric ?? '');
    return n.isEmpty ? 'Mốc ${number(at)}' : 'Mốc ${number(at)} $n';
  }

  /// `Thêm 3% lên mốc 100%`, `Thêm 7 cây tới mốc 50`.
  static String nextStep(KpiStep s, KpiReward r) {
    if (r.byPercent) {
      return 'Thêm ${number(s.need)}% lên mốc ${number(s.at)}%';
    }
    final n = noun(r.metric ?? '');
    final need = n.isEmpty ? number(s.need) : '${number(s.need)} $n';
    return 'Thêm $need tới mốc ${number(s.at)}';
  }

  // ---- Thưởng / phạt ----

  static const penaltyKinds = ['customer_defect', 'rework', 'late', 'penalty'];

  static String kindLabel(String kind) => switch (kind) {
    'bonus' => 'Thưởng',
    'penalty' => 'Phạt khác',
    'customer_defect' => 'Khách báo lỗi',
    'rework' => 'Làm lại',
    'late' => 'Trễ hạn',
    'qc_error' => 'Lỗi kiểm tra',
    'feedback_fail' => 'Phản hồi lỗi',
    _ => kind,
  };

  /// Nhãn chip lý do trong sheet (ngắn hơn: "Khác").
  static String reasonChip(String kind) =>
      kind == 'penalty' ? 'Khác' : kindLabel(kind);

  /// Số tiền của một lần thưởng / phạt: ghi trên điều chỉnh, không thì theo
  /// danh mục của chỉ tiêu. Phạt là số âm.
  static int adjustmentAmount(KpiAdjustment a, KpiPlanDetail plan) {
    final v = a.amount ?? plan.ruleAmount(a.kind);
    return a.isBonus ? v : -v;
  }

  /// Nhãn nguồn của dòng bằng chứng.
  static String sourceLabel(String? type) => switch (type) {
    'task' => 'Việc',
    'order' || 'sales_order' => 'Đơn hàng',
    'payment' || 'order_payment' => 'Khoản thu',
    'quote' => 'Báo giá',
    'customer' || 'contact' => 'Khách hàng',
    _ => 'Dòng sổ',
  };
}
