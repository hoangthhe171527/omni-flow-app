import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/sales_calendar.dart';
import '../data/sales_api.dart';

/// Các trang đã nạp của một danh sách theo con trỏ (Lịch nhắc, Hoạt động).
@immutable
class CursorList<T> {
  const CursorList({
    this.rows = const [],
    this.nextCursor,
    this.loadingMore = false,
    this.counts = const {},
    this.date,
  });

  final List<T> rows;
  final String? nextCursor;
  final bool loadingMore;

  /// Lịch nhắc: số đếm theo nguồn + nhóm, của trang đầu.
  final Map<String, int> counts;

  /// Lịch nhắc: hôm nay theo API.
  final DateTime? date;

  bool get hasMore => nextCursor != null;

  CursorList<T> copyWith({
    List<T>? rows,
    String? nextCursor,
    bool clearCursor = false,
    bool? loadingMore,
  }) => CursorList<T>(
    rows: rows ?? this.rows,
    nextCursor: clearCursor ? null : (nextCursor ?? this.nextCursor),
    loadingMore: loadingMore ?? this.loadingMore,
    counts: counts,
    date: date,
  );
}

/// Lịch nhắc (`GET /sales/calendar`, Bản Chính 6C) theo nguồn đang chọn; null = mọi nguồn.
class SalesCalendarController
    extends
        AutoDisposeFamilyAsyncNotifier<
          CursorList<SalesCalendarRow>,
          SalesCalendarKind?
        > {
  int _generation = 0;

  @override
  Future<CursorList<SalesCalendarRow>> build(SalesCalendarKind? kind) async {
    ++_generation;
    final page = await ref.watch(salesApiProvider).calendar(kind: kind?.code);
    return CursorList(
      rows: page.rows,
      nextCursor: page.nextCursor,
      counts: page.counts,
      date: page.date,
    );
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore || current.loadingMore) return;
    final gen = _generation;
    state = AsyncData(current.copyWith(loadingMore: true));
    try {
      final next = await ref
          .read(salesApiProvider)
          .calendar(kind: arg?.code, cursor: current.nextCursor);
      if (gen != _generation) return;
      final seen = {for (final r in current.rows) r.key};
      state = AsyncData(
        current.copyWith(
          rows: [
            ...current.rows,
            for (final r in next.rows)
              if (seen.add(r.key)) r,
          ],
          nextCursor: next.nextCursor,
          clearCursor: next.nextCursor == null,
          loadingMore: false,
        ),
      );
    } catch (_) {
      if (gen == _generation) {
        state = AsyncData(current.copyWith(loadingMore: false));
      }
    }
  }

  /// Xong một nhắc tay (`POST /crm/reminders/{id}/complete`) rồi tải lại.
  Future<void> complete(String id) async {
    await ref.read(salesApiProvider).completeReminder(id);
    ref.invalidateSelf();
  }
}

final salesCalendarProvider = AsyncNotifierProvider.autoDispose
    .family<
      SalesCalendarController,
      CursorList<SalesCalendarRow>,
      SalesCalendarKind?
    >(SalesCalendarController.new);

/// Bộ lọc màn Hoạt động.
@immutable
class SalesActivityFilter {
  const SalesActivityFilter({this.period = '7', this.type});

  /// `1` · `7` · `30` · `all`.
  final String period;
  final SalesActivityType? type;

  @override
  bool operator ==(Object other) =>
      other is SalesActivityFilter &&
      other.period == period &&
      other.type == type;

  @override
  int get hashCode => Object.hash(period, type);
}

/// Hoạt động (`GET /sales/activities`, Bản Chính 6C): mới nhất trước, theo con trỏ.
class SalesActivityController
    extends
        AutoDisposeFamilyAsyncNotifier<
          CursorList<SalesActivityRow>,
          SalesActivityFilter
        > {
  int _generation = 0;

  @override
  Future<CursorList<SalesActivityRow>> build(SalesActivityFilter f) async {
    ++_generation;
    final page = await ref
        .watch(salesApiProvider)
        .activities(period: f.period, type: f.type?.code);
    return CursorList(rows: page.rows, nextCursor: page.nextCursor);
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore || current.loadingMore) return;
    final gen = _generation;
    state = AsyncData(current.copyWith(loadingMore: true));
    try {
      final next = await ref
          .read(salesApiProvider)
          .activities(
            period: arg.period,
            type: arg.type?.code,
            cursor: current.nextCursor,
          );
      if (gen != _generation) return;
      final seen = {for (final r in current.rows) r.key};
      state = AsyncData(
        current.copyWith(
          rows: [
            ...current.rows,
            for (final r in next.rows)
              if (seen.add(r.key)) r,
          ],
          nextCursor: next.nextCursor,
          clearCursor: next.nextCursor == null,
          loadingMore: false,
        ),
      );
    } catch (_) {
      if (gen == _generation) {
        state = AsyncData(current.copyWith(loadingMore: false));
      }
    }
  }
}

final salesActivityProvider = AsyncNotifierProvider.autoDispose
    .family<
      SalesActivityController,
      CursorList<SalesActivityRow>,
      SalesActivityFilter
    >(SalesActivityController.new);
