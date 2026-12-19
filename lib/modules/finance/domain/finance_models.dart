import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import 'finance_month_utils.dart';
import 'finance_seed_catalog.dart';

export 'finance_month_utils.dart';
export 'finance_seed_catalog.dart';

part 'finance_ledger_models.dart';
part 'expense_attachment.dart';

/// Trạng thái thanh toán của một khoản chi.
enum ExpenseStatus {
  paid('paid', 'Đã trả đủ'),
  unpaid('unpaid', 'Chưa trả'),
  partial('partial', 'Trả một phần');

  const ExpenseStatus(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static ExpenseStatus fromString(String? raw) => switch (raw) {
    'paid' => ExpenseStatus.paid,
    'partial' => ExpenseStatus.partial,
    _ => ExpenseStatus.unpaid,
  };
}

/// Phân loại nguồn tiền (`/finance/money-accounts`).
enum MoneyAccountKind {
  bank('bank', 'TK ngân hàng'),
  company('company', 'Chuyển khoản công ty'),
  cash('cash', 'Tiền mặt'),
  advance('advance', 'Tiền ứng');

  const MoneyAccountKind(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static MoneyAccountKind fromString(String? raw) => switch (raw) {
    'company' => MoneyAccountKind.company,
    'cash' => MoneyAccountKind.cash,
    'advance' => MoneyAccountKind.advance,
    _ => MoneyAccountKind.bank,
  };
}

/// Chế độ sắp xếp danh sách chi phí đa chiều chuẩn iOS.
enum ExpenseSortMode {
  spentDateDesc('spent_desc', 'Ngày ghi nhận (mới nhất)'),
  createdAtDesc('created_desc', 'Thời gian nhập (mới nhập)'),
  paidDateDesc('paid_desc', 'Ngày thanh toán (mới trả)'),
  category('category', 'Loại chi phí (theo nhóm)'),
  amountDesc('amount_desc', 'Số tiền (cao › thấp)'),
  amountAsc('amount_asc', 'Số tiền (thấp › cao)');

  const ExpenseSortMode(this.id, this.label);

  final String id;
  final String label;
}

/// Nhóm chi phí (`GET/POST/PUT /finance/expense-groups`).
@immutable
class ExpenseGroup {
  const ExpenseGroup({
    required this.id,
    required this.name,
    required this.color,
    this.countsAsExpense = true,
    this.sortOrder = 0,
    this.archived = false,
    this.expenseCount = 0,
    this.yearTotal = 0,
  });

  factory ExpenseGroup.fromJson(Map<String, dynamic> json) {
    return ExpenseGroup(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      color: '${json['color'] ?? '#0A7D76'}',
      countsAsExpense: json['counts_as_expense'] != false,
      sortOrder: _asInt(json['sort_order']),
      archived: json['archived'] == true,
      expenseCount: _asInt(json['expense_count']),
      yearTotal: _asInt(json['year_total']),
    );
  }

  final String id;
  final String name;
  final String color;
  final bool countsAsExpense;
  final int sortOrder;
  final bool archived;
  final int expenseCount;
  final int yearTotal;

  Color get parsedColor => FinanceMonthUtils.parseHexColor(color);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'counts_as_expense': countsAsExpense,
    'sort_order': sortOrder,
    'archived': archived,
    'expense_count': expenseCount,
    'year_total': yearTotal,
  };
}

/// Nguồn tiền (`/finance/money-accounts`).
@immutable
class MoneyAccount {
  const MoneyAccount({
    required this.id,
    required this.name,
    required this.kind,
    this.sortOrder = 0,
    this.archived = false,
    this.expenseCount = 0,
  });

  factory MoneyAccount.fromJson(Map<String, dynamic> json) {
    return MoneyAccount(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      kind: MoneyAccountKind.fromString(json['kind'] as String?),
      sortOrder: _asInt(json['sort_order']),
      archived: json['archived'] == true,
      expenseCount: _asInt(json['expense_count']),
    );
  }

  final String id;
  final String name;
  final MoneyAccountKind kind;
  final int sortOrder;
  final bool archived;
  final int expenseCount;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.apiValue,
    'sort_order': sortOrder,
    'archived': archived,
    'expense_count': expenseCount,
  };
}

/// Một lần thanh toán của khoản chi (`payments` trong `ExpenseItem`).
@immutable
class ExpensePayment {
  const ExpensePayment({
    required this.id,
    required this.paidOn,
    required this.amount,
    this.accountId,
    this.accountName,
    this.note,
  });

