import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../domain/finance_models.dart';
import '../domain/opening_debt.dart';

final financeApiProvider = Provider<FinanceApi>((ref) {
  return FinanceApi(ref.watch(apiClientProvider));
});

/// Danh mục nhóm chi phí kèm mẫu 5 khoản chi cố định trả về từ `GET /finance/expense-groups`.
class ExpenseGroupsCatalog {
  const ExpenseGroupsCatalog({
    required this.groups,
    required this.recurringTemplates,
  });

  final List<ExpenseGroup> groups;
  final List<RecurringTemplateMeta> recurringTemplates;
}

/// API client cho Sổ chi phí (`/finance/...`, tương đối với `/api/v1`).
class FinanceApi {
  const FinanceApi(this._api);

  final ApiClient _api;

  Future<ExpenseGroupsCatalog> fetchGroupsCatalog({int? year}) async {
    final resp = await _api.get(
      '/finance/expense-groups',
      query: {'year': ?year},
    );
    final items = resp.list.isNotEmpty
        ? resp.list
        : (resp.object['items'] is List
              ? (resp.object['items'] as List)
                    .whereType<Map>()
                    .map((e) => e.cast<String, dynamic>())
                    .toList()
              : const <Map<String, dynamic>>[]);
    final groups = [for (final item in items) ExpenseGroup.fromJson(item)];

    final rawMeta = resp.raw['meta'];
    final rawTemplates = rawMeta is Map ? rawMeta['recurring_templates'] : null;
    final templates = rawTemplates is List
        ? rawTemplates
              .whereType<Map>()
              .map(
                (e) =>
                    RecurringTemplateMeta.fromJson(e.cast<String, dynamic>()),
              )
              .toList()
        : const <RecurringTemplateMeta>[];

    return ExpenseGroupsCatalog(groups: groups, recurringTemplates: templates);
  }

  Future<List<ExpenseGroup>> fetchGroups({int? year}) async {
    final catalog = await fetchGroupsCatalog(year: year);
    return catalog.groups;
  }

  Future<ExpenseGroup> createGroup({
    required String name,
    String color = '#0A7D76',
    bool countsAsExpense = true,
  }) async {
    final resp = await _api.post(
      '/finance/expense-groups',
      body: {
        'name': name.trim(),
        'color': color,
        'counts_as_expense': countsAsExpense,
      },
    );
    final body = resp.object;
    final item = body['item'] is Map
        ? (body['item'] as Map).cast<String, dynamic>()
        : body;
    return ExpenseGroup.fromJson(item);
  }

  /// `PUT /finance/expense-groups/{id}` — chỉ gửi khoá đã đổi (giống web
  /// `buildGroupUpdate`): `name`, `counts_as_expense`, `archived`.
  Future<ExpenseGroup> updateGroup(
    String id, {
    String? name,
    bool? countsAsExpense,
    bool? archived,
  }) async {
    final resp = await _api.put(
      '/finance/expense-groups/${Uri.encodeComponent(id)}',
      body: {
        if (name != null) 'name': name.trim(),
        'counts_as_expense': ?countsAsExpense,
        'archived': ?archived,
      },
    );
    return ExpenseGroup.fromJson(_item(resp.object));
  }

  /// `DELETE /finance/expense-groups/{id}` — còn khoản thì API trả 422.
  Future<void> deleteGroup(String id) async {
    await _api.delete('/finance/expense-groups/${Uri.encodeComponent(id)}');
  }

  /// `PUT /finance/money-accounts/{id}` — `name`, `archived`.
  Future<MoneyAccount> updateAccount(
    String id, {
    String? name,
    bool? archived,
  }) async {
    final resp = await _api.put(
      '/finance/money-accounts/${Uri.encodeComponent(id)}',
      body: {if (name != null) 'name': name.trim(), 'archived': ?archived},
    );
    return MoneyAccount.fromJson(_item(resp.object));
  }

  /// `DELETE /finance/money-accounts/{id}` — còn khoản thì API trả 422.
  Future<void> deleteAccount(String id) async {
    await _api.delete('/finance/money-accounts/${Uri.encodeComponent(id)}');
  }

  static Map<String, dynamic> _item(Map<String, dynamic> body) =>
      body['item'] is Map
      ? (body['item'] as Map).cast<String, dynamic>()
      : body;

  Future<List<MoneyAccount>> fetchAccounts() async {
    final resp = await _api.get('/finance/money-accounts');
    final items = resp.list.isNotEmpty
        ? resp.list
        : (resp.object['items'] is List
              ? (resp.object['items'] as List)
                    .whereType<Map>()
                    .map((e) => e.cast<String, dynamic>())
                    .toList()
              : const <Map<String, dynamic>>[]);
    return [for (final item in items) MoneyAccount.fromJson(item)];
  }

  Future<MoneyAccount> createAccount({
    required String name,
    MoneyAccountKind kind = MoneyAccountKind.bank,
  }) async {
    final resp = await _api.post(
      '/finance/money-accounts',
      body: {'name': name.trim(), 'kind': kind.apiValue},
    );
    final body = resp.object;
    final item = body['item'] is Map
        ? (body['item'] as Map).cast<String, dynamic>()
        : body;
    return MoneyAccount.fromJson(item);
  }

