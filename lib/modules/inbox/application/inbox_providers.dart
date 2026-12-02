import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/network/active_tenant.dart';
import '../../../core/network/api_envelope.dart';
import '../../../security/session/api_capabilities.dart';
import '../../../security/session/session_controller.dart';
import '../data/inbox_api.dart';
import '../domain/conversation.dart';
import '../domain/inbox_filter.dart';
import '../domain/inbox_permissions.dart';
import 'inbox_realtime.dart';

/// Module notifications bấm tín hiệu FCM qua file này; nó đã dọn sang
/// `inbox_realtime.dart` cùng hai tín hiệu gộp nhịp, nhưng vẫn ở đúng chỗ cũ
/// đối với người import.
export 'inbox_realtime.dart' show inboxRealtimeSignalProvider;

final inboxAccessProvider = Provider<InboxAccess>((ref) {
  return InboxAccess.of(ref.watch(accessProvider));
});

final inboxFilterProvider =
    NotifierProvider<InboxFilterController, InboxFilter>(
      InboxFilterController.new,
    );

class InboxFilterController extends Notifier<InboxFilter> {
  @override
  InboxFilter build() {
    ref.watch(activeTenantIdProvider);
    return const InboxFilter();
  }

  void setQuick(InboxQuickFilter quick) => state = state.copyWith(quick: quick);

  void setSearch(String search) => state = state.copyWith(search: search);

  void setChannel(Object? channel) => state = state.copyWith(
    channel: channel,
    // A specific account only makes sense within its own platform.
    connectionId: null,
  );

  void setConnection(String? connectionId) =>
      state = state.copyWith(connectionId: connectionId);

  void setLabel(String? label) => state = state.copyWith(label: label);

  /// Đặt lại toàn bộ, kể cả ô tìm. Báo qua [inboxFilterResetsProvider] để ô
  /// tìm huỷ lượt gõ đang chờ — kể cả khi `search` vốn đã rỗng nên không đổi.
  void reset() {
    state = const InboxFilter();
    ref.read(inboxFilterResetsProvider.notifier).state++;
  }

  /// Gỡ mọi bộ lọc được đếm trong [InboxFilter.activeCount]; giữ ô tìm (ô tìm
  /// có nút xoá riêng).
  void clearFilters() => state = InboxFilter(search: state.search);

  /// "Đặt lại" của nút phễu: gỡ mọi mục trong menu ([InboxFilter.menuCount]),
  /// giữ ô tìm và viên lọc nhanh đang chọn.
  void clearMenuFilters() => state = InboxFilter(
    search: state.search,
    quick: InboxFilter.pillQuick.contains(state.quick)
        ? state.quick
        : InboxQuickFilter.all,
  );
}

/// Tăng mỗi lần [InboxFilterController.reset] chạy.
final inboxFilterResetsProvider = StateProvider<int>((ref) => 0);

/// Query the current filter resolves to, including the caller's user id for the
/// "Của tôi" filter.
final _inboxQueryProvider = Provider<Map<String, dynamic>>((ref) {
  final filter = ref.watch(inboxFilterProvider);
  final userId = ref.watch(sessionProvider).user?.id;
  return filter.toQuery(currentUserId: userId);
});

final inboxFacetsProvider = FutureProvider.autoDispose<InboxFacets>((
  ref,
) async {
  // Keep the counts alive briefly across tab switches so the pills don't blink.
  ref.keepAlive();
  return ref.watch(inboxApiProvider).facets(ref.watch(_inboxQueryProvider));
});

/// Unread count on the inbox tab. Falls back to 0 rather than throwing — a
/// failed badge fetch must never break the shell.
final inboxUnreadBadgeProvider = Provider<int>((ref) {
  return ref.watch(inboxFacetsProvider).valueOrNull?.unread ?? 0;
});

final inboxLabelsProvider = FutureProvider.autoDispose<List<String>>((ref) {
  return ref.watch(inboxApiProvider).labels();
});

