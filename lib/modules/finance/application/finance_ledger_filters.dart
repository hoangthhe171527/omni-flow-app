part of 'finance_providers.dart';

/// Tìm kiếm, sắp xếp và bộ lọc của danh sách khoản chi (chỉ đổi trạng thái xem).
mixin _FinanceLedgerFilters on _FinanceLedgerCore {
  /// Bật / tắt thanh tìm kiếm.
  void toggleSearch() {
    final nextOpen = !state.searchOpen;
    state = state.copyWith(
      searchOpen: nextOpen,
      searchQuery: nextOpen ? state.searchQuery : '',
    );
  }

  /// Đóng thanh tìm kiếm và xoá từ khoá.
  void clearSearch() {
    state = state.copyWith(searchOpen: false, searchQuery: '');
  }

  /// Cập nhật từ khoá tìm kiếm.
  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  /// Đổi chế độ sắp xếp danh sách.
  void setSortMode(ExpenseSortMode mode) {
    state = state.copyWith(sortMode: mode);
  }

  /// Bật / tắt bảng tỷ trọng nhóm.
  void toggleGroupBreakdown() {
    state = state.copyWith(grpOpen: !state.grpOpen);
  }

  /// Lọc theo trạng thái `'paid'` hoặc `'owe'`.
  void toggleStatusFilter(String status) {
    final next = state.fltStatus == status ? null : status;
    state = state.copyWith(fltStatus: () => next);
  }

  /// Lọc theo nhóm chi phí.
  void toggleGroupFilter(String groupId) {
    final next = state.fltGroup == groupId ? null : groupId;
    state = state.copyWith(fltGroup: () => next);
  }

  /// Xoá toàn bộ bộ lọc và đưa sắp xếp về mặc định.
  void clearFilters() {
    state = state.copyWith(
      fltStatus: () => null,
      fltGroup: () => null,
      sortMode: ExpenseSortMode.spentDateDesc,
    );
  }
}