  factory ExpensePayment.fromJson(Map<String, dynamic> json) {
    return ExpensePayment(
      id: '${json['id'] ?? legacyPaymentId}',
      paidOn: '${json['paid_on'] ?? json['d'] ?? ''}',
      amount: _asInt(json['amount'] ?? json['a']),
      accountId: _asNullableString(json['account_id']),
      accountName: _asNullableString(json['account_name'] ?? json['acc']),
      note: _asNullableString(json['note']),
    );
  }

  static const String legacyPaymentId = 'legacy';

  final String id;
  final String paidOn;
  final int amount;
  final String? accountId;
  final String? accountName;
  final String? note;

  bool get isLegacy => id == legacyPaymentId || id.isEmpty;

  ExpensePayment copyWith({
    String? id,
    String? paidOn,
    int? amount,
    String? accountId,
    String? accountName,
    String? note,
  }) {
    return ExpensePayment(
      id: id ?? this.id,
      paidOn: paidOn ?? this.paidOn,
      amount: amount ?? this.amount,
      accountId: accountId ?? this.accountId,
      accountName: accountName ?? this.accountName,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toInputJson() => {
    if (!isLegacy) 'id': id,
    'paid_on': paidOn,
    'amount': amount,
    'account_id': accountId,
    'note': note,
  };
}

/// Khoản chi trong sổ tháng (`/finance/expenses`).
@immutable
class ExpenseItem {
  const ExpenseItem({
    required this.id,
    required this.spentOn,
    required this.month,
    required this.groupId,
    this.groupName,
    this.groupColor,
    this.countsAsExpense = true,
    required this.title,
    required this.amount,
    this.accountId,
    this.accountName,
    required this.status,
    this.paidAmount,
    required this.outstanding,
    this.note,
    this.importId,
    this.createdAt = '',
    this.rawCreatedAt,
    this.payments = const [],
    this.attachments = const [],
  });

  factory ExpenseItem.fromJson(Map<String, dynamic> json) {
    final rawPayments = json['payments'];
    final payments = rawPayments is List
        ? rawPayments
              .whereType<Map>()
              .map((e) => ExpensePayment.fromJson(e.cast<String, dynamic>()))
              .toList()
        : const <ExpensePayment>[];
    final rawAttachments = json['attachments'];
    final attachments = rawAttachments is List
        ? rawAttachments
              .whereType<Map>()
              .map((e) => ExpenseAttachment.fromJson(e.cast<String, dynamic>()))
              .toList()
        : const <ExpenseAttachment>[];
    final spentOn = '${json['spent_on'] ?? ''}';
    final month =
        _asNullableString(json['month']) ??
        (spentOn.length >= 7
            ? spentOn.substring(0, 7)
            : FinanceMonthUtils.currentVnMonth());
    final status = ExpenseStatus.fromString(json['status'] as String?);
    final amount = _asInt(json['amount']);
    final paidAmount = json['paid_amount'] == null
        ? null
        : _asInt(json['paid_amount']);
    final fallbackPaid = switch (status) {
      ExpenseStatus.paid => amount,
      ExpenseStatus.partial => paidAmount ?? 0,
      ExpenseStatus.unpaid => 0,
    };
    final outstanding = json['outstanding'] != null
        ? _asInt(json['outstanding'])
        : (amount < 0 ? 0 : math.max(0, amount - fallbackPaid));
    final rawCreated = _asNullableString(
      json['created_at'] ?? json['createdAt'],
    );
    final defaultCreated = spentOn.isNotEmpty
        ? FinanceMonthUtils.shortDayMonth(spentOn)
        : '';

    return ExpenseItem(
      id: '${json['id'] ?? ''}',
      spentOn: spentOn,
      month: FinanceMonthUtils.toYearMonth(month),
      groupId: '${json['group_id'] ?? ''}',
      groupName: _asNullableString(json['group_name']),
      groupColor: _asNullableString(json['group_color']),
      countsAsExpense: json['counts_as_expense'] != false,
      title: '${json['title'] ?? ''}',
      amount: amount,
      accountId: _asNullableString(json['account_id']),
      accountName: _asNullableString(json['account_name']),
      status: status,
      paidAmount: paidAmount,
      outstanding: outstanding,
      note: _asNullableString(json['note']),
      importId: _asNullableString(json['import_id']),
      createdAt: FinanceMonthUtils.formatServerTimestamp(
        rawCreated,
        fallback: defaultCreated,
      ),
      rawCreatedAt: rawCreated,
      payments: payments,
      attachments: attachments,
    );
  }

  final String id;
  final String spentOn;
  final String month;
  final String groupId;
  final String? groupName;
  final String? groupColor;
  final bool countsAsExpense;
  final String title;
  final int amount;
  final String? accountId;
  final String? accountName;
  final ExpenseStatus status;
  final int? paidAmount;
  final int outstanding;
  final String? note;
  final String? importId;

  /// Thời điểm nhập khoản chi theo giờ VN (`DD/MM HH:mm`, ví dụ `'02/11 09:30'`).
  final String createdAt;

  /// Chuỗi ISO-8601 gốc từ máy chủ (dùng để sắp xếp chính xác theo thời điểm nhập).
  final String? rawCreatedAt;
  final List<ExpensePayment> payments;
  final List<ExpenseAttachment> attachments;

  /// Khoản hoàn tiền / chiết khấu âm nhập từ Excel (API Ruling 18).
  bool get isRefund => amount < 0;

  /// Tổng tiền đã trả (khớp `ExpenseRules::paidPortion` trên API).
  int get paidTotal {
    if (amount < 0) return amount;
    if (payments.isNotEmpty) {
      return payments.fold<int>(0, (sum, p) => sum + p.amount);
    }
    return switch (status) {
      ExpenseStatus.paid => amount,
      ExpenseStatus.partial => paidAmount ?? math.max(0, amount - outstanding),
      ExpenseStatus.unpaid => 0,
    };
  }

  /// Phần còn phải trả (khớp `ExpenseRules::outstanding` trên API).
  int get remainingAmount {
    if (amount < 0) return 0;
    if (payments.isNotEmpty && !payments.any((p) => p.isLegacy)) {
      return math.max(0, amount - paidTotal);
    }
    return math.max(0, outstanding);
  }

  bool get isPaid =>
      status == ExpenseStatus.paid || (amount > 0 && remainingAmount <= 0);
  bool get isPartial =>
      !isPaid && (status == ExpenseStatus.partial || paidTotal > 0);
  bool get isUnpaid => !isPaid && !isPartial;

  /// Đúng khi khoản này đã được trả đủ trong đúng 1 lần duy nhất (`one = pays.length <= 1 && !left`).
  bool get isSingleFullPayment => isPaid && payments.length <= 1;

  bool get hasPaymentHistory => payments.isNotEmpty || paidTotal > 0;

  bool get hasStoredPayments =>
      payments.isNotEmpty && !payments.any((p) => p.isLegacy);

  Color get resolvedColor => FinanceMonthUtils.parseHexColor(
    groupColor ?? FinanceSeedCatalog.colorForGroupId(groupId),
  );

  String get resolvedGroupName =>
      (groupName != null && groupName!.trim().isNotEmpty)
      ? groupName!
      : FinanceSeedCatalog.nameForGroupId(groupId);

  /// Phụ đề dòng: `Tên nhóm · Nguồn tiền`.
  String get rowSubtitle {
    final acc = effectiveAccountName;
    if (acc != null && acc.isNotEmpty) {
      return '$resolvedGroupName · $acc';
    }
    return resolvedGroupName;
  }

  /// Nguồn tiền hiển thị: ưu tiên nguồn của lần trả, sau đó đến `accountName` (không tự bịa khi rỗng).
  String? get effectiveAccountName {
    final distinctNames = <String>[];
    for (final p in payments) {
      final name = p.accountName?.trim();
      if (name != null && name.isNotEmpty && !distinctNames.contains(name)) {
        distinctNames.add(name);
      }
    }
    if (distinctNames.length == 1) return distinctNames.first;
    if (distinctNames.length > 1) {
      return '${distinctNames.last} (+${distinctNames.length - 1})';
    }
    if (accountName != null && accountName!.trim().isNotEmpty) {
      return accountName!.trim();
    }
    return null;
  }

  String? defaultPaymentAccountId(List<MoneyAccount> accounts) {
    final usable = {
      for (final a in accounts)
        if (!a.archived) a.id,
    };
    final lastPaymentAcc = payments.isNotEmpty ? payments.last.accountId : null;
    final cashAcc = accounts
        .where((a) => !a.archived && a.kind == MoneyAccountKind.cash)
        .map((a) => a.id)
        .firstOrNull;
    for (final candidate in [lastPaymentAcc, accountId, cashAcc]) {
      if (candidate != null && usable.contains(candidate)) {
        return candidate;
      }
    }
    return accounts.where((a) => !a.archived).map((a) => a.id).firstOrNull;
  }

  List<Map<String, dynamic>> buildAddPaymentInputs({
    required String paidOn,
    required int paymentAmount,
    String? paymentAccountId,
    String? note,
  }) {
    final safePaidOn = FinanceMonthUtils.clampPaidOn(paidOn);
    return [
      for (final p in payments) p.toInputJson(),
      {
        'paid_on': safePaidOn,
        'amount': paymentAmount,
        'account_id': paymentAccountId ?? accountId,
        'note': note,
      },
    ];
  }

  List<Map<String, dynamic>>? buildPayInFullInputs({
    required String today,
    String? defaultAccountId,
  }) {
    final rest = remainingAmount;
    if (rest <= 0) return null;
    return buildAddPaymentInputs(
      paidOn: today,
      paymentAmount: rest,
      paymentAccountId: defaultAccountId ?? accountId,
    );
  }

  Map<String, dynamic> buildAmountUpdateBody(int newAmount) {
    if (!hasStoredPayments &&
        status == ExpenseStatus.partial &&
        paidAmount != null &&
        paidAmount! >= newAmount) {
      return {'amount': newAmount, 'status': ExpenseStatus.paid.apiValue};
    }
    return {'amount': newAmount};
  }

  /// Giờ nhập rút gọn (`09:30`) trích từ `createdAt` (`02/11 09:30`).
  String get createdTimeOnly {
    final parts = createdAt.trim().split(RegExp(r'\s+'));
    return parts.length > 1 ? parts.last : createdAt;
  }

  /// Ngày thanh toán gần nhất (`YYYY-MM-DD`), hoặc `''` nếu chưa thanh toán.
  String get lastPaidDateIso {
    if (payments.isNotEmpty) {
      return payments.last.paidOn;
    }
    return isPaid ? spentOn : '';
  }

  ExpenseItem copyWith({
    String? id,
    String? spentOn,
    String? month,
    String? groupId,
    String? groupName,
    String? groupColor,
    bool? countsAsExpense,
    String? title,
    int? amount,
    String? accountId,
    String? accountName,
    ExpenseStatus? status,
    int? paidAmount,
    int? outstanding,
    String? note,
    String? createdAt,
    String? rawCreatedAt,
    List<ExpensePayment>? payments,
    List<ExpenseAttachment>? attachments,
  }) {
    return ExpenseItem(
      id: id ?? this.id,
      spentOn: spentOn ?? this.spentOn,
      month: month ?? this.month,
      groupId: groupId ?? this.groupId,
      groupName: groupName ?? this.groupName,
      groupColor: groupColor ?? this.groupColor,
      countsAsExpense: countsAsExpense ?? this.countsAsExpense,
      title: title ?? this.title,
      amount: amount ?? this.amount,
      accountId: accountId ?? this.accountId,
      accountName: accountName ?? this.accountName,
      status: status ?? this.status,
      paidAmount: paidAmount ?? this.paidAmount,
      outstanding: outstanding ?? this.outstanding,
      note: note ?? this.note,
      importId: importId,
      createdAt: createdAt ?? this.createdAt,
      rawCreatedAt: rawCreatedAt ?? this.rawCreatedAt,
      payments: payments ?? this.payments,
      attachments: attachments ?? this.attachments,
    );
  }
}

int _asInt(Object? value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

String? _asNullableString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// Lô đã về kho nhưng chưa chốt giá vốn (`GET /finance/periods` → `unclosed_lots[]`).
@immutable
class FinanceUnclosedLot {
  const FinanceUnclosedLot({
    required this.id,
    required this.code,
    this.receivedAt,
    this.reclose = false,
  });

  factory FinanceUnclosedLot.fromJson(Map<String, dynamic> json) =>
      FinanceUnclosedLot(
        id: '${json['id'] ?? ''}',
        code: '${json['code'] ?? ''}',
        receivedAt: _asNullableString(json['received_at']),
        reclose: json['reclose'] == true,
      );

  final String id;
  final String code;
  final String? receivedAt;
  final bool reclose;
}

/// Trạng thái khoá sổ kỳ tài chính (`GET /finance/periods`, Wave 5 L3).
@immutable
class FinancePeriods {
  const FinancePeriods({
    this.locked = const [],
    this.last,
    this.next,
    this.unclosedLots = const [],
  });

  factory FinancePeriods.fromJson(Map<String, dynamic> json) {
    final rawLocked = json['locked'];
    final locked = rawLocked is List
        ? rawLocked
              .whereType<Map>()
              .map((e) => '${e['month'] ?? ''}')
              .where((m) => m.isNotEmpty)
              .toList()
        : const <String>[];
    final rawLots = json['unclosed_lots'];
    final unclosedLots = rawLots is List
        ? rawLots
              .whereType<Map>()
              .map(
                (e) => FinanceUnclosedLot.fromJson(e.cast<String, dynamic>()),
              )
              .toList()
        : const <FinanceUnclosedLot>[];
    return FinancePeriods(
      locked: locked,
      last: _asNullableString(json['last']),
      next: _asNullableString(json['next']),
      unclosedLots: unclosedLots,
    );
  }

  final List<String> locked;
  final String? last;
  final String? next;
  final List<FinanceUnclosedLot> unclosedLots;
}
