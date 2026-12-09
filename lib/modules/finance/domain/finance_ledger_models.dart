part of 'finance_models.dart';

/// Tổng hợp theo nhóm trong `summary.by_group`.
@immutable
class LedgerGroupTotal {
  const LedgerGroupTotal({
    required this.groupId,
    this.name,
    this.color,
    this.countsAsExpense = true,
    required this.amount,
    required this.count,
  });

  factory LedgerGroupTotal.fromJson(Map<String, dynamic> json) {
    return LedgerGroupTotal(
      groupId: '${json['group_id'] ?? ''}',
      name: _asNullableString(json['name']),
      color: _asNullableString(json['color']),
      countsAsExpense: json['counts_as_expense'] != false,
      amount: _asInt(json['amount']),
      count: _asInt(json['count']),
    );
  }

  final String groupId;
  final String? name;
  final String? color;
  final bool countsAsExpense;
  final int amount;
  final int count;

  Color get resolvedColor => FinanceMonthUtils.parseHexColor(
    color ?? FinanceSeedCatalog.colorForGroupId(groupId),
  );
  String get resolvedName => (name != null && name!.trim().isNotEmpty)
      ? name!
      : FinanceSeedCatalog.nameForGroupId(groupId);
}

@immutable
class LedgerExcludedSummary {
  const LedgerExcludedSummary({required this.total, required this.count});

  factory LedgerExcludedSummary.fromJson(Map<String, dynamic> json) {
    return LedgerExcludedSummary(
      total: _asInt(json['total']),
      count: _asInt(json['count']),
    );
  }

  final int total;
  final int count;
}

@immutable
class LedgerPrevMonthSummary {
  const LedgerPrevMonthSummary({required this.month, required this.total});

  factory LedgerPrevMonthSummary.fromJson(Map<String, dynamic> json) {
    return LedgerPrevMonthSummary(
      month: '${json['month'] ?? ''}',
      total: _asInt(json['total']),
    );
  }

  final String month;
  final int total;
}

@immutable
class LedgerCashOutSummary {
  const LedgerCashOutSummary({required this.total, required this.earlier});

  factory LedgerCashOutSummary.fromJson(Map<String, dynamic> json) {
    return LedgerCashOutSummary(
      total: _asInt(json['total']),
      earlier: _asInt(json['earlier']),
    );
  }

  final int total;
  final int earlier;
}

/// Tóm tắt cả tháng trong `GET /finance/expenses?month=`.
@immutable
class LedgerSummary {
  const LedgerSummary({
    required this.total,
    required this.paid,
    required this.outstanding,
    required this.count,
    required this.paidCount,
    required this.unpaidCount,
    required this.partialCount,
    this.excluded = const LedgerExcludedSummary(total: 0, count: 0),
    this.byGroup = const [],
    this.prevMonth = const LedgerPrevMonthSummary(month: '', total: 0),
    this.revenue = 0,
    this.cashOut = const LedgerCashOutSummary(total: 0, earlier: 0),
  });

