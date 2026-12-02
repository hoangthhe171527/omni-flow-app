import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/realtime/realtime_client.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/platform/omni_motion_scope.dart';
import '../../../design/platform/omni_platform.dart';
import '../../../design/tokens/tokens.dart';
import '../../../core/utils/text_search.dart';
import '../application/call/call_providers.dart';
import '../application/chat_presence.dart';
import '../application/chat_providers.dart';
import '../application/chat_search_controller.dart';
import '../application/chat_sounds.dart';
import '../application/chat_thread_controller.dart';
import '../domain/call_machine.dart';
import '../domain/chat_call.dart';
import '../domain/chat_format.dart';
import '../domain/chat_media.dart';
import '../domain/chat_models.dart';
import '../routes.dart';
import 'chat_disabled_view.dart';
import 'chat_list_page.dart' show ChatRoomAvatar;
import 'widgets/chat_backdrop.dart';
import 'widgets/chat_bubble.dart';
import 'widgets/chat_call_log.dart';
import 'widgets/chat_composer.dart';
import 'widgets/chat_emoji_panel.dart';
import 'widgets/chat_search_ui.dart';
import 'widgets/chat_typing.dart';

/// Cuộc trò chuyện (màn đẩy, che thanh tab): đầu màn ‹ · avatar + tên + "6
/// người" / "đang soạn…" · ⓘ; tin xếp từ dưới lên; ô soạn ghim đáy.
/// Đã rời nhóm → thanh báo thay ô soạn (vẫn đọc tin cũ).
///
/// Tương tác (thiết kế "Tương tác Nhắn tin"): ba chấm đang soạn cuối luồng
/// khi đang ở đáy; dưới tin cuối của tôi "Đang gửi… → Đã gửi → Đã xem 10:31"
/// (nhóm "5 người đã xem ›" mở danh sách); nhãn dán, emoji to; thanh cảm xúc
/// có "+" thả emoji bất kỳ.
///
/// Tìm trong hội thoại: kéo nhẹ đầu màn (hoặc kéo quá đầu luồng) xuống, hoặc
/// ⓘ → Tìm tin. Đầu màn thành ô tìm + Huỷ + chip lọc; có kết quả thì thanh
/// đáy "1/12 ˄ ˅" thay ô soạn, tin đích nhấp nháy, chữ khớp tô vàng. Huỷ trả
/// về đúng chỗ đang đọc.
class ChatRoomPage extends ConsumerStatefulWidget {
  const ChatRoomPage({
    super.key,
    required this.roomId,
    this.focusMessageId,
    this.focusSeq,
    this.startSearch = false,
  });

  final String roomId;

  /// Mở thẳng chế độ tìm (ⓘ → Tìm tin khi Thông tin là màn gốc).
  final bool startSearch;

  /// Mở từ chuông "nhắc bạn" / kết quả tìm: cuộn tới tin này (nạp tin cũ tới
  /// [focusSeq] nếu cần) và viền một nhịp.
  final String? focusMessageId;
  final int? focusSeq;

  @override
  ConsumerState<ChatRoomPage> createState() => _ChatRoomPageState();
}

