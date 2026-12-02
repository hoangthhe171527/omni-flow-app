import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/channel.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/permissions/access_scope.dart';
import '../../../core/realtime/realtime_client.dart';
import '../../../security/session/session_controller.dart';
import '../../chat/chat.dart';
import '../application/inbox_providers.dart';
import '../application/inbox_realtime.dart';
import '../application/inbox_sounds.dart';
import '../data/inbox_api.dart';
import '../domain/inbox_filter.dart';
import '../inbox_routes.dart';
import '../domain/conversation.dart';
import 'widgets/conversation_actions.dart';
import 'widgets/conversation_peek.dart';
import 'widgets/conversation_row.dart';
import 'widgets/inbox_filter_bar.dart';
import 'widgets/inbox_pinned_section.dart';
import 'widgets/message_hits_section.dart';

class InboxPage extends ConsumerStatefulWidget {
  const InboxPage({super.key});

  @override
  ConsumerState<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends ConsumerState<InboxPage>
    with WidgetsBindingObserver {
  final _scrollController = ScrollController();
  bool _filtersOpen = false;
  Timer? _syncTimer;

  /// Nhịp poll dự phòng theo trạng thái socket thật (MS-I38).
  final _realtime = InboxRealtime.inbox();
  String? _syncCursor;
  bool _syncing = false;

  /// Tab Hộp thư đang hiện? Một tab nằm trong `IndexedStack` vẫn sống nhưng
  /// `TickerMode` tắt; poll dự phòng cho một màn không ai nhìn là request phí.
  bool _tabVisible = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addObserver(this);
    _realtime.setState(
      ref.read(realtimeStatusProvider).valueOrNull ?? RealtimeStatus.disabled,
    );
    _startRealtimeFallback();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible == _tabVisible) return;
    _tabVisible = visible;
    // Hiện lại thì dựng lại hẹn giờ; ẩn đi thì `_startRealtimeFallback` chỉ huỷ.
    _startRealtimeFallback();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _syncTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(inboxListProvider.notifier).refresh();
      _startRealtimeFallback();
    } else {
      _syncTimer?.cancel();
      _syncTimer = null;
    }
  }

  /// The catch-up poll, at whichever interval the socket's health calls for.
  ///
  /// Hẹn giờ MỘT lượt rồi tự đặt lại, không `Timer.periodic`: chu kỳ của một
  /// `Timer` là cố định lúc tạo, mà nhịp ở đây giãn dần sau mỗi lượt và mang
  /// nhiễu riêng từng lượt. Kênh còn sống thì không có lượt nào cả.
  void _startRealtimeFallback() {
    _syncTimer?.cancel();
    _syncTimer = null;
    if (!_tabVisible) return;
    final period = _realtime.pollInterval;
    if (period == null) return;
    _syncTimer = Timer(period, _pollTick);
  }

  Future<void> _pollTick() async {
    _syncTimer = null;
    await _catchUpChanges();
    if (!mounted) return;
    // Vẫn chưa có socket sau lượt này: lượt sau giãn ra.
    _realtime.tickBackoff();
    _startRealtimeFallback();
  }

  Future<void> _catchUpChanges() async {
    if (!mounted || _syncing) return;
    _syncing = true;
    try {
      final changes = await ref.read(inboxApiProvider).changes(_syncCursor);
      if (!mounted) return;
      _syncCursor = changes.cursor.isEmpty ? _syncCursor : changes.cursor;
      if (changes.count > 0) {
        // Gộp trang 1, không dựng lại: đang cuộn thì không nhảy về đầu
        // (APP-I3). `mergeLatest` cũng làm mới số đếm.
        await ref.read(inboxListProvider.notifier).mergeLatest();
      }
    } catch (_) {
      // The next interval retries; a temporary network failure must not blank
      // the cached inbox or make the app look disconnected.
    } finally {
      _syncing = false;
    }
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 400) {
      ref.read(inboxListProvider.notifier).loadMore();
    }
  }

  Future<void> _openFilters(Rect anchor) async {
    if (_filtersOpen) return;
    setState(() => _filtersOpen = true);
    await showInboxFilterMenu(context: context, anchor: anchor);
    if (mounted) setState(() => _filtersOpen = false);
  }

  Future<void> _openPeek(Conversation c) async {
    final actions = ConversationActions(ref, context);
    await showConversationPeek(
      context: context,
      conversation: c,
      onOpen: () =>
          context.pushNamed(InboxRoutes.thread, pathParameters: {'id': c.id}),
      onAction: (action) => switch (action) {
        PeekAction.markRead => actions.markRead(c),
        PeekAction.markUnread => actions.markUnread(c),
        PeekAction.assign => actions.assign(c),
        PeekAction.label => actions.addLabel(c),
        PeekAction.pin => actions.setPinned(c, true),
        PeekAction.unpin => actions.setPinned(c, false),
        PeekAction.mute => actions.setMuted(c, true),
        PeekAction.unmute => actions.setMuted(c, false),
        PeekAction.archive => actions.setArchived(c, true),
        PeekAction.reopen => actions.setArchived(c, false),
        PeekAction.block => actions.setBlocked(c, true),
        PeekAction.unblock => actions.setBlocked(c, false),
      },
    );
  }

  /// Số chưa đọc của lượt danh sách trước — so để biết tin khách vừa đến
  /// (âm thanh). Null = chưa có mốc: mở Hộp thư không kêu vì tin cũ.
  Map<String, int>? _unreadSeen;

  /// Nháp theo hội thoại (dòng "Nháp: …"), đọc trong `build`.
  Map<String, String> _drafts = const {};

  void _soundForArrivals(List<Conversation> items) {
    final previous = _unreadSeen;
    // Danh sách rỗng (đang tải) không làm mốc.
    if (items.isNotEmpty || previous != null) {
      _unreadSeen = {for (final c in items) c.id: c.unread};
    }
    if (!_tabVisible) return;
    final myId = ref.read(sessionProvider).user?.id;
    if (inboxInboundArrivals(previous, items, myId).isNotEmpty) {
      ref.read(inboxSoundsProvider).incoming();
    }
  }

  Widget _row(Conversation conversation) => ConversationRow(
    key: ValueKey('row-${conversation.id}'),
    conversation: conversation,
    draft: _drafts['inbox:${conversation.id}'],
    onPeek: () => _openPeek(conversation),
    onTap: () {
      // Mở từ danh sách đang lọc theo ô tìm → vào "Tìm gần đây".
      OmniSearchScreen.remember(
        context,
        OmniSearchItem<Conversation>(
          id: conversation.id,
          title: conversation.title,
        ),
      );
      context.pushNamed(
        InboxRoutes.thread,
        pathParameters: {'id': conversation.id},
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    // Một tín hiệu gộp nhịp cho cả danh sách lẫn số đếm. Danh sách tự gộp
    // trang 1 vì `InboxListController` nghe tín hiệu này; ở đây chỉ còn số đếm.
    // Trước đây chỗ này gọi thêm `refresh()` trong khi controller cũng đang
    // dựng lại — hai lượt tải cho một sự kiện.
    ref.listen<int>(inboxListSignalProvider, (previous, next) {
      if (previous == next || !mounted) return;
      ref.invalidate(inboxFacetsProvider);
    });

    // A socket that drops has to put the poll back on its tight interval, and a
    // socket that comes up has to stop it again.
    ref.listen<AsyncValue<RealtimeStatus>>(realtimeStatusProvider, (_, next) {
      final status = next.valueOrNull ?? RealtimeStatus.disabled;
      if (_realtime.setState(status) && mounted) {
        _startRealtimeFallback();
      }
    });
    // Âm thanh (chốt 01/12): tin khách đến hội thoại giao cho tôi / chưa
    // giao, khi danh sách đang hiện.
    ref.listen<AsyncValue<ConversationListState>>(inboxListProvider, (_, next) {
      final items = next.valueOrNull?.items;
      if (items != null) _soundForArrivals(items);
    });
    _drafts = ref.watch(chatDraftsProvider);
    final access = ref.watch(inboxAccessProvider);
    final list = ref.watch(inboxListProvider);
    // Mục ghim lỗi hay đang tải thì ẩn — danh sách chính vẫn hiện.
    final pinned =
        ref.watch(pinnedConversationsProvider).valueOrNull ??
        const <Conversation>[];
    // Lọc nằm ở ô tìm của thanh trên (người dùng bỏ hàng chip 2026-11-08).
    final lead = pinned.isEmpty ? 0 : 1;
    // Tin khớp nội dung ô tìm (bug sheet 12/11/2026): nhóm "Tin nhắn" cuối danh
    // sách. Lỗi hay đang tải thì ẩn — danh sách hội thoại vẫn hiện.
    final hits =
        ref.watch(inboxMessageSearchProvider).valueOrNull ??
        const <MessageSearchHit>[];
    final term = ref.watch(inboxFilterProvider.select((f) => f.search.trim()));
    final scheme = Theme.of(context).colorScheme;

    // Thanh tìm chung (01/12/2026): Hộp thư tìm trên máy chủ (cả nội dung
    // tin) nên lọc tại chỗ danh sách của mình; lớp tìm chỉ hiện "Tìm gần đây"
    // lúc chưa gõ.
    return OmniSearchScreen<Conversation>(
      id: 'inbox',
      onOpen: (it) =>
          context.pushNamed(InboxRoutes.thread, pathParameters: {'id': it.id}),
      child: Scaffold(
        extendBodyBehindAppBar: access.readScope != AccessScope.own,
        // Header and list on ONE plane. The AppBar was painted with `background`
        // (#F8F8FC) while the rows use `surface` (white), so the whole search area
        // read as a tinted panel framing itself — the "khung mờ" around the search
        // field was that seam, not a border on the field.
        // Nền xám để thẻ nhóm lồng nổi lên.
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: OmniTopBar(
          semanticsTitle: 'Hộp thư',
          bottom: InboxSearchRow(
            filtersOpen: _filtersOpen,
            onOpenFilters: _openFilters,
          ),
          // Tất cả · Chưa đọc · Của tôi ra ngoài dạng viên (duyệt 02/12/2026);
          // phễu giữ kênh / nhãn / tình trạng.
          filters: const InboxQuickPills(),
        ),
        body: OmniTopBarOverlap.wrap(
          child: Builder(
            builder: (context) {
              final topInset = OmniTopBarOverlap.of(context);
              return Column(
                children: [
                  // A member scoped to `inbox.read.own` sees only threads assigned to
                  // them — not the unassigned pool. Saying so up front stops "hộp thư
                  // trống" being read as a sync failure.
                  if (access.readScope == AccessScope.own)
                    // A quiet line, not a coloured banner. It is a standing fact about
                    // this rep's scope, not an alert — a filled strip gave it the weight
                    // of a warning every single time the screen opened.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                      child: Text(
                        'Bạn đang xem các hội thoại được gán cho mình.',
                        style: OmniType.micro.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  Expanded(
                    child: RefreshIndicator.adaptive(
                      key: const Key('inbox-conversation-list'),
                      edgeOffset: topInset,
                      onRefresh: () =>
                          ref.read(inboxListProvider.notifier).refresh(),
                      child: OmniAsyncView(
                        value: list,
                        onRetry: () => ref.invalidate(inboxListProvider),
                        // Rỗng chỉ khi CẢ HAI mục rỗng.
                        isEmpty: (state) =>
                            state.items.isEmpty &&
                            pinned.isEmpty &&
                            hits.isEmpty,
                        empty: _empty(),
                        data: (state) => ListView.separated(
                          controller: _scrollController,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: EdgeInsets.only(
                            top: topInset,
                            // Phần thanh tab che + 24 (G9), không hằng 112.
                            bottom: OmniFabLayer.listBottom(
                              context,
                              hasFab: false,
                            ),
                          ),
                          // Mục "Đã ghim" (nếu có) là dòng đầu của CÙNG danh
                          // sách: một ScrollController, `loadMore` vẫn theo
                          // `extentAfter`.
                          itemCount:
                              lead +
                              state.items.length +
                              (state.hasMore ? 1 : 0) +
                              (hits.isEmpty ? 0 : 1),
                          // Zalo separates rows with a hairline indented past the
                          // avatar (18 + 38 + 10 = 66), not a gap. Gaps between
                          // bordered cards were what made the list read as a table of
                          // records.
                          // Không kẻ vạch ngay dưới mục ghim: mục đó kết thúc
                          // bằng tiêu đề "Hội thoại", dòng đầu nằm sát dưới.
                          separatorBuilder: (_, rawIndex) =>
                              rawIndex < lead ||
                                  (hits.isNotEmpty &&
                                      rawIndex ==
                                          lead +
                                              state.items.length +
                                              (state.hasMore ? 1 : 0) -
                                              1)
                              ? const SizedBox.shrink()
                              : Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: ColoredBox(
                                    color: scheme.surface,
                                    child: Divider(
                                      height: 1,
                                      thickness: 1,
                                      indent: 66,
                                      endIndent: 0,
                                      color: OmniColors.byBrightness(
                                        context,
                                        OmniColors.divider,
                                        OmniColors.darkBorder,
                                      ),
                                    ),
                                  ),
                                ),
                          itemBuilder: (context, rawIndex) {
                            if (rawIndex < lead) {
                              return InboxPinnedSection(
                                items: pinned,
                                rowBuilder: _row,
                              );
                            }
                            final index = rawIndex - lead;
                            if (hits.isNotEmpty &&
                                index ==
                                    state.items.length +
                                        (state.hasMore ? 1 : 0)) {
                              return MessageHitsSection(
                                hits: hits,
                                term: term,
                                onOpen: (hit) => context.pushNamed(
                                  InboxRoutes.thread,
                                  pathParameters: {'id': hit.conversation.id},
                                  queryParameters: {
                                    'q': term,
                                    'm': hit.message.id,
                                  },
                                ),
                              );
                            }
                            if (index >= state.items.length) {
                              return const Padding(
                                padding: EdgeInsets.all(OmniSpacing.lg),
                                child: Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator.adaptive(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                ),
                              );
                            }
                            // Nhóm lồng (viomni-apple-uiux.html `.group`): cả
                            // danh sách hội thoại là một thẻ bo 16 cách mép 16.
                            const r = Radius.circular(16);
                            final last =
                                index == state.items.length - 1 &&
                                !state.hasMore;
                            return Padding(
                              padding: EdgeInsets.fromLTRB(
                                16,
                                index == 0 && lead == 0 ? 8 : 0,
                                16,
                                0,
                              ),
                              child: Material(
                                color: scheme.surface,
                                clipBehavior: Clip.antiAlias,
                                borderRadius: BorderRadius.vertical(
                                  top: index == 0 ? r : Radius.zero,
                                  bottom: last ? r : Radius.zero,
                                ),
                                child: _row(state.items[index]),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _empty() {
    final filter = ref.read(inboxFilterProvider);
    // Chỉ viên lọc nhanh đang bật: câu ngắn + "Xem tất cả" về viên đầu.
    if (filter.quick != InboxQuickFilter.all &&
        InboxFilter.pillQuick.contains(filter.quick) &&
        filter.menuCount == 0 &&
        filter.search.isEmpty) {
      final unread = filter.quick == InboxQuickFilter.unread;
      return Center(
        child: OmniPillFilterEmpty(
          key: const Key('inbox-pill-empty'),
          icon: unread ? LucideIcons.checkCheck : LucideIcons.userCheck,
          title: unread
              ? 'Không có hội thoại chưa đọc'
              : 'Chưa có hội thoại giao cho bạn',
          onShowAll: () => ref
              .read(inboxFilterProvider.notifier)
              .setQuick(InboxQuickFilter.all),
        ),
      );
    }
    final filtered =
        filter.quick != InboxQuickFilter.all ||
        filter.search.isNotEmpty ||
        filter.channel != null ||
        filter.label != null;

    return OmniEmptyState(
      icon: filtered ? LucideIcons.funnelX : LucideIcons.messagesSquare,
      title: filtered ? 'Không có hội thoại khớp bộ lọc' : 'Hộp thư trống',
      message: filtered
          ? 'Thử bỏ bớt bộ lọc để xem thêm hội thoại.'
          : 'Tin nhắn từ Zalo, Facebook, TikTok và website sẽ hiện ở đây.',
      actionLabel: filtered ? 'Xoá bộ lọc' : null,
      onAction: () => ref.read(inboxFilterProvider.notifier).reset(),
    );
  }
}

/// Platform row used by the filter bar — kept here so the page and the bar agree
/// on which platforms are offered and in what order.
const inboxChannelOrder = <Channel>[
  Channel.zalo,
  Channel.zaloPersonal,
  Channel.facebook,
  Channel.facebookPersonal,
  Channel.tiktok,
  Channel.web,
  Channel.instagram,
  Channel.whatsapp,
];