  factory LedgerSummary.fromJson(Map<String, dynamic> json) {
    final rawByGroup = json['by_group'];
    final byGroup = rawByGroup is List
        ? rawByGroup
              .whereType<Map>()
              .map((e) => LedgerGroupTotal.fromJson(e.cast<String, dynamic>()))
              .toList()
        : const <LedgerGroupTotal>[];
    final excludedMap = json['excluded'] is Map
        ? (json['excluded'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final prevMonthMap = json['prev_month'] is Map
        ? (json['prev_month'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final cashOutMap = json['cash_out'] is Map
        ? (json['cash_out'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};

    return LedgerSummary(
      total: _asInt(json['total']),
      paid: _asInt(json['paid']),
      outstanding: _asInt(json['outstanding']),
      count: _asInt(json['count']),
      paidCount: _asInt(json['paid_count']),
      unpaidCount: _asInt(json['unpaid_count']),
      partialCount: _asInt(json['partial_count']),
      excluded: LedgerExcludedSummary.fromJson(excludedMap),
      byGroup: byGroup,
      prevMonth: LedgerPrevMonthSummary.fromJson(prevMonthMap),
      revenue: _asInt(json['revenue']),
      cashOut: LedgerCashOutSummary.fromJson(cashOutMap),
    );
  }

  /// Tự tính `LedgerSummary` lạc quan từ danh sách `items` (khớp `ExpenseSummary.php`),
  /// bảo toàn `prevMonth`, `revenue` và `cashOut` của máy chủ.
  factory LedgerSummary.fromItems({
    required List<ExpenseItem> items,
    required List<ExpenseGroup> groups,
    LedgerPrevMonthSummary prevMonth = const LedgerPrevMonthSummary(
      month: '',
      total: 0,
    ),
    int revenue = 0,
    LedgerCashOutSummary cashOut = const LedgerCashOutSummary(
      total: 0,
      earlier: 0,
    ),
  }) {
    var total = 0;
    var paid = 0;
    var outstanding = 0;
    var count = 0;
    var paidCount = 0;
    var unpaidCount = 0;
    var partialCount = 0;
    var excludedTotal = 0;
    var excludedCount = 0;
    final groupSums = <String, int>{};
    final groupCounts = <String, int>{};
    final groupItemMeta = <String, ExpenseItem>{};

    final groupMap = {for (final g in groups) g.id: g};

    for (final item in items) {
      final grp = groupMap[item.groupId];
      final counts = grp?.countsAsExpense ?? item.countsAsExpense;
      if (!counts) {
        excludedTotal += item.amount;
        excludedCount++;
      } else {
        total += item.amount;
        paid += item.paidTotal;
        outstanding += item.remainingAmount;
        count++;
        if (item.isPaid) {
          paidCount++;
        } else if (item.isPartial) {
          partialCount++;
        } else {
          unpaidCount++;
        }
      }
      groupSums[item.groupId] = (groupSums[item.groupId] ?? 0) + item.amount;
      groupCounts[item.groupId] = (groupCounts[item.groupId] ?? 0) + 1;
      groupItemMeta.putIfAbsent(item.groupId, () => item);
    }

    final byGroup =
        <LedgerGroupTotal>[
          for (final entry in groupSums.entries)
            LedgerGroupTotal(
              groupId: entry.key,
              name:
                  groupMap[entry.key]?.name ??
                  groupItemMeta[entry.key]?.groupName ??
                  FinanceSeedCatalog.nameForGroupId(entry.key),
              color:
                  groupMap[entry.key]?.color ??
                  groupItemMeta[entry.key]?.groupColor ??
                  FinanceSeedCatalog.colorForGroupId(entry.key),
              countsAsExpense:
                  groupMap[entry.key]?.countsAsExpense ??
                  groupItemMeta[entry.key]?.countsAsExpense ??
                  true,
              amount: entry.value,
              count: groupCounts[entry.key] ?? 1,
            ),
        ]..sort((a, b) {
          final c = b.amount.compareTo(a.amount);
          return c != 0 ? c : a.resolvedName.compareTo(b.resolvedName);
        });

    return LedgerSummary(
      total: total,
      paid: paid,
      outstanding: outstanding,
      count: count,
      paidCount: paidCount,
      unpaidCount: unpaidCount,
      partialCount: partialCount,
      excluded: LedgerExcludedSummary(
        total: excludedTotal,
        count: excludedCount,
      ),
      byGroup: byGroup,
      prevMonth: prevMonth,
      revenue: revenue,
      cashOut: cashOut,
    );
  }

  final int total;
  final int paid;
  final int outstanding;
  final int count;
  final int paidCount;
  final int unpaidCount;
  final int partialCount;
  final LedgerExcludedSummary excluded;
  final List<LedgerGroupTotal> byGroup;
  final LedgerPrevMonthSummary prevMonth;
  final int revenue;
  final LedgerCashOutSummary cashOut;

  int get owedCount => unpaidCount + partialCount;

  double get paidRatio => total > 0 ? (paid / total).clamp(0.0, 1.0) : 1.0;

  /// Thông tin pill so sánh với tháng liền trước (`+8% vs T10` hoặc `−14% vs T10`).
  ({String text, bool isIncrease})? get deltaPill {
    if (prevMonth.total <= 0 || total <= 0 || prevMonth.month.isEmpty) {
      return null;
    }
    final diff = total - prevMonth.total;
    final dp = (diff.abs() / prevMonth.total * 100).round();
    final prevNum = FinanceMonthUtils.monthNumberOf(prevMonth.month);
    final sign = diff >= 0 ? '+' : '−';
    return (text: '$sign$dp% vs T$prevNum', isIncrease: diff > 0);
  }
}

/// Dữ liệu sổ chi phí của một tháng (`GET /finance/expenses?month=`).
@immutable
class MonthLedger {
  const MonthLedger({
    required this.month,
    required this.items,
    this.truncated = false,
    required this.summary,
  });

  factory MonthLedger.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<Map>()
              .map((e) => ExpenseItem.fromJson(e.cast<String, dynamic>()))
              .toList()
        : const <ExpenseItem>[];
    final summaryMap = json['summary'] is Map
        ? (json['summary'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};

    return MonthLedger(
      month: FinanceMonthUtils.toYearMonth(
        '${json['month'] ?? FinanceMonthUtils.currentVnMonth()}',
      ),
      items: items,
      truncated: json['truncated'] == true,
      summary: LedgerSummary.fromJson(summaryMap),
    );
  }

  final String month;
  final List<ExpenseItem> items;
  final bool truncated;
  final LedgerSummary summary;
}

/// Gợi ý khoản chi cố định đầu tháng (`RECUR`).
@immutable
class RecurringExpenseSuggestion {
  const RecurringExpenseSuggestion({
    required this.key,
    required this.baseTitle,
    required this.titleForMonth,
    required this.groupId,
    required this.groupName,
    required this.groupColor,
    required this.suggestedAmount,
    required this.spentOnForMonth,
    this.accountId,
    this.accountName,
    this.history = const [],
  });

  final String key;
  final String baseTitle;
  final String titleForMonth;
  final String groupId;
  final String groupName;
  final String groupColor;
  final int suggestedAmount;
  final String spentOnForMonth;
  final String? accountId;
  final String? accountName;
  final List<({String monthLabel, int amount})> history;

  Color get resolvedColor => FinanceMonthUtils.parseHexColor(groupColor);
}
