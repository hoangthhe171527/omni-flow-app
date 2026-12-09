import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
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

part 'chat_room_bars.dart';
part 'chat_room_body.dart';
part 'chat_room_actions.dart';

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

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on AppException catch (e) {
      if (mounted) showOmniToast(context, humanError(e));
    }
  }

  /// "+" trên thanh cảm xúc: bảng emoji đầy đủ, chọn là thả.
  Future<void> _pickReaction(ChatMessage m) async {
    final emoji = await showChatReactionPicker(context);
    if (emoji == null || !mounted) return;
    await _react(m, ChatReactions.keyFor(emoji));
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

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}