final quickRepliesProvider = FutureProvider.autoDispose<List<QuickReply>?>(
  (ref) => ref.watch(inboxApiProvider).quickReplies(),
);

final conversationAssetsProvider = FutureProvider.autoDispose
    .family<ConversationAssets, String>((ref, id) {
      return ref.watch(inboxApiProvider).assets(id);
    });

class ConversationListState {
  const ConversationListState({
    this.items = const [],
    this.cursor = const CursorPage.empty(),
    this.loadedBeyondFirstPage = false,
    this.loadingMore = false,
  });

  final List<Conversation> items;

  /// Con trỏ của trang CUỐI đã tải — `loadMore` đi tiếp từ đây.
  final CursorPage cursor;

  /// Đã cuộn quá trang 1: tin mới thì GỘP trang 1 lên đầu, không thay cả
  /// danh sách (APP-I3).
  final bool loadedBeyondFirstPage;
  final bool loadingMore;

  bool get hasMore => cursor.hasMore;

  ConversationListState copyWith({
    List<Conversation>? items,
    CursorPage? cursor,
    bool? loadedBeyondFirstPage,
    bool? loadingMore,
  }) => ConversationListState(
    items: items ?? this.items,
    cursor: cursor ?? this.cursor,
    loadedBeyondFirstPage: loadedBeyondFirstPage ?? this.loadedBeyondFirstPage,
    loadingMore: loadingMore ?? this.loadingMore,
  );
}