class _ChatRoomPageState extends ConsumerState<ChatRoomPage>
    with WidgetsBindingObserver {
  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};
  ChatReplyRef? _reply;
  ChatMessage? _editing;
  String? _highlight;
  bool _focused = false;

  /// Đang ở đáy luồng (danh sách đảo: cuộn gần 0) — chỉ lúc này mới hiện ba
  /// chấm "đang soạn" cuối luồng.
  bool _atBottom = true;

  // ---- Tìm trong hội thoại ----
  bool _searching = false;
  final _searchText = TextEditingController();
  Timer? _searchDebounce;

  /// Chỗ đang đọc trước khi tìm (offset tính từ đáy) — Huỷ trả về đây.
  double _savedOffset = 0;
  int _hit = 0;
  String? _hitId;
  double _pull = 0;

  ChatSearchController get _search =>
      ref.read(chatSearchProvider(widget.roomId).notifier);
  late final StateController<String?> _openRoom = ref.read(
    openChatRoomProvider.notifier,
  );

  ChatThreadController get _thread =>
      ref.read(chatThreadProvider(widget.roomId).notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _highlight = widget.focusMessageId;
    _scroll.addListener(() {
      // Danh sách đảo: "đầu" (tin cũ) là cuối cuộn.
      if (_scroll.position.extentAfter < 300) _thread.loadOlder();
      if (_scroll.offset < 200 &&
          ref.read(chatThreadProvider(widget.roomId)).hasNewer) {
        _thread.loadNewer();
      }
      final bottom = _scroll.offset <= 48;
      if (bottom != _atBottom) setState(() => _atBottom = bottom);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _setVisible(true);
      if (mounted && widget.startSearch) _openSearch();
    });
  }

  /// Màn đang hiện: đánh dấu đọc + giữ "phòng đang mở" để push tiền cảnh của
  /// chính phòng này không hiện.
  void _setVisible(bool visible) {
    _thread.setVisible(visible);
    if (visible) {
      _openRoom.state = widget.roomId;
    } else if (_openRoom.state == widget.roomId) {
      _openRoom.state = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _setVisible(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    final open = _openRoom;
    final id = widget.roomId;
    // Sau khung hình: không đổi provider giữa lúc cây widget đang gỡ.
    Future.microtask(() {
      // Cả ProviderScope có thể đã gỡ cùng màn (đăng xuất, test).
      if (open.mounted && open.state == id) open.state = null;
    });
    WidgetsBinding.instance.removeObserver(this);
    _searchDebounce?.cancel();
    _searchText.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ChatRoomPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Router dùng lại màn cho phòng khác (mở từ thông báo khi đang ở một
    // phòng): chế độ tìm của phòng cũ không được theo sang.
    if (oldWidget.roomId != widget.roomId && _searching) {
      _searchDebounce?.cancel();
      _searchText.clear();
      _searching = false;
      _hitId = null;
      _hit = 0;
    }
  }

  // ------------------------------------------------------------- tìm

  void _openSearch() {
    if (_searching) return;
    HapticFeedback.selectionClick();
    _savedOffset = _scroll.hasClients ? _scroll.offset : 0;
    _search.clear();
    _searchText.clear();
    setState(() {
      _searching = true;
      _hit = 0;
      _hitId = null;
    });
  }

  Future<void> _closeSearch() async {
    _searchDebounce?.cancel();
    final reload = ref.read(chatThreadProvider(widget.roomId)).hasNewer;
    _search.clear();
    _searchText.clear();
    setState(() {
      _searching = false;
      _hitId = null;
    });
    // Đã nhảy tới một khúc giữa: nạp lại khúc mới nhất rồi về chỗ cũ.
    if (reload) await _thread.load();
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      _scroll.jumpTo(_savedOffset.clamp(0.0, max));
    });
  }

  /// Chờ ngừng gõ 300 ms; dưới 2 chữ là chưa tìm (trừ khi đang lọc).
  void _queryChanged(String text) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      const Duration(milliseconds: 300),
      () => _search.search(text),
    );
  }

  void _querySubmitted(String text) {
    _searchDebounce?.cancel();
    final s = ref.read(chatSearchProvider(widget.roomId));
    if (s.results.isNotEmpty && s.query == text.trim()) {
      _goTo(_hit + 1); // Enter = cũ hơn
    } else {
      _search.search(text);
    }
  }

  Future<void> _pickSender() async {
    final room = ref.read(chatThreadProvider(widget.roomId)).room;
    final myId = ref.read(chatMeProvider).id;
    final current = ref.read(chatSearchProvider(widget.roomId));
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Người gửi'),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                title: 'Mọi người',
                selected: current.sender == null,
                onTap: () => Navigator.of(sheet).pop(''),
              ),
              for (final p in _people(room, myId))
                OmniGroupRow(
                  key: ValueKey('chat-sender-${p.id}'),
                  leading: OmniAvatar(
                    name: p.name,
                    size: 32,
                    borderRadius: 999,
                  ),
                  title: p.name,
                  selected: current.sender == p.id,
                  onTap: () => Navigator.of(sheet).pop(p.id),
                ),
            ],
          ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    await _search.filter(
      sender: pick.isEmpty ? null : pick,
      kind: current.kind,
    );
  }

  /// Người trong phòng cho "Tin của" / lọc người gửi: người khác trước, mình
  /// ("Bạn") cuối.
  List<({String id, String name})> _people(ChatRoom? room, String? myId) {
    final members = room?.members ?? const <ChatMember>[];
    return [
      for (final m in members)
        if (m.userId != myId) (id: m.userId, name: m.name),
      if (myId != null) (id: myId, name: 'Bạn'),
    ];
  }

  /// Tới kết quả thứ [i] (0 = mới nhất). Quá cuối trang thì nạp trang sau.
  Future<void> _goTo(int i) async {
    if (i < 0) return;
    var s = ref.read(chatSearchProvider(widget.roomId));
    if (i >= s.results.length) {
      if (!s.hasMore) return;
      await _search.loadMore();
      if (!mounted) return;
      s = ref.read(chatSearchProvider(widget.roomId));
      if (i >= s.results.length) return;
    }
    final m = s.results[i];
    setState(() {
      _hit = i;
      _hitId = m.id;
    });
    final t = ref.read(chatThreadProvider(widget.roomId));
    if (!t.messages.any((x) => x.id == m.id)) {
      // Gần khúc đang có thì tải lùi (giữ được chỗ đọc); xa thì nhảy một lượt
      // bằng `around_seq`.
      final first = t.firstSeq;
      if (!t.hasNewer && m.seq < first && first - m.seq <= 120) {
        await _thread.ensureLoaded(m.seq);
      } else {
        await _thread.loadAround(m.seq);
      }
    }
    if (!mounted) return;
    _reveal(m.id);
  }

  void _reveal(String id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[id]?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: .5,
        duration: OmniMotion.enabled(context)
            ? const Duration(milliseconds: 250)
            : Duration.zero,
      );
    });
  }

  Future<void> _showResults() async {
    final s = ref.read(chatSearchProvider(widget.roomId));
    final i = await showChatSearchResults(
      context,
      results: s.results,
      current: _hit,
      myId: ref.read(chatMeProvider).id,
    );
    if (i != null && mounted) await _goTo(i);
  }

  /// Kéo quá đầu luồng (tin cũ nhất, danh sách đảo) xuống → mở ô tìm.
  bool _onThreadScroll(ScrollNotification n) {
    if (_searching || n.depth != 0) return false;
    final m = n.metrics;
    if (n is OverscrollNotification && n.overscroll > 0) {
      _pull += n.overscroll;
    } else if (n is ScrollUpdateNotification && m.pixels > m.maxScrollExtent) {
      _pull = m.pixels - m.maxScrollExtent;
    } else if (n is ScrollEndNotification) {
      _pull = 0;
    }
    if (_pull > 56 && !ref.read(chatThreadProvider(widget.roomId)).hasOlder) {
      _pull = 0;
      _openSearch();
    }
    return false;
  }

  Future<List<ChatLocalFile>> _pick(bool image) async {
    try {
      if (image) {
        final picked = await ImagePicker().pickMultiImage(
          imageQuality: kChatImageQuality,
          maxWidth: kChatImageMaxDimension.toDouble(),
          maxHeight: kChatImageMaxDimension.toDouble(),
          limit: 10,
        );
        return [
          for (final x in picked)
            ChatLocalFile(path: x.path, name: x.name, image: true),
        ];
      }
      final result = await FilePicker.pickFiles(allowMultiple: true);
      return [
        for (final f in result?.files ?? const <PlatformFile>[])
          if (f.path != null) ChatLocalFile(path: f.path!, name: f.name),
      ];
    } on PlatformException {
      if (mounted) {
        showOmniToast(
          context,
          'Không mở được trình chọn. Kiểm tra quyền trong Cài đặt.',
        );
      }
      return const [];
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on AppException catch (e) {
      if (mounted) showOmniToast(context, humanError(e));
    }
  }

  void _replyTo(ChatMessage m) {
    setState(() {
      _editing = null;
      _reply = ChatReplyRef(
        id: m.id,
        seq: m.seq,
        senderName: m.senderName,
        preview: ChatFormat.messagePreview(m),
        kind: m.kind,
      );
    });
  }

  /// Thả / gỡ một cảm xúc. Tin đã đủ 12 loại → câu riêng (422
  /// `CHAT_REACTION_LIMIT`), lỗi khác → câu chung.
  Future<void> _react(ChatMessage m, String key) async {
    try {
      await _thread.react(m, key);
    } on AppException catch (e) {
      if (!mounted) return;
      final reason = switch (e) {
        ValidationException(:final reason) => reason,
        RequestRejectedException(:final reason) => reason,
        _ => null,
      };
      showOmniToast(
        context,
        reason == ChatErrors.reactionLimit
            ? 'Tin này đã đủ 12 loại cảm xúc. Chọn một loại đã có.'
            : humanError(e),
      );
    }
  }

  /// "+" trên thanh cảm xúc: bảng emoji đầy đủ, chọn là thả.
  Future<void> _pickReaction(ChatMessage m) async {
    final emoji = await showChatReactionPicker(context);
    if (emoji == null || !mounted) return;
    await _react(m, ChatReactions.keyFor(emoji));
  }

  /// Ai đã xem tin [m] (nhóm): Đã xem · giờ / Chưa xem.
  Future<void> _showSeen(ChatMessage m) async {
    final room = ref.read(chatThreadProvider(widget.roomId)).room;
    if (room == null) return;
    final myId = ref.read(chatMeProvider).id;
    final others = [
      for (final mem in room.members ?? const <ChatMember>[])
        if (mem.userId != myId) mem,
    ];
    final seen = others.where((x) => x.lastReadSeq >= m.seq).toList()
      ..sort((a, b) {
        final x = a.lastReadAt, y = b.lastReadAt;
        if (x == null || y == null) return x == null ? 1 : -1;
        return x.compareTo(y);
      });
    final unseen = others.where((x) => x.lastReadSeq < m.seq).toList();
    final at = m.createdAt;
    await showOmniSheet<void>(
      context: context,
      builder: (_) => OmniSheetBody(
        semanticsLabel: 'Người đã xem',
        header: OmniSheetHeader(
          title: 'Đã xem',
          subtitle: at == null ? null : 'Tin lúc ${Formatters.time(at)}',
        ),
        children: [
          OmniGroupSection(
            title: 'Đã xem · ${seen.length}',
            children: [
              for (final mem in seen)
                OmniGroupRow(
                  key: ValueKey('chat-seen-${mem.userId}'),
                  leading: OmniAvatar(
                    name: mem.name,
                    imageUrl: mem.avatar,
                    size: 36,
                    borderRadius: 999,
                  ),
                  title: mem.name,
                  value: ChatFormat.seenAt(mem.lastReadAt),
                  chevron: false,
                ),
            ],
          ),
          if (unseen.isNotEmpty) ...[
            const SizedBox(height: OmniGroupSection.sheetGap),
            OmniGroupSection(
              title: 'Chưa xem · ${unseen.length}',
              children: [
                for (final mem in unseen)
                  OmniGroupRow(
                    key: ValueKey('chat-unseen-${mem.userId}'),
                    leading: Opacity(
                      opacity: .6,
                      child: OmniAvatar(
                        name: mem.name,
                        imageUrl: mem.avatar,
                        size: 36,
                        borderRadius: 999,
                      ),
                    ),
                    title: mem.name,
                    chevron: false,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _menu(ChatMessage m, bool outbound, Widget bubble) async {
    final myId = ref.read(chatMeProvider).id;
    final canModify = m.canModify(myId, DateTime.now());
    final myKey = m.myReactionKey(myId);
    final group = ref.read(chatThreadProvider(widget.roomId)).room?.isGroup;
    await showMessageActions(
      context: context,
      bubble: bubble,
      outbound: outbound,
      reactionChoices: ChatReactions.emojis,
      myReaction: myKey == null ? null : ChatReactions.emojiOf(myKey),
      onReact: (emoji) => _react(m, ChatReactions.keyFor(emoji)),
      onMore: () => _pickReaction(m),
      items: [
        MessageActionItem(
          label: 'Trả lời',
          icon: LucideIcons.reply,
          onTap: () => _replyTo(m),
        ),
        if (m.body.isNotEmpty)
          MessageActionItem(
            label: 'Sao chép',
            icon: LucideIcons.copy,
            onTap: () {
              Clipboard.setData(ClipboardData(text: m.body));
              showOmniToast(context, 'Đã sao chép');
            },
          ),
        if (outbound && (group ?? false) && !m.isPending)
          MessageActionItem(
            label: 'Người đã xem',
            icon: LucideIcons.eye,
            onTap: () => _showSeen(m),
          ),
        if (canModify && m.body.isNotEmpty && !m.isSticker)
          MessageActionItem(
            label: 'Sửa',
            icon: LucideIcons.pencil,
            onTap: () => setState(() {
              _reply = null;
              _editing = m;
            }),
          ),
        if (canModify)
          MessageActionItem(
            label: 'Thu hồi',
            icon: LucideIcons.undo2,
            onTap: () => _recall(m),
          ),
      ],
    );
  }

  Future<void> _recall(ChatMessage m) async {
    final sure = await showOmniConfirm(
      context: context,
      title: 'Thu hồi tin này?',
      message: m.body.isNotEmpty
          ? m.body
          : 'Tin và tệp đính kèm sẽ bị xoá với mọi người.',
      confirmLabel: 'Thu hồi',
      destructive: true,
    );
    if (sure) await _run(() => _thread.recall(m.id));
  }

  Future<void> _showReactors(ChatMessage m, ChatRoom? room) async {
    final names = {
      for (final mem in room?.members ?? const <ChatMember>[])
        mem.userId: mem.name,
    };
    final me = ref.read(chatMeProvider);
    await showOmniSheet<void>(
      context: context,
      builder: (_) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Cảm xúc'),
        children: [
          OmniGroupSection(
            children: [
              for (final r in m.reactions)
                for (final id in r.userIds)
                  OmniGroupRow(
                    leading: Text(r.emoji, style: OmniChatType.reaction),
                    title: id == me.id ? 'Bạn' : (names[id] ?? 'Thành viên'),
                    chevron: false,
                  ),
            ],
          ),
        ],
      ),
    );
  }

  /// Gọi thoại người kia (phòng 1-1, cờ `chat_call` bật, chưa rời phòng).
  /// Null = không có nút / dòng nhật ký không "Gọi lại". Đang trong cuộc gọi
  /// → chạm = về màn gọi.
  VoidCallback? _callAction(ChatRoom? room) {
    if (room == null || room.isGroup || room.left) return null;
    if (!ref.read(chatCallEnabledProvider)) return null;
    final peer = room.peer;
    if (peer == null) return null;
    return () {
      final call = ref.read(chatCallProvider.notifier);
      if (callBusy(call.call)) {
        call.expand();
        return;
      }
      unawaited(
        call.dial(
          room.id,
          ChatCallParty(id: peer.id, name: peer.name, avatar: peer.avatar),
        ),
      );
    };
  }

  Future<void> _openInfo() async {
    _setVisible(false);
    // Thông tin trả `ChatInfoResult.search` khi người dùng chọn "Tìm tin".
    final result = await context.pushNamed<Object>(
      ChatRoutes.info,
      pathParameters: {'id': widget.roomId},
    );
    if (!mounted) return;
    _setVisible(true);
    switch (result) {
      case ChatRoutes.searchResult:
        _openSearch();
      // "Ảnh, tệp, liên kết" → Đi tới tin nhắn.
      case ChatJumpTo(:final messageId, :final seq):
        await focusOn(messageId, seq);
      // Trạng thái trống "Gửi ảnh" / "Gửi tệp": chọn rồi gửi ngay.
      case ChatComposeRequest(:final image):
        final files = await _pick(image);
        if (!mounted || files.isEmpty) return;
        _thread.send(files: files);
        if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  /// Cuộn tới tin [id] và viền một nhịp. Chưa có trong luồng: gần khúc đang
  /// xem thì tải lùi tới [seq], xa thì nhảy một lượt bằng `around_seq`.
  @visibleForTesting
  Future<void> focusOn(String id, int? seq) async {
    if (seq != null && seq > 0) {
      final t = ref.read(chatThreadProvider(widget.roomId));
      if (!t.messages.any((m) => m.id == id)) {
        final first = t.firstSeq;
        if (!t.hasNewer && seq < first && first - seq <= 120) {
          await _thread.ensureLoaded(seq);
        } else {
          await _thread.loadAround(seq);
        }
      }
    }
    if (!mounted) return;
    setState(() => _highlight = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[id]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: .5,
          duration: const Duration(milliseconds: 250),
        );
      }
    });
    Timer(const Duration(seconds: 2), () {
      if (mounted && _highlight == id) setState(() => _highlight = null);
    });
  }

  void _maybeFocus(ChatThreadState state) {
    final id = widget.focusMessageId;
    if (_focused || id == null || state.loading || state.room == null) return;
    _focused = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) focusOn(id, widget.focusSeq);
    });
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(chatPermsProvider);
    final state = ref.watch(chatThreadProvider(widget.roomId));
    if (!perms.canUse || state.disabled) return const ChatDisabledView();

    final room = state.room;
    final me = ref.watch(chatMeProvider);
    final drafts = ref.read(chatDraftsProvider);
    final status = ref.watch(realtimeStatusProvider).valueOrNull;
    // Chỉ khi mất hẳn kết nối; "suy giảm" là một kênh bị từ chối, không
    // phải mất mạng.
    final offline = status == RealtimeStatus.disconnected;
    _maybeFocus(state);

    // Giữ bộ âm thanh sống khi màn mở + cho nó biết phòng này có tắt
    // thông báo không (phòng mở từ push có thể chưa trong danh sách).
    final sounds = ref.watch(chatSoundsProvider);
    if (room != null) sounds.noteRoom(room);

    final typingNames = state.typing.values
        .map(ChatFormat.shortName)
        .where((n) => n.isNotEmpty)
        .toList();
    // 1-1: dòng trạng thái hoạt động dưới tên; "đang soạn…" thắng nó.
    final peer = room != null && !room.isGroup ? room.peer : null;
    final mark = peer == null
        ? ChatPresenceMark.none
        : ref
              .watch(chatPresenceProvider)
              .mark(
                peer.id,
                snapshotOnline: peer.online,
                snapshotSeen: peer.lastSeenAt,
              );
    final subtitle = typingNames.isNotEmpty
        ? ChatFormat.typing(typingNames, group: room?.isGroup ?? false)
        : (room == null
              ? ''
              : peer != null
              ? ChatFormat.presence(
                  online: mark.online,
                  lastSeenAt: mark.lastSeenAt,
                )
              : ChatFormat.roomSubtitle(
                  room,
                  removed: state.removedByOther(me.id),
                ));

    final scheme = Theme.of(context).colorScheme;
    final search = _searching
        ? ref.watch(chatSearchProvider(widget.roomId))
        : const ChatSearchState();
    // Kết quả mới về → tới kết quả mới nhất.
    ref.listen(chatSearchProvider(widget.roomId), (prev, next) {
      if (!_searching) return;
      if ((prev?.loading ?? false) && !next.loading) {
        if (next.results.isNotEmpty) {
          _goTo(0);
        } else {
          setState(() => _hitId = null);
        }
      }
    });
    String? senderLabel;
    if (search.sender != null) {
      senderLabel = search.sender == me.id
          ? 'Bạn'
          : ChatFormat.shortName(
              (room?.members ?? const <ChatMember>[])
                      .where((m) => m.userId == search.sender)
                      .firstOrNull
                      ?.name ??
                  'Người gửi',
            );
    }
    final hasResults = _searching && search.results.isNotEmpty;
    // Cờ `chat_call` đổi → nút gọi + "Gọi lại" của nhật ký vẽ lại.
    final callOn = ref.watch(chatCallEnabledProvider);
    final inCall =
        callOn && ref.watch(chatCallProvider.select((v) => callBusy(v.state)));

    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) _closeSearch();
      },
      child: Scaffold(
        backgroundColor: OmniColors.threadOf(context),
        appBar: _searching
            ? ChatSearchHeader(
                controller: _searchText,
                onChanged: _queryChanged,
                onSubmitted: _querySubmitted,
                onCancel: _closeSearch,
                kind: search.kind,
                onKind: (k) => _search.filter(sender: search.sender, kind: k),
                senderLabel: senderLabel,
                onSender: _pickSender,
              )
            : _RoomHeader(
                room: room,
                subtitle: subtitle,
                myId: me.id,
                onInfo: room == null ? null : _openInfo,
                onPullDown: room == null ? null : _openSearch,
                onCall: _callAction(room),
                inCall: inCall,
              ),
        body: Column(
          children: [
            if (offline)
              Container(
                key: const Key('chat-offline'),
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
                color: scheme.surfaceContainerHighest,
                child: Semantics(
                  liveRegion: true,
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.wifiOff,
                        size: OmniIconSize.sm,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Mất mạng · tin chưa gửi được sẽ chờ bạn gửi lại',
                          style: OmniType.caption.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            // Nền chat riêng chỉ ở luồng tin; thanh trên, ô soạn giữ đặc.
            Expanded(
              child: ChatBackdrop(
                code: room?.myBackground,
                child: _searching && !hasResults
                    ? _searchState(search, room, me.id)
                    : _body(state, me.id, search),
              ),
            ),
            if (_searching)
              hasResults
                  ? ChatSearchResultsBar(
                      index: _hit,
                      total: search.results.length,
                      more: search.hasMore,
                      current: _hit < search.results.length
                          ? search.results[_hit]
                          : null,
                      myId: me.id,
                      onList: _showResults,
                      onOlder:
                          _hit + 1 < search.results.length || search.hasMore
                          ? () => _goTo(_hit + 1)
                          : null,
                      onNewer: _hit > 0 ? () => _goTo(_hit - 1) : null,
                    )
                  : const SizedBox.shrink()
            else if (room != null && room.left)
              _LeftBar(removed: state.removedByOther(me.id))
            else if (room != null)
              ChatComposer(
                key: ValueKey('composer-${widget.roomId}'),
                initialText: drafts[widget.roomId] ?? '',
                members: room.members ?? const [],
                isGroup: room.isGroup,
                myId: me.id,
                replyTo: _reply,
                editing: _editing,
                onCancelReply: () => setState(() => _reply = null),
                onCancelEdit: () => setState(() => _editing = null),
                onTyping: _thread.typed,
                onTypingStop: _thread.typingStopped,
                onSendSticker: (sticker) {
                  _thread.sendSticker(sticker, replyTo: _reply);
                  setState(() => _reply = null);
                  if (_scroll.hasClients) _scroll.jumpTo(0);
                },
                onChanged: (text) {
                  if (_editing != null) return;
                  final map = Map.of(ref.read(chatDraftsProvider));
                  if (text.trim().isEmpty) {
                    map.remove(widget.roomId);
                  } else {
                    map[widget.roomId] = text;
                  }
                  ref.read(chatDraftsProvider.notifier).state = map;
                },
                onPickFiles: _pick,
                onSend: (c) {
                  _thread.send(
                    body: c.body,
                    files: c.files,
                    replyTo: c.replyTo,
                    mentions: c.mentions,
                  );
                  setState(() => _reply = null);
                  if (_scroll.hasClients) _scroll.jumpTo(0);
                },
                onEdit: (m, body) {
                  setState(() => _editing = null);
                  if (body.isNotEmpty && body != m.body) {
                    _run(() => _thread.edit(m.id, body));
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Thân màn khi đang tìm mà chưa có kết quả: gợi ý / đang tìm / lỗi /
  /// không có.
  Widget _searchState(ChatSearchState s, ChatRoom? room, String? myId) {
    if (s.idle) {
      return ChatSearchIdle(
        people: _people(room, myId),
        onPick: (id) => _search.filter(sender: id, kind: s.kind),
      );
    }
    if (s.loading) return const ChatSearchLoading();
    if (s.error != null) {
      return Center(
        child: OmniEmptyState(
          key: const Key('chat-search-error'),
          compact: true,
          icon: LucideIcons.wifiOff,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa tìm được. Thử lại.',
          actionLabel: 'Thử lại',
          onAction: () => _search.filter(sender: s.sender, kind: s.kind),
        ),
      );
    }
    final noun = s.kind?.noun ?? 'tin';
    final title = s.query.isEmpty
        ? 'Không có $noun nào'
        : 'Không có $noun khớp “${s.query}”';
    final String? clearLabel = s.kind != null
        ? 'Bỏ lọc ${s.kind!.label}'
        : (s.sender != null ? 'Bỏ lọc người gửi' : null);
    return Center(
      child: OmniEmptyState(
        key: const Key('chat-search-empty'),
        compact: true,
        icon: LucideIcons.searchX,
        tone: OmniEmptyTone.neutral,
        title: title,
        message: s.kind != null ? 'Đang lọc: ${s.kind!.label}' : null,
        actionLabel: clearLabel,
        onAction: clearLabel == null
            ? null
            : () => _search.filter(
                sender: s.kind != null ? s.sender : null,
                kind: null,
              ),
      ),
    );
  }

  Widget _body(
    ChatThreadState state,
    String? myId, [
    ChatSearchState search = const ChatSearchState(),
  ]) {
    final marks = _searching && search.query.isNotEmpty
        ? foldDiacritics(
            search.query,
          ).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList()
        : const <String>[];
    if (state.loading && state.messages.isEmpty) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (state.error != null && state.room == null) {
      return Center(
        child: OmniEmptyState(
          key: const Key('chat-room-error'),
          icon: LucideIcons.wifiOff,
          tone: OmniEmptyTone.neutral,
          title: 'Không tải được tin nhắn',
          message: 'Kiểm tra kết nối rồi thử lại.',
          actionLabel: 'Thử lại',
          onAction: _thread.load,
        ),
      );
    }
    final room = state.room;
    final messages = state.messages;
    if (messages.isEmpty) {
      return Center(
        child: OmniEmptyState(
          compact: true,
          icon: LucideIcons.messageCircle,
          title: room?.isGroup ?? false
              ? 'Nhóm chưa có tin'
              : 'Chưa có tin nhắn',
          message: 'Gửi lời chào đầu tiên.',
        ),
      );
    }

    // Chỉ tin GẦN NHẤT của cả luồng, khi nó là của tôi: "Đang gửi…" (bong
    // bóng tự báo) → "Đã gửi" → "Đã xem 10:31" (1-1) / "5 người đã xem ›"
    // (nhóm). Người khác đã trả lời sau đó → không dòng trạng thái nào.
    final statusMsg = myId == null
        ? null
        : ChatFormat.statusMessage(messages, myId);
    final lastMine = statusMsg != null && statusMsg.seq > 0 ? statusMsg : null;
    ChatReceipt? receipt;
    if (lastMine != null && room != null) {
      final readers =
          (room.members ?? const <ChatMember>[])
              .where(
                (mem) => mem.userId != myId && mem.lastReadSeq >= lastMine.seq,
              )
              .toList()
            ..sort((a, b) {
              final x = a.lastReadAt, y = b.lastReadAt;
              if (x == null || y == null) return x == null ? 1 : -1;
              return y.compareTo(x);
            });
      if (readers.isEmpty) {
        receipt = const ChatReceipt('Đã gửi');
      } else if (room.isGroup) {
        receipt = ChatReceipt(
          '${readers.length} người đã xem',
          avatars: [for (final r in readers) (name: r.name, avatar: r.avatar)],
          onTap: () => _showSeen(lastMine),
        );
      } else {
        final at = ChatFormat.seenAt(readers.first.lastReadAt);
        receipt = ChatReceipt(at.isEmpty ? 'Đã xem' : 'Đã xem $at');
      }
    }

    final group = room?.isGroup ?? false;
    final items = <Widget>[];
    for (var i = 0; i < messages.length; i++) {
      final m = messages[i];
      final prev = i > 0 ? messages[i - 1] : null;
      final next = i < messages.length - 1 ? messages[i + 1] : null;
      final at = m.createdAt;
      final prevAt = prev?.createdAt;
      final newDay =
          at != null &&
          (prevAt == null ||
              VnTime.day(at) != VnTime.day(prevAt) ||
              at.difference(prevAt).inMinutes > 60);
      if (newDay) items.add(ChatDayStamp(text: Formatters.threadStamp(at)));
      if (m.isSystem) {
        items.add(ChatSystemLine(text: m.body));
        continue;
      }
      if (m.isCall) {
        items.add(
          ChatCallLogLine(
            key: ValueKey('call:${m.key}'),
            message: m,
            myId: myId,
            onCallBack: _callAction(room),
          ),
        );
        continue;
      }
      bool sameCluster(ChatMessage? a, ChatMessage b) =>
          a != null &&
          !a.isSystem &&
          !a.isCall &&
          a.senderId == b.senderId &&
          a.createdAt != null &&
          b.createdAt != null &&
          b.createdAt!.difference(a.createdAt!).inMinutes.abs() <= 5;
      final withPrev = sameCluster(prev, m) && !newDay;
      final withNext = next != null && sameCluster(m, next);
      final outbound = m.senderId == myId;
      final key = _keys.putIfAbsent(m.key, GlobalKey.new);

      final bubble = ChatBubble(
        key: key,
        message: m,
        outbound: outbound,
        myId: myId,
        gutter: group && !outbound,
        showSender: group && !outbound && !withPrev,
        showAvatar: group && !outbound && !withNext,
        groupedWithPrevious: withPrev,
        lastInGroup: !withNext,
        highlight: _highlight != null && _highlight == m.id,
        searchHit: _searching && _hitId == m.id,
        marks: marks,
        receipt: identical(m, lastMine) ? receipt : null,
        showSending: identical(m, statusMsg),
        onMenu: () => _menu(
          m,
          outbound,
          ChatBubble(message: m, outbound: outbound, myId: myId),
        ),
        onReply: () => _replyTo(m),
        onLike: () => _react(m, 'like'),
        onRetry: m.clientMessageId == null
            ? null
            : () => _thread.retry(m.clientMessageId!),
        onRetryFile: m.clientMessageId == null
            ? null
            : (a) => _thread.retryFile(m.clientMessageId!, a.localPath ?? ''),
        onDiscard: m.clientMessageId == null
            ? null
            : () => _thread.discard(m.clientMessageId!),
        onReactions: () => _showReactors(m, room),
      );
      items.add(bubble);
    }

    // Ba chấm "đang soạn" cuối luồng — chỉ khi đang ở đáy.
    if (state.typing.isNotEmpty && _atBottom && !_searching) {
      final names = state.typing.values.where((n) => n.isNotEmpty).toList();
      final label = ChatFormat.typing(
        names.map(ChatFormat.shortName).toList(),
        group: group,
      ).replaceAll('…', '');
      items.add(
        ChatTypingRow(
          names: names,
          group: group,
          label: group ? label : '${room?.title ?? ''} $label'.trim(),
        ),
      );
    }

    // Dựng đủ mọi tin (không lười): cuộn tới một tin cũ (kết quả tìm,
    // chuông "nhắc bạn") cần tin đó có mặt trong cây.
    return NotificationListener<ScrollNotification>(
      onNotification: _onThreadScroll,
      child: SingleChildScrollView(
        key: const Key('chat-messages'),
        controller: _scroll,
        reverse: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.only(bottom: 12, top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (state.loadingOlder)
              const Padding(
                padding: EdgeInsets.all(OmniSpacing.lg),
                child: Center(child: CircularProgressIndicator.adaptive()),
              ),
            ...items,
          ],
        ),
      ),
    );
  }
}

/// Thanh báo thay ô soạn khi đã rời / bị bớt khỏi nhóm (`.cn-nosend`): khối
/// bo 32 nền xám (khác nền hội thoại cả Sáng lẫn Tối).
class _LeftBar extends StatelessWidget {
  const _LeftBar({this.removed = false});

  /// Bị người khác bớt (khác tự rời).
  final bool removed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Container(
          key: const Key('chat-left-bar'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(32),
          ),
          child: Semantics(
            liveRegion: true,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  LucideIcons.logOut,
                  size: OmniIconSize.sm,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    removed
                        ? 'Bạn đã được mời ra khỏi nhóm'
                        : 'Bạn đã rời nhóm, không gửi tin được nữa',
                    textAlign: TextAlign.center,
                    style: OmniType.caption.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Đầu màn hội thoại (`.th-head`): ‹ · avatar 36 + tên + dòng phụ · ⓘ.
class _RoomHeader extends StatelessWidget implements PreferredSizeWidget {
  const _RoomHeader({
    required this.room,
    required this.subtitle,
    this.onInfo,
    this.myId,
    this.onPullDown,
    this.onCall,
    this.inCall = false,
  });

  final String? myId;

  /// Gọi thoại (chỉ phòng 1-1, cờ `chat_call` bật). Null = không có nút.
  final VoidCallback? onCall;

  /// Đang trong một cuộc gọi: nút gọi mờ, chạm = về màn gọi.
  final bool inCall;

  /// Kéo nhẹ đầu màn xuống → mở ô tìm trong hội thoại.
  final VoidCallback? onPullDown;

  final ChatRoom? room;
  final String subtitle;
  final VoidCallback? onInfo;

  static const _height = 92.0;

  @override
  Size get preferredSize => const Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = room;
    var pulled = 0.0;
    // Có nút gọi: hai ô bên rộng bằng nhau (96) để tên vẫn ở giữa.
    final side = onCall != null && onInfo != null ? 96.0 : 52.0;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: onPullDown == null ? null : (_) => pulled = 0,
      onVerticalDragUpdate: onPullDown == null
          ? null
          : (d) {
              pulled += d.delta.dy;
              if (pulled > 24) {
                pulled = -1e9; // một lần mỗi cú kéo
                onPullDown!();
              }
            },
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: Material(
          color: scheme.surface,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: scheme.outlineVariant, width: .5),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: _height - 8,
                child: Row(
                  children: [
                    SizedBox(
                      width: side,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: 52,
                          child: OmniTopBarAction(
                            icon: isApple(context)
                                ? LucideIcons.chevronLeft
                                : LucideIcons.arrowLeft,
                            tooltip: 'Quay lại',
                            color: scheme.primary,
                            onPressed: () {
                              final nav = Navigator.of(context);
                              if (nav.canPop()) {
                                nav.maybePop();
                              } else {
                                context.goNamed(ChatRoutes.list);
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: r == null
                          ? const SizedBox.shrink()
                          : Semantics(
                              button: onInfo != null,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: onInfo,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    ChatRoomAvatar(
                                      room: r,
                                      size: 36,
                                      myId: myId,
                                      presence: true,
                                      awayPill: false,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      r.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: OmniType.bodySm.copyWith(
                                        fontWeight: FontWeight.w600,
                                        height: 1.2,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                    if (subtitle.isNotEmpty)
                                      Text(
                                        subtitle,
                                        key: const Key('chat-room-subtitle'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: OmniChatType.meta.copyWith(
                                          height: 1.2,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                    SizedBox(
                      width: side,
                      child: onInfo == null
                          ? null
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (onCall != null)
                                  SizedBox(
                                    width: 44,
                                    child: OmniTopBarAction(
                                      key: const Key('chat-room-call'),
                                      icon: LucideIcons.phone,
                                      tooltip: inCall
                                          ? 'Đang trong cuộc gọi'
                                          : 'Gọi thoại',
                                      color: inCall
                                          ? scheme.onSurfaceVariant
                                          : scheme.primary,
                                      onPressed: onCall!,
                                    ),
                                  ),
                                SizedBox(
                                  width: 52,
                                  child: OmniTopBarAction(
                                    icon: LucideIcons.info,
                                    tooltip: r?.isGroup ?? false
                                        ? 'Thông tin nhóm'
                                        : 'Thông tin',
                                    color: scheme.primary,
                                    onPressed: onInfo!,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
