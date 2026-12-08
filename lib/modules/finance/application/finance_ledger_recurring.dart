part of 'finance_providers.dart';

/// Thẻ Khoản cố định: chọn, sửa số tiền và ghi các khoản cố định của tháng.
mixin _FinanceLedgerRecurring on _FinanceLedgerCore {
  /// Mở / đóng thẻ Khoản cố định.
  void toggleRecurringExpanded() {
    state = state.copyWith(recurOpen: !state.recurOpen);
  }

  /// Tick / bỏ tick một khoản cố định.
  void toggleRecurringItem(int index) {
    final suggestions = state.activeRecurringSuggestions;
    if (index < 0 || index >= suggestions.length) return;
    final key = suggestions[index].key;
    final ym = state.activeMonth;
    final currentSet = Set<String>.from(
      state.recurUnselectedKeysByMonth[ym] ?? const <String>{},
    );
    if (currentSet.contains(key)) {
      currentSet.remove(key);
    } else {
      currentSet.add(key);
    }
    final nextMap = Map<String, Set<String>>.from(
      state.recurUnselectedKeysByMonth,
    )..[ym] = currentSet;
    state = state.copyWith(recurUnselectedKeysByMonth: nextMap);
  }

  /// Chỉnh số tiền của một khoản cố định.
  void updateRecurringAmount(int index, int newAmount) {
    final suggestions = state.activeRecurringSuggestions;
    if (index < 0 || index >= suggestions.length || newAmount <= 0) return;
    final key = suggestions[index].key;
    final ym = state.activeMonth;

    final nextAmtForMonth = Map<String, int>.from(
      state.recurCustomAmountsByMonth[ym] ?? const <String, int>{},
    )..[key] = newAmount;
    final nextCustomMap = Map<String, Map<String, int>>.from(
      state.recurCustomAmountsByMonth,
    )..[ym] = nextAmtForMonth;

    final nextUnselected = Set<String>.from(
      state.recurUnselectedKeysByMonth[ym] ?? const <String>{},
    )..remove(key);
    final nextUnselectedMap = Map<String, Set<String>>.from(
      state.recurUnselectedKeysByMonth,
    )..[ym] = nextUnselected;

    state = state.copyWith(
      recurCustomAmountsByMonth: nextCustomMap,
      recurUnselectedKeysByMonth: nextUnselectedMap,
    );
  }

  /// Ghi các khoản cố định vào tháng hiện tại và đồng bộ `POST /finance/expenses` lên API.
  Future<void> commitRecurring({bool all = false}) async {
    final ym = state.activeMonth;
    if (state.recurDismissedMonths.contains(ym)) return;

    final suggestions = state.activeRecurringSuggestions;
    final sel = state.recurSel;
    final amtList = state.recurAmt;

    final chosen = <({RecurringExpenseSuggestion suggestion, int amount})>[];
    for (var i = 0; i < suggestions.length; i++) {
      if (all || (i < sel.length && sel[i])) {
        chosen.add((
          suggestion: suggestions[i],
          amount: i < amtList.length
              ? amtList[i]
              : suggestions[i].suggestedAmount,
        ));
      }
    }
    if (chosen.isEmpty) return;

    final validChosen = [
      for (final c in chosen)
        if (c.amount > 0) c,
    ];
    if (validChosen.isEmpty) {
      state = state.copyWith(recurOpen: true);
      showToast('Chạm vào từng khoản cố định để nhập số tiền trước khi ghi');
      return;
    }

    final rollbackState = state;
    var seq = state.nextSeq;
    final optimisticItems = <ExpenseItem>[];
    final optimisticIds = <String>{};
    var totalAdded = 0;
    final nowFormatted = FinanceMonthUtils.formatServerTimestamp(
      VnTime.now(state.clock).toIso8601String(),
    );

    for (final entry in validChosen) {
      final s = entry.suggestion;
      final amt = entry.amount;
      final tempId = 'tmp_${seq++}';
      optimisticIds.add(tempId);
      totalAdded += amt;
      final paidOn = FinanceMonthUtils.clampPaidOn(
        s.spentOnForMonth,
        state.clock,
      );
      optimisticItems.add(
        ExpenseItem(
          id: tempId,
          spentOn: s.spentOnForMonth,
          month: ym,
          groupId: s.groupId,
          groupName: s.groupName,
          groupColor: s.groupColor,
          countsAsExpense: state.groupById(s.groupId).countsAsExpense,
          title: s.titleForMonth,
          amount: amt,
          accountId: s.accountId,
          accountName: s.accountName,
          status: ExpenseStatus.paid,
          paidAmount: amt,
          outstanding: 0,
          createdAt: nowFormatted,
          payments: [
            ExpensePayment(
              id: 'p_$tempId',
              paidOn: paidOn,
              amount: amt,
              accountId: s.accountId,
              accountName: s.accountName,
            ),
          ],
        ),
      );
    }

    final updatedMonthList = <ExpenseItem>[
      ...optimisticItems,
      ...state.activeMonthItems,
    ];
    final updatedItemsByMonth = Map<String, List<ExpenseItem>>.from(
      state.itemsByMonth,
    )..[ym] = updatedMonthList;
    final updatedDismissed = Set<String>.from(state.recurDismissedMonths)
      ..add(ym);
    final updatedDirty = Set<String>.from(state.dirtyMonths)..add(ym);

    state = state.copyWith(
      itemsByMonth: updatedItemsByMonth,
      recurDismissedMonths: updatedDismissed,
      dirtyMonths: updatedDirty,
      recurOpen: false,
      nextSeq: seq,
      syncing: true,
    );
    _flashRows(optimisticIds);

    final createBatchFuture = Future.wait<ExpenseItem>([
      for (final entry in validChosen)
        _api.createExpense(
          spentOn: entry.suggestion.spentOnForMonth,
          groupId: entry.suggestion.groupId,
          title: entry.suggestion.titleForMonth,
          amount: entry.amount,
          accountId: entry.suggestion.accountId,
          payments: [
            {
              'paid_on': FinanceMonthUtils.clampPaidOn(
                entry.suggestion.spentOnForMonth,
                state.clock,
              ),
              'amount': entry.amount,
              'account_id': entry.suggestion.accountId,
              'note': null,
            },
          ],
        ),
    ]);

    showToast(
      'Đã ghi ${validChosen.length} khoản cố định · ${FinanceMonthUtils.formatVndSpace(totalAdded)}',
      onUndo: () async {
        final createdItems = await createBatchFuture;
        await Future.wait<void>([
          for (final item in createdItems) _api.deleteExpense(item.id),
        ]);
        if (_disposed) return;
        final nextDismissed = Set<String>.from(state.recurDismissedMonths)
          ..remove(ym);
        state = state.copyWith(recurDismissedMonths: nextDismissed);
        await _refreshMonths({ym});
      },
    );

    try {
      final createdItems = await createBatchFuture;
      if (_disposed) return;
      _flashRows({for (final c in createdItems) c.id});
      await _refreshMonths({ym});
    } catch (e) {
      if (_disposed) return;
      state = rollbackState.copyWith(toast: () => null, syncing: false);
      showToast(_errorMessageOf(e));
    }
  }
}
