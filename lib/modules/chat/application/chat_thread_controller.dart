import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/client_id.dart';
import '../data/chat_api.dart';
import '../domain/chat_backgrounds.dart';
import '../domain/chat_models.dart';
import 'chat_providers.dart';
import 'chat_realtime.dart';
import 'chat_rooms_controller.dart';
import 'chat_sounds.dart';

/// Một tệp đã chọn, chưa tải lên.
class ChatLocalFile {
  const ChatLocalFile({
    required this.path,
    required this.name,
    this.image = false,
  });

  final String path;
  final String name;
  final bool image;
}

/// Lượt gửi đang giữ trên máy (đang gửi / gửi lỗi). [clientMessageId] sinh MỘT
/// lần cho bong bóng và giữ nguyên khi "Gửi lại" — server nhận trùng thì trả
/// tin cũ (200 `replayed`), không tạo tin thứ hai. Tệp đã tải lên giữ id để
/// gửi lại không tải lần hai.
class _Outbox {
  _Outbox({
    required this.clientMessageId,
    required this.body,
    required this.files,
    this.replyTo,
    this.mentions = const [],
    this.sticker,
  });

  final String clientMessageId;
  final String body;
  final List<ChatLocalFile> files;
  final ChatReplyRef? replyTo;
  final List<String> mentions;
  final ChatStickerRef? sticker;
  final Map<String, String> uploaded = {};

  /// Tệp tải lỗi ở lượt trước — ô album hiện "Thử lại" cho đúng tệp đó.
  final Set<String> failed = {};

  /// Tệp đang tải → tiến độ 0..1.
  final Map<String, double> progress = {};
}

class ChatThreadState {
  const ChatThreadState({
    this.room,
    this.messages = const [],
    this.loading = true,
    this.error,
    this.hasOlder = false,
    this.loadingOlder = false,
    this.hasNewer = false,
    this.disabled = false,
    this.typing = const {},
    this.removedBy,
  });

  /// Người đã bớt tôi khỏi nhóm (sự kiện `member.removed.removed_by`).
  final String? removedBy;

  final ChatRoom? room;

  /// Tin đã có seq (tăng dần), rồi bong bóng chờ / lỗi của tôi ở cuối.
  final List<ChatMessage> messages;
  final bool loading;
  final Object? error;
  final bool hasOlder;
  final bool loadingOlder;

  /// Đang xem một khúc giữa (nhảy tới kết quả tìm bằng `around_seq`): còn
  /// tin mới hơn chưa nạp. Tin realtime của người khác chờ tới khi về cuối.
  final bool hasNewer;

  /// API báo cờ `chat` tắt (403 FEATURE_DISABLED).
  final bool disabled;

  /// Người đang soạn: user_id → tên (thứ tự whisper tới).
  final Map<String, String> typing;

  bool get left => room?.left ?? false;

  int get lastSeq {
    for (var i = messages.length - 1; i >= 0; i--) {
      if (messages[i].seq > 0) return messages[i].seq;
    }
    return 0;
  }

  int get firstSeq {
    for (final m in messages) {
      if (m.seq > 0) return m.seq;
    }
    return 0;
  }

  ChatThreadState copyWith({
    ChatRoom? room,
    List<ChatMessage>? messages,
    bool? loading,
    Object? error,
    bool clearError = false,
    bool? hasOlder,
    bool? loadingOlder,
    bool? hasNewer,
    bool? disabled,
    Map<String, String>? typing,
    String? removedBy,
  }) => ChatThreadState(
    room: room ?? this.room,
    messages: messages ?? this.messages,
    loading: loading ?? this.loading,
    error: clearError ? null : (error ?? this.error),
    hasOlder: hasOlder ?? this.hasOlder,
    loadingOlder: loadingOlder ?? this.loadingOlder,
    hasNewer: hasNewer ?? this.hasNewer,
    disabled: disabled ?? this.disabled,
    typing: typing ?? this.typing,
    removedBy: removedBy ?? this.removedBy,
  );

