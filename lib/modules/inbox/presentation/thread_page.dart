import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/media_url.dart';
import '../../../design/components/components.dart';
import '../../../design/platform/omni_motion_scope.dart';
import '../../../design/tokens/tokens.dart';
import '../../../core/realtime/realtime_client.dart';
import '../../settings/settings.dart';
import '../application/inbox_providers.dart';
import '../application/inbox_realtime.dart';
import '../application/inbox_sounds.dart';
import '../application/inbox_typing.dart';
import '../application/media_url_resolver.dart';
import '../application/thread_controller.dart';
import '../data/inbox_api.dart';
import '../domain/conversation.dart';
import '../domain/message.dart';
import '../domain/outbound_capabilities.dart';
import '../domain/pending_attachment.dart';
import '../../../security/session/session_controller.dart';
import '../../chat/chat.dart';
import '../../opportunities/opportunities.dart';
import '../../tasks/domain/task_permissions.dart';
import '../../tasks/routes.dart';
import '../../tasks/tasks.dart';
import '../../team/team.dart';
import '../inbox_routes.dart';
import 'message_key_registry.dart';
import 'thread_info_page.dart';
import 'widgets/attachment_picking.dart';
import 'widgets/composer_snack_bar.dart';
import 'widgets/message_bubble.dart';
import 'widgets/message_composer.dart';
import 'widgets/message_images.dart';
import 'widgets/thread_header.dart';
import 'widgets/thread_intro.dart';
import 'widgets/thread_live_parts.dart';

export '../application/media_url_resolver.dart' show mediaReloadCooldown;

/// Đồng hồ của [mediaReloadCooldown] — test thay để khỏi chờ 10 phút thật.
@visibleForTesting
DateTime Function() mediaReloadClock = DateTime.now;

/// Rule-based, not generated: openers a rep would type anyway, offered as one
/// tap. Deliberately generic — a wrong "smart" suggestion costs more trust
/// than no suggestion.
const _defaultTemplates = <String>[
  'Dạ em chào anh/chị ạ!',
  'Em gửi báo giá ạ',
  'Em gọi lại ngay',
  'Cảm ơn anh/chị đã quan tâm.',
  'Anh/chị cho em xin số điện thoại để tư vấn nhé.',
  'Bên em đang có chương trình ưu đãi ạ.',
];

class ThreadPage extends ConsumerStatefulWidget {
  const ThreadPage({
    super.key,
    required this.conversationId,
    this.initialQuery,
    this.focusMessageId,
  });

  final String conversationId;

  /// Mở từ kết quả tìm của Hộp thư (bug sheet 12/11/2026): bật ô tìm với từ
  /// này và nhảy tới [focusMessageId] (kể cả tin cũ — tìm tự nạp tin về).
  final String? initialQuery;
  final String? focusMessageId;

  @override
  ConsumerState<ThreadPage> createState() => _ThreadPageState();
}

