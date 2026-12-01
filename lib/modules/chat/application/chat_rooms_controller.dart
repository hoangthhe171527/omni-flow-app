import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../data/chat_api.dart';
import '../domain/chat_format.dart';
import '../domain/chat_models.dart';
import 'chat_providers.dart';
import 'chat_realtime.dart';

class ChatRoomsState {
  const ChatRoomsState({
    this.rooms = const [],
    this.loading = true,
    this.error,
    this.hasMore = false,
    this.nextBefore,
    this.loadingMore = false,
  });

  final List<ChatRoom> rooms;
  final bool loading;
  final Object? error;
  final bool hasMore;
  final String? nextBefore;
  final bool loadingMore;

  List<ChatRoom> get pinned => rooms.where((r) => r.pinned).toList();
  List<ChatRoom> get recent => rooms.where((r) => !r.pinned).toList();

  ChatRoomsState copyWith({
    List<ChatRoom>? rooms,
    bool? loading,
    Object? error,
    bool clearError = false,
    bool? hasMore,
    String? nextBefore,
    bool? loadingMore,
  }) => ChatRoomsState(
    rooms: rooms ?? this.rooms,
    loading: loading ?? this.loading,
    error: clearError ? null : (error ?? this.error),
    hasMore: hasMore ?? this.hasMore,
    nextBefore: nextBefore ?? this.nextBefore,
    loadingMore: loadingMore ?? this.loadingMore,
  );
}

/// Danh sách phòng: ghim ở trên (mới ghim trước), rồi theo tin cuối mới nhất.
///
/// Realtime: `room.bumped` cập nhật seq / chưa đọc / tin cuối (phòng chưa có
/// trong danh sách — 1-1 vừa có tin đầu — đọc chi tiết rồi chèn);
/// `room.updated` đổi tên; `member.removed` bỏ phòng; nối lại socket → tải lại;
/// không có socket → đọc lại trang đầu theo nhịp khi đang được xem.
class ChatRoomsController extends StateNotifier<ChatRoomsState> {
  ChatRoomsController(this._api, ChatRealtimeHub? hub)
    : super(const ChatRoomsState()) {
    _sub = hub?.events.listen(_onEvent);
    unawaited(load());
  }

  final ChatApi _api;
  StreamSubscription<ChatEvent>? _sub;
  final _fetching = <String>{};

