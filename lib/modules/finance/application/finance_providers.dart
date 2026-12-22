// Notifier Sổ chi phí (gọi API, hàng chờ, thông báo). Trạng thái và các phép
// suy nằm ở `finance_ledger_state.dart`, export lại ở đây để chỗ gọi cũ không
// đổi import (rà soát kiến trúc 27/11/2026). Thân notifier chia theo việc thành
// các mixin trong part file `finance_ledger_*.dart` (lõi đồng bộ + toast, bộ lọc,
// khoản cố định, khoản chi, thanh toán, sửa nhanh); API công khai không đổi.
export 'finance_ledger_state.dart';
export '../domain/opening_debt.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/network/active_tenant.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/text_search.dart';
import '../../../security/session/session_controller.dart';
import '../data/finance_api.dart';
import '../domain/finance_models.dart';
import '../domain/opening_debt.dart';
import 'finance_ledger_state.dart';

part 'finance_ledger_core.dart';
part 'finance_ledger_filters.dart';
part 'finance_ledger_recurring.dart';
part 'finance_ledger_expenses.dart';
part 'finance_ledger_payments.dart';
part 'finance_ledger_edits.dart';

/// Đồng hồ nghiệp vụ cho Sổ chi phí (`null` = giờ thực tế, có thể override trong test).
final financeClockProvider = Provider<DateTime?>((ref) => null);

/// Trạng thái khoá sổ kỳ + lô chưa chốt giá vốn (`GET /finance/periods`).
final financePeriodsProvider = FutureProvider.autoDispose<FinancePeriods?>((
  ref,
) async {
  ref.watch(activeTenantIdProvider);
  final session = ref.watch(sessionProvider);
  if (!session.apiSupports('finance.periods')) return null;
  try {
    return await ref.watch(financeApiProvider).fetchPeriods();
  } catch (_) {
    return null;
  }
});

final financeLedgerProvider =
    NotifierProvider<FinanceLedgerNotifier, FinanceLedgerState>(
      FinanceLedgerNotifier.new,
    );

/// Tăng khi tạo / xoá / ghi thu-chi công nợ đầu kỳ để danh sách đọc lại.
final openingDebtsRevisionProvider = StateProvider<int>((ref) => 0);

/// Danh sách công nợ đầu kỳ (`GET /finance/opening-debts`).
final openingDebtsProvider = FutureProvider.autoDispose
    .family<List<OpeningDebt>, OpeningDebtKind?>((ref, kind) async {
      ref.watch(activeTenantIdProvider);
      ref.watch(openingDebtsRevisionProvider);
      return ref.watch(financeApiProvider).fetchOpeningDebts(kind: kind);
    });

class FinanceLedgerNotifier extends Notifier<FinanceLedgerState>
    with
        _FinanceLedgerCore,
        _FinanceLedgerFilters,
        _FinanceLedgerRecurring,
        _FinanceLedgerExpenses,
        _FinanceLedgerPayments,
        _FinanceLedgerEdits {
  @override
  FinanceLedgerState build() {
    _disposed = false;
    // Bắt buộc watch `activeTenantIdProvider` + `financeApiProvider` để khi đổi
    // workspace/tenant hoặc logout, provider tự huỷ bộ nhớ đệm cũ.
    ref.watch(activeTenantIdProvider);
    ref.watch(financeApiProvider);
    final clock = ref.watch(financeClockProvider);

    ref.onDispose(() {
      _disposed = true;
      _toastTimer?.cancel();
      _flashTimer?.cancel();
    });

    final initial = FinanceLedgerState.initial(clock: clock);
    Future.microtask(_hydrateInitial);
    return initial;
  }
}
