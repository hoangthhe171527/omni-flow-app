import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/realtime/realtime_client.dart';
import '../../../security/session/session_controller.dart';

/// Một sự kiện Nhắn tin đã bỏ tiền tố `chat.`: `message.created`,
/// `message.updated`, `room.updated`, `read.updated`, `room.bumped`,
/// `member.removed` (01-api §5) — hoặc [reconnected] khi socket nối lại.
class ChatEvent {
  const ChatEvent(this.name, [this.data = const {}]);

  /// Socket vừa nối lại sau khi rớt: danh sách tải lại, phòng đang mở bù hụt
  /// từ seq cuối.
  static const reconnected = 'reconnected';

  /// Nhịp hỏi lại khi socket KHÔNG nối (tắt cấu hình, rớt, auth hỏng): phòng
  /// đang mở bù hụt theo seq. `data['full'] == true` mỗi vài nhịp: danh sách
  /// và huy hiệu đọc lại.
  static const poll = 'poll';

  final String name;
  final Map<String, dynamic> data;

  String? get roomId {
    final v = data['room_id'];
    return v == null ? null : '$v';
  }
}

/// Cổng realtime của Nhắn tin: MỘT lượt nghe kênh cá nhân `user.{id}` (mọi
/// nội dung chat đi trên kênh này), phát lại thành luồng [events] cho danh
/// sách, huy hiệu và phòng đang mở. Kênh `chat.room.{id}` chỉ dùng cho whisper
/// "đang soạn" — [listenRoom] trả hàm huỷ, client đếm tham chiếu theo kênh.
class ChatRealtimeHub {
  ChatRealtimeHub({
    RealtimeClient? client,
    String? userId,
    this.pollEvery = defaultPollEvery,
    this.fullPollEvery = defaultFullPollEvery,
    bool Function()? isForeground,
  }) : _client = client,
       _isForeground = isForeground ?? _appInForeground {
    final c = client;
    if (c == null || userId == null || userId.isEmpty) return;
    _unsubscribeUser = c.subscribePrivate('user.$userId', _onUserEvent);
    _lastStatus = c.status.value;
    _wasConnected = _lastStatus == RealtimeStatus.connected;
    c.status.addListener(_onStatus);
    _syncPoll();
  }

  /// Nhịp hỏi lại của phòng đang mở khi không có socket. PHẢI ngắn hơn cửa sổ
  /// gộp đẩy của server (`chat.push_delay_seconds` = 8 s) trừ nhịp gộp đọc:
  /// tin tới phòng đang mở được đánh dấu đọc trước khi job đẩy chạy, nên
  /// người đang đọc phòng không nhận push của chính phòng đó.
  static const defaultPollEvery = Duration(seconds: 4);

  /// Mỗi bấy nhiêu nhịp thì danh sách + huy hiệu đọc lại (≈ 12 s).
  static const defaultFullPollEvery = 3;

  final Duration pollEvery;
  final int fullPollEvery;
  final bool Function() _isForeground;
  final RealtimeClient? _client;
  final _events = StreamController<ChatEvent>.broadcast();
  void Function()? _unsubscribeUser;
  RealtimeStatus? _lastStatus;
  bool _wasConnected = false;
  bool _disposed = false;
  Timer? _poll;
  int _ticks = 0;

  static bool _appInForeground() {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }

  /// Đang hỏi lại theo nhịp (socket không nối).
  @visibleForTesting
  bool get polling => _poll?.isActive ?? false;

  Stream<ChatEvent> get events => _events.stream;

  void _onUserEvent(RealtimeEvent event) {
    if (!event.event.startsWith('chat.')) return;
    emit(ChatEvent(event.event.substring(5), event.data));
  }

  void _onStatus() {
    final now = _client!.status.value;
    final before = _lastStatus;
    _lastStatus = now;
    _syncPoll();
    if (now != RealtimeStatus.connected) return;
    if (_wasConnected && before != RealtimeStatus.connected) {
      emit(const ChatEvent(ChatEvent.reconnected));
    }
    _wasConnected = true;
  }

  /// Socket không nối — kể cả bản dựng thiếu `REALTIME_*` (`disabled`) và
  /// kênh `user.{id}` không ký được (`degraded`) — thì hỏi lại theo nhịp.
  /// Không có lưới này, Nhắn tin đứng im hoàn toàn: push vẫn tới (server
  /// không thấy con trỏ đọc nhích), còn màn đang mở không hiện tin.
  void _syncPoll() {
    final status = _client?.status.value;
    final need = status != null && status != RealtimeStatus.connected;
    if (!need || _disposed) {
      _poll?.cancel();
      _poll = null;
      return;
    }
    if (_poll?.isActive ?? false) return;
    _ticks = 0;
    _poll = Timer.periodic(pollEvery, (_) => _tick());
  }

  void _tick() {
    final c = _client;
    // Ở nền (hoặc socket đang tạm ngắt vì nền): tin đi qua push, khỏi gọi mạng.
    if (c == null || c.isPaused || !_isForeground()) return;
    _ticks++;
    emit(ChatEvent(ChatEvent.poll, {'full': _ticks % fullPollEvery == 0}));
  }

  /// Phát một sự kiện cho mọi người nghe (bài kiểm và bản demo dùng trực tiếp).
  void emit(ChatEvent event) {
    if (_disposed) return;
    _events.add(event);
  }

  /// Nghe whisper của một phòng (`client-typing`). Trả hàm thôi nghe.
  void Function() listenRoom(
    String roomId,
    void Function(String event, Map<String, dynamic> data) onWhisper,
  ) {
    final c = _client;
    if (c == null) return () {};
    return c.subscribePrivate('chat.room.$roomId', (e) {
      if (!e.event.startsWith('client-')) return;
      onWhisper(e.event.substring(7), e.data);
    });
  }

  /// Trả `true` khi whisper đã đi (kênh phòng đã ký xong).
  bool whisper(String roomId, String event, Map<String, dynamic> data) =>
      _client?.whisper('chat.room.$roomId', event, data) ?? false;

  void dispose() {
    _disposed = true;
    _poll?.cancel();
    _poll = null;
    _unsubscribeUser?.call();
    _client?.status.removeListener(_onStatus);
    unawaited(_events.close());
  }
}

final chatRealtimeHubProvider = Provider<ChatRealtimeHub>((ref) {
  final userId = ref.watch(sessionProvider.select((s) => s.user?.id));
  final hub = ChatRealtimeHub(
    client: ref.watch(realtimeClientProvider),
    userId: userId,
  );
  ref.onDispose(hub.dispose);
  return hub;
});
