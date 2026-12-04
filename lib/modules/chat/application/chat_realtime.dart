import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/realtime/realtime_client.dart';
import '../../../security/session/session_controller.dart';
import '../domain/chat_call.dart';
import '../domain/call_ports.dart';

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

  /// Trạng thái cuộc gọi (`chat.call.updated` trên `user.{id}`, hợp đồng gọi
  /// thoại §Sự kiện realtime).
  Stream<ChatCall> get calls => events
      .where((e) => e.name == 'call.updated')
      .map((e) => ChatCall.tryParse(e.data['call']))
      .where((c) => c != null)
      .cast<ChatCall>();

  /// Socket nối lại: cuộc gọi đọc lại `/chat/calls/active`.
  Stream<void> get reconnects =>
      events.where((e) => e.name == ChatEvent.reconnected);

  /// Kênh báo hiệu WebRTC của một cuộc (`private-chat.call.{id}`, whisper
  /// `offer/answer/ice/restart`). Whisper gửi khi kênh chưa ký xong được giữ
  /// lại và gửi lại theo nhịp ngắn (ICE chỉ đi một lần).
  CallSignal joinCall(
    String callId,
    void Function(String name, Map<String, dynamic> data) onSignal,
  ) => _CallChannel(_client, callId, onSignal);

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

class _CallChannel implements CallSignal {
  _CallChannel(this._client, String callId, this._onSignal)
    : _name = 'chat.call.$callId' {
    final c = _client;
    debugPrint(
      '[call] vào kênh $_name: socket=${c?.status.value.name ?? 'none'} '
      'paused=${c?.isPaused ?? false}',
    );
    // Cuộc gọi CẦN socket, kể cả khi app ở nền: bấm Nhận trên CallKit lúc
    // khoá màn KHÔNG đưa app về `resumed`, mà socket có thể đang tạm ngắt
    // (vỏ app `pause()` sau 60 s ở nền — hẹn giờ ấy còn bắn ngay khi push VoIP
    // đánh thức app iOS đã treo). Kênh xin ký lúc tạm ngắt thì không bao giờ
    // được ký → offer không tới, answer không đi (lỗi prod 02/12).
    // `connect()` bỏ tạm ngắt; là no-op khi socket đang sống.
    if (c != null && c.isPaused) unawaited(c.connect());
    _off = c?.subscribePrivate(_name, (e) {
      if (!e.event.startsWith('client-')) return;
      debugPrint('[call] nhận ${e.event} từ ${e.data['from_device']}');
      _onSignal(e.event.substring(7), e.data);
    });
    if (c != null) _guard = Timer(subscribeDeadline, _checkSubscribed);
  }

  /// Hạn để kênh được ký. Quá hạn mà socket vẫn "connected" thì socket đã
  /// chết lặng (app ở nền < 60 s rồi iOS treo: không `onDone`, watchdog 90 s
  /// quá chậm) → ép nối lại socket mới, kênh tự ký lại khi bắt tay xong.
  static const subscribeDeadline = Duration(seconds: 3);

  /// Số lần ép nối lại tối đa cho một cuộc (mất mạng thật thì thôi, cuộc tự
  /// kết thúc theo luật kết nối lại).
  static const maxForcedReconnects = 3;

  Timer? _guard;
  int _forced = 0;

  void _checkSubscribed() {
    _guard = null;
    final c = _client;
    if (_left || c == null || c.isSubscribedPrivate(_name)) {
      if (c != null && !_left) debugPrint('[call] đã ký $_name');
      return;
    }
    if (_forced >= maxForcedReconnects) {
      debugPrint('[call] $_name vẫn chưa ký sau $_forced lần nối lại');
      return;
    }
    _forced++;
    debugPrint(
      '[call] $_name chưa ký sau ${subscribeDeadline.inSeconds} s '
      '(socket=${c.status.value.name} paused=${c.isPaused}) -> ép nối lại '
      'socket (lần $_forced)',
    );
    unawaited(c.reconnect());
    _guard = Timer(subscribeDeadline, _checkSubscribed);
  }

  static const _retry = Duration(milliseconds: 250);

  /// Quá lâu chưa ký được kênh (mất mạng): bỏ hàng đợi — offer tự gửi lại,
  /// cuộc tự kết thúc sau 15 s kết nối lại.
  static const _maxTries = 40;

  final RealtimeClient? _client;
  final String _name;
  final void Function(String name, Map<String, dynamic> data) _onSignal;
  void Function()? _off;
  final _queue = <(String, Map<String, dynamic>)>[];
  Timer? _timer;
  int _tries = 0;
  bool _left = false;

  @override
  void send(String name, Map<String, dynamic> data) {
    if (_left) return;
    _queue.add((name, data));
    _flush();
  }

  void _flush() {
    final c = _client;
    if (_left || c == null) return;
    while (_queue.isNotEmpty) {
      final (name, data) = _queue.first;
      if (!c.whisper(_name, name, data)) break;
      if (name != 'ice') debugPrint('[call] gửi $name trên $_name');
      _queue.removeAt(0);
    }
    if (_queue.isEmpty) {
      _tries = 0;
      return;
    }
    if (_timer?.isActive ?? false) return;
    if (++_tries > _maxTries) {
      debugPrint(
        '[call] bỏ ${_queue.length} whisper: $_name chưa ký được '
        '(socket=${c.status.value.name} paused=${c.isPaused})',
      );
      _queue.clear();
      _tries = 0;
      return;
    }
    _timer = Timer(_retry, _flush);
  }

  @override
  void leave() {
    _left = true;
    _guard?.cancel();
    _timer?.cancel();
    _queue.clear();
    _off?.call();
  }
}
