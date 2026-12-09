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

part 'thread_page_parts.dart';
part 'thread_page_search.dart';
part 'thread_page_actions.dart';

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

  Future<void> _pollTick() async {
    _syncTimer = null;
    await _catchUpChanges();
    if (!mounted) return;
    _realtime.tickBackoff();
    _startRealtimeFallback();
  }

  Timer? _sideRefreshTimer;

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

  String _customerName() =>
      ref
          .read(conversationProvider(widget.conversationId))
          .valueOrNull
          ?.title ??
      '';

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

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}