  /// Đã rời vì người khác bớt (không phải tự rời): sự kiện `member.removed`
  /// có `removed_by` khác tôi, hoặc tin hệ thống cuối nói về tôi là
  /// `member_removed` (không phải `member_left`).
  bool removedByOther(String? myId) {
    if (!left || myId == null) return false;
    final by = removedBy ?? room?.removedBy;
    if (by != null) return by != myId;
    for (var i = messages.length - 1; i >= 0; i--) {
      final m = messages[i];
      if (!m.isSystem) continue;
      if (m.systemAction == 'member_left' &&
          (m.systemActorId == myId || m.systemUserIds.contains(myId))) {
        return false;
      }
      if (m.systemAction == 'member_removed' &&
          m.systemUserIds.contains(myId)) {
        return m.systemActorId != myId;
      }
    }
    return false;
  }
}

/// Một cuộc trò chuyện đang mở.
///
/// Luật (01-api §4–§5):
/// - Gộp tin theo `id` VÀ `client_message_id`: echo realtime của tin tôi vừa
///   gửi, phản hồi POST và lượt bù hụt chỉ ra MỘT bong bóng.
/// - `message.created` có `seq > seq cuối + 1` → bù hụt bằng `after_seq`; nối
///   lại socket, hoặc nhịp hỏi lại khi không có socket ([ChatEvent.poll]) →
///   bù từ seq cuối.
/// - Đang soạn: whisper `typing` ≤ 1 lần / [typingThrottle], `typing-stop`
///   khi xoá trống / gửi; bên nhận ẩn sau [typingTtl], khi tin của người đó
///   tới, hoặc khi nhận `typing-stop`.
/// - Cuộn lên → `before_seq`.
/// - Đánh dấu đã đọc khi màn đang hiện (gộp [readDebounce]).
/// - Gửi lỗi → bong bóng đỏ "Gửi lại · Bỏ"; KHÔNG BAO GIỜ tự gửi lại.
class ChatThreadController extends StateNotifier<ChatThreadState> {
  ChatThreadController({
    required ChatApi api,
    required this.roomId,
    required this.myId,
    this.myName,
    this.hub,
    this.rooms,
    this.onRead,
    this.onSent,
    this.onIncoming,
    this.readDebounce = const Duration(milliseconds: 500),
    this.typingTtl = const Duration(seconds: 6),
    this.typingThrottle = const Duration(seconds: 3),
    String Function()? newId,
    DateTime Function()? clock,
  }) : _api = api,
       _newId = newId ?? newClientId,
       _clock = clock ?? DateTime.now,
       super(const ChatThreadState()) {
    _sub = hub?.events.listen(_onEvent);
    unawaited(load());
  }

  final ChatApi _api;
  final String roomId;
  final String? myId;
  final String? myName;
  final ChatRealtimeHub? hub;
  final ChatRoomsController? rooms;
  final void Function()? onRead;

  /// Máy chủ vừa nhận một tin tôi gửi (tiếng "vút").
  final void Function()? onSent;

  /// Lượt bù hụt (không socket / nối lại) đưa về tin mới của người khác —
  /// realtime thì tiếng "ting" nghe thẳng từ hub.
  final void Function(ChatMessage message)? onIncoming;
  final Duration readDebounce;
  final Duration typingTtl;
  final Duration typingThrottle;
  final String Function() _newId;
  final DateTime Function() _clock;

  StreamSubscription<ChatEvent>? _sub;
  void Function()? _unlistenRoom;
  final _outbox = <String, _Outbox>{};
  final _typingTimers = <String, Timer>{};
  Timer? _readTimer;
  int _readSent = 0;
  bool _visible = false;
  bool _filling = false;
  bool _fillAgain = false;
  DateTime? _lastTypingSent;