  Future<void> load() async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      final page = await _api.rooms();
      if (!mounted) return;
      state = ChatRoomsState(
        rooms: _sorted(page.rooms),
        loading: false,
        hasMore: page.hasMore,
        nextBefore: page.nextBefore,
      );
    } on AppException catch (e) {
      if (mounted) state = state.copyWith(loading: false, error: e);
    }
  }

  Future<void> refresh() => load();

  /// Trang đầu đọc lại, gộp theo id vào danh sách đang có (giữ các trang đã
  /// cuộn tới). Lỗi thì giữ nguyên — nhịp sau thử lại.
  Future<void> _reloadQuietly() async {
    if (state.loading) return;
    try {
      final page = await _api.rooms();
      if (!mounted) return;
      final fresh = {for (final r in page.rooms) r.id: r};
      state = state.copyWith(
        rooms: _sorted([
          ...page.rooms,
          ...state.rooms.where((r) => !fresh.containsKey(r.id)),
        ]),
      );
    } on AppException {
      // Giữ danh sách cũ.
    }
  }

  Future<void> loadMore() async {
    if (!state.hasMore || state.loadingMore || state.nextBefore == null) {
      return;
    }
    state = state.copyWith(loadingMore: true);
    try {
      final page = await _api.rooms(before: state.nextBefore);
      if (!mounted) return;
      final known = {for (final r in state.rooms) r.id};
      state = state.copyWith(
        rooms: _sorted([
          ...state.rooms,
          ...page.rooms.where((r) => !known.contains(r.id)),
        ]),
        hasMore: page.hasMore,
        nextBefore: page.nextBefore,
        loadingMore: false,
      );
    } on AppException {
      if (mounted) state = state.copyWith(loadingMore: false);
    }
  }

  void _onEvent(ChatEvent e) {
    final id = e.roomId;
    switch (e.name) {
      case ChatEvent.reconnected:
        unawaited(load());
      // Không có socket: chỉ đọc lại khi danh sách đang được xem (có màn
      // nghe), và đọc lặng — không bật vòng xoay mỗi nhịp.
      case ChatEvent.poll when e.data['full'] == true && hasListeners:
        unawaited(_reloadQuietly());
      case 'room.bumped' when id != null:
        _bump(id, e.data);
      case 'room.updated' when id != null:
        // Hai dạng cùng tên sự kiện: đổi tên / ảnh (tới mọi thành viên, có
        // `room`) và đổi nền của tôi (chỉ `{room_id, my_background}`). Khoá
        // vắng thì giữ nguyên trường đó — không ghi đè bằng null.
        final room = e.data['room'];
        final name = room is Map ? room['name'] : null;
        final count = room is Map ? room['member_count'] : null;
        final (hasBg, bg) = ChatRoom.backgroundIn(e.data);
        _patch(id, (r) {
          final next = r.copyWith(
            name: name is String ? name : null,
            memberCount: count is num ? count.toInt() : null,
          );
          return hasBg ? next.withBackground(bg) : next;
        });
      case 'member.removed' when id != null:
        remove(id);
    }
  }

  void _bump(String id, Map<String, dynamic> data) {
    final index = state.rooms.indexWhere((r) => r.id == id);
    if (index < 0) {
      // Phòng mới với tôi (1-1 vừa có tin đầu, vừa được thêm vào nhóm).
      unawaited(_fetchAndInsert(id));
      return;
    }
    final last = data['last_message'];
    final seq = data['seq'];
    final unread = data['unread'];
    final muted = data['muted'];
    _patch(
      id,
      (r) => r.copyWith(
        seq: seq is num ? seq.toInt() : null,
        unread: unread is num ? unread.toInt() : null,
        muted: muted is bool ? muted : null,
        lastMessage: last is Map
            ? ChatLastMessage.fromJson(last.cast<String, dynamic>())
            : null,
        lastMessageAt: DateTime.tryParse('${data['last_message_at'] ?? ''}'),
      ),
    );
  }

  Future<void> _fetchAndInsert(String id) async {
    if (!_fetching.add(id)) return;
    try {
      final room = await _api.room(id);
      if (mounted && !room.left) upsert(room);
    } on AppException {
      // Không đọc được (đã bị bớt ngay sau đó…): bỏ qua, lượt tải sau đúng.
    } finally {
      _fetching.remove(id);
    }
  }

  void _patch(String id, ChatRoom Function(ChatRoom room) change) {
    final rooms = [
      for (final r in state.rooms)
        if (r.id == id) change(r) else r,
    ];
    state = state.copyWith(rooms: _sorted(rooms));
  }

  /// Chèn hoặc thay một phòng (vừa mở 1-1, vừa tạo nhóm, đổi ghim…).
  void upsert(ChatRoom room) {
    final rooms = [
      for (final r in state.rooms)
        if (r.id != room.id) r,
      // Chi tiết phòng có members; dòng danh sách giữ lại khi có sẵn.
      room,
    ];
    state = state.copyWith(rooms: _sorted(rooms));
  }

  void remove(String id) {
    state = state.copyWith(
      rooms: state.rooms.where((r) => r.id != id).toList(),
    );
  }

  /// Nền riêng vừa đổi (lạc quan, hoàn tác, sự kiện): chỉ đổi nền.
  void setBackgroundLocal(String id, String? code) =>
      _patch(id, (r) => r.withBackground(code));

  /// Đã đọc tới [seq] trên máy này: chấm đỏ tắt ngay, không chờ realtime.
  void markReadLocal(String id, int seq) {
    _patch(id, (r) {
      if (seq < r.lastReadSeq) return r;
      final unread = r.seq - seq;
      return r.copyWith(lastReadSeq: seq, unread: unread < 0 ? 0 : unread);
    });
  }

  /// Tin vừa gửi từ máy này: dòng nhảy lên đầu ngay (chưa chờ `room.bumped`).
  void noteSent(ChatMessage m) {
    _patch(
      m.roomId,
      (r) => r.copyWith(
        seq: m.seq > r.seq ? m.seq : r.seq,
        lastReadSeq: m.seq > r.lastReadSeq ? m.seq : r.lastReadSeq,
        unread: 0,
        lastMessage: ChatLastMessage(
          id: m.id,
          senderId: m.senderId,
          senderName: m.senderName,
          kind: m.kind,
          preview: ChatFormat.messagePreview(m),
          recalled: false,
          at: m.createdAt,
        ),
        lastMessageAt: m.createdAt,
      ),
    );
  }

  Future<ChatRoom> setPinned(ChatRoom room, bool pinned) async {
    final next = await _api.updateMe(room.id, pinned: pinned);
    if (mounted) upsert(next);
    return next;
  }

  /// Tắt thông báo "tới khi bật lại" (API cần mốc: đặt rất xa) hoặc bật lại.
  Future<ChatRoom> setMuted(ChatRoom room, bool muted) async {
    final next = muted
        ? await _api.updateMe(room.id, mutedUntil: DateTime.utc(2099))
        : await _api.updateMe(room.id, unmute: true);
    if (mounted) upsert(next);
    return next;
  }

  static List<ChatRoom> _sorted(List<ChatRoom> rooms) {
    int at(DateTime? d) => d?.millisecondsSinceEpoch ?? 0;
    final pinned = rooms.where((r) => r.pinned).toList()
      ..sort((a, b) => at(b.pinnedAt).compareTo(at(a.pinnedAt)));
    final rest = rooms.where((r) => !r.pinned).toList()
      ..sort((a, b) => at(b.lastMessageAt).compareTo(at(a.lastMessageAt)));
    return [...pinned, ...rest];
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }
}