/// The conversation list. Rebuilds whenever the filter changes; exposes
/// `loadMore` for infinite scroll and `refresh` for pull-to-refresh.
class InboxListController
    extends AutoDisposeAsyncNotifier<ConversationListState> {
  /// Bumped by every (re)build; see [loadMore].
  int _generation = 0;

  /// Hẹn làm mới số đếm (badge tab + pill) sau một loạt `conversation.updated`.
  Timer? _facetsTimer;

  /// Số đếm hộp thư chỉ cần đúng trong vài giây: tenant sôi động bắn
  /// `conversation.updated` liên tục, và mỗi lô từng kéo theo một GET facets.
  /// Gộp mọi lô trong 3 giây thành MỘT lượt (lượt đầu mở cửa sổ, các lô sau
  /// trong cửa sổ đi chung).
  static const facetsDebounce = Duration(seconds: 3);

  void _invalidateFacetsSoon() {
    if (_facetsTimer?.isActive ?? false) return;
    _facetsTimer = Timer(facetsDebounce, () {
      _facetsTimer = null;
      ref.invalidate(inboxFacetsProvider);
    });
  }

  @override
  Future<ConversationListState> build() async {
    _generation++;
    ref.onDispose(() => _facetsTimer?.cancel());
    // `message.created` (đã gộp nhịp 400ms) KHÔNG dựng lại danh sách về trang
    // 1 — đang cuộn tới trang 3 mà nhảy về 30 dòng đầu là mất chỗ đang đọc
    // (APP-I3). Chỉ gộp trang 1 lên đầu. `listen` cũng giữ tín hiệu sống, nên
    // kênh tenant vẫn tự mở như khi `watch`.
    ref.listen<int>(inboxListSignalProvider, (previous, next) {
      if (previous != next) unawaited(_catchUp());
    });
    // `conversation.updated` KHÔNG dựng lại danh sách: chỉ vá đúng dòng đổi.
    ref.listen<ConversationUpdateBatch?>(inboxConversationUpdatesProvider, (
      _,
      batch,
    ) {
      if (batch != null) unawaited(_applyUpdates(batch));
    });
    final query = ref.watch(_inboxQueryProvider);
    final page = await ref
        .watch(inboxApiProvider)
        .list(query: query, pinned: _pinnedParam());
    return ConversationListState(items: page.items, cursor: page.cursor);
  }

  /// Kéo để làm mới / quay lại app: về trang 1 như một lượt tải mới.
  ///
  /// Không gọi lại [build]: mỗi lần gọi `build` ngoài vòng dựng là thêm một
  /// bộ `ref.listen` nữa, và một tín hiệu sau đó chạy gộp trang hai lần.
  ///
  /// Kết quả về khi danh sách đã được dựng lại (đổi bộ lọc, một lượt làm mới
  /// khác) thì bỏ: nó thuộc một danh sách không còn nữa (review M3).
  Future<void> refresh() async {
    ref.invalidate(inboxFacetsProvider);
    // Trước `await`: sau đó provider có thể đã bị dọn, `ref` không còn dùng
    // được.
    _refreshPinned();
    final generation = ++_generation;
    final result = await AsyncValue.guard(() async {
      final page = await ref
          .read(inboxApiProvider)
          .list(query: ref.read(_inboxQueryProvider), pinned: _pinnedParam());
      return ConversationListState(items: page.items, cursor: page.cursor);
    });
    if (generation != _generation) return;
    state = result;
  }

  /// Nhịp poll dự phòng thấy có thay đổi: gộp trang 1 lên đầu, giữ các trang
  /// đã cuộn (cùng đường với tin mới qua realtime).
  Future<void> mergeLatest() {
    ref.invalidate(inboxFacetsProvider);
    _refreshPinned();
    return _catchUp();
  }

  /// Mục "Đã ghim" làm mới cùng nhịp với danh sách chính — chỉ khi nó đang
  /// được dựng (không dựng hộ một provider không ai xem).
  void _refreshPinned() {
    if (!ref.exists(pinnedConversationsProvider)) return;
    try {
      unawaited(ref.read(pinnedConversationsProvider.notifier).refresh());
    } catch (_) {
      // Provider vừa bị dọn giữa hai lệnh: không có gì để làm mới.
    }
  }

  /// `pinned=0` ở MỌI lượt tải danh sách chính: hội thoại tôi ghim nằm trong
  /// mục "Đã ghim". Quên một chỗ là dòng ghim hiện hai lần sau lượt gộp. Tab
  /// "Đã chặn" không có mục ghim, nên không lọc — hội thoại ghim đã chặn
  /// phải hiện ở đó.
  bool? _pinnedParam() =>
      ref.read(inboxFilterProvider).quick == InboxQuickFilter.blocked
      ? null
      : false;

  /// Hội thoại [c] có thuộc danh sách CHÍNH không: như [InboxFilter.matches],
  /// cộng luật "dòng ghim ở mục Đã ghim" (trừ tab "Đã chặn").
  bool? _belongs(Conversation c) {
    final filter = ref.read(inboxFilterProvider);
    if (c.isPinned && filter.quick != InboxQuickFilter.blocked) return false;
    return filter.matches(c, currentUserId: ref.read(sessionProvider).user?.id);
  }

  /// Tín hiệu hay nhịp poll: gộp trang 1. Danh sách đang LỖI (chưa có giá trị
  /// nào, vd lượt đầu rơi lúc mạng chập chờn) thì tải lại trang 1 — không thì
  /// màn đứng ở trạng thái lỗi tới khi người dùng tự bấm "Thử lại" (review M2).
  Future<void> _catchUp() {
    if (state.hasError && state.valueOrNull == null) return refresh();
    return _mergeFirstPage();
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore || current.loadingMore) return;
    final generation = _generation;

    state = AsyncData(current.copyWith(loadingMore: true));

    try {
      final next = await ref
          .read(inboxApiProvider)
          .list(
            query: ref.read(_inboxQueryProvider),
            before: current.cursor.nextBefore,
            pinned: _pinnedParam(),
          );
      // The list was rebuilt while this page was in flight (filter change,
      // realtime signal, pull-to-refresh): its page 2 belongs to a list that
      // no longer exists. The fresh list wins.
      if (generation != _generation) return;
      // Append to what is on screen NOW — a [patch] may have landed meanwhile.
      final latest = state.valueOrNull ?? current;
      // Một hội thoại mới chèn lên đầu (vá theo `conversation.updated`) đẩy
      // các trang phía server lùi một dòng: bỏ dòng đã có thay vì hiện hai lần.
      final shown = {for (final c in latest.items) c.id};
      state = AsyncData(
        ConversationListState(
          items: [
            ...latest.items,
            for (final c in next.items)
              if (!shown.contains(c.id)) c,
          ],
          cursor: next.cursor,
          loadedBeyondFirstPage: true,
        ),
      );
    } catch (_) {
      if (generation != _generation) return;
      final latest = state.valueOrNull ?? current;
      // Keep what's on screen; the footer shows a retry.
      state = AsyncData(
        latest.copyWith(cursor: current.cursor, loadingMore: false),
      );
    }
  }

  /// Applies a locally-known change without a round trip — used after assign,
  /// mark-read and labelling so the row updates the moment the sheet closes.
  void patch(Conversation updated) {
    final current = state.valueOrNull;
    if (current == null) return;
    // copyWith: a page in flight stays in flight — dropping the flag would let
    // a second scroll request the same page again.
    state = AsyncData(
      current.copyWith(
        items: [
          for (final item in current.items)
            if (item.id == updated.id) updated else item,
        ],
      ),
    );
  }

  /// Áp một thay đổi tự mình vừa làm (đóng, đọc, gán, nhãn) và XÉT LẠI theo
  /// bộ lọc — cùng vị từ với server ([InboxFilter.matches]). Hội thoại vừa
  /// lưu trữ rời tab "Tất cả" ngay; không tự xét được (đang tìm) thì vá.
  ///
  /// Khớp mà chưa có trên màn thì CHÈN (vd vừa bỏ ghim: dòng rời mục "Đã
  /// ghim" và phải về đúng chỗ ở đây, không biến khỏi cả hai mục).
  void reconcile(Conversation updated) {
    switch (_belongs(updated)) {
      case false:
        _remove({updated.id});
      case true:
        _insert(updated);
      case null:
        patch(updated);
    }
    ref.invalidate(inboxFacetsProvider);
  }

  /// Vá theo id tối đa bấy nhiêu dòng mỗi loạt; nhiều hơn (gán hàng loạt)
  /// thì làm mới trang 1 kiểu gộp — một request thay vì hàng chục.
  static const _maxPatchIds = 10;

  /// Áp một loạt `conversation.updated` mà KHÔNG co danh sách về trang 1.
  ///
  /// Mỗi hội thoại liên quan được hỏi lại đúng một lần (GET theo id), rồi
  /// XÉT LẠI theo bộ lọc đang chọn ([InboxFilter.matches], cùng vị từ với
  /// server):
  /// - còn khớp: vá tại chỗ (đang hiện) hoặc chèn theo `last_message_at` (chưa
  ///   hiện — vd vừa được giao cho mình);
  /// - hết khớp: bỏ dòng — hội thoại vừa được giao rời tab "Chưa gán" ngay;
  /// - không tự xét được (đang tìm kiếm…): vá rồi gộp trang 1 từ server.
  ///
  /// 404/403 thì bỏ dòng (không còn thuộc về người xem). `deleted` bỏ dòng
  /// không hỏi. `read` của hội thoại không có trên màn thì bỏ qua — người
  /// khác mở hội thoại không thêm gì vào danh sách của mình.
  Future<void> _applyUpdates(ConversationUpdateBatch batch) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final generation = _generation;
    final blockedTab =
        ref.read(inboxFilterProvider).quick == InboxQuickFilter.blocked;

    final loaded = {for (final c in current.items) c.id};
    final deleted = <String>{};
    var fetch = <String>[];
    var merge = batch.unscoped;
    batch.reasonsById.forEach((id, reasons) {
      // Vừa bị chặn: bỏ dòng NGAY, không hỏi lại — kể cả khi loạt quá dài
      // phải gộp trang 1, vì gộp trang 1 không chạm tới dòng ở trang 3.
      final justBlocked =
          !blockedTab &&
          reasons.contains('blocked') &&
          !reasons.contains('unblocked');
      if (reasons.contains('deleted') || justBlocked) {
        if (loaded.contains(id)) deleted.add(id);
      } else if (loaded.contains(id) || !reasons.every((r) => r == 'read')) {
        fetch.add(id);
      }
    });
    if (fetch.length > _maxPatchIds) {
      fetch = const [];
      merge = true;
    }
    if (!merge && deleted.isEmpty && fetch.isEmpty) return;

    _invalidateFacetsSoon();
    if (deleted.isNotEmpty) _remove(deleted);

    final api = ref.read(inboxApiProvider);
    final fresh = <Conversation>[];
    final gone = <String>{};
    await Future.wait(
      fetch.map((id) async {
        try {
          fresh.add(await api.get(id));
        } on NotFoundException {
          gone.add(id);
        } on ForbiddenException {
          gone.add(id);
        } catch (_) {
          // Dòng đang hiện thì giữ bản cũ (nhịp poll sẽ sửa); hội thoại chưa
          // hiện thì không biết có thuộc danh sách không — hỏi trang 1.
          if (!loaded.contains(id)) merge = true;
        }
      }),
    );
    if (generation != _generation) return;

    for (final c in fresh) {
      final matches = _belongs(c);
      if (matches == null) {
        if (loaded.contains(c.id)) patch(c);
        merge = true;
      } else if (!matches) {
        gone.add(c.id);
      } else if (loaded.contains(c.id)) {
        patch(c);
      } else {
        _insert(c);
      }
    }
    if (gone.isNotEmpty) _remove(gone);

    if (merge) await _mergeFirstPage();
  }

  /// Chèn một hội thoại vừa khớp bộ lọc vào đúng chỗ theo `last_message_at`
  /// (mới nhất trên cùng). Cũ hơn mọi dòng đã tải mà server còn trang sau thì
  /// không chèn: chỗ của nó ở trang chưa tải, cuộn tới sẽ gặp.
  void _insert(Conversation c) {
    final current = state.valueOrNull;
    if (current == null) return;
    if (current.items.any((x) => x.id == c.id)) {
      patch(c);
      return;
    }
    final at = c.lastMessageAt;
    var index = at == null
        ? -1
        : current.items.indexWhere(
            (x) => x.lastMessageAt == null || x.lastMessageAt!.isBefore(at),
          );
    if (index < 0) {
      if (current.hasMore) return;
      index = current.items.length;
    }
    state = AsyncData(
      current.copyWith(items: [...current.items]..insert(index, c)),
    );
  }

  /// Lấy trang 1 và đặt lên đầu, GIỮ các trang đã cuộn phía sau.
  Future<void> _mergeFirstPage() async {
    final generation = _generation;
    final CursorPaged<Conversation> page;
    try {
      page = await ref
          .read(inboxApiProvider)
          .list(query: ref.read(_inboxQueryProvider), pinned: _pinnedParam());
    } catch (_) {
      return;
    }
    if (generation != _generation) return;
    final latest = state.valueOrNull;
    if (latest == null) return;

    // Mới có trang 1 trên màn: thay hẳn, như một lượt tải lại thường.
    if (!latest.loadedBeyondFirstPage && !latest.loadingMore) {
      state = AsyncData(
        ConversationListState(items: page.items, cursor: page.cursor),
      );
      return;
    }

    // Hơn một trang hội thoại có tin mới từ lượt gộp trước (vd socket chết
    // lặng, poll 2 phút): trang 1 chưa chạm tới phần đã tải, và một hội thoại
    // chưa từng tải mà nằm ngoài trang 1 sẽ không bao giờ hiện — `loadMore`
    // đi tiếp từ con trỏ cũ, sau chỗ nó (review M1). Tải tiếp tới khi gặp một
    // dòng đã có trên màn và chưa đổi; quá trần thì thay hẳn cửa sổ bằng phần
    // vừa tải (con trỏ theo trang cuối vừa tải), như một lượt làm mới.
    final known = {for (final c in latest.items) c.id: c.lastMessageAt};
    bool reachesKnown(List<Conversation> items) => items.any(
      (c) => known.containsKey(c.id) && known[c.id] == c.lastMessageAt,
    );
    final fetched = [...page.items];
    var tail = page;
    var pages = 1;
    while (!reachesKnown(tail.items) &&
        tail.cursor.hasMore &&
        pages < _maxMergePages) {
      try {
        tail = await ref
            .read(inboxApiProvider)
            .list(
              query: ref.read(_inboxQueryProvider),
              before: tail.cursor.nextBefore,
              pinned: _pinnedParam(),
            );
      } catch (_) {
        return;
      }
      if (generation != _generation) return;
      fetched.addAll(tail.items);
      pages++;
    }
    final current = state.valueOrNull;
    if (current == null) return;

    final seen = <String>{};
    final fresh = [
      for (final c in fetched)
        if (seen.add(c.id)) c,
    ];
    if (!reachesKnown(tail.items)) {
      // Trang đang tải dở (nếu có) thuộc cửa sổ cũ: bỏ nó.
      _generation++;
      state = AsyncData(
        ConversationListState(
          items: fresh,
          cursor: tail.cursor,
          loadedBeyondFirstPage: true,
        ),
      );
      return;
    }

    // Giữ con trỏ của trang đã cuộn: `loadMore` đi tiếp từ chỗ cũ.
    state = AsyncData(
      current.copyWith(
        items: [
          ...fresh,
          for (final c in current.items)
            if (!seen.contains(c.id)) c,
        ],
      ),
    );
  }

  /// Trần số trang một lượt gộp được tải (xem [_mergeFirstPage]).
  static const _maxMergePages = 4;

  void _remove(Set<String> ids) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        items: [
          for (final c in current.items)
            if (!ids.contains(c.id)) c,
        ],
      ),
    );
  }
}

