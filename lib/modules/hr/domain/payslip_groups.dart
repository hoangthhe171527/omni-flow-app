import 'hr_models.dart';

/// Nhóm khoản thu nhập trên phiếu lương, kèm ứng dụng sinh ra số (artifact
/// tách hoa hồng/KPI/phụ cấp, duyệt 10/12/2026): người nhận lương biết khoản
/// nào do Nhân sự cài, khoản nào tự tính từ Bán hàng / Công việc.
enum PayslipGroup {
  /// Lương theo công, tăng ca, bốc cont.
  base('Lương và công', null),

  /// Trách nhiệm, ăn trưa, xăng xe, chuyên cần, khoản tự thêm, bảo hành, khác.
  allowance('Phụ cấp', 'Nhân sự'),

  /// Hoa hồng — tự tính khi chốt KPI tháng (nguồn `crm`).
  commission('Hoa hồng', 'Bán hàng'),

  /// Thưởng KPI đội — tự tính khi chốt KPI tháng (nguồn `tasks`).
  kpi('Thưởng KPI', 'Công việc');

  const PayslipGroup(this.title, this.source);

  final String title;

  /// Ứng dụng nơi cài khoản này; `null` = không ghi.
  final String? source;
}

/// Mã dòng của `PayrollCalculator::explain` (omni-flow-api) → nhóm. Mã lạ
/// (khoản tự thêm) vào Phụ cấp.
PayslipGroup payslipGroupOf(String code) => switch (code) {
  'L' || 'N' || 'O' => PayslipGroup.base,
  'HH' => PayslipGroup.commission,
  'V' => PayslipGroup.kpi,
  _ => PayslipGroup.allowance,
};

/// Dòng thu nhập theo nhóm, giữ thứ tự nhóm và thứ tự dòng; nhóm rỗng bị bỏ.
List<(PayslipGroup, List<PayLine>)> groupIncome(List<PayLine> income) => [
  for (final g in PayslipGroup.values)
    if (income.any((l) => payslipGroupOf(l.code) == g))
      (
        g,
        [
          for (final l in income)
            if (payslipGroupOf(l.code) == g) l,
        ],
      ),
];
