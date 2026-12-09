import 'finance_models.dart';

/// Danh mục chuẩn, tiện ích gợi ý lịch sử 3 tháng và dữ liệu mẫu dùng riêng cho Demo Mode / Unit Test.
abstract final class FinanceSeedCatalog {
  /// 5 mẫu khoản cố định chuẩn (khớp `DefaultFinanceCatalog::RECURRING_TEMPLATES` trên API).
  static const List<RecurringTemplateMeta> defaultRecurringTemplates = [
    RecurringTemplateMeta(
      key: 'chi_phi_kho',
      title: 'Chi phí kho',
      seedKey: 'thue_kho',
      groupName: 'Thuê kho',
    ),
    RecurringTemplateMeta(
      key: 'dien_nuoc',
      title: 'Điện nước',
      seedKey: 'dien_nuoc',
      groupName: 'Điện nước & tiện ích',
    ),
    RecurringTemplateMeta(
      key: 'lai_vay',
      title: 'Lãi vay',
      seedKey: 'lai_vay',
      groupName: 'Lãi vay',
    ),
    RecurringTemplateMeta(
      key: 'ke_toan_dich_vu',
      title: 'Dịch vụ kế toán',
      seedKey: 'thue_phi',
      groupName: 'Thuế & phí',
    ),
  ];

  static const List<ExpenseGroup> defaultGroups = [
    ExpenseGroup(
      id: 'op',
      name: 'Kho bãi & vận hành',
      color: '#0A7D76',
      sortOrder: 1,
    ),
    ExpenseGroup(
      id: 'pe',
      name: 'Nhân sự & tiền lương',
      color: '#2563EB',
      sortOrder: 2,
    ),
    ExpenseGroup(
      id: 'fn',
      name: 'Lãi vay & tài chính',
      color: '#7C3AED',
      sortOrder: 3,
    ),
    ExpenseGroup(
      id: 'ad',
      name: 'Kế toán & hành chính',
      color: '#64748B',
      sortOrder: 4,
    ),
    ExpenseGroup(
      id: 'mk',
      name: 'Tiếp thị & bán hàng',
      color: '#D97706',
      sortOrder: 5,
    ),
    ExpenseGroup(
      id: 'sw',
      name: 'Phần mềm & tên miền',
      color: '#1D4ED8',
      sortOrder: 6,
    ),
    ExpenseGroup(
      id: 'ot',
      name: 'Chi phí khác',
      color: '#94A3B8',
      sortOrder: 7,
    ),
  ];

  static const List<MoneyAccount> defaultAccounts = [
    MoneyAccount(
      id: 'acc_bank',
      name: 'TK ngân hàng',
      kind: MoneyAccountKind.bank,
      sortOrder: 1,
    ),
    MoneyAccount(
      id: 'acc_cash',
      name: 'Tiền mặt',
      kind: MoneyAccountKind.cash,
      sortOrder: 2,
    ),
    MoneyAccount(
      id: 'acc_wallet',
      name: 'Tiền ứng',
      kind: MoneyAccountKind.advance,
      sortOrder: 3,
    ),
  ];

  /// Tạo danh sách chip gợi ý trên bàn phím từ tháng gần nhất (không hiển thị cố định 3 tháng).
  static List<({String label, int amount})> buildHistoryChips(
    List<({String monthLabel, int amount})>? history,
  ) {
    if (history == null || history.isEmpty) return const [];
    final latest = history.last;
    return [
      (
        label:
            '${latest.monthLabel} · ${FinanceMonthUtils.formatNumber(latest.amount)}',
        amount: latest.amount,
      ),
    ];
  }

  static String nameForGroupId(String groupId) {
    for (final g in defaultGroups) {
      if (g.id == groupId) return g.name;
    }
    return 'Khác';
  }

  static String colorForGroupId(String groupId) {
    for (final g in defaultGroups) {
      if (g.id == groupId) return g.color;
    }
    return '#94A3B8';
  }
}
