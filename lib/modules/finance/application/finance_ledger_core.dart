part of 'finance_providers.dart';

/// Lõi Sổ chi phí: tải và đồng bộ tháng với máy chủ, toast + Hoàn tác, nháy
/// dòng và các phép thay khoản chi trong bộ nhớ dùng chung cho mọi thao tác.
mixin _FinanceLedgerCore on Notifier<FinanceLedgerState> {
  Timer? _toastTimer;

  Timer? _flashTimer;

  int _toastCounter = 0;

  bool _disposed = false;

  FinanceApi get _api => ref.read(financeApiProvider);

  String _errorMessageOf(Object error) {
    if (error is AppException && error.message.trim().isNotEmpty) {
      return error.message;
    }
    return 'Không thể đồng bộ dữ liệu với máy chủ. Vui lòng thử lại.';
  }

  Future<void> _hydrateInitial() async {
    if (_disposed) return;
    final ym = state.activeMonth;
    final year = FinanceMonthUtils.yearOf(ym);

    try {
      final results = await Future.wait<Object?>([
        _api.fetchGroupsCatalog(year: year),
        _api.fetchAccounts(),
        _api.fetchMonthLedger(month: ym),
      ]);
      if (_disposed) return;

      final catalog = results[0] as ExpenseGroupsCatalog;
      final remoteAccounts = results[1] as List<MoneyAccount>;
      final remoteLedger = results[2] as MonthLedger;

      final itemsMap = Map<String, List<ExpenseItem>>.from(state.itemsByMonth)
        ..[remoteLedger.month] = remoteLedger.items;
      final summariesMap = Map<String, LedgerSummary>.from(
        state.summariesByMonth,
      )..[remoteLedger.month] = remoteLedger.summary;
      final loaded = Set<String>.from(state.loadedMonths)
        ..add(remoteLedger.month);
      final dirty = Set<String>.from(state.dirtyMonths)
        ..remove(remoteLedger.month);

      state = state.copyWith(
        groups: catalog.groups,
        recurringTemplates: catalog.recurringTemplates,
        accounts: remoteAccounts,
        catalogYear: year,
        itemsByMonth: itemsMap,
        summariesByMonth: summariesMap,
        loadedMonths: loaded,
        dirtyMonths: dirty,
        isLoading: false,
        syncing: false,
        errorMessage: () => null,
      );

      unawaited(_prefetchHistoryMonths(ym));
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        isLoading: false,
        syncing: false,
        errorMessage: () => _errorMessageOf(e),
      );
    }
  }

  /// Tải ngầm 3 tháng liền trước (`M-1`, `M-2`, `M-3`) để chuyển tab tức thì và có lịch sử thật cho gợi ý.
  Future<void> _prefetchHistoryMonths(String anchorYm) async {
    final months = <String>[
      FinanceMonthUtils.shiftMonth(anchorYm, -1),
      FinanceMonthUtils.shiftMonth(anchorYm, -2),
      FinanceMonthUtils.shiftMonth(anchorYm, -3),
    ];
    final missing = [
      for (final m in months)
        if (!state.loadedMonths.contains(m)) m,
    ];
    if (missing.isEmpty || _disposed) return;

    final fetched = await Future.wait<MonthLedger?>([
      for (final m in missing)
        _api
            .fetchMonthLedger(month: m)
            .then<MonthLedger?>((v) => v)
            .catchError((_) => null),
    ]);
    if (_disposed) return;

    final nextItems = Map<String, List<ExpenseItem>>.from(state.itemsByMonth);
    final nextSummaries = Map<String, LedgerSummary>.from(
      state.summariesByMonth,
    );
    final nextLoaded = Set<String>.from(state.loadedMonths);

    var changed = false;
    for (final ledger in fetched) {
      if (ledger == null) continue;
      if (state.dirtyMonths.contains(ledger.month)) continue;
      nextItems[ledger.month] = ledger.items;
      nextSummaries[ledger.month] = ledger.summary;
      nextLoaded.add(ledger.month);
      changed = true;
    }

    if (changed) {
      state = state.copyWith(
        itemsByMonth: nextItems,
        summariesByMonth: nextSummaries,
        loadedMonths: nextLoaded,
      );
    }
  }

  /// Làm mới dữ liệu từ máy chủ (kéo để làm mới hoặc bấm Thử lại).
  Future<void> refresh() async {
    if (_disposed) return;
    final ym = state.activeMonth;
    final year = FinanceMonthUtils.yearOf(ym);
    final hasLoaded = state.loadedMonths.contains(ym);

    state = state.copyWith(
      isLoading: !hasLoaded,
      syncing: hasLoaded,
      errorMessage: () => null,
    );

    try {
      final results = await Future.wait<Object?>([
        _api.fetchGroupsCatalog(year: year),
        _api.fetchAccounts(),
        _api.fetchMonthLedger(month: ym),
      ]);
      if (_disposed) return;

      final catalog = results[0] as ExpenseGroupsCatalog;
      final remoteAccounts = results[1] as List<MoneyAccount>;
      final remoteLedger = results[2] as MonthLedger;

      final itemsMap = Map<String, List<ExpenseItem>>.from(state.itemsByMonth)
        ..[remoteLedger.month] = remoteLedger.items;
      final summariesMap = Map<String, LedgerSummary>.from(
        state.summariesByMonth,
      )..[remoteLedger.month] = remoteLedger.summary;
      final loaded = Set<String>.from(state.loadedMonths)
        ..add(remoteLedger.month);
      final dirty = Set<String>.from(state.dirtyMonths)
        ..remove(remoteLedger.month);

      state = state.copyWith(
        groups: catalog.groups,
        recurringTemplates: catalog.recurringTemplates,
        accounts: remoteAccounts,
        catalogYear: year,
        itemsByMonth: itemsMap,
        summariesByMonth: summariesMap,
        loadedMonths: loaded,
        dirtyMonths: dirty,
        isLoading: false,
        syncing: false,
        errorMessage: () => null,
      );

      unawaited(_prefetchHistoryMonths(ym));
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        isLoading: false,
        syncing: false,
        errorMessage: hasLoaded ? () => null : () => _errorMessageOf(e),
      );
      if (hasLoaded) {
        showToast(_errorMessageOf(e));
      }
    }
  }

  Future<void> _refreshMonths(Set<String> months) async {
    if (months.isEmpty || _disposed) return;
    final toFetch = <String>{
      ...months,
      // Nếu sửa tháng liền trước của `activeMonth`, làm mới luôn `activeMonth` để `prev_month` chuẩn xác.
      if (months.contains(FinanceMonthUtils.shiftMonth(state.activeMonth, -1)))
        state.activeMonth,
    };

    final monthList = toFetch.toList();
    final results = <MonthLedger?>[];
    const batchSize = 3;
    for (var i = 0; i < monthList.length; i += batchSize) {
      if (_disposed) return;
      final end = math.min(i + batchSize, monthList.length);
      final batch = monthList.sublist(i, end);
      final batchResults = await Future.wait<MonthLedger?>([
        for (final m in batch)
          _api
              .fetchMonthLedger(month: m)
              .then<MonthLedger?>((v) => v)
              .catchError((_) => null),
      ]);
      results.addAll(batchResults);
    }
    if (_disposed) return;

    final nextItems = Map<String, List<ExpenseItem>>.from(state.itemsByMonth);
    final nextSummaries = Map<String, LedgerSummary>.from(
      state.summariesByMonth,
    );
    final nextLoaded = Set<String>.from(state.loadedMonths);
    final nextDirty = Set<String>.from(state.dirtyMonths);

    for (final ledger in results) {
      if (ledger == null) continue;
      nextItems[ledger.month] = ledger.items;
      nextSummaries[ledger.month] = ledger.summary;
      nextLoaded.add(ledger.month);
      nextDirty.remove(ledger.month);
    }

    state = state.copyWith(
      itemsByMonth: nextItems,
      summariesByMonth: nextSummaries,
      loadedMonths: nextLoaded,
      dirtyMonths: nextDirty,
      syncing: false,
    );
  }

  /// Chọn tháng (`pickMonth`) và tải dữ liệu thực của tháng đó từ API.
  /// Đảm bảo tập hợp các tháng `months` đã được tải từ API (phục vụ màn Tổng hợp chi phí Tháng · Quý · Năm).
  Future<void> ensureMonthsLoaded(
    Iterable<String> months, {
    bool forceRefresh = false,
  }) async {
    final normalized = <String>{
      for (final m in months) FinanceMonthUtils.toYearMonth(m, state.clock),
    };
    final toFetch = forceRefresh
        ? normalized
        : normalized.difference(state.loadedMonths);
    if (toFetch.isEmpty) return;
    state = state.copyWith(syncing: true);
    await _refreshMonths(toFetch);
  }

  Future<void> selectMonth(String ymOrSlash) async {
    final ym = FinanceMonthUtils.toYearMonth(ymOrSlash, state.clock);
    final alreadyLoaded = state.loadedMonths.contains(ym);
    final targetYear = FinanceMonthUtils.yearOf(ym);
    final yearChanged = targetYear != state.catalogYear;

    state = state.copyWith(
      activeMonth: ym,
      fltStatus: () => null,
      fltGroup: () => null,
      recurOpen: false,
      isLoading: !alreadyLoaded,
      syncing: alreadyLoaded,
      errorMessage: () => null,
    );

    try {
      final futures = <Future<Object?>>[
        _api.fetchMonthLedger(month: ym),
        if (yearChanged || state.groups.isEmpty)
          _api.fetchGroupsCatalog(year: targetYear),
        if (state.accounts.isEmpty) _api.fetchAccounts(),
      ];
      final results = await Future.wait<Object?>(futures);
      if (_disposed) return;

      final ledger = results[0] as MonthLedger;
      var idx = 1;
      ExpenseGroupsCatalog? newCatalog;
      if (yearChanged || state.groups.isEmpty) {
        newCatalog = results[idx++] as ExpenseGroupsCatalog;
      }
      List<MoneyAccount>? newAccounts;
      if (state.accounts.isEmpty && idx < results.length) {
        newAccounts = results[idx] as List<MoneyAccount>;
      }

      final nextItems = Map<String, List<ExpenseItem>>.from(state.itemsByMonth)
        ..[ledger.month] = ledger.items;
      final nextSummaries = Map<String, LedgerSummary>.from(
        state.summariesByMonth,
      )..[ledger.month] = ledger.summary;
      final nextLoaded = Set<String>.from(state.loadedMonths)
        ..add(ledger.month);
      final nextDirty = Set<String>.from(state.dirtyMonths)
        ..remove(ledger.month);

      state = state.copyWith(
        itemsByMonth: nextItems,
        summariesByMonth: nextSummaries,
        loadedMonths: nextLoaded,
        dirtyMonths: nextDirty,
        groups: newCatalog?.groups,
        recurringTemplates: newCatalog?.recurringTemplates,
        catalogYear: newCatalog != null ? targetYear : state.catalogYear,
        accounts: newAccounts,
        isLoading: false,
        syncing: false,
        errorMessage: () => null,
      );

      unawaited(_prefetchHistoryMonths(ym));
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        isLoading: false,
        syncing: false,
        errorMessage: alreadyLoaded ? () => null : () => _errorMessageOf(e),
      );
      if (alreadyLoaded) {
        showToast(_errorMessageOf(e));
      }
    }
  }

  /// Thực thi Hoàn tác đồng bộ máy chủ (`undoBtn`).
  Future<void> undo() async {
    final undoFn = state.toast?.onUndo;
    if (undoFn == null) return;
    _toastTimer?.cancel();
    state = state.copyWith(toast: () => null, syncing: true);
    try {
      await undoFn();
      if (_disposed) return;
      showToast('Đã hoàn tác thao tác');
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(syncing: false);
      showToast(_errorMessageOf(e));
    }
  }

  /// Ẩn toast hiện tại.
  void dismissToast() {
    _toastTimer?.cancel();
    state = state.copyWith(toast: () => null);
  }

  /// Hiển thị toast ở đáy màn hình. Toast có Hoàn tác ở lại tới khi bấm hoặc
  /// có toast mới (giữ `onUndo` cho [undo]); toast thường xoá sau 4,5 giây.
  void showToast(String text, {Future<void> Function()? onUndo}) {
    _toastTimer?.cancel();
    final msg = FinanceToastMessage(
      id: ++_toastCounter,
      text: text,
      onUndo: onUndo,
    );
    state = state.copyWith(toast: () => msg);
    if (onUndo != null) return;
    _toastTimer = Timer(const Duration(milliseconds: 4500), () {
      if (!_disposed && state.toast?.id == msg.id) {
        state = state.copyWith(toast: () => null);
      }
    });
  }

  void _flashRows(Set<String> ids) {
    _flashTimer?.cancel();
    state = state.copyWith(flashedIds: ids);
    _flashTimer = Timer(const Duration(milliseconds: 1400), () {
      if (!_disposed) {
        state = state.copyWith(flashedIds: const <String>{});
      }
    });
  }

  ({String month, ExpenseItem item})? _locateItem(String itemId) {
    for (final entry in state.itemsByMonth.entries) {
      for (final item in entry.value) {
        if (item.id == itemId) {
          return (month: entry.key, item: item);
        }
      }
    }
    return null;
  }

  void _replaceItemInMonth(
    String month,
    ExpenseItem updated, {
    bool markDirty = false,
  }) {
    final list = state.itemsByMonth[month];
    if (list == null) return;
    final nextList = [
      for (final item in list)
        if (item.id == updated.id) updated else item,
    ];
    final nextMap = Map<String, List<ExpenseItem>>.from(state.itemsByMonth)
      ..[month] = nextList;
    final nextDirty = markDirty
        ? (Set<String>.from(state.dirtyMonths)..add(month))
        : state.dirtyMonths;
    state = state.copyWith(
      itemsByMonth: nextMap,
      dirtyMonths: nextDirty,
      syncing: markDirty ? true : state.syncing,
    );
  }

  void _replaceItemByIdInMonth(
    String month,
    String oldId,
    ExpenseItem replacement,
  ) {
    final list = state.itemsByMonth[month];
    if (list == null) return;
    final nextList = [
      for (final item in list)
        if (item.id == oldId) replacement else item,
    ];
    final nextMap = Map<String, List<ExpenseItem>>.from(state.itemsByMonth)
      ..[month] = nextList;
    state = state.copyWith(itemsByMonth: nextMap);
  }

  MoneyAccount? _resolveAccount({
    String? accountId,
    String? accountName,
    required bool fallbackDefault,
  }) {
    final usable = state.usableAccounts;
    if (accountId != null && accountId.trim().isNotEmpty) {
      for (final a in usable) {
        if (a.id == accountId.trim()) return a;
      }
    }
    if (accountName != null && accountName.trim().isNotEmpty) {
      final targetLower = accountName.trim().toLowerCase();
      for (final a in usable) {
        if (a.name.trim().toLowerCase() == targetLower) return a;
      }
      final folded = foldDiacritics(targetLower);
      if (folded.contains('tien mat')) {
        final cash = usable
            .where((a) => a.kind == MoneyAccountKind.cash)
            .firstOrNull;
        if (cash != null) return cash;
      } else if (folded.contains('ung') || folded.contains('vi')) {
        final adv = usable
            .where((a) => a.kind == MoneyAccountKind.advance)
            .firstOrNull;
        if (adv != null) return adv;
      } else if (folded.contains('ngan hang') ||
          folded.contains('chuyen khoan')) {
        final bank = usable
            .where((a) => a.kind == MoneyAccountKind.bank)
            .firstOrNull;
        if (bank != null) return bank;
      }
    }
    return fallbackDefault ? state.defaultPaymentAccount : null;
  }
}