final inboxListProvider =
    AutoDisposeAsyncNotifierProvider<
      InboxListController,
      ConversationListState
    >(InboxListController.new);

/// Mục "Đã ghim" ở đầu Hộp thư: MỘT trang `pinned=1&per_page=50` theo cùng
/// bộ lọc với danh sách chính (danh sách chính `pinned=0`), nên hai mục gộp
/// lại đúng bằng kết quả bộ lọc, không trùng, không sót.
final pinnedConversationsProvider =
    AutoDisposeAsyncNotifierProvider<
      PinnedConversationsController,
      List<Conversation>
    >(PinnedConversationsController.new);

class PinnedConversationsController
    extends AutoDisposeAsyncNotifier<List<Conversation>> {
  /// = trần ghim của server (`InboxController::PIN_LIMIT`): mục luôn gọn
  /// trong một trang.
  static const pageSize = 50;

  int _generation = 0;

  @override
  Future<List<Conversation>> build() async {
    _generation++;
    ref.listen<int>(inboxListSignalProvider, (previous, next) {
      if (previous != next) unawaited(refresh());
    });
    ref.listen<ConversationUpdateBatch?>(inboxConversationUpdatesProvider, (
      _,
      batch,
    ) {
      if (batch != null) _onUpdates(batch);
    });
    final query = ref.watch(_inboxQueryProvider);
    // Tab "Đã chặn": không có mục ghim.
    if (ref.read(inboxFilterProvider).quick == InboxQuickFilter.blocked) {
      return const [];
    }
    return _fetch(query);
  }

  Future<List<Conversation>> _fetch(Map<String, dynamic> query) async {
    final page = await ref
        .read(inboxApiProvider)
        .list(query: query, pinned: true, perPage: pageSize);
    // `is_pinned` là sự thật: API cũ không hiểu `pinned` trả cả danh sách,
    // và mục ghim không được thành bản sao của danh sách chính.
    return [
      for (final c in page.items)
        if (c.isPinned && !c.isBlocked) c,
    ];
  }

  /// Tải lại; lỗi thì GIỮ dữ liệu cũ (mục ghim không bao giờ làm hỏng màn).
  Future<void> refresh() async {
    if (ref.read(inboxFilterProvider).quick == InboxQuickFilter.blocked) {
      return;
    }
    final generation = ++_generation;
    try {
      final items = await _fetch(ref.read(_inboxQueryProvider));
      if (generation != _generation) return;
      state = AsyncData(items);
    } catch (_) {
      // Lượt sau sửa; đang có dữ liệu thì giữ.
    }
  }

  /// `conversation.updated`: vừa chặn thì bỏ ngay; đụng tới một dòng đang
  /// ghim hoặc lý do khác `read` thì tải lại (≤ 50 dòng, một request).
  void _onUpdates(ConversationUpdateBatch batch) {
    final shown = {for (final c in state.valueOrNull ?? const []) c.id};
    var reload = batch.unscoped;
    batch.reasonsById.forEach((id, reasons) {
      if (reasons.contains('deleted') ||
          (reasons.contains('blocked') && !reasons.contains('unblocked'))) {
        remove(id);
      } else if (shown.contains(id) || !reasons.every((r) => r == 'read')) {
        reload = true;
      }
    });
    if (reload) unawaited(refresh());
  }

  /// Áp kết quả một thao tác của chính mình: không còn ghim / đã chặn / hết
  /// khớp bộ lọc → bỏ; còn lại chèn hoặc thay, theo `last_message_at`.
  void upsert(Conversation c) {
    final current = state.valueOrNull;
    if (current == null) return;
    final filter = ref.read(inboxFilterProvider);
    if (filter.quick == InboxQuickFilter.blocked) return;
    final userId = ref.read(sessionProvider).user?.id;
    if (!c.isPinned ||
        c.isBlocked ||
        filter.matches(c, currentUserId: userId) == false) {
      remove(c.id);
      return;
    }
    final rest = [
      for (final x in current)
        if (x.id != c.id) x,
    ];
    final at = c.lastMessageAt;
    var index = at == null
        ? -1
        : rest.indexWhere(
            (x) => x.lastMessageAt == null || x.lastMessageAt!.isBefore(at),
          );
    if (index < 0) index = rest.length;
    state = AsyncData([...rest]..insert(index, c));
  }

  void remove(String id) {
    final current = state.valueOrNull;
    if (current == null || !current.any((c) => c.id == id)) return;
    state = AsyncData([
      for (final c in current)
        if (c.id != id) c,
    ]);
  }
}

final conversationProvider = FutureProvider.autoDispose
    .family<Conversation, String>((ref, id) {
      return ref.watch(inboxApiProvider).get(id);
    });

final conversationContextProvider = FutureProvider.autoDispose
    .family<ConversationContext, String>((ref, id) {
      return ref.watch(inboxApiProvider).context(id);
    });

/// Tin khớp NỘI DUNG ô tìm (bug sheet 12/11/2026): từ 2 ký tự, khi API khai
/// `inbox.message_search`, theo cùng bộ lọc với danh sách. Rỗng khi không tìm.
final inboxMessageSearchProvider =
    FutureProvider.autoDispose<List<MessageSearchHit>>((ref) async {
      final search = ref.watch(
        inboxFilterProvider.select((f) => f.search.trim()),
      );
      final supported = ref.watch(
        apiSupportsProvider(ApiCapability.inboxMessageSearch),
      );
      if (!supported || search.length < 2) return const [];
      return ref
          .watch(inboxApiProvider)
          .searchAllMessages(search, filter: ref.watch(_inboxQueryProvider));
    });