class _ThreadPageState extends ConsumerState<ThreadPage>
    with WidgetsBindingObserver {
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  Timer? _syncTimer;

  /// Nhịp poll dự phòng theo trạng thái socket thật (MS-I38).
  final _realtime = InboxRealtime.thread();
  String? _syncCursor;
  bool _syncing = false;
  Timer? _searchDebounce;

  /// Tin cần nhảy tới ở lượt tìm đầu (mở từ kết quả tìm Hộp thư).
  String? _pendingFocusId;
  Message? _replyingTo;

  /// Câu 422 của server khi gửi (`channel_send_unsupported`), hiện trong
  /// composer tới lượt gửi sau.
  String? _sendError;
  bool _searchMode = false;
  List<Message> _searchResults = const [];
  int _searchIndex = 0;

  /// Đang ở đáy luồng (danh sách đảo: cuộn gần 0). Tin mới về lúc này thì
  /// luồng tự theo xuống; đang đọc phía trên thì giữ chỗ + viên "N tin mới".
  bool _atBottom = true;

  /// Tin khách về trong lúc đang đọc phía trên (viên "N tin mới").
  int _unseen = 0;

  /// Tin server cuối cùng của lượt state trước — so để biết tin nào vừa về
  /// (viên tin mới, âm thanh). Null = chưa có mốc (lượt tải đầu).
  String? _lastServerId;

  /// Đã từng nối kênh: lần `connected` sau là NỐI LẠI → bù khoảng hụt.
  bool _everConnected = false;

  /// Khoá nháp của hội thoại này trong kho nháp chung với Nhắn tin.
  String get _draftKey => 'inbox:${widget.conversationId}';

  /// Xin URL ký mới khi media hết hạn (MS-I24 + việc dồn từ Đợt 7 cho video).
  ///
  /// MỘT cái cho cả màn: nó là chỗ giữ "đã xin cho tệp nào rồi", thời gian
  /// nghỉ, và việc gộp cả loạt tệp hết hạn vào một lượt tải lại.
  late final MediaUrlResolver _mediaResolver = MediaUrlResolver(
    onReload: () =>
        ref.read(threadProvider(widget.conversationId).notifier).reloadMedia(),
    lookup: _freshMediaUrl,
    clock: () => mediaReloadClock(),
  );

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addObserver(this);
    _realtime.setState(
      ref.read(realtimeStatusProvider).valueOrNull ?? RealtimeStatus.disabled,
    );
    _startRealtimeFallback();
    final query = widget.initialQuery?.trim() ?? '';
    if (query.length >= 2) {
      _pendingFocusId = widget.focusMessageId;
      _searchController.text = query;
      _searchMode = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search(query);
      });
    }
    // Opening a thread is the act of reading it.
    Future.microtask(() async {
      // `/read` cần `inbox.write` (routes.php:49). Người chỉ đọc không gọi:
      // số chưa đọc là của hội thoại, giữ cho người phụ trách (INB-I28, Q3).
      if (!ref.read(inboxAccessProvider).canSend) return;
      try {
        await ref.read(inboxApiProvider).markRead(widget.conversationId);
        // Patch the ROW too, not just the filter counts. patch()'s own
        // docstring says it exists for "assign, mark-read and labelling", but
        // mark-read never called it — so returning from a thread you had just
        // read left it bold with a red badge until the next full refetch.
        final current = ref
            .read(conversationProvider(widget.conversationId))
            .valueOrNull;
        if (current != null) {
          ref.read(inboxListProvider.notifier).patch(current.asRead());
        }
        ref.invalidate(inboxFacetsProvider);
      } on AppException {
        // Non-critical: the badge stays until the next refresh.
      }
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _searchDebounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _syncTimer?.cancel();
    _sideRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Trở lại tiền cảnh: chỉ tải phần hụt (`after_seq`), không cả trang.
      _catchUpThread();
      _startRealtimeFallback();
    } else {
      _syncTimer?.cancel();
      _syncTimer = null;
    }
  }

  /// The catch-up poll, at whichever interval the socket's health calls for.
  ///
  /// Hẹn giờ một lượt rồi tự đặt lại — xem ghi chú ở `inbox_page.dart`.
  void _startRealtimeFallback() {
    _syncTimer?.cancel();
    _syncTimer = null;
    final period = _realtime.pollInterval;
    if (period == null) return;
    _syncTimer = Timer(period, _pollTick);
  }

  Future<void> _pollTick() async {
    _syncTimer = null;
    await _catchUpChanges();
    if (!mounted) return;
    _realtime.tickBackoff();
    _startRealtimeFallback();
  }

  Future<void> _catchUpChanges() async {
    if (!mounted || _syncing) return;
    _syncing = true;
    try {
      final changes = await ref
          .read(inboxApiProvider)
          .changes(_syncCursor, conversationId: widget.conversationId);
      if (!mounted) return;
      _syncCursor = changes.cursor.isEmpty ? _syncCursor : changes.cursor;
      if (changes.count > 0) {
        // Chỉ luồng tin cần tươi ngay; hội thoại + số đếm đợi 10 giây (một lượt
        // poll có đổi từng bắn 3 request).
        _refreshThread(immediateSide: false);
      }
    } catch (_) {
      // The next cursor poll retries without clearing the visible thread.
    } finally {
      _syncing = false;
    }
  }

  Timer? _sideRefreshTimer;

  void _refreshThread({bool immediateSide = true}) {
    // refresh(), not invalidate(). Invalidating rebuilt the thread from the
    // server every few seconds, which erased everything the server does not know
    // about: a failed send waiting to be retried (gone before the rep could act
    // on it), every older page they had scrolled back through, and the notifier
    // an in-flight send was about to write its result to.
    unawaited(
      ref
          .read(threadProvider(widget.conversationId).notifier)
          .refresh()
          .catchError((_) {
            // A refresh that fails leaves what is on screen; the next poll
            // retries. Nothing here should surface as an error to the rep.
          }),
    );
    if (immediateSide) {
      _sideRefreshTimer?.cancel();
      _sideRefreshTimer = null;
      _invalidateSide();
    } else if (!(_sideRefreshTimer?.isActive ?? false)) {
      _sideRefreshTimer = Timer(const Duration(seconds: 10), () {
        _sideRefreshTimer = null;
        if (mounted) _invalidateSide();
      });
    }
  }

  /// Bù khoảng hụt theo seq (Đợt 2): nối lại socket, trở lại tiền cảnh. Luồng
  /// chưa có seq thì bộ điều khiển tự rơi về tải trang mới nhất.
  void _catchUpThread() {
    unawaited(
      ref
          .read(threadProvider(widget.conversationId).notifier)
          .fillGap()
          .catchError((_) {
            // Lỗi mạng: lượt nối lại / poll sau sẽ bù.
          }),
    );
    _invalidateSide();
  }

  void _invalidateSide() {
    ref.invalidate(conversationProvider(widget.conversationId));
    ref.invalidate(inboxFacetsProvider);
  }

  /// Ảnh trong tin không tải được — thường là link ký đã quá 12 giờ. Tải lại
  /// tin để lấy URL ký mới, đúng MỘT lần cho cả loạt ảnh hỏng cùng lúc; ảnh vẫn
  /// hỏng sau đó (tệp đã xoá, mất mạng) không kéo thành vòng lặp tải lại.
  ///
  /// Thời gian nghỉ 10 phút chỉ tính từ lượt tải lại THÀNH CÔNG: lượt hỏng
  /// (đang mất mạng) không được khoá việc phục hồi khi mạng đã về.
  void _onMediaLoadError() => _reloadMedia(userInitiated: false);

  /// Người dùng bấm "Tải lại ảnh": bỏ qua thời gian nghỉ (một lần bấm là một
  /// lượt, không thể thành vòng lặp), vẫn không chồng lượt đang chạy.
  void _onMediaUserRetry() => _reloadMedia(userInitiated: true);

  void _reloadMedia({required bool userInitiated}) =>
      unawaited(_mediaResolver.reloadAll(force: userInitiated));

  /// URL ký mới của đúng tệp này sau lượt tải lại, tra theo khoá cache (bỏ
  /// `expires`/`signature`) nên bản cũ và bản mới là MỘT tệp.
  String? _freshMediaUrl(String url) {
    final key = mediaCacheKey(resolveMediaUrl(url));
    final state = ref.read(threadProvider(widget.conversationId)).valueOrNull;
    if (state == null) return null;
    for (final message in state.messages) {
      for (final attachment in message.attachments) {
        final candidate = resolveMediaUrl(attachment.url);
        if (mediaCacheKey(candidate) == key) return candidate;
      }
    }
    return null;
  }

  void _onScroll() {
    final controller = ref.read(threadProvider(widget.conversationId).notifier);
    // The list is reversed, so "older" is at the far end of the scroll extent.
    if (_scrollController.position.extentAfter < 200) {
      controller.loadOlder();
    }
    // Cửa sổ quanh một kết quả tìm: gần đáy thì tải tiếp phía mới hơn.
    if (_scrollController.offset < 200 &&
        (ref
                .read(threadProvider(widget.conversationId))
                .valueOrNull
                ?.hasNewer ??
            false)) {
      controller.loadNewer();
    }
    final bottom = _scrollController.offset <= 48;
    if (bottom != _atBottom || (bottom && _unseen > 0)) {
      setState(() {
        _atBottom = bottom;
        if (bottom) _unseen = 0;
      });
    }
  }

  /// Lượt state mới của luồng: tin nào vừa về SAU tin server cuối lần trước?
  /// - đang ở đáy: theo xuống (tin mới nằm ngay chỗ mắt nhìn);
  /// - đang đọc phía trên: giữ chỗ, đếm tin khách vào viên "N tin mới";
  /// - tin khách tới hội thoại giao cho tôi / chưa giao: "ting".
  void _onThreadChanged(ThreadState state) {
    final messages = state.messages;
    final previous = _lastServerId;
    _lastServerId = messages.isEmpty ? null : messages.last.id;
    if (previous == null || previous == _lastServerId || state.hasNewer) {
      return;
    }
    final at = messages.indexWhere((m) => m.id == previous);
    if (at < 0) return;
    final myId = ref.read(sessionProvider).user?.id;
    final arrived = [
      for (final m in messages.skip(at + 1))
        if (!m.isNote && !m.isMineFor(myId)) m,
    ];
    if (arrived.isEmpty) return;
    final conversation = ref
        .read(conversationProvider(widget.conversationId))
        .valueOrNull;
    if (conversation != null &&
        inboxSoundsFor(conversation, myId) &&
        inboxThreadInbound(messages, previous)) {
      ref.read(inboxSoundsProvider).incoming();
    }
    if (_atBottom) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _atBottom) _scrollToBottom();
      });
    } else {
      final customers = arrived
          .where((m) => m.author == MessageAuthor.customer)
          .length;
      if (customers > 0 && mounted) setState(() => _unseen += customers);
    }
  }

  /// Viên "N tin mới": về đáy (rời cửa sổ tìm nếu đang ở đó).
  Future<void> _jumpToLatest() async {
    setState(() => _unseen = 0);
    final controller = ref.read(threadProvider(widget.conversationId).notifier);
    if (ref.read(threadProvider(widget.conversationId)).valueOrNull?.hasNewer ??
        false) {
      try {
        await controller.backToLatest();
      } on Object {
        // Giữ cửa sổ đang có; lượt sau thử lại.
      }
    }
    if (mounted) _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    // Tín hiệu của RIÊNG hội thoại này — tin mới, khách đã xem, và cả FCM ở
    // nền trước — gộp nhịp 400ms. Nghe nó cũng chính là mở kênh của nó. Biên
    // nhận "đã xem" của một hội thoại KHÁC không còn kéo màn này tải lại, và
    // biên nhận của chính nó được vá tại chỗ chứ không qua đây.
    ref.listen<int>(threadSignalProvider(widget.conversationId), (
      previous,
      next,
    ) {
      if (previous == next) return;
      _refreshThread();
    });

    // Mỗi lần cửa sổ tin đổi (trang cũ tải thêm, refresh thay cả cửa sổ) là
    // một lần dọn key của tin không còn trên màn.
    ref.listen<AsyncValue<ThreadState>>(threadProvider(widget.conversationId), (
      previous,
      next,
    ) {
      final state = next.valueOrNull;
      if (state != null) {
        _pruneMessageKeys(state);
        _onThreadChanged(state);
      }
    });

    ref.listen<AsyncValue<RealtimeStatus>>(realtimeStatusProvider, (_, next) {
      final status = next.valueOrNull ?? RealtimeStatus.disabled;
      final wasConnected = _realtime.status == RealtimeStatus.connected;
      if (_realtime.setState(status) && mounted) {
        _startRealtimeFallback();
      }
      // NỐI LẠI sau khi rơi: bù đúng phần hụt bằng `after_seq`.
      if (status == RealtimeStatus.connected) {
        if (_everConnected && !wasConnected && mounted) _catchUpThread();
        _everConnected = true;
      }
    });
    final typers = ref.watch(inboxTypingProvider(widget.conversationId));

    final conversation = ref.watch(conversationProvider(widget.conversationId));
    final thread = ref.watch(threadProvider(widget.conversationId));
    final access = ref.watch(inboxAccessProvider);
    final policy = ref.watch(accessProvider);
    final canCreateTask = policy.can(TaskPermissions.write);
    final session = ref.watch(sessionProvider);
    final canCreateOpportunity =
        session.featureEnabled('opportunities') &&
        policy.can(OpportunityPermissions.create);
    final myUserId = session.user?.id;
    final typingLabel = inboxTypingLabel(
      colleagues: typers.names,
      customer: (conversation.valueOrNull?.typing ?? false)
          ? conversation.valueOrNull?.title
          : null,
    );
    // Null = API cũ thiếu khoá: giữ chữ + ảnh, ẩn Tệp.
    final capabilities = conversation.valueOrNull?.outboundCapabilities;
    // Tên người thả cảm xúc: danh bạ đội nếu ĐÃ nạp ở nơi khác (không kéo cả
    // danh bạ chỉ để mở một hội thoại), không thì tên server chụp lúc thả.
    // Theo dõi cờ "đã nạp": danh bạ nạp SAU khi mở (sheet Gán…) thì tên đổi
    // theo ngay. `exists` giữ cho trường hợp provider bị override.
    final directoryLoaded =
        ref.watch(teamDirectoryLoadedProvider) ||
        ref.exists(teamDirectoryProvider);
    final memberNames = directoryLoaded
        ? {
            for (final entry in ref.watch(teamMemberByIdProvider).entries)
              entry.key: entry.value.name,
          }
        : const <String, String>{};

    return Scaffold(
      // Kiểu iMessage (duyệt 26/11/2026): nền trang trắng (tối: đen), tin
      // khách là bong bóng xám nên vẫn tách khỏi nền.
      backgroundColor: OmniColors.byBrightness(
        context,
        OmniColors.card,
        OmniColors.darkBackground,
      ),
      appBar: ThreadHeader(
        conversation: conversation.valueOrNull,
        onInfo: _openInfo,
        searchMode: _searchMode,
        searchController: _searchController,
        searchFocusNode: _searchFocusNode,
        searchResultCount: _searchResults.length,
        searchResultIndex: _searchResults.isEmpty ? 0 : _searchIndex,
        onSearchChanged: _search,
        onSearchPrevious: () => _moveSearch(-1),
        onSearchNext: () => _moveSearch(1),
        onCloseSearch: _closeSearch,
      ),
      body: SurfaceBackdrop(
        showPattern: false,
        child: ComposerSnackBarScope(
          barKey: _bottomBarKey,
          child: Column(
            children: [
              Expanded(
                // No tint layer over the canvas: it fought the chat background and
                // washed the bubbles back down into the page.
                child: OmniAsyncView(
                  value: thread,
                  // Mở lần đầu: tin đã biết (dòng xem trước) hiện ngay, khung
                  // xương hình bong bóng cho phần còn lại.
                  loading: ThreadSkeleton(preview: _knownPreview()),
                  onRetry: () =>
                      ref.invalidate(threadProvider(widget.conversationId)),
                  isEmpty: (state) => state.isEmpty,
                  empty: const OmniEmptyState(
                    icon: LucideIcons.messageCircle,
                    title: 'Chưa có tin nhắn',
                    message: 'Gửi tin đầu tiên để bắt đầu cuộc trò chuyện.',
                  ),
                  data: (state) => MediaReloadScope(
                    onLoadError: _onMediaLoadError,
                    onUserRetry: _onMediaUserRetry,
                    resolver: _mediaResolver,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: _MessageList(
                            state: state,
                            controller: _scrollController,
                            conversation: conversation.valueOrNull,
                            // retry(), not send(): a fresh send would drop the reply the
                            // rep was answering, leave the failed bubble sitting below the
                            // new one, and — because it would carry a new idempotency key —
                            // deliver a second copy whenever the first attempt had in fact
                            // reached the server.
                            onRetry: _retry,
                            onDiscard: (message) => ref
                                .read(
                                  threadProvider(
                                    widget.conversationId,
                                  ).notifier,
                                )
                                .discard(message.id),
                            onReply: (message) =>
                                setState(() => _replyingTo = message),
                            // `/pin` cần `inbox.write`; null thì menu ẩn mục "Ghim".
                            onPin: access.canSend ? _togglePin : null,
                            onCreateTask: canCreateTask
                                ? _createTaskFrom
                                : null,
                            onCreateOpportunity: canCreateOpportunity
                                ? _createOpportunityFrom
                                : null,
                            // `team-reactions` cần `inbox.write`; cần biết tôi là ai
                            // để đảo đúng mục của mình.
                            onReact:
                                access.canReact &&
                                    myUserId != null &&
                                    myUserId.isNotEmpty
                                ? (message, emoji) => _react(
                                    message,
                                    emoji,
                                    myUserId: myUserId,
                                    myName: session.user?.fullName,
                                  )
                                : null,
                            myUserId: myUserId,
                            myName: session.user?.fullName,
                            memberNames: memberNames,
                            keyForMessage: _keyForMessage,
                            // Đang soạn: chỉ khi đang ở đáy (không đẩy chỗ đang đọc).
                            typingLabel: _atBottom && !_searchMode
                                ? typingLabel
                                : '',
                          ),
                        ),
                        if (_unseen > 0)
                          Positioned(
                            right: 12,
                            bottom: 12,
                            child: ThreadNewMessagesPill(
                              count: _unseen,
                              onTap: _jumpToLatest,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              KeyedSubtree(
                key: _bottomBarKey,
                child: access.canSend && capabilities?.canSendText == false
                    ? const _ChannelCannotSendBar()
                    : access.canSend
                    ? MessageComposer(
                        initialText:
                            ref.read(chatDraftsProvider)[_draftKey] ?? '',
                        onChanged: _saveDraft,
                        onTyping: () => ref
                            .read(
                              inboxTypingProvider(
                                widget.conversationId,
                              ).notifier,
                            )
                            .typed(),
                        onTypingStop: () => ref
                            .read(
                              inboxTypingProvider(
                                widget.conversationId,
                              ).notifier,
                            )
                            .stopped(),
                        replyTo: _replyingTo,
                        onCancelReply: () => setState(() => _replyingTo = null),
                        capabilities: capabilities,
                        errorText: _sendError,
                        onPickImages: (remaining) =>
                            _pickImages(remaining, capabilities),
                        onTakePhoto: () => _takePhoto(capabilities),
                        onPickFiles: _pickFiles,
                        onCreateTask: canCreateTask
                            ? () => context.pushNamed(
                                TaskRoutes.create,
                                extra: CreateTaskArgs(
                                  initialTitle: 'Liên hệ ${_customerName()}'
                                      .trim(),
                                ),
                              )
                            : null,
                        loadTemplates: _loadTemplates,
                        onSend: _sendWithAttachments,
                      )
                    : _ReadOnlyBar(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Nháp theo hội thoại (giữ khi rời hội thoại, dòng "Nháp: …" ở danh sách).
  void _saveDraft(String text) {
    final drafts = ref.read(chatDraftsProvider);
    final had = drafts[_draftKey];
    if (text.trim().isEmpty) {
      if (had == null) return;
      ref.read(chatDraftsProvider.notifier).state = Map.of(drafts)
        ..remove(_draftKey);
      return;
    }
    if (had == text) return;
    ref.read(chatDraftsProvider.notifier).state = {...drafts, _draftKey: text};
  }

  /// Tin đã biết từ dòng danh sách, CHỈ khi chắc là tin khách (hội thoại còn
  /// chưa đọc) — đoán sai bên là tệ hơn không hiện.
  String? _knownPreview() {
    final items = ref.read(inboxListProvider).valueOrNull?.items;
    final row = items?.where((c) => c.id == widget.conversationId).firstOrNull;
    if (row == null || row.unread <= 0) return null;
    return row.lastMessage;
  }

  /// Thanh dưới đáy (composer / dòng chỉ xem): snackbar nổi phía trên nó.
  final _bottomBarKey = GlobalKey(debugLabel: 'thread-bottom-bar');

  /// Tải từng tệp lên `POST /inbox/media` rồi gửi tin. Dùng cho cả composer
  /// (chữ + ảnh + tệp) lẫn ghi âm (một tệp `voice`, không chữ). `type` của
  /// tệp là cái server trả từ upload (MIME dò được), không đoán theo đuôi —
  /// bản ghi WAV về thành `audio`.
  Future<void> _sendWithAttachments(
    String text,
    List<PendingAttachment> attachments,
    Message? replyTo,
  ) async {
    final controller = ref.read(threadProvider(widget.conversationId).notifier);
    final api = ref.read(inboxApiProvider);
    if (_sendError != null) setState(() => _sendError = null);
    try {
      final upload = Future.wait(
        attachments.map((a) => api.uploadMedia(a.path, filename: a.name)),
      );
      final sending = controller.sendAfterUpload(
        text,
        attachments: upload,
        replyTo: replyTo,
      );
      // Tự gửi → xuống đáy NGAY (bong bóng "Đang gửi…" đã vào luồng).
      _unseen = 0;
      if (ref
              .read(threadProvider(widget.conversationId))
              .valueOrNull
              ?.hasNewer ??
          false) {
        unawaited(controller.backToLatest().catchError((Object _) {}));
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToBottom();
      });
      await sending;
    } on AppException catch (error) {
      if (error is ValidationException &&
          error.reason == kChannelSendUnsupported) {
        // Server không tạo tin: báo NGAY trong composer, nháp giữ nguyên
        // (composer giữ khi onSend ném).
        if (mounted) setState(() => _sendError = error.message);
      } else {
        _toast(error.message);
      }
      rethrow;
    } on Object {
      // Lỗi ngoài API (đọc tệp hỏng…): vẫn báo, và ném lại để composer giữ
      // chữ và khay ảnh (INB-I22).
      _toast('Không tải tệp lên được. Vui lòng thử lại.');
      rethrow;
    }
    if (mounted) setState(() => _replyingTo = null);
    _scrollToBottom();
  }

  /// Dọn theo cửa sổ đang hiển thị mỗi khi state đổi (xem [_pruneMessageKeys]);
  /// trước đây là một Map giữ key của mọi tin từng đi qua màn hình.
  final _messageKeys = MessageKeyRegistry();

  GlobalKey _keyForMessage(String id) => _messageKeys.keyFor(id);

  void _pruneMessageKeys(ThreadState state) {
    _messageKeys.prune({
      for (final message in state.visible) message.id,
      // Kết quả tìm kiếm cần key để cuộn tới, kể cả khi tin đó vừa được
      // mergeMessages vào cửa sổ.
      for (final message in _searchResults) message.id,
    });
  }

  void _openSearch() {
    setState(() => _searchMode = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  void _closeSearch() {
    // Đã nhảy tới một khúc giữa (`around`): quay về tin mới nhất.
    unawaited(
      ref
          .read(threadProvider(widget.conversationId).notifier)
          .backToLatest()
          .catchError((Object _) {}),
    );
    _searchDebounce?.cancel();
    _searchController.clear();
    _searchFocusNode.unfocus();
    setState(() {
      _searchMode = false;
      _searchResults = const [];
      _searchIndex = 0;
    });
  }

  void _search(String value) {
    _searchDebounce?.cancel();
    final query = value.trim();
    if (query.length < 2) {
      setState(() {
        _searchResults = const [];
        _searchIndex = 0;
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 280), () async {
      try {
        final all = await ref
            .read(inboxApiProvider)
            .searchMessages(widget.conversationId, query);
        // Ghi chú nội bộ ẩn khỏi danh sách tin nên không có đích để cuộn tới.
        final found = all.where((m) => !m.isNote).toList();
        if (!mounted || _searchController.text.trim() != query) return;
        final focus = _pendingFocusId;
        _pendingFocusId = null;
        final focusIndex = focus == null
            ? -1
            : found.indexWhere((m) => m.id == focus);
        setState(() {
          _searchResults = found;
          _searchIndex = focusIndex < 0 ? 0 : focusIndex;
        });
        _ensureSearchVisible();
      } on AppException catch (error) {
        if (mounted) _toast(error.message);
      }
    });
  }

  void _moveSearch(int delta) {
    if (_searchResults.isEmpty) return;
    setState(() {
      _searchIndex = (_searchIndex + delta) % _searchResults.length;
      if (_searchIndex < 0) _searchIndex = _searchResults.length - 1;
    });
    _ensureSearchVisible();
  }

  void _ensureSearchVisible() {
    if (_searchResults.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final hit = _searchResults[_searchIndex];
      final targetId = hit.id;
      if (_messageKeys.lookup(targetId)?.currentContext == null) {
        // Tin chưa có trên màn: tải đúng trang quanh nó (`around=`), không
        // đoán vị trí. API cũ / 404 → gộp tin đó vào rồi ước lượng như cũ.
        final controller = ref.read(
          threadProvider(widget.conversationId).notifier,
        );
        bool landed;
        try {
          landed = await controller.jumpTo(targetId);
        } on AppException {
          landed = false;
        }
        if (!mounted) return;
        if (!landed) controller.mergeMessages([hit]);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _jumpToOffscreenSearchTarget(targetId);
        });
        return;
      }
      final key = _messageKeys.lookup(_searchResults[_searchIndex].id);
      final target = key?.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: OmniMotion.of(context).base,
          curve: Curves.easeOut,
          alignment: 0.35,
        );
      }
    });
  }

  void _jumpToOffscreenSearchTarget(String targetId) {
    if (!_scrollController.hasClients) return;
    final visible =
        ref
            .read(threadProvider(widget.conversationId))
            .valueOrNull
            ?.visible
            .where((m) => !m.isNote)
            .toList(growable: false) ??
        const <Message>[];
    final idx = visible.indexWhere((m) => m.id == targetId);
    if (idx < 0 || visible.isEmpty) return;
    final reversedIndex = visible.length - 1 - idx;
    final pos = _scrollController.position;
    final ratio = visible.length <= 1
        ? 0.0
        : reversedIndex / (visible.length - 1);
    final estimatedOffset = (ratio * pos.maxScrollExtent).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    _scrollController.jumpTo(estimatedOffset);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final mountedTarget = _messageKeys.lookup(targetId)?.currentContext;
      if (mountedTarget != null) {
        Scrollable.ensureVisible(
          mountedTarget,
          duration: OmniMotion.of(context).base,
          curve: Curves.easeOut,
          alignment: 0.35,
        );
      }
    });
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: OmniMotion.of(context).base,
      curve: Curves.easeOut,
    );
  }

  Future<void> _togglePin(Message message) async {
    try {
      final pinned = await ref
          .read(threadProvider(widget.conversationId).notifier)
          .togglePin(message.id);
      if (mounted) {
        _toast(pinned ? 'Đã ghim tin nhắn.' : 'Đã bỏ ghim tin nhắn.');
      }
    } on AppException catch (error) {
      _toast(error.message);
    }
  }

  /// Thả / bỏ cảm xúc nội bộ. Bộ điều khiển cập nhật lạc quan và tự hoàn tác
  /// khi lỗi; ở đây chỉ báo. Messenger lấy TRƯỚC khi chờ.
  Future<void> _react(
    Message message,
    String emoji, {
    required String myUserId,
    String? myName,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final controller = ref.read(threadProvider(widget.conversationId).notifier);
    try {
      await controller.toggleTeamReaction(
        message.id,
        emoji,
        myUserId: myUserId,
        myName: myName,
      );
    } on Object {
      if (!mounted) return;
      showToastAboveBar(
        null,
        'Không thả được cảm xúc. Vui lòng thử lại.',
        barKey: _bottomBarKey,
        messenger: messenger,
      );
    }
  }

  /// Tiêu đề việc từ một tin: dòng đầu, tối đa 80 ký tự. Tin không có chữ
  /// (chỉ ảnh/tệp) thì để trống cho người dùng tự đặt.
  void _createTaskFrom(Message message) {
    final firstLine = message.text.trim().split('\n').first.trim();
    context.pushNamed(
      TaskRoutes.create,
      extra: CreateTaskArgs(
        initialTitle: firstLine.isEmpty
            ? null
            : firstLine.characters.take(80).toString(),
      ),
    );
  }

  void _createOpportunityFrom(Message message) {
    final customerId = ref
        .read(conversationProvider(widget.conversationId))
        .valueOrNull
        ?.customerId;
    context.pushNamed(
      OpportunityRoutes.create,
      queryParameters: {
        if (customerId != null && customerId.isNotEmpty) 'customer': customerId,
      },
    );
  }

  String _customerName() =>
      ref
          .read(conversationProvider(widget.conversationId))
          .valueOrNull
          ?.title ??
      '';

  /// Mẫu trả lời của tenant; chưa có (hoặc lỗi mạng) thì dùng bộ câu mở đầu
  /// mặc định — đừng để khay trống chỉ vì máy chủ chưa cấu hình.
  Future<List<String>> _loadTemplates() async {
    try {
      final replies = await ref.read(quickRepliesProvider.future);
      if (replies == null || replies.isEmpty) return _defaultTemplates;
      return [for (final q in replies) q.body];
    } catch (_) {
      return _defaultTemplates;
    }
  }

  /// "Gửi lại": tin đã có id server đi qua `/resend` (bộ điều khiển quyết).
  /// Quá hạn thì chỉ gửi thành tin MỚI khi người dùng đồng ý — khách có thể
  /// nhận lại phần đã tới.
  void _retry(Message message) {
    final controller = ref.read(threadProvider(widget.conversationId).notifier);
    unawaited(
      controller.retry(
        message,
        confirmNewSend: (serverMessage) async {
          if (!mounted) return false;
          return showOmniConfirm(
            context: context,
            title: 'Gửi thành tin mới?',
            message:
                '$serverMessage Gửi tin mới thì khách có thể nhận lại '
                'những phần đã tới.',
            confirmLabel: 'Gửi tin mới',
          );
        },
      ),
    );
  }

  /// Trình chọn ảnh/tệp nằm ở `attachment_picking.dart` (thử được bằng trình
  /// chọn giả). Không mở được (từ chối quyền, máy ảnh bận) thì báo, không im.
  Future<List<PendingAttachment>> _pickImages(
    int remaining,
    OutboundCapabilities? capabilities,
  ) async {
    try {
      return await pickInboxImages(ImagePicker(), remaining, capabilities);
    } on PickerUnavailable catch (e) {
      _toast(e.message);
      return const [];
    }
  }

  Future<PendingAttachment?> _takePhoto(
    OutboundCapabilities? capabilities,
  ) async {
    try {
      return await takeInboxPhoto(ImagePicker(), capabilities);
    } on PickerUnavailable catch (e) {
      _toast(e.message);
      return null;
    }
  }

  Future<List<PendingAttachment>> _pickFiles(int remaining) async {
    try {
      return await pickInboxFiles();
    } on PickerUnavailable catch (e) {
      _toast(e.message);
      return const [];
    }
  }

  Future<void> _openInfo() async {
    final result = await context.pushNamed<ThreadInfoResult>(
      InboxRoutes.threadInfo,
      pathParameters: {'id': widget.conversationId},
    );
    if (result == ThreadInfoResult.search && mounted) _openSearch();
  }

  void _toast(String message) {
    if (!mounted) return;
    showToastAboveBar(context, message, barKey: _bottomBarKey);
  }
}

class _MessageList extends StatelessWidget {
  const _MessageList({
    required this.state,
    required this.controller,
    required this.conversation,
    required this.onRetry,
    required this.onDiscard,
    required this.onReply,
    required this.onPin,
    required this.onCreateTask,
    required this.onCreateOpportunity,
    required this.onReact,
    required this.myUserId,
    required this.myName,
    required this.memberNames,
    required this.keyForMessage,
    this.typingLabel = '',
  });

  final ThreadState state;
  final ScrollController controller;
  final Conversation? conversation;
  final void Function(Message message) onRetry;
  final void Function(Message message) onDiscard;
  final void Function(Message message) onReply;
  final void Function(Message message)? onPin;
  final void Function(Message message)? onCreateTask;
  final void Function(Message message)? onCreateOpportunity;
  final void Function(Message message, String emoji)? onReact;
  final String? myUserId;
  final String? myName;
  final Map<String, String> memberNames;
  final GlobalKey Function(String id) keyForMessage;

  /// "Lan đang trả lời" cuối luồng; rỗng = không hiện.
  final String typingLabel;

  @override
  Widget build(BuildContext context) {
    // Rendered bottom-up so new messages land where the eye already is and
    // loading history never shifts the viewport.
    // `visible` is history plus this device's outbox — a queued or failed
    // send is not in `messages` and would otherwise never render. It is sorted
    // once per state; indexing it from the end instead of `.reversed.toList()`
    // means this build copies nothing.
    final visible = state.visible
        .where((m) => !m.isNote)
        .toList(growable: false);
    final conversation = this.conversation;
    final showIntro =
        !state.hasMore && conversation != null && !conversation.isGroup;
    final isGroup = conversation?.isGroup ?? false;
    final count = visible.length;
    // Trạng thái (Đang gửi… / Đã gửi / Đã xem 10:42) CHỈ ở tin cuối của cả
    // luồng, và chỉ khi tin đó là CỦA TÔI (như Nhắn tin, chốt 01/12): khách
    // hay đồng nghiệp đã nói sau đó thì không còn dòng trạng thái nào.
    final last = count == 0 ? null : visible[count - 1];
    final statusMessage = last != null && last.isMineFor(myUserId)
        ? last
        : null;
    final typing = typingLabel.isNotEmpty ? 1 : 0;
    // The list runs newest→oldest: reversed index i is visible[count - 1 - i].
    Message? at(int reversedIndex) =>
        reversedIndex < 0 || reversedIndex >= count
        ? null
        : visible[count - 1 - reversedIndex];
    // Khoá ổn định theo id: tin mới chèn ở đáy không làm các bong bóng đang
    // hiện đổi chỗ (giữ chỗ khi đang đọc phía trên).
    final indexById = <String, int>{
      for (var i = 0; i < count; i++) visible[count - 1 - i].id: i + typing,
    };

    return ListView.builder(
      controller: controller,
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      // 12 đều hai bên: cột tin vào (sau avatar) và cột tin ra soi gương nhau.
      padding: const EdgeInsets.fromLTRB(
        12,
        OmniSpacing.lg,
        12,
        OmniSpacing.md,
      ),
      itemCount: typing + count + (state.hasMore ? 1 : 0) + (showIntro ? 1 : 0),
      findChildIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        final value = key.value;
        if (value == 'typing') return typing == 1 ? 0 : null;
        if (!value.startsWith('m:')) return null;
        return indexById[value.substring(2)];
      },
      itemBuilder: (context, rawIndex) {
        if (typing == 1 && rawIndex == 0) {
          return ThreadTypingRow(
            key: const ValueKey('typing'),
            label: typingLabel,
          );
        }
        final index = rawIndex - typing;
        if (index >= count) {
          if (showIntro) return ThreadIntro(conversation: conversation);
          return const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              ),
            ),
          );
        }

        final message = at(index)!;
        // Newest→oldest, so the *next* index is the earlier message.
        final earlier = at(index + 1);
        final later = at(index - 1);
        final needsStamp = threadNeedsStamp(message, earlier);
        final laterStamped = later != null && threadNeedsStamp(later, message);

        // Cụm: tin liền nhau cùng phía, cách nhau ≤ 5 phút, không mốc giờ
        // chen giữa (như Nhắn tin). Chỉ tin CUỐI cụm mang đuôi / avatar.
        final grouped =
            !needsStamp &&
            earlier != null &&
            threadSameCluster(earlier, message);
        final isLastInGroup =
            later == null || laterStamped || !threadSameCluster(message, later);

        return KeyedSubtree(
          key: ValueKey('m:${message.id}'),
          child: KeyedSubtree(
            key: keyForMessage(message.id),
            child: Column(
              // Without this the Column defaults to centre, which collapsed to
              // the bubble's own width and parked every message in the middle
              // of the screen — the side a message is on is the whole point of
              // a thread.
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (needsStamp) _DaySeparator(date: message.sentAt!),
                MessageBubble(
                  message: message,
                  showSender: isGroup && !message.isOutbound && !grouped,
                  groupedWithPrevious: grouped,
                  isLastInGroup: isLastInGroup,
                  isLatestOutbound: identical(message, statusMessage),
                  // 1-1 không có avatar nhỏ bên tin khách (duyệt 26/11/2026).
                  showAvatar: isGroup,
                  // Kênh không có đường gửi đi: gửi lại không bao giờ được.
                  onRetry:
                      message.status == DeliveryStatus.failed &&
                          !message.isChannelUnsupported
                      ? () => onRetry(message)
                      : null,
                  onDiscard: message.status == DeliveryStatus.failed
                      ? () => onDiscard(message)
                      : null,
                  onReply: () => onReply(message),
                  onPin: onPin == null ? null : () => onPin!(message),
                  onCreateTask: onCreateTask == null
                      ? null
                      : () => onCreateTask!(message),
                  onCreateOpportunity: onCreateOpportunity == null
                      ? null
                      : () => onCreateOpportunity!(message),
                  // Chỉ tin đã có id server: tin nháp chưa có gì để thả lên.
                  onReact:
                      onReact == null ||
                          message.isPending ||
                          message.isNote ||
                          message.id.isEmpty
                      ? null
                      : (emoji) => onReact!(message, emoji),
                  myUserId: myUserId,
                  myName: myName,
                  memberNames: memberNames,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Mốc giờ giữa luồng (như Nhắn tin app): tin đầu, sang ngày mới (giờ VN —
/// không theo ngày UTC hay múi máy, APP-I14), hoặc cách tin trước > 60 phút.
@visibleForTesting
bool threadNeedsStamp(Message message, Message? earlier) {
  final at = message.sentAt;
  if (at == null) return false;
  final before = earlier?.sentAt;
  if (before == null) return true;
  return VnTime.day(at) != VnTime.day(before) ||
      at.difference(before).inMinutes > 60;
}

/// Hai tin liền nhau cùng cụm: cùng phía và cách nhau ≤ 5 phút.
@visibleForTesting
bool threadSameCluster(Message earlier, Message later) {
  if (earlier.isOutbound != later.isOutbound) return false;
  final a = earlier.sentAt;
  final b = later.sentAt;
  if (a == null || b == null) return true;
  return b.difference(a).inMinutes.abs() <= 5;
}

class _DaySeparator extends StatelessWidget {
  const _DaySeparator({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // Mốc giờ trần, giữa: "09:40, Hôm nay". Cỡ 12 w500, chữ thường: mốc là
    // phụ, không to bằng tin. Lề trên 24 tách hẳn khỏi cụm trước; tin đầu cụm
    // sau đã tự cách 16.
    // Chữ phụ `muted` cả hai chế độ: #8A95A8 cũ chỉ 3,0:1 trên trắng (C1).
    final color = scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Center(
        child: Text(
          Formatters.threadStamp(date),
          style: OmniType.micro.copyWith(
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// Kênh của hội thoại không gửi tin đi được (`can_send:false` hoặc `text:
/// none`, vd TikTok): thay composer, cùng chỗ với [_ReadOnlyBar].
class _ChannelCannotSendBar extends StatelessWidget {
  const _ChannelCannotSendBar();

  @override
  Widget build(BuildContext context) => const _NoComposerBar(
    icon: LucideIcons.ban,
    text:
        'Kênh này chưa gửi tin được từ Hộp thư — hãy trả lời trên ứng dụng '
        'của kênh.',
  );
}

class _ReadOnlyBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) => const _NoComposerBar(
    icon: LucideIcons.lock,
    text: 'Bạn chỉ có quyền xem hội thoại này.',
  );
}

class _NoComposerBar extends StatelessWidget {
  const _NoComposerBar({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        // Chỗ ô soạn tin: nền đặc bo 16 (spec phong cách iOS §3.1 — kính chỉ
        // cho điều hướng).
        child: Container(
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: OmniRadius.xxlAll,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: OmniIconSize.sm, color: scheme.onSurfaceVariant),
              const SizedBox(width: OmniSpacing.sm),
              Expanded(
                child: Text(
                  text,
                  style: OmniType.caption.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
