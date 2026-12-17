import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_envelope.dart';

/// Các dòng đã tải của một danh sách phân trang theo máy chủ.
@immutable
class PagedListState<T> {
  const PagedListState({
    required this.rows,
    required this.page,
    required this.hasMore,
    this.total = 0,
    this.counts = const {},
    this.loadingMore = false,
    this.loadFailed = false,
  });

  final List<T> rows;

  /// Trang server cuối cùng đã tải.
  final int page;

  /// Server còn trang sau.
  final bool hasMore;

  /// Tổng số dòng khớp lọc trên máy chủ.
  final int total;

  /// [Paged.counts] của trang đầu.
  final Map<String, int> counts;
  final bool loadingMore;

  /// Lượt tải thêm vừa hỏng: dừng tự tải, chờ người dùng bấm thử lại (không
  /// thì ô "đang tải" cuối danh sách tự gọi lại mãi khi mạng hỏng).
  final bool loadFailed;
}

/// Danh sách phân trang, tải thêm khi cuộn tới cuối. Server lọc theo [arg] —
/// app không lọc lại. Lớp con chỉ khai [watchChanges], [fetch] và [idOf].
abstract class PagedListController<T, A>
    extends AutoDisposeFamilyAsyncNotifier<PagedListState<T>, A> {
  static const pageSize = 50;
  int _generation = 0;

  /// `ref.watch` các số "đã ghi" khiến danh sách đọc lại từ đầu.
  void watchChanges();

  Future<Paged<T>> fetch(int page);

  String idOf(T row);

  @override
  Future<PagedListState<T>> build(A arg) async {
    watchChanges();
    // Lượt tải thêm đang bay của bản trước bị bỏ (xem loadMore).
    _generation++;
    final r = await fetch(1);
    return PagedListState(
      rows: r.items,
      page: 1,
      hasMore: r.hasMore,
      total: r.pagination.total,
      counts: r.counts,
    );
  }

  Future<void> loadMore() async {
    final cur = state.valueOrNull;
    if (cur == null || cur.loadingMore || !cur.hasMore) return;
    final gen = _generation;
    PagedListState<T> next({
      List<T> more = const [],
      int? page,
      bool? hasMore,
      bool loading = false,
      bool failed = false,
    }) => PagedListState(
      rows: [...cur.rows, ...more],
      page: page ?? cur.page,
      hasMore: hasMore ?? cur.hasMore,
      total: cur.total,
      counts: cur.counts,
      loadingMore: loading,
      loadFailed: failed,
    );
    state = AsyncData(next(loading: true));
    try {
      final page = cur.page + 1;
      final r = await fetch(page);
      if (gen != _generation) return;
      // Dòng mới chen vào giữa hai lượt làm dịch trang: bỏ dòng lặp.
      final seen = {for (final o in cur.rows) idOf(o)};
      state = AsyncData(
        next(
          more: [
            for (final o in r.items)
              if (seen.add(idOf(o))) o,
          ],
          page: page,
          hasMore: r.hasMore && r.items.isNotEmpty,
        ),
      );
    } catch (_) {
      if (gen != _generation) return;
      state = AsyncData(next(failed: true));
    }
  }
}