final chatRoomsProvider =
    StateNotifierProvider<ChatRoomsController, ChatRoomsState>((ref) {
      // Đọc api / hub qua `read`: đổi người / công ty thì sessionProvider đổi
      // → chatPermsProvider đổi → tạo lại controller.
      ref.watch(chatPermsProvider);
      return ChatRoomsController(
        ref.watch(chatApiProvider),
        ref.watch(chatRealtimeHubProvider),
      );
    });

/// Việc trên phòng không gắn với màn nào (mở 1-1, tạo nhóm, rời nhóm…):
/// màn gọi qua đây, không gọi thẳng API (luật `core_layer_test`).
class ChatRoomActions {
  ChatRoomActions(this._api, this._rooms, this._drafts);

  final ChatApi _api;
  final ChatRoomsController _rooms;
  final StateController<Map<String, String>> _drafts;

  Future<ChatRoom> openDirect(String userId) async {
    final room = await _api.openDirect(userId);
    // 1-1 chưa có tin không hiện trong danh sách cho tới tin đầu.
    if (room.lastMessage != null) _rooms.upsert(room);
    return room;
  }

  Future<ChatRoom> createGroup(String name, List<String> memberIds) async {
    final room = await _api.createGroup(name, memberIds);
    _rooms.upsert(room);
    return room;
  }

  Future<ChatRoom> rename(String roomId, String name) async {
    final room = await _api.rename(roomId, name);
    _rooms.upsert(room);
    return room;
  }

  Future<ChatRoom> addMembers(String roomId, List<String> userIds) =>
      _api.addMembers(roomId, userIds);

  /// Quản trị bớt [userId] khỏi nhóm.
  Future<ChatRoom> removeMember(String roomId, String userId) =>
      _api.removeMember(roomId, userId);

  /// Quản trị chuyển quyền cho [userId].
  Future<ChatRoom> transferOwner(String roomId, String userId) =>
      _api.transferOwner(roomId, userId);

  /// Đổi ảnh nhóm từ tệp ảnh đã chọn (đã nén ở client).
  Future<ChatRoom> setAvatar(String roomId, String path) async {
    final room = await _api.uploadAvatar(roomId, path);
    _rooms.upsert(room);
    return room;
  }

  Future<ChatRoom> removeAvatar(String roomId) async {
    final room = await _api.removeAvatar(roomId);
    _rooms.upsert(room);
    return room;
  }

  /// Rời nhóm: phòng biến khỏi danh sách, nháp bỏ.
  Future<void> leave(String roomId, String myId) async {
    await _api.removeMember(roomId, myId);
    _rooms.remove(roomId);
    final drafts = Map.of(_drafts.state)..remove(roomId);
    _drafts.state = drafts;
  }

  Future<ChatRoom> setPinned(ChatRoom room, bool pinned) =>
      _rooms.setPinned(room, pinned);

  Future<ChatRoom> setMuted(ChatRoom room, bool muted) =>
      _rooms.setMuted(room, muted);
}

final chatRoomActionsProvider = Provider<ChatRoomActions>((ref) {
  return ChatRoomActions(
    ref.watch(chatApiProvider),
    ref.watch(chatRoomsProvider.notifier),
    ref.watch(chatDraftsProvider.notifier),
  );
});
