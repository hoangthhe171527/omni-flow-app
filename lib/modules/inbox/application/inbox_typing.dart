import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/realtime/realtime_client.dart';
import '../../../security/session/session_controller.dart';

/// Đồng nghiệp đang soạn trả lời trong MỘT hội thoại (whisper `client-typing`
/// trên kênh `conversation.{id}` — cùng tín hiệu web đã phát và đã nhận,
/// `joinConversationCollab`). Whisper đi thẳng giữa các máy của nhân viên,
/// KHÔNG BAO GIỜ ra kênh ngoài (Zalo, Messenger): khách không thấy gì.
///
/// Trạng thái: user_id → tên, theo thứ tự bắt đầu soạn.
@immutable
class InboxTypers {
  const InboxTypers([this.byId = const {}]);

  final Map<String, String> byId;

  bool get isEmpty => byId.isEmpty;

  List<String> get names => [
    for (final name in byId.values)
      if (name.trim().isNotEmpty) name.trim(),
  ];
}

class InboxTypingController extends StateNotifier<InboxTypers> {
  InboxTypingController({
    required RealtimeClient? client,
    required this.conversationId,
    required this.myId,
    required this.myName,
    this.ttl = defaultTtl,
    this.throttle = defaultThrottle,
    DateTime Function()? clock,
  }) : _client = client,
       _now = clock ?? DateTime.now,
       super(const InboxTypers()) {
    final c = client;
    if (c != null && conversationId.isNotEmpty) {
      _unsubscribe = c.subscribePrivate(_channel, _onEvent);
    }
  }

  /// Khớp web (`INBOX_TYPING_TTL_MS = 4000`, nhịp whisper 1,5 s).
  static const defaultTtl = Duration(seconds: 4);
  static const defaultThrottle = Duration(milliseconds: 1500);

  final RealtimeClient? _client;
  final String conversationId;
  final String? myId;
  final String? myName;
  final Duration ttl;
  final Duration throttle;
  final DateTime Function() _now;

  void Function()? _unsubscribe;
  final _timers = <String, Timer>{};
  DateTime? _lastSent;

  String get _channel => 'conversation.$conversationId';

  void _onEvent(RealtimeEvent e) {
    if (!e.event.startsWith('client-')) return;
    receive(e.event.substring(7), e.data);
  }

  /// Một whisper tới (bài kiểm gọi thẳng). Chỉ nhận đúng hình dạng
  /// `{id|user_id: string, name: string}` — client khác gửi gì cũng tới.
  @visibleForTesting
  void receive(String event, Map<String, dynamic> data) {
    if (!mounted) return;
    final rawId = data['user_id'] ?? data['id'];
    final id = rawId is String ? rawId : (rawId is num ? '$rawId' : '');
    if (id.isEmpty || id == myId) return;
    switch (event) {
      case 'typing':
        final name = data['name'] is String ? data['name'] as String : '';
        _timers.remove(id)?.cancel();
        _timers[id] = Timer(ttl, () => _clear(id));
        if (state.byId[id] == name) return;
        state = InboxTypers({...state.byId, id: name});
      case 'typing-stop':
      case 'bye':
        _clear(id);
    }
  }

  void _clear(String id) {
    _timers.remove(id)?.cancel();
    if (!mounted || !state.byId.containsKey(id)) return;
    state = InboxTypers(Map.of(state.byId)..remove(id));
  }

  /// Gõ phím trong ô soạn: whisper `typing` (tối đa mỗi [throttle]). Kênh chưa
  /// ký xong thì whisper không đi và KHÔNG tính nhịp — phím sau thử lại.
  void typed() {
    final me = myId;
    final c = _client;
    if (me == null || me.isEmpty || c == null) return;
    final now = _now();
    final last = _lastSent;
    if (last != null && now.difference(last) < throttle) return;
    final sent = c.whisper(_channel, 'typing', {
      'id': me,
      'user_id': me,
      'name': myName ?? '',
    });
    if (sent) _lastSent = now;
  }

  /// Ô soạn vừa trống (xoá hết / đã gửi): báo `typing-stop` để máy khác ẩn
  /// ngay thay vì chờ hết [ttl]. Chỉ báo khi đã từng báo `typing`.
  void stopped() {
    final me = myId;
    if (_lastSent == null || me == null) return;
    _lastSent = null;
    _client?.whisper(_channel, 'typing-stop', {'user_id': me});
  }

  @override
  void dispose() {
    stopped();
    _unsubscribe?.call();
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    super.dispose();
  }
}

final inboxTypingProvider = StateNotifierProvider.autoDispose
    .family<InboxTypingController, InboxTypers, String>((ref, conversationId) {
      final user = ref.watch(sessionProvider.select((s) => s.user));
      return InboxTypingController(
        client: ref.watch(realtimeClientProvider),
        conversationId: conversationId,
        myId: user?.id,
        myName: user?.fullName,
      );
    });
