part of 'finance_providers.dart';

/// Sửa nhanh một khoản chi: số tiền, tên, nhóm và ngày chi.
mixin _FinanceLedgerEdits on _FinanceLedgerCore {
  /// Đổi số tiền của khoản chi và đồng bộ đúng thứ tự `PUT /expenses` + `PUT /payments` theo luật E6.
  Future<void> updateExpenseAmount(String itemId, int newAmount) async {
    final found = _locateItem(itemId);
    if (found == null || newAmount <= 0 || newAmount == found.item.amount) {
      return;
    }
    final item = found.item;
    if (item.isRefund) {
      showToast('Không thể sửa số tiền của khoản hoàn/chiết khấu âm');
      return;
    }

    final isSingleFull = item.isSingleFullPayment && item.payments.length == 1;
    if (!isSingleFull && item.hasStoredPayments && newAmount < item.paidTotal) {
      showToast(
        'Số tiền mới không thể nhỏ hơn số đã trả (${FinanceMonthUtils.formatVndSpace(item.paidTotal)})',
      );
      return;
    }

    final oldAmount = item.amount;
    final prevPaymentInputs = [for (final p in item.payments) p.toInputJson()];
    final rollbackState = state;

    List<ExpensePayment> nextPayments = item.payments;
    if (isSingleFull) {
      nextPayments = [item.payments.first.copyWith(amount: newAmount)];
    }
    final newPaid = nextPayments.isNotEmpty
        ? nextPayments.fold<int>(0, (s, p) => s + p.amount)
        : (item.isPaid ? newAmount : (item.paidAmount ?? 0));
    final newLeft = math.max(0, newAmount - newPaid);
    final newStatus = newLeft <= 0
        ? ExpenseStatus.paid
        : (newPaid > 0 ? ExpenseStatus.partial : ExpenseStatus.unpaid);

    final updatedItem = item.copyWith(
      amount: newAmount,
      status: newStatus,
      paidAmount: newPaid,
      outstanding: newLeft,
      payments: nextPayments,
    );

    _replaceItemInMonth(found.month, updatedItem, markDirty: true);
    _flashRows({item.id});

    Future<ExpenseItem> runSync() async {
      if (isSingleFull) {
        final singleInput = [
          item.payments.first
              .copyWith(
                amount: newAmount,
                paidOn: FinanceMonthUtils.clampPaidOn(
                  item.payments.first.paidOn,
                  state.clock,
                ),
              )
              .toInputJson(),
        ];
        if (newAmount < oldAmount) {
          // Giảm lần trả trước rồi mới giảm tổng tiền để không vi phạm `amount_below_paid`.
          await _api.replacePayments(expenseId: item.id, payments: singleInput);
          return _api.updateExpense(id: item.id, patch: {'amount': newAmount});
        } else {
          await _api.updateExpense(id: item.id, patch: {'amount': newAmount});
          return _api.replacePayments(
            expenseId: item.id,
            payments: singleInput,
          );
        }
      }
      return _api.updateExpense(
        id: item.id,
        patch: item.buildAmountUpdateBody(newAmount),
      );
    }

    final syncFuture = runSync();

    showToast(
      'Đã cập nhật số tiền · ${FinanceMonthUtils.formatVndSpace(newAmount)}',
      onUndo: () async {
        await syncFuture;
        if (isSingleFull) {
          if (oldAmount < newAmount) {
            await _api.replacePayments(
              expenseId: item.id,
              payments: prevPaymentInputs,
            );
            await _api.updateExpense(id: item.id, patch: {'amount': oldAmount});
          } else {
            await _api.updateExpense(id: item.id, patch: {'amount': oldAmount});
            await _api.replacePayments(
              expenseId: item.id,
              payments: prevPaymentInputs,
            );
          }
        } else {
          await _api.updateExpense(id: item.id, patch: {'amount': oldAmount});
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

  /// Đổi tiêu đề khoản chi (`PUT /finance/expenses/{id}`).
  Future<void> updateExpenseTitle(String itemId, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    final found = _locateItem(itemId);
    if (found == null || found.item.title == trimmed) return;

    final prevTitle = found.item.title;
    final rollbackState = state;
    _replaceItemInMonth(found.month, found.item.copyWith(title: trimmed));

    final updateFuture = _api.updateExpense(
      id: itemId,
      patch: {'title': trimmed},
    );

    showToast(
      'Đã đổi tên khoản chi',
      onUndo: () async {
        await updateFuture;
        await _api.updateExpense(id: itemId, patch: {'title': prevTitle});
        await _refreshMonths({found.month});
      },
    );

    try {
      final serverItem = await updateFuture;
      if (_disposed) return;
      _replaceItemInMonth(found.month, serverItem);
      await _refreshMonths({found.month});
    } catch (e) {
      if (_disposed) return;
      state = rollbackState.copyWith(toast: () => null, syncing: false);
      showToast(_errorMessageOf(e));
    }
  }

  /// Đổi nhóm chi phí (`PUT /finance/expenses/{id}`).
  Future<void> updateExpenseGroup(String itemId, String newGroupId) async {
    final found = _locateItem(itemId);
    if (found == null || found.item.groupId == newGroupId) return;

    final prevGroupId = found.item.groupId;
    final grp = state.groupById(newGroupId);
    final rollbackState = state;

    final updatedItem = found.item.copyWith(
      groupId: grp.id,
      groupName: grp.name,
      groupColor: grp.color,
      countsAsExpense: grp.countsAsExpense,
    );
    _replaceItemInMonth(found.month, updatedItem, markDirty: true);

    final updateFuture = _api.updateExpense(
      id: itemId,
      patch: {'group_id': grp.id},
    );

    showToast(
      'Đã chuyển sang nhóm "${grp.name}"',
      onUndo: () async {
        await updateFuture;
        await _api.updateExpense(id: itemId, patch: {'group_id': prevGroupId});
        await _refreshMonths({found.month});
      },
    );

    try {
      final serverItem = await updateFuture;
      if (_disposed) return;
      _replaceItemInMonth(found.month, serverItem, markDirty: true);
      await _refreshMonths({found.month});
    } catch (e) {
      if (_disposed) return;
      state = rollbackState.copyWith(toast: () => null, syncing: false);
      showToast(_errorMessageOf(e));
    }
  }

  /// Đổi ngày ghi nhận (`PUT /finance/expenses/{id}`), hỗ trợ cả trường hợp chuyển sang tháng khác.
  Future<void> updateExpenseDate(String itemId, String newIsoDate) async {
    final found = _locateItem(itemId);
    if (found == null) return;
    final normalized = FinanceMonthUtils.toIsoDate(newIsoDate, found.month);
    if (found.item.spentOn == normalized) return;

    final prevSpentOn = found.item.spentOn;
    final prevMonth = found.month;
    final newMonth = normalized.substring(0, 7);
    final prevPayments = found.item.payments;
    final rollbackState = state;

    final syncSinglePaymentDate =
        prevPayments.length == 1 &&
        prevPayments.first.paidOn == prevSpentOn &&
        !found.item.isRefund;
    final clampedPaidOn = FinanceMonthUtils.clampPaidOn(
      normalized,
      state.clock,
    );

    final nextPayments = syncSinglePaymentDate
        ? [prevPayments.first.copyWith(paidOn: clampedPaidOn)]
        : prevPayments;
    final updatedItem = found.item.copyWith(
      spentOn: normalized,
      month: newMonth,
      payments: nextPayments,
    );

    if (newMonth == prevMonth) {
      _replaceItemInMonth(prevMonth, updatedItem, markDirty: true);
    } else {
      final oldBucket = [
        for (final e in state.itemsByMonth[prevMonth] ?? const <ExpenseItem>[])
          if (e.id != itemId) e,
      ];
      final newBucket = <ExpenseItem>[
        updatedItem,
        ...(state.itemsByMonth[newMonth] ?? const <ExpenseItem>[]),
      ];
      final nextMap = Map<String, List<ExpenseItem>>.from(state.itemsByMonth)
        ..[prevMonth] = oldBucket
        ..[newMonth] = newBucket;
      final nextDirty = Set<String>.from(state.dirtyMonths)
        ..add(prevMonth)
        ..add(newMonth);
      state = state.copyWith(
        itemsByMonth: nextMap,
        dirtyMonths: nextDirty,
        syncing: true,
      );
    }

    Future<ExpenseItem> runSync() async {
      var res = await _api.updateExpense(
        id: itemId,
        patch: {'spent_on': normalized},
      );
      if (syncSinglePaymentDate) {
        res = await _api.replacePayments(
          expenseId: itemId,
          payments: [nextPayments.first.toInputJson()],
        );
      }
      return res;
    }

    final syncFuture = runSync();

    showToast(
      'Đã đổi ngày ghi nhận · ${FinanceMonthUtils.fullDayMonthYear(normalized, fallbackMonth: newMonth)}',
      onUndo: () async {
        await syncFuture;
        await _api.updateExpense(id: itemId, patch: {'spent_on': prevSpentOn});
        if (syncSinglePaymentDate) {
          await _api.replacePayments(
            expenseId: itemId,
            payments: [
              prevPayments.first
                  .copyWith(
                    paidOn: FinanceMonthUtils.clampPaidOn(
                      prevPayments.first.paidOn,
                      state.clock,
                    ),
                  )
                  .toInputJson(),
            ],
          );
        }
        await _refreshMonths({prevMonth, newMonth});
      },
    );

    try {
      await syncFuture;
      if (_disposed) return;
      await _refreshMonths({prevMonth, newMonth});
    } catch (e) {
      if (_disposed) return;
      state = rollbackState.copyWith(toast: () => null, syncing: false);
      showToast(_errorMessageOf(e));
    }
  }
}
