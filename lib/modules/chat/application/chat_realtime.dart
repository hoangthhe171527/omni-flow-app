import 'dart:async';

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
  ChatRealtimeHub({RealtimeClient? client, String? userId}) : _client = client {
    final c = client;
    if (c == null || userId == null || userId.isEmpty) return;
    _unsubscribeUser = c.subscribePrivate('user.$userId', _onUserEvent);
    _lastStatus = c.status.value;
    _wasConnected = _lastStatus == RealtimeStatus.connected;
    c.status.addListener(_onStatus);
  }

  final RealtimeClient? _client;
  final _events = StreamController<ChatEvent>.broadcast();
  void Function()? _unsubscribeUser;
  RealtimeStatus? _lastStatus;
  bool _wasConnected = false;
  bool _disposed = false;

  Stream<ChatEvent> get events => _events.stream;

  void _onUserEvent(RealtimeEvent event) {
    if (!event.event.startsWith('chat.')) return;
    emit(ChatEvent(event.event.substring(5), event.data));
  }

  void _onStatus() {
    final now = _client!.status.value;
    final before = _lastStatus;
    _lastStatus = now;
    if (now != RealtimeStatus.connected) return;
    if (_wasConnected && before != RealtimeStatus.connected) {
      emit(const ChatEvent(ChatEvent.reconnected));
    }
    _wasConnected = true;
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

  void whisper(String roomId, String event, Map<String, dynamic> data) =>
      _client?.whisper('chat.room.$roomId', event, data);

  void dispose() {
    _disposed = true;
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
