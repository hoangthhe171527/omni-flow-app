part of 'finance_providers.dart';

/// Tạo, sao chép, xoá khoản chi và quản lý tệp đính kèm.
mixin _FinanceLedgerExpenses on _FinanceLedgerCore {
  /// Thêm một khoản chi mới và đồng bộ `POST /finance/expenses` lên API.
  Future<ExpenseItem?> addExpense({
    required String title,
    required int amount,
    required String groupId,
    required String spentOn,
    required bool isPaid,
    String? paidOn,
    String? accountId,
    String? accountName,
    String? note,
    String? createdAt,
    List<ExpenseAttachment> attachments = const [],
  }) async {
    final isoDate = FinanceMonthUtils.toIsoDate(spentOn, state.activeMonth);
    final targetMonth = isoDate.substring(0, 7);
    final resolvedGroupId =
        groupId.isNotEmpty && state.groups.any((g) => g.id == groupId)
        ? groupId
        : state.defaultGroupId;
    if (resolvedGroupId.isEmpty) {
      showToast('Chưa có danh mục nhóm chi phí khả dụng');
      return null;
    }

    final grp = state.groupById(resolvedGroupId);
    final resolvedAcc = _resolveAccount(
      accountId: accountId,
      accountName: accountName,
      fallbackDefault: isPaid,
    );
    final cleanTitle = title.trim().isNotEmpty ? title.trim() : grp.name;
    final tempId = 'tmp_${state.nextSeq}';
    final effectivePaidOn = (paidOn != null && paidOn.trim().isNotEmpty)
        ? FinanceMonthUtils.clampPaidOn(
            FinanceMonthUtils.toIsoDate(paidOn.trim(), targetMonth),
            state.clock,
          )
        : FinanceMonthUtils.clampPaidOn(isoDate, state.clock);
    final nowDisplay =
        createdAt ??
        FinanceMonthUtils.formatServerTimestamp(
          VnTime.now(state.clock).toIso8601String(),
        );

    final optimisticItem = ExpenseItem(
      id: tempId,
      spentOn: isoDate,
      month: targetMonth,
      groupId: grp.id,
      groupName: grp.name,
      groupColor: grp.color,
      countsAsExpense: grp.countsAsExpense,
      title: cleanTitle,
      amount: amount,
      accountId: resolvedAcc?.id,
      accountName: resolvedAcc?.name,
      status: isPaid ? ExpenseStatus.paid : ExpenseStatus.unpaid,
      paidAmount: isPaid ? amount : 0,
      outstanding: isPaid ? 0 : amount,
      note: note,
      createdAt: nowDisplay,
      payments: isPaid
          ? [
              ExpensePayment(
                id: 'p_$tempId',
                paidOn: effectivePaidOn,
                amount: amount,
                accountId: resolvedAcc?.id,
                accountName: resolvedAcc?.name,
              ),
            ]
          : const [],
      attachments: attachments,
    );

    final rollbackState = state;
    final existingMonthList =
        state.itemsByMonth[targetMonth] ?? const <ExpenseItem>[];
    final updatedMap = Map<String, List<ExpenseItem>>.from(state.itemsByMonth)
      ..[targetMonth] = <ExpenseItem>[optimisticItem, ...existingMonthList];
    final updatedDirty = Set<String>.from(state.dirtyMonths)..add(targetMonth);

    state = state.copyWith(
      itemsByMonth: updatedMap,
      dirtyMonths: updatedDirty,
      nextSeq: state.nextSeq + 1,
      fltStatus: () => null,
      fltGroup: () => null,
      syncing: true,
    );
    if (targetMonth == state.activeMonth) {
      _flashRows({tempId});
    }

    final paymentInputs = isPaid
        ? <Map<String, dynamic>>[
            {
              'paid_on': effectivePaidOn,
              'amount': amount,
              'account_id': resolvedAcc?.id,
              'note': null,
            },
          ]
        : const <Map<String, dynamic>>[];

    final attachmentInputs = <Map<String, dynamic>>[
      for (final a in attachments)
        if (a.url.trim().isNotEmpty) a.toInputJson(),
    ];

    final createFuture = _api.createExpense(
      spentOn: isoDate,
      groupId: grp.id,
      title: cleanTitle,
      amount: amount,
      accountId: resolvedAcc?.id,
      note: note,
      payments: paymentInputs,
      attachments: attachmentInputs.isEmpty ? null : attachmentInputs,
    );

    showToast(
      'Đã thêm "$cleanTitle" · ${FinanceMonthUtils.formatVndSpace(amount)}',
      onUndo: () async {
        final created = await createFuture;
        await _api.deleteExpense(created.id);
        await _refreshMonths({targetMonth});
      },
    );

    try {
      final created = await createFuture;
      if (_disposed) return created;
      _replaceItemByIdInMonth(targetMonth, tempId, created);
      if (targetMonth == state.activeMonth) {
        _flashRows({created.id});
      }
      await _refreshMonths({targetMonth});
      return created;
    } catch (e) {
      if (_disposed) return null;
      state = rollbackState.copyWith(toast: () => null, syncing: false);
      showToast(_errorMessageOf(e));
      return null;
    }
  }

  /// Đính kèm thêm một chứng từ đã tải lên (`POST /finance/attachments`) vào khoản chi.
  Future<void> addAttachmentToExpense(
    String itemId,
    ExpenseAttachment attachment,
  ) async {
    final found = _locateItem(itemId);
    if (found == null) return;
    final prevAttachments = found.item.attachments;
    final nextAttachments = <ExpenseAttachment>[...prevAttachments, attachment];

    final rollbackState = state;
    _replaceItemInMonth(
      found.month,
      found.item.copyWith(attachments: nextAttachments),
    );

    final updateFuture = _api.updateExpense(
      id: itemId,
      patch: {
        'attachments': [for (final a in nextAttachments) a.toInputJson()],
      },
    );

    showToast(
      'Đã đính kèm "${attachment.name}"',
      onUndo: () async {
        await updateFuture;
        await _api.updateExpense(
          id: itemId,
          patch: {
            'attachments': [for (final a in prevAttachments) a.toInputJson()],
          },
        );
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

  /// Xoá một chứng từ đính kèm khỏi khoản chi trên máy chủ.
  Future<void> removeAttachmentFromExpense(
    String itemId,
    String attachmentId,
  ) async {
    final found = _locateItem(itemId);
    if (found == null) return;
    final prevAttachments = found.item.attachments;
    final nextAttachments = <ExpenseAttachment>[
      for (final a in prevAttachments)
        if (a.id != attachmentId) a,
    ];

    final rollbackState = state;
    _replaceItemInMonth(
      found.month,
      found.item.copyWith(attachments: nextAttachments),
    );

    final updateFuture = _api.updateExpense(
      id: itemId,
      patch: {
        'attachments': [for (final a in nextAttachments) a.toInputJson()],
      },
    );

    showToast(
      'Đã gỡ chứng từ đính kèm',
      onUndo: () async {
        await updateFuture;
        await _api.updateExpense(
          id: itemId,
          patch: {
            'attachments': [for (final a in prevAttachments) a.toInputJson()],
          },
        );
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

  /// Sao chép khoản chi sang tháng kế tiếp (trạng thái Chưa trả) và ghi lên API.
  Future<void> duplicateToNextMonth(String itemId) async {
    final found = _locateItem(itemId);
    if (found == null) return;
    final item = found.item;
    if (item.amount <= 0) {
      showToast('Không thể sao chép khoản hoàn/chiết khấu âm');
      return;
    }

    final targetMonth = FinanceMonthUtils.shiftMonth(found.month, 1);
    final targetSpentOn = FinanceMonthUtils.shiftDateToMonth(
      item.spentOn,
      targetMonth,
    );
    final adaptedTitle = FinanceMonthUtils.adaptTitleToMonth(
      item.title,
      fromMonth: found.month,
      toMonth: targetMonth,
    );

    final usableGroupId = state.usableGroups.any((g) => g.id == item.groupId)
        ? item.groupId
        : state.defaultGroupId;
    final usableAccId =
        item.accountId != null &&
            state.usableAccounts.any((a) => a.id == item.accountId)
        ? item.accountId
        : null;

    final tempId = 'tmp_${state.nextSeq}';
    final rollbackState = state;
    final nowDisplay = FinanceMonthUtils.formatServerTimestamp(
      VnTime.now(state.clock).toIso8601String(),
    );

    final copy = ExpenseItem(
      id: tempId,
      spentOn: targetSpentOn,
      month: targetMonth,
      groupId: usableGroupId,
      groupName: state.groupById(usableGroupId).name,
      groupColor: state.groupById(usableGroupId).color,
      countsAsExpense: state.groupById(usableGroupId).countsAsExpense,
      title: adaptedTitle,
      amount: item.amount,
      accountId: usableAccId,
      accountName: state.accountById(usableAccId)?.name,
      status: ExpenseStatus.unpaid,
      paidAmount: 0,
      outstanding: item.amount,
      note: item.note,
      createdAt: nowDisplay,
      payments: const [],
      attachments: item.attachments,
    );

    if (state.loadedMonths.contains(targetMonth)) {
      final bucket = <ExpenseItem>[
        copy,
        ...(state.itemsByMonth[targetMonth] ?? const <ExpenseItem>[]),
      ];
      final updatedMap = Map<String, List<ExpenseItem>>.from(state.itemsByMonth)
        ..[targetMonth] = bucket;
      final updatedDirty = Set<String>.from(state.dirtyMonths)
        ..add(targetMonth);
      state = state.copyWith(
        itemsByMonth: updatedMap,
        dirtyMonths: updatedDirty,
        nextSeq: state.nextSeq + 1,
        syncing: true,
      );
    } else {
      state = state.copyWith(nextSeq: state.nextSeq + 1, syncing: true);
    }

    final attachmentInputs = <Map<String, dynamic>>[
      for (final a in item.attachments)
        if (a.url.trim().isNotEmpty) a.toInputJson(),
    ];

    final createFuture = _api.createExpense(
      spentOn: targetSpentOn,
      groupId: usableGroupId,
      title: adaptedTitle,
      amount: item.amount,
      accountId: usableAccId,
      note: item.note,
      payments: const [],
      attachments: attachmentInputs.isEmpty ? null : attachmentInputs,
    );

    showToast(
      'Đã sao chép sang ${FinanceMonthUtils.formatMonthSlash(targetMonth)} (Chưa trả)',
      onUndo: () async {
        final created = await createFuture;
        await _api.deleteExpense(created.id);
        await _refreshMonths({targetMonth});
      },
    );

    try {
      final created = await createFuture;
      if (_disposed) return;
      if (state.loadedMonths.contains(targetMonth)) {
        _replaceItemByIdInMonth(targetMonth, tempId, created);
      }
      await _refreshMonths({targetMonth});
    } catch (e) {
      if (_disposed) return;
      state = rollbackState.copyWith(toast: () => null, syncing: false);
      showToast(_errorMessageOf(e));
    }
  }

  /// Xoá khoản chi (`DELETE /finance/expenses/{id}`) kèm Hoàn tác tạo lại trên máy chủ.
  Future<void> deleteExpense(String itemId) async {
    final found = _locateItem(itemId);
    if (found == null) return;
    final deleted = found.item;
    final rollbackState = state;

    final list = [
      for (final e in state.itemsByMonth[found.month] ?? const <ExpenseItem>[])
        if (e.id != itemId) e,
    ];
    final updatedMap = Map<String, List<ExpenseItem>>.from(state.itemsByMonth)
      ..[found.month] = list;
    final updatedDirty = Set<String>.from(state.dirtyMonths)..add(found.month);

    state = state.copyWith(
      itemsByMonth: updatedMap,
      dirtyMonths: updatedDirty,
      syncing: true,
    );

    final deleteFuture = _api.deleteExpense(itemId);

    final canRecreate = deleted.amount > 0;
    showToast(
      'Đã xoá "${deleted.title}"',
      onUndo: canRecreate
          ? () async {
              await deleteFuture;
              final usableGroupId =
                  state.usableGroups.any((g) => g.id == deleted.groupId)
                  ? deleted.groupId
                  : state.defaultGroupId;
              final usableAccId =
                  deleted.accountId != null &&
                      state.usableAccounts.any((a) => a.id == deleted.accountId)
                  ? deleted.accountId
                  : null;
              final attachmentInputs = <Map<String, dynamic>>[
                for (final a in deleted.attachments)
                  if (a.url.trim().isNotEmpty) a.toInputJson(),
              ];
              final paymentInputs = <Map<String, dynamic>>[
                for (final p in deleted.payments)
                  {
                    'paid_on': FinanceMonthUtils.clampPaidOn(
                      p.paidOn,
                      state.clock,
                    ),
                    'amount': p.amount,
                    'account_id':
                        p.accountId != null &&
                            state.usableAccounts.any((a) => a.id == p.accountId)
                        ? p.accountId
                        : usableAccId,
                    'note': p.note,
                  },
              ];
              await _api.createExpense(
                spentOn: deleted.spentOn,
                groupId: usableGroupId,
                title: deleted.title,
                amount: deleted.amount,
                accountId: usableAccId,
                note: deleted.note,
                payments: paymentInputs,
                attachments: attachmentInputs.isEmpty ? null : attachmentInputs,
              );
              await _refreshMonths({found.month});
            }
          : null,
    );

    try {
      await deleteFuture;
      if (_disposed) return;
      await _refreshMonths({found.month});
    } catch (e) {
      if (_disposed) return;
      state = rollbackState.copyWith(toast: () => null, syncing: false);
      showToast(_errorMessageOf(e));
    }
  }
}