  Future<MonthLedger> fetchMonthLedger({
    required String month,
    String? groupId,
    String? accountId,
    String? status,
    String? q,
  }) async {
    final ym = FinanceMonthUtils.toYearMonth(month);
    final resp = await _api.get(
      '/finance/expenses',
      query: {
        'month': ym,
        'group_id': ?groupId,
        'account_id': ?accountId,
        'status': ?status,
        'q': ?q,
      },
    );
    return MonthLedger.fromJson(resp.object);
  }

  /// Tạo khoản chi mới (`POST /finance/expenses`).
  /// Khi truyền `payments` (kể cả mảng rỗng `[]` cho khoản chưa trả theo hợp đồng E5),
  /// API cấm gửi đồng thời `status` / `paid_amount` (`prohibits:status,paid_amount`).
  Future<ExpenseItem> createExpense({
    required String spentOn,
    required String groupId,
    required String title,
    required int amount,
    ExpenseStatus? status,
    int? paidAmount,
    String? accountId,
    String? note,
    List<Map<String, dynamic>>? payments,
    List<Map<String, dynamic>>? attachments,
  }) async {
    final hasPayments = payments != null;
    final resp = await _api.post(
      '/finance/expenses',
      body: {
        'spent_on': spentOn,
        'group_id': groupId,
        'title': title.trim(),
        'amount': amount,
        if (!hasPayments && status != null) 'status': status.apiValue,
        if (!hasPayments && paidAmount != null) 'paid_amount': paidAmount,
        'account_id': ?accountId,
        'note': ?note,
        if (hasPayments) 'payments': payments,
        'attachments': ?attachments,
      },
    );
    final body = resp.object;
    final item = body['item'] is Map
        ? (body['item'] as Map).cast<String, dynamic>()
        : body;
    return ExpenseItem.fromJson(item);
  }

  Future<ExpenseItem> updateExpense({
    required String id,
    required Map<String, dynamic> patch,
  }) async {
    final resp = await _api.put(
      '/finance/expenses/${pathSegment(id)}',
      body: patch,
    );
    final body = resp.object;
    final item = body['item'] is Map
        ? (body['item'] as Map).cast<String, dynamic>()
        : body;
    return ExpenseItem.fromJson(item);
  }

  Future<void> deleteExpense(String id) async {
    await _api.delete('/finance/expenses/${pathSegment(id)}');
  }

  Future<ExpenseItem> replacePayments({
    required String expenseId,
    required List<Map<String, dynamic>> payments,
  }) async {
    final resp = await _api.put(
      '/finance/expenses/${pathSegment(expenseId)}/payments',
      body: {'payments': payments},
    );
    final body = resp.object;
    final item = body['item'] is Map
        ? (body['item'] as Map).cast<String, dynamic>()
        : body;
    return ExpenseItem.fromJson(item);
  }

  /// Tải tệp chứng từ / phiếu chi lên máy chủ (`POST /finance/attachments`).
  Future<ExpenseAttachment> uploadAttachment({
    required String filePath,
    String? filename,
  }) async {
    final resp = await _api.upload(
      '/finance/attachments',
      field: 'file',
      filePath: filePath,
      filename: filename,
    );
    final body = resp.object;
    final item = body['item'] is Map
        ? (body['item'] as Map).cast<String, dynamic>()
        : body;
    return ExpenseAttachment.fromJson(item);
  }

  /// Trạng thái khoá sổ các kỳ + danh sách lô về kho chưa chốt giá vốn
  /// (`GET /finance/periods`, Wave 5 L3).
  Future<FinancePeriods> fetchPeriods() async {
    final resp = await _api.get('/finance/periods');
    return FinancePeriods.fromJson(resp.object);
  }

  // ---------------- Công nợ đầu kỳ (Nhóm 3) ----------------

  Future<List<OpeningDebt>> fetchOpeningDebts({
    OpeningDebtKind? kind,
    bool onlyOpen = false,
  }) async {
    final resp = await _api.get(
      '/finance/opening-debts',
      query: {
        if (kind != null) 'kind': kind.wire,
        if (onlyOpen) 'only_open': 1,
      },
    );
    return [for (final j in resp.list) OpeningDebt.fromJson(j)];
  }

  Future<OpeningDebt> createOpeningDebt({
    required OpeningDebtKind kind,
    required String partyName,
    required int amount,
    required String asOfDate,
    String? partyType,
    String? partyId,
    String? note,
  }) async {
    final resp = await _api.post(
      '/finance/opening-debts',
      body: {
        'kind': kind.wire,
        'party_name': partyName.trim(),
        'amount': amount,
        'as_of_date': asOfDate,
        'party_type': ?partyType,
        'party_id': ?partyId,
        'note': ?note,
      },
    );
    return OpeningDebt.fromJson(resp.object);
  }

  Future<void> deleteOpeningDebt(String id) async {
    await _api.delete('/finance/opening-debts/${Uri.encodeComponent(id)}');
  }

  Future<OpeningDebt> recordOpeningDebtPayment({
    required String debtId,
    required int amount,
    required String date,
    required String accountId,
    String? note,
  }) async {
    final resp = await _api.post(
      '/finance/opening-debts/${Uri.encodeComponent(debtId)}/payments',
      body: {
        'amount': amount,
        'date': date,
        'account_id': accountId,
        'note': ?note,
      },
    );
    return OpeningDebt.fromJson(resp.object);
  }
}