  /// Nền đang lưu lạc quan: `(mã,)` khi PATCH chưa về. Bản đọc lại phòng
  /// (nhịp hỏi lại, sự kiện) giữ mã này thay vì nháy về nền cũ.
  (String?,)? _pendingBackground;
  int _backgroundTurn = 0;

  ChatRoom _keepPending(ChatRoom room) {
    final p = _pendingBackground;
    return p == null ? room : room.withBackground(p.$1);
  }

  // ---------------------------------------------------------------- tải

  Future<void> load() async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      final room = await _api.room(roomId);
      final page = await _api.messages(roomId);
      if (!mounted) return;
      _readSent = room.lastReadSeq;
      // Kênh whisper chỉ cho thành viên còn trong phòng: người đã rời đăng ký
      // sẽ bị từ chối (403) và làm kênh realtime "suy giảm".
      if (!room.left && _unlistenRoom == null) {
        _unlistenRoom = hub?.listenRoom(roomId, _onWhisper);
      }
      state = state.copyWith(
        room: _keepPending(room),
        messages: _merge(const [], page.messages)
          ..addAll(state.messages.where((m) => m.isPending)),
        loading: false,
        hasOlder: page.hasMore,
        hasNewer: false,
      );
      _scheduleRead();
    } on ForbiddenException catch (e) {
      if (!mounted) return;
      if (e.reason == ChatErrors.featureDisabled) {
        state = state.copyWith(loading: false, disabled: true);
      } else {
        state = state.copyWith(loading: false, error: e);
      }
    } on AppException catch (e) {
      if (mounted) state = state.copyWith(loading: false, error: e);
    }
  }

  /// Cuộn lên đầu: trang tin cũ hơn tin nhỏ nhất đang có.
  Future<void> loadOlder() async {
    if (!state.hasOlder || state.loadingOlder) return;
    final first = state.firstSeq;
    if (first <= 1) {
      state = state.copyWith(hasOlder: false);
      return;
    }
    state = state.copyWith(loadingOlder: true);
    try {
      final page = await _api.messages(roomId, beforeSeq: first);
      if (!mounted) return;
      state = state.copyWith(
        messages: _merge(state.messages, page.messages),
        hasOlder: page.hasMore,
        loadingOlder: false,
      );
    } on AppException {
      if (mounted) state = state.copyWith(loadingOlder: false);
    }
  }

  /// Nạp tin cũ hơn cho tới khi có tin [seq] (mở từ kết quả tìm / chuông
  /// "nhắc bạn"). Trả `true` khi tin đã nằm trong danh sách.
  Future<bool> ensureLoaded(int seq) async {
    if (seq <= 0) return false;
    var guard = 0;
    while (state.firstSeq > seq && state.hasOlder && guard++ < 40) {
      final before = state.firstSeq;
      await loadOlder();
      if (!mounted || state.firstSeq == before) break;
    }
    return state.messages.any((m) => m.seq == seq);
  }

  /// Nhảy tới tin [seq] ở xa (kết quả tìm): thay khúc đang xem bằng trang
  /// `around_seq` (một lượt, thay vì tải lùi từng trang). Trả `true` khi tin
  /// đã nằm trong danh sách.
  Future<bool> loadAround(int seq, {int limit = 40}) async {
    if (seq <= 0) return false;
    if (state.messages.any((m) => m.seq == seq)) return true;
    try {
      final page = await _api.messages(roomId, aroundSeq: seq, limit: limit);
      if (!mounted) return false;
      state = state.copyWith(
        messages: _merge(const [], page.messages)
          ..addAll(state.messages.where((m) => m.isPending)),
        hasOlder: page.hasMore,
        hasNewer: page.hasMoreAfter,
      );
    } on AppException {
      return false;
    }
    return state.messages.any((m) => m.seq == seq);
  }

  /// Cuộn xuống cuối khúc giữa: nạp trang mới hơn (`after_seq`).
  Future<void> loadNewer() async {
    if (!state.hasNewer || _filling) return;
    _filling = true;
    try {
      final page = await _api.messages(
        roomId,
        afterSeq: state.lastSeq,
        limit: 40,
      );
      if (!mounted) return;
      state = state.copyWith(
        messages: _merge(state.messages, page.messages),
        hasNewer: page.hasMore && page.messages.isNotEmpty,
      );
      _scheduleRead();
    } on AppException {
      // Lượt cuộn sau thử lại.
    } finally {
      _filling = false;
    }
  }

  /// Bù hụt từ [fromSeq] (mặc định seq cuối) bằng `after_seq` cho tới khi hết.
  Future<void> fillGap({int? fromSeq}) async {
    if (_filling) {
      _fillAgain = true;
      return;
    }
    _filling = true;
    try {
      do {
        _fillAgain = false;
        var after = fromSeq ?? state.lastSeq;
        fromSeq = null;
        var more = true;
        while (more && mounted) {
          final page = await _api.messages(roomId, afterSeq: after, limit: 50);
          if (!mounted) return;
          final known = {for (final m in state.messages) m.id};
          state = state.copyWith(
            messages: _merge(state.messages, page.messages),
          );
          final fresh = page.messages.where(
            (m) => !known.contains(m.id) && m.senderId != myId,
          );
          if (fresh.isNotEmpty) onIncoming?.call(fresh.last);
          more = page.hasMore && page.messages.isNotEmpty;
          if (page.messages.isNotEmpty) after = page.messages.last.seq;
        }
      } while (_fillAgain && mounted);
      if (mounted && state.hasNewer) state = state.copyWith(hasNewer: false);
      _scheduleRead();
    } on AppException {
      // Lượt sau (sự kiện kế, nối lại) bù tiếp.
    } finally {
      _filling = false;
    }
  }

  // ------------------------------------------------------------ realtime

  void _onEvent(ChatEvent e) {
    // Nối lại socket, hoặc nhịp hỏi lại khi không có socket: bù từ seq cuối.
    // Bù xong là đánh dấu đọc (màn đang hiện) — trước khi job đẩy của server
    // chạy, nên người đang mở phòng không nhận push của chính phòng này.
    if (e.name == ChatEvent.reconnected || e.name == ChatEvent.poll) {
      if (state.loading || state.room == null) return;
      unawaited(fillGap());
      // Không socket thì `read.updated` / `room.updated` cũng không tới: đọc
      // lại phòng (con trỏ đọc của người khác, tên, thành viên) mỗi nhịp đầy.
      if (e.name == ChatEvent.poll && e.data['full'] == true) {
        unawaited(_reloadRoom());
      }
      return;
    }
    if (e.roomId != roomId) return;
    switch (e.name) {
      case 'message.created':
        final raw = e.data['message'];
        if (raw is! Map) return;
        final m = ChatMessage.fromJson(raw.cast<String, dynamic>());
        final last = state.lastSeq;
        _clearTyping(m.senderId);
        // Đang xem khúc giữa: tin mới của người khác nạp khi cuộn về cuối.
        if (state.hasNewer && m.senderId != myId) return;
        state = state.copyWith(messages: _merge(state.messages, [m]));
        if (last > 0 && m.seq > last + 1) unawaited(fillGap(fromSeq: last));
        _scheduleRead();
      case 'message.updated':
        final raw = e.data['message'];
        if (raw is! Map) return;
        final m = ChatMessage.fromJson(raw.cast<String, dynamic>());
        state = state.copyWith(messages: _merge(state.messages, [m]));
      case 'read.updated':
        final user = '${e.data['user_id'] ?? ''}';
        final seq = e.data['last_read_seq'];
        final room = state.room;
        if (room == null || seq is! num) return;
        // `at` = giờ đọc (tuong-tac-api §3) → "Đã xem 10:31".
        final at = DateTime.tryParse('${e.data['at'] ?? ''}');
        state = state.copyWith(
          room: room.copyWith(
            members: [
              for (final m in room.members ?? const <ChatMember>[])
                m.userId == user ? m.withRead(seq.toInt(), at: at) : m,
            ],
          ),
        );
      case 'room.updated':
        // Dạng chỉ `{room_id, my_background}` (tôi đổi nền ở máy khác): đổi
        // nền ngay, không đọc lại. Dạng đầy đủ (tên, ảnh…): đọc lại phòng.
        final (hasBg, bg) = ChatRoom.backgroundIn(e.data);
        final room = state.room;
        if (hasBg && room != null && _pendingBackground == null) {
          state = state.copyWith(room: room.withBackground(bg));
        }
        if (!hasBg || e.data.containsKey('room')) unawaited(_reloadRoom());
      case 'member.removed':
        // Tôi vừa rời / bị bớt (sự kiện chỉ tới người đó): chỉ còn đọc tin cũ.
        final room = state.room;
        final by = e.data['removed_by'];
        if (room != null) {
          state = state.copyWith(
            room: room.copyWith(left: true, members: []),
            removedBy: by == null ? null : '$by',
          );
        }
        _unlistenRoom?.call();
        _unlistenRoom = null;
    }
  }

  Future<void> _reloadRoom() async {
    try {
      final room = await _api.room(roomId);
      if (mounted) state = state.copyWith(room: _keepPending(room));
    } on AppException {
      // Giữ thông tin cũ.
    }
  }

  /// Đổi nền riêng ("Chỉ mình tôi"): đổi ngay trên màn + danh sách, lưu
  /// sau; API lỗi thì về nền cũ và ném lại để màn báo. [code] null hoặc
  /// `macdinh` = Mặc định.
  Future<void> setBackground(String? code) async {
    final room = state.room;
    if (room == null) return;
    final wire = code == null ? null : ChatBackgrounds.wire(code);
    final before = room.myBackground;
    final turn = ++_backgroundTurn;
    _pendingBackground = (wire,);
    state = state.copyWith(room: room.withBackground(wire));
    rooms?.setBackgroundLocal(roomId, wire);
    try {
      final saved = await _api.setBackground(roomId, wire);
      if (turn != _backgroundTurn) return;
      _pendingBackground = null;
      _applyBackground(saved);
    } on AppException {
      if (turn != _backgroundTurn) rethrow;
      _pendingBackground = null;
      _applyBackground(before);
      rethrow;
    }
  }

  void _applyBackground(String? code) {
    rooms?.setBackgroundLocal(roomId, code);
    final room = state.room;
    if (mounted && room != null) {
      state = state.copyWith(room: room.withBackground(code));
    }
  }

  void _onWhisper(String event, Map<String, dynamic> data) {
    final user = '${data['user_id'] ?? ''}';
    if (user.isEmpty || user == myId) return;
    if (event == 'typing-stop') {
      _clearTyping(user);
      return;
    }
    if (event != 'typing') return;
    final name = '${data['name'] ?? ''}';
    _typingTimers[user]?.cancel();
    _typingTimers[user] = Timer(typingTtl, () => _clearTyping(user));
    state = state.copyWith(typing: {...state.typing, user: name});
  }

  /// Bài kiểm đẩy một whisper mà không cần socket thật.
  @visibleForTesting
  void debugWhisper(String event, Map<String, dynamic> data) =>
      _onWhisper(event, data);

  void _clearTyping(String user) {
    _typingTimers.remove(user)?.cancel();
    if (!state.typing.containsKey(user) || !mounted) return;
    state = state.copyWith(typing: Map.of(state.typing)..remove(user));
  }

  /// Gõ phím trong ô soạn: whisper "typing" (tối đa mỗi [typingThrottle]).
  /// Kênh phòng chưa ký xong (vừa mở phòng) thì whisper không đi: KHÔNG tính
  /// là đã gửi, để phím kế tiếp thử lại ngay thay vì chờ hết nhịp 3 giây.
  void typed() {
    final now = _clock();
    final last = _lastTypingSent;
    if (last != null && now.difference(last) < typingThrottle) return;
    if (state.left) return;
    final sent =
        hub?.whisper(roomId, 'typing', {
          'user_id': myId,
          'name': myName ?? '',
        }) ??
        false;
    if (sent) _lastTypingSent = now;
  }

  /// Ô soạn vừa trống (xoá hết / gửi): báo `typing-stop` để bên kia ẩn ngay
  /// thay vì chờ 6 s. Chỉ báo khi đã từng báo `typing`.
  void typingStopped() {
    if (_lastTypingSent == null) return;
    _lastTypingSent = null;
    if (state.left) return;
    hub?.whisper(roomId, 'typing-stop', {'user_id': myId});
  }

  // ------------------------------------------------------------- đã đọc

  /// Màn đang hiện (vào / ra nền, đẩy màn khác lên trên).
  void setVisible(bool visible) {
    _visible = visible;
    if (visible) _scheduleRead();
  }

  void _scheduleRead() {
    if (!_visible || state.left) return;
    final seq = state.lastSeq;
    if (seq <= _readSent) return;
    _readTimer?.cancel();
    _readTimer = Timer(readDebounce, () => unawaited(_sendRead()));
  }

  Future<void> _sendRead() async {
    final seq = state.lastSeq;
    if (seq <= _readSent || !mounted) return;
    _readSent = seq;
    rooms?.markReadLocal(roomId, seq);
    try {
      await _api.markRead(roomId, seq);
      onRead?.call();
    } on AppException {
      // Lượt sau gửi lại con trỏ lớn hơn.
      _readSent = 0;
    }
  }

  // ---------------------------------------------------------------- gửi

  /// Gửi một bong bóng mới. Trả `client_message_id` của nó.
  String send({
    String body = '',
    List<ChatLocalFile> files = const [],
    ChatReplyRef? replyTo,
    List<String> mentions = const [],
  }) {
    final text = body.trim();
    final clientId = _newId();
    _outbox[clientId] = _Outbox(
      clientMessageId: clientId,
      body: text,
      files: files,
      replyTo: replyTo,
      mentions: mentions,
    );
    state = state.copyWith(
      messages: [...state.messages, _pendingBubble(_outbox[clientId]!, null)],
    );
    unawaited(_deliver(clientId));
    return clientId;
  }

  /// Gửi một nhãn dán (chạm là gửi, như Zalo / Messenger). Trả
  /// `client_message_id`.
  String sendSticker(ChatStickerRef sticker, {ChatReplyRef? replyTo}) {
    final clientId = _newId();
    _outbox[clientId] = _Outbox(
      clientMessageId: clientId,
      body: '',
      files: const [],
      replyTo: replyTo,
      sticker: sticker,
    );
    state = state.copyWith(
      messages: [...state.messages, _pendingBubble(_outbox[clientId]!, null)],
    );
    unawaited(_deliver(clientId));
    return clientId;
  }

  /// "Thử lại" trên một ô album: tải lại tệp lỗi rồi gửi, CÙNG
  /// `client_message_id`. Tệp đã tải lên không tải lại — nên chỉ tệp đó (và
  /// tệp chưa kịp tải) đi lại.
  void retryFile(String clientMessageId, String path) => retry(clientMessageId);

  /// "Gửi lại" một bong bóng lỗi — CÙNG `client_message_id`.
  void retry(String clientMessageId) {
    final box = _outbox[clientMessageId];
    if (box == null) return;
    _replacePending(clientMessageId, _pendingBubble(box, null));
    unawaited(_deliver(clientMessageId));
  }

  /// "Bỏ" một bong bóng lỗi.
  void discard(String clientMessageId) {
    _outbox.remove(clientMessageId);
    state = state.copyWith(
      messages: state.messages
          .where((m) => !(m.isPending && m.clientMessageId == clientMessageId))
          .toList(),
    );
  }

  Future<void> _deliver(String clientId) async {
    final box = _outbox[clientId];
    if (box == null) return;
    // Tải từng tệp; một tệp lỗi không chặn các tệp sau — "Thử lại" trên ô
    // chỉ phải tải lại đúng tệp lỗi.
    AppException? uploadError;
    for (final f in box.files) {
      if (box.uploaded.containsKey(f.path)) continue;
      box.failed.remove(f.path);
      box.progress[f.path] = 0;
      _replacePending(clientId, _pendingBubble(box, null));
      var shown = 0.0;
      try {
        final a = await _api.upload(
          roomId,
          path: f.path,
          name: f.name,
          onProgress: (sent, total) {
            if (total <= 0) return;
            final p = (sent / total).clamp(0.0, 1.0);
            box.progress[f.path] = p;
            // Vẽ lại theo bước 10% — không dựng lại luồng mỗi gói tin.
            if (p - shown >= .1 || p >= 1) {
              shown = p;
              _replacePending(clientId, _pendingBubble(box, null));
            }
          },
        );
        box.uploaded[f.path] = a.id;
      } on AppException catch (e) {
        box.failed.add(f.path);
        uploadError ??= e;
      } finally {
        box.progress.remove(f.path);
      }
    }
    if (!mounted) return;
    if (uploadError != null) {
      _fail(box, uploadError);
      return;
    }
    try {
      final sent = await _api.send(
        roomId,
        clientMessageId: clientId,
        body: box.body,
        // Theo thứ tự đã chọn (album), không theo thứ tự tải xong.
        attachmentIds: [for (final f in box.files) box.uploaded[f.path]!],
        replyTo: box.replyTo?.id,
        mentions: box.mentions,
        sticker: box.sticker,
      );
      if (!mounted) return;
      _outbox.remove(clientId);
      state = state.copyWith(messages: _merge(state.messages, [sent]));
      onSent?.call();
      // Gửi tin = đã đọc tới tin đó (server); danh sách nhảy lên đầu.
      if (sent.seq > _readSent) _readSent = sent.seq;
      rooms?.noteSent(sent);
    } on AppException catch (e) {
      if (!mounted) return;
      _fail(box, e);
    }
  }

  void _fail(_Outbox box, AppException e) {
    if (e is ForbiddenException && e.reason == ChatErrors.notMember) {
      final room = state.room;
      if (room != null) {
        state = state.copyWith(room: room.copyWith(left: true));
      }
    }
    _replacePending(
      box.clientMessageId,
      _pendingBubble(box, failureText(e, 'Mất mạng, chưa gửi được.')),
    );
  }

  ChatMessage _pendingBubble(_Outbox box, String? error) => ChatMessage(
    id: '',
    roomId: roomId,
    seq: 0,
    senderId: myId ?? '',
    senderName: myName ?? '',
    kind: box.sticker != null
        ? 'sticker'
        : (box.files.isEmpty ? 'text' : 'file'),
    body: box.body,
    sticker: box.sticker,
    attachments: [
      for (final f in box.files)
        ChatAttachment(
          id: box.uploaded[f.path] ?? '',
          name: f.name,
          url: '',
          type: f.image ? 'image' : 'file',
          mime: '',
          size: 0,
          localPath: f.path,
          phase: box.uploaded.containsKey(f.path)
              ? null
              : box.failed.contains(f.path)
              ? ChatUploadPhase.failed
              : box.progress.containsKey(f.path)
              ? ChatUploadPhase.uploading
              : ChatUploadPhase.waiting,
          progress: box.progress[f.path],
        ),
    ],
    replyTo: box.replyTo,
    mentions: box.mentions,
    clientMessageId: box.clientMessageId,
    createdAt: _clock(),
    sendState: error == null ? ChatSendState.sending : ChatSendState.failed,
    sendError: error,
  );

  void _replacePending(String clientId, ChatMessage bubble) {
    if (!mounted) return;
    state = state.copyWith(
      messages: [
        for (final m in state.messages)
          if (m.isPending && m.clientMessageId == clientId) bubble else m,
      ],
    );
  }

  // ------------------------------------------------------ sửa, thu hồi…

  Future<void> edit(String messageId, String body) async {
    final m = await _api.edit(messageId, body.trim());
    if (mounted) state = state.copyWith(messages: _merge(state.messages, [m]));
  }

  Future<void> recall(String messageId) async {
    final m = await _api.recall(messageId);
    if (mounted) state = state.copyWith(messages: _merge(state.messages, [m]));
  }

  /// Thả / bỏ cảm xúc [key] (khoá cũ hoặc chính emoji — [ChatReactions.keyFor]).
  /// Chọn lại cảm xúc tôi đã thả = bỏ. Quá 12 loại: API trả 422
  /// `CHAT_REACTION_LIMIT` (chỗ gọi báo người dùng).
  Future<void> react(ChatMessage message, String key) async {
    if (message.isPending || message.recalled || message.isSystem) return;
    final on = !message.reactedWith(key, myId);
    final m = await _api.react(message.id, key, on: on);
    if (mounted) state = state.copyWith(messages: _merge(state.messages, [m]));
  }

  // --------------------------------------------------------------- gộp

  /// Gộp [incoming] vào [current]: khoá `id`, và `client_message_id` thay
  /// bong bóng chờ của tôi. Tin đã thu hồi / sửa thay bản cũ. Sắp theo seq;
  /// bong bóng chờ / lỗi ở cuối theo thứ tự gửi.
  static List<ChatMessage> _merge(
    List<ChatMessage> current,
    List<ChatMessage> incoming,
  ) {
    final byId = <String, ChatMessage>{};
    final pending = <ChatMessage>[];
    for (final m in current) {
      if (m.isPending) {
        pending.add(m);
      } else {
        byId[m.id] = m;
      }
    }
    for (final m in incoming) {
      if (m.id.isEmpty) continue;
      final old = byId[m.id];
      // Sự kiện đến trễ không được đè bản mới hơn (thu hồi, sửa).
      if (old != null && old.recalled && !m.recalled) continue;
      byId[m.id] = m;
      final cid = m.clientMessageId;
      if (cid != null) pending.removeWhere((p) => p.clientMessageId == cid);
    }
    // Bong bóng chờ mà server đã có (cùng client_message_id) thì bỏ.
    final serverClientIds = {
      for (final m in byId.values)
        if (m.clientMessageId != null) m.clientMessageId!,
    };
    pending.removeWhere((p) => serverClientIds.contains(p.clientMessageId));
    final sorted = byId.values.toList()..sort((a, b) => a.seq.compareTo(b.seq));
    return [...sorted, ...pending];
  }

  @override
  void dispose() {
    _readTimer?.cancel();
    for (final t in _typingTimers.values) {
      t.cancel();
    }
    unawaited(_sub?.cancel());
    _unlistenRoom?.call();
    super.dispose();
  }
}

final chatThreadProvider = StateNotifierProvider.autoDispose
    .family<ChatThreadController, ChatThreadState, String>((ref, roomId) {
      final me = ref.watch(chatMeProvider);
      return ChatThreadController(
        api: ref.watch(chatApiProvider),
        roomId: roomId,
        myId: me.id,
        myName: me.name,
        hub: ref.watch(chatRealtimeHubProvider),
        rooms: ref.read(chatRoomsProvider.notifier),
        onRead: () => ref.read(unreadChatProvider.notifier).schedule(),
        onSent: () => ref.read(chatSoundsProvider).sent(),
        onIncoming: (m) => ref.read(chatSoundsProvider).incoming(m),
      );
    });
