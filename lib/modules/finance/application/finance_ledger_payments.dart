part of 'finance_providers.dart';

/// Thanh toán khoản chi: trả đủ, ghi một lần trả, đổi ngày trả và tài khoản trả.
mixin _FinanceLedgerPayments on _FinanceLedgerCore {
  /// Trả đủ ngay lập tức qua `PUT /finance/expenses/{id}/payments`.
  Future<void> markPaidFull(
    String itemId, {
    String? accountId,
    String? accountName,
  }) async {
    final found = _locateItem(itemId);
    if (found == null) return;
    final item = found.item;
    final left = item.remainingAmount;
    if (left <= 0 || item.isRefund) return;

    final resolvedAcc = _resolveAccount(
      accountId: accountId ?? item.defaultPaymentAccountId(state.accounts),
      accountName: accountName ?? item.effectiveAccountName,
      fallbackDefault: true,
    );
    final today = FinanceMonthUtils.todayIso(state.clock);
    final paymentInputs = item.buildPayInFullInputs(
      today: today,
      defaultAccountId: resolvedAcc?.id,
    );
    if (paymentInputs == null) return;

    final prevPaymentInputs = [for (final p in item.payments) p.toInputJson()];
    final rollbackState = state;

    final optimisticPayments = <ExpensePayment>[
      ...item.payments,
      ExpensePayment(
        id: 'p_${item.id}_${item.payments.length + 1}',
        paidOn: today,
        amount: left,
        accountId: resolvedAcc?.id,
        accountName: resolvedAcc?.name,
      ),
    ];
    final updatedItem = item.copyWith(
      status: ExpenseStatus.paid,
      paidAmount: item.amount,
      outstanding: 0,
      payments: optimisticPayments,
    );

    _replaceItemInMonth(found.month, updatedItem, markDirty: true);
    _flashRows({item.id});

    final accLabel = resolvedAcc?.name ?? item.effectiveAccountName;
    final payFuture = _api.replacePayments(
      expenseId: item.id,
      payments: paymentInputs,
    );

    showToast(
      accLabel != null && accLabel.isNotEmpty
          ? 'Đã trả đủ · ${FinanceMonthUtils.formatVndSpace(left)} ($accLabel)'
          : 'Đã trả đủ · ${FinanceMonthUtils.formatVndSpace(left)}',
      onUndo: () async {
        await payFuture;
        await _api.replacePayments(
          expenseId: item.id,
          payments: prevPaymentInputs,
        );
        await _refreshMonths({found.month});
      },
    );

    try {
      final serverItem = await payFuture;
      if (_disposed) return;
      _replaceItemInMonth(found.month, serverItem, markDirty: true);
      await _refreshMonths({found.month});
    } catch (e) {
      if (_disposed) return;
      state = rollbackState.copyWith(toast: () => null, syncing: false);
      showToast(_errorMessageOf(e));
    }
  }

  /// Ghi nhận một lần thanh toán bất kỳ qua `PUT /finance/expenses/{id}/payments`.
  Future<void> recordPayment(
    String itemId, {
    required int amount,
    String? accountId,
    String? accountName,
  }) async {
    final found = _locateItem(itemId);
    if (found == null || amount <= 0) return;
    final item = found.item;
    final left = item.remainingAmount;
    if (left <= 0 || item.isRefund) return;

    final add = math.min(amount, left);
    final resolvedAcc = _resolveAccount(
      accountId: accountId ?? item.defaultPaymentAccountId(state.accounts),
      accountName: accountName ?? item.effectiveAccountName,
      fallbackDefault: true,
    );
    final today = FinanceMonthUtils.todayIso(state.clock);
    final paymentInputs = item.buildAddPaymentInputs(
      paidOn: today,
      paymentAmount: add,
      paymentAccountId: resolvedAcc?.id,
    );
    final prevPaymentInputs = [for (final p in item.payments) p.toInputJson()];
    final rollbackState = state;

    final updatedPayments = <ExpensePayment>[
      ...item.payments,
      ExpensePayment(
        id: 'p_${item.id}_${item.payments.length + 1}',
        paidOn: today,
        amount: add,
        accountId: resolvedAcc?.id,
        accountName: resolvedAcc?.name,
      ),
    ];
    final newPaidTotal = updatedPayments.fold<int>(0, (s, p) => s + p.amount);
    final newLeft = math.max(0, item.amount - newPaidTotal);
    final newStatus = newLeft <= 0
        ? ExpenseStatus.paid
        : (newPaidTotal > 0 ? ExpenseStatus.partial : ExpenseStatus.unpaid);

    final updatedItem = item.copyWith(
      status: newStatus,
      paidAmount: newPaidTotal,
      outstanding: newLeft,
      payments: updatedPayments,
    );

    _replaceItemInMonth(found.month, updatedItem, markDirty: true);
    _flashRows({item.id});

    final accLabel = resolvedAcc?.name ?? item.effectiveAccountName;
    final payFuture = _api.replacePayments(
      expenseId: item.id,
      payments: paymentInputs,
    );

    showToast(
      newLeft <= 0
          ? (accLabel != null && accLabel.isNotEmpty
                ? 'Đã trả đủ · ${FinanceMonthUtils.formatVndSpace(add)} ($accLabel)'
                : 'Đã trả đủ · ${FinanceMonthUtils.formatVndSpace(add)}')
          : 'Đã ghi trả ${FinanceMonthUtils.formatVndSpace(add)} · còn ${FinanceMonthUtils.formatVndSpace(newLeft)}',
      onUndo: () async {
        await payFuture;
        await _api.replacePayments(
          expenseId: item.id,
          payments: prevPaymentInputs,
        );
        await _refreshMonths({found.month});
      },
    );

    try {
      final serverItem = await payFuture;
      if (_disposed) return;
      _replaceItemInMonth(found.month, serverItem, markDirty: true);
      await _refreshMonths({found.month});
    } catch (e) {
      if (_disposed) return;
      state = rollbackState.copyWith(toast: () => null, syncing: false);
      showToast(_errorMessageOf(e));
    }
  }

  /// Đổi ngày thanh toán của khoản chi (`PUT /finance/expenses/{id}/payments`).
  Future<void> updateExpensePaymentDate(
    String itemId,
    String newPaidOnIso, {
    int paymentIndex = 0,
  }) async {
    final found = _locateItem(itemId);
    if (found == null) return;
    final item = found.item;
    if (item.isRefund || item.payments.isEmpty) return;
    if (paymentIndex < 0 || paymentIndex >= item.payments.length) return;

    final clampedPaidOn = FinanceMonthUtils.clampPaidOn(
      FinanceMonthUtils.toIsoDate(newPaidOnIso, found.month),
      state.clock,
    );
    final prevPayments = item.payments;
    if (prevPayments[paymentIndex].paidOn == clampedPaidOn) return;

    final rollbackState = state;
    final nextPayments = <ExpensePayment>[
      for (var i = 0; i < prevPayments.length; i++)
        i == paymentIndex
            ? prevPayments[i].copyWith(paidOn: clampedPaidOn)
            : prevPayments[i],
    ];
    final updatedItem = item.copyWith(payments: nextPayments);
    _replaceItemInMonth(found.month, updatedItem, markDirty: true);

    final syncFuture = _api.replacePayments(
      expenseId: itemId,
      payments: [
        for (final p in nextPayments)
          p
              .copyWith(
                paidOn: FinanceMonthUtils.clampPaidOn(p.paidOn, state.clock),
              )
              .toInputJson(),
      ],
    );

    showToast(
      'Đã đổi ngày thanh toán · ${FinanceMonthUtils.fullDayMonthYear(clampedPaidOn, fallbackMonth: found.month)}',
      onUndo: () async {
        await syncFuture;
        await _api.replacePayments(
          expenseId: itemId,
          payments: [
            for (final p in prevPayments)
              p
                  .copyWith(
                    paidOn: FinanceMonthUtils.clampPaidOn(
                      p.paidOn,
                      state.clock,
                    ),
                  )
                  .toInputJson(),
          ],
        );
        await _refreshMonths({found.month});
      },
    );

    try {
      final serverItem = await syncFuture;
      if (_disposed) return;
      _replaceItemInMonth(found.month, serverItem, markDirty: true);
      await _refreshMonths({found.month});
    } catch (e) {
      if (_disposed) return;
      state = rollbackState.copyWith(toast: () => null, syncing: false);
      showToast(_errorMessageOf(e));
    }
  }

  /// Đổi nguồn tiền (`PUT /finance/expenses/{id}` + đồng bộ nguồn lần trả cuối nếu đã có `payments`).
  Future<void> updateExpenseAccount(
    String itemId,
    String newAccountIdOrName,
  ) async {
    final found = _locateItem(itemId);
    if (found == null) return;
    final item = found.item;

    final resolvedAcc = _resolveAccount(
      accountId: newAccountIdOrName,
      accountName: newAccountIdOrName,
      fallbackDefault: false,
    );
    final nextAccId = resolvedAcc?.id;
    final nextAccName = resolvedAcc?.name ?? '';

    if (nextAccId == item.accountId &&
        (item.payments.isEmpty || item.payments.last.accountId == nextAccId)) {
      return;
    }

    final prevAccId = item.accountId;
    final prevPayments = item.payments;
    final rollbackState = state;

    var nextPayments = item.payments;
    final canSyncPayments = item.payments.isNotEmpty && !item.isRefund;
    if (canSyncPayments) {
      nextPayments = [
        for (var i = 0; i < item.payments.length; i++)
          if (i == item.payments.length - 1)
            item.payments[i].copyWith(
              accountId: nextAccId,
              accountName: nextAccName,
            )
          else
            item.payments[i],
      ];
    }

    final updatedItem = item.copyWith(
      accountId: nextAccId,
      accountName: nextAccName,
      payments: nextPayments,
    );
    _replaceItemInMonth(found.month, updatedItem, markDirty: true);

    Future<ExpenseItem> runSync() async {
      var res = await _api.updateExpense(
        id: itemId,
        patch: {'account_id': nextAccId},
      );
      if (canSyncPayments) {
        res = await _api.replacePayments(
          expenseId: itemId,
          payments: [
            for (final p in nextPayments)
              p
                  .copyWith(
                    paidOn: FinanceMonthUtils.clampPaidOn(
                      p.paidOn,
                      state.clock,
                    ),
                  )
                  .toInputJson(),
          ],
        );
      }
      return res;
    }

    final syncFuture = runSync();

    showToast(
      nextAccName.isNotEmpty
          ? 'Đã đổi nguồn tiền · $nextAccName'
          : 'Đã bỏ chọn nguồn tiền',
      onUndo: () async {
        await syncFuture;
        await _api.updateExpense(id: itemId, patch: {'account_id': prevAccId});
        if (canSyncPayments) {
          await _api.replacePayments(
            expenseId: itemId,
            payments: [
              for (final p in prevPayments)
                p
                    .copyWith(
                      paidOn: FinanceMonthUtils.clampPaidOn(
                        p.paidOn,
                        state.clock,
                      ),
                    )
                    .toInputJson(),
            ],
          );
        }
        await _refreshMonths({found.month});
      },
    );

    try {
      final serverItem = await syncFuture;
      if (_disposed) return;
      _replaceItemInMonth(found.month, serverItem, markDirty: true);
      await _refreshMonths({found.month});
    } catch (e) {
      if (_disposed) return;
      state = rollbackState.copyWith(toast: () => null, syncing: false);
      showToast(_errorMessageOf(e));
    }
  }
}
