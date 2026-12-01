import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/network/active_tenant.dart';
import '../../../core/realtime/pusher_protocol.dart';
import '../../../core/realtime/realtime_client.dart';
import '../data/chat_api.dart';
import '../domain/chat_format.dart';
import '../domain/chat_models.dart';
import 'chat_providers.dart';
import 'chat_realtime.dart';

/// Dấu hoạt động của MỘT người, đã gộp kênh presence với ảnh chụp của API.
@immutable
class ChatPresenceMark {
  const ChatPresenceMark({this.online = false, this.lastSeenAt});

  static const none = ChatPresenceMark();

  final bool online;
  final DateTime? lastSeenAt;
}

/// "Ai đang hoạt động" của Nhắn tin (tuong-tac-api §8, artifact đã duyệt
/// 01/12/2026).
@immutable
class ChatPresenceState {
  const ChatPresenceState({
    this.visible = true,
    this.supported = true,
    this.live = false,
    this.online = const {},
    this.seen = const {},
    this.users = const {},
    this.tick = 0,
  });

  /// `show_presence` của TÔI (theo tài khoản). Tắt = hai chiều: không ai thấy
  /// tôi, tôi không thấy ai.
  final bool visible;

  /// API có presence (`/chat/me` không 404). API cũ → ẩn mọi dấu, không lỗi.
  final bool supported;

  /// Đã nhận danh sách `here` của kênh: từ đây [online] là nguồn, ảnh chụp
  /// `online` của API thôi tính.
  final bool live;

  /// Người đang ở kênh (đã cộng 20 s giữ chỗ chống nhấp nháy).
  final Set<String> online;

  /// Lần cuối thấy biết được TỪ KÊNH (lúc họ rời) — mới hơn ảnh chụp API.
  final Map<String, DateTime> seen;

  /// `user_info` từ kênh (tên, ảnh): người có thể chưa ở `/chat/people`.
  final Map<String, ChatPeer> users;

  /// Tăng mỗi nhịp 60 s: chữ "N phút" tính lại theo giờ.
  final int tick;

  /// Có hiện dấu nào không.
  bool get on => visible && supported;

  /// Gộp [snapshotOnline] / [snapshotSeen] (API) với kênh cho [userId].
  ChatPresenceMark mark(
    String? userId, {
    bool snapshotOnline = false,
    DateTime? snapshotSeen,
  }) {
    if (!on || userId == null || userId.isEmpty) return ChatPresenceMark.none;
    final liveSeen = seen[userId];
    final last = liveSeen == null
        ? snapshotSeen
        : (snapshotSeen == null || liveSeen.isAfter(snapshotSeen)
              ? liveSeen
              : snapshotSeen);
    return ChatPresenceMark(
      online: live ? online.contains(userId) : snapshotOnline,
      lastSeenAt: last,
    );
  }

  ChatPresenceState copyWith({
    bool? visible,
    bool? supported,
    bool? live,
    Set<String>? online,
    Map<String, DateTime>? seen,
    Map<String, ChatPeer>? users,
    int? tick,
  }) => ChatPresenceState(
    visible: visible ?? this.visible,
    supported: supported ?? this.supported,
    live: live ?? this.live,
    online: online ?? this.online,
    seen: seen ?? this.seen,
    users: users ?? this.users,
    tick: tick ?? this.tick,
  );
}

/// Vào kênh `presence-tenant.{id}.chat`, ping 60 s ở tiền cảnh, `away` khi
/// app vào nền (`paused`), nghe `chat.me.updated` để tự rời / vào lại kênh.
///
/// Chống nhấp nháy: người rời kênh vẫn "đang hoạt động" thêm [grace] (chuyển
/// app nhanh, mất sóng ngắn); vào lại trong khoảng đó thì như chưa rời.
class ChatPresenceController extends StateNotifier<ChatPresenceState> {
  ChatPresenceController({
    ChatApi? api,
    RealtimeClient? client,
    String? channel,
    ChatRealtimeHub? hub,
    String? myId,
    this.pingEvery = defaultPingEvery,
    this.grace = defaultGrace,
    DateTime Function()? clock,
    bool watchLifecycle = true,
  }) : _api = api,
       _client = client,
       _channel = channel,
       _myId = myId,
       _now = clock ?? DateTime.now,
       super(
         api == null
             ? const ChatPresenceState(supported: false)
             : const ChatPresenceState(),
       ) {
    if (api == null) return;
    _hubSub = hub?.events.listen((e) {
      if (e.name != 'me.updated') return;
      final v = e.data['show_presence'];
      if (v is bool) _apply(v);
    });
    if (watchLifecycle) {
      _lifecycle = AppLifecycleListener(onStateChange: onLifecycle);
    }
    unawaited(_start());
  }

  static const defaultPingEvery = Duration(seconds: 60);
  static const defaultGrace = Duration(seconds: 20);

  final ChatApi? _api;
  final RealtimeClient? _client;
  final String? _channel;
  final String? _myId;
  final DateTime Function() _now;
  final Duration pingEvery;
  final Duration grace;

  StreamSubscription<ChatEvent>? _hubSub;
  AppLifecycleListener? _lifecycle;
  void Function()? _leave;
  Timer? _ping;
  final Map<String, Timer> _graceTimers = {};
  bool _away = false;

  Future<void> _start() async {
    try {
      final visible = await _api!.showPresence();
      if (!mounted) return;
      state = state.copyWith(visible: visible);
    } on NotFoundException {
      // API chưa có presence: ẩn mọi dấu, không gọi gì thêm.
      if (mounted) state = state.copyWith(supported: false);
      return;
    } on AppException {
      // Mạng chập chờn: coi như bật (mặc định của server); ping kế tiếp thử lại.
    }
    if (mounted && state.on && !_away) _enter();
  }

  /// Vào kênh + ping ngay + hẹn nhịp. Chưa chọn công ty (không có kênh) thì
  /// không có gì để báo: presence tính theo công ty.
  void _enter() {
    if (_channel == null) return;
    _join();
    unawaited(_sendPing());
    _ping?.cancel();
    _ping = Timer.periodic(pingEvery, (_) {
      if (!mounted) return;
      state = state.copyWith(tick: state.tick + 1);
      unawaited(_sendPing());
    });
  }

  /// Rời kênh, thôi ping. [clear]: xoá cả dấu đã biết (tắt hiện trạng thái).
  void _exit({bool clear = false}) {
    _ping?.cancel();
    _ping = null;
    _leave?.call();
    _leave = null;
    for (final t in _graceTimers.values) {
      t.cancel();
    }
    _graceTimers.clear();
    if (!mounted) return;
    state = clear
        ? ChatPresenceState(visible: state.visible, supported: state.supported)
        : state.copyWith(live: false, online: const {});
  }

  void _join() {
    final c = _client;
    final ch = _channel;
    if (c == null || ch == null || _leave != null) return;
    _leave = c.subscribe(ch, _onChannel);
  }

  Future<void> _sendPing() async {
    try {
      await _api?.presencePing();
    } on NotFoundException {
      if (!mounted) return;
      _exit(clear: true);
      state = state.copyWith(supported: false);
    } on AppException {
      // Nhịp sau thử lại; dấu hoạt động là gợi ý.
    }
  }

  void _onChannel(RealtimeEvent e) {
    if (!mounted) return;
    switch (e.event) {
      case PusherProtocol.subscriptionSucceeded:
        final presence = e.data['presence'];
        final hash = presence is Map ? presence['hash'] : null;
        final users = <String, ChatPeer>{};
        if (hash is Map) {
          hash.forEach((id, info) {
            final key = '$id';
            if (key == _myId) return;
            users[key] = _peer(key, info);
          });
        }
        for (final t in _graceTimers.values) {
          t.cancel();
        }
        _graceTimers.clear();
        state = state.copyWith(
          live: true,
          online: users.keys.toSet(),
          users: {...state.users, ...users},
        );
      case PusherProtocol.memberAdded:
        final id = '${e.data['user_id'] ?? ''}';
        if (id.isEmpty || id == _myId) return;
        _graceTimers.remove(id)?.cancel();
        state = state.copyWith(
          online: {...state.online, id},
          users: {...state.users, id: _peer(id, e.data['user_info'])},
        );
      case PusherProtocol.memberRemoved:
        final id = '${e.data['user_id'] ?? ''}';
        if (id.isEmpty || id == _myId) return;
        _graceTimers.remove(id)?.cancel();
        _graceTimers[id] = Timer(grace, () {
          _graceTimers.remove(id);
          if (!mounted) return;
          state = state.copyWith(
            online: {...state.online}..remove(id),
            seen: {...state.seen, id: _now()},
          );
        });
      case PusherProtocol.subscriptionError:
        // 403: vừa ẩn ở máy khác, cờ tắt, API cũ. Dùng ảnh chụp của API.
        _leave?.call();
        _leave = null;
        state = state.copyWith(live: false, online: const {});
    }
  }

  static ChatPeer _peer(String id, Object? info) {
    final m = info is Map ? info.cast<String, dynamic>() : const {};
    return ChatPeer(
      id: id,
      name: '${m['name'] ?? ''}',
      avatar: m['avatar'] is String ? m['avatar'] as String : null,
    );
  }

  /// Máy khác (hoặc chính màn Cài đặt) đổi `show_presence`.
  void _apply(bool visible) {
    if (!mounted || visible == state.visible) return;
    if (!visible) {
      state = state.copyWith(visible: false);
      _exit(clear: true);
      return;
    }
    state = state.copyWith(visible: true);
    if (state.on && !_away) _enter();
  }

  /// Công tắc "Hiện trạng thái hoạt động": đổi ngay, lỗi thì trả về cũ và
  /// ném lại cho màn báo.
  Future<void> setVisible(bool visible) async {
    final api = _api;
    if (api == null || !state.supported) return;
    final before = state.visible;
    _apply(visible);
    try {
      final saved = await api.setShowPresence(visible);
      _apply(saved);
    } on AppException {
      _apply(before);
      rethrow;
    }
  }

  @visibleForTesting
  void onLifecycle(AppLifecycleState s) {
    switch (s) {
      case AppLifecycleState.paused:
        if (_away) return;
        _away = true;
        _exit();
        if (state.on) {
          unawaited(_api?.presenceAway().then((_) {}, onError: (Object _) {}));
        }
      case AppLifecycleState.resumed:
        if (!_away) return;
        _away = false;
        if (state.on) _enter();
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    unawaited(_hubSub?.cancel());
    _ping?.cancel();
    _leave?.call();
    for (final t in _graceTimers.values) {
      t.cancel();
    }
    _graceTimers.clear();
    super.dispose();
  }
}

final chatPresenceProvider =
    StateNotifierProvider<ChatPresenceController, ChatPresenceState>((ref) {
      if (!ref.watch(chatPermsProvider).canUse) {
        return ChatPresenceController();
      }
      final tenantId = ref.watch(activeTenantIdProvider);
      return ChatPresenceController(
        api: ref.watch(chatApiProvider),
        client: ref.watch(realtimeClientProvider),
        channel: tenantId == null || tenantId.isEmpty
            ? null
            : 'presence-tenant.$tenantId.chat',
        hub: ref.watch(chatRealtimeHubProvider),
        myId: ref.watch(chatMeProvider).id,
      );
    });

/// Một người trong công ty kèm dấu hoạt động — dải đầu danh sách và nhóm
/// "Đang hoạt động / Không hoạt động" của ô tìm.
@immutable
class ChatActivePerson {
  const ChatActivePerson({
    required this.id,
    required this.name,
    this.avatar,
    this.mark = ChatPresenceMark.none,
    this.roomId,
    this.lastTalk,
  });

  final String id;
  final String name;
  final String? avatar;
  final ChatPresenceMark mark;

  /// Phòng 1-1 đã có (chạm → mở thẳng, khỏi gọi `/rooms/direct`).
  final String? roomId;

  /// Lần nhắn gần nhất với người này (xếp trong mỗi nhóm).
  final DateTime? lastTalk;

  int? awayMinutes(DateTime now) => ChatFormat.awayMinutes(
    online: mark.online,
    lastSeenAt: mark.lastSeenAt,
    clock: now,
  );
}

/// Gộp người (`/chat/people` + `user_info` của kênh) với dấu hoạt động và
/// phòng 1-1. Thứ tự: đang hoạt động, rồi theo lần nhắn gần nhất, rồi tên.
List<ChatActivePerson> chatPeopleWithPresence({
  required List<ChatPerson> people,
  required List<ChatRoom> rooms,
  required ChatPresenceState presence,
  String? myId,
}) {
  final direct = <String, ChatRoom>{
    for (final r in rooms)
      if (!r.isGroup && r.peer != null) r.peer!.id: r,
  };
  final out = <String, ChatActivePerson>{};
  ChatActivePerson make(
    String id,
    String name,
    String? avatar,
    bool online,
    DateTime? seen,
  ) {
    final room = direct[id];
    return ChatActivePerson(
      id: id,
      name: name,
      avatar: avatar,
      mark: presence.mark(id, snapshotOnline: online, snapshotSeen: seen),
      roomId: room?.id,
      lastTalk: room?.lastMessageAt,
    );
  }

  for (final p in people) {
    if (p.id.isEmpty || p.id == myId) continue;
    out[p.id] = make(p.id, p.name, p.avatar, p.online, p.lastSeenAt);
  }
  if (presence.on) {
    presence.users.forEach((id, u) {
      if (id == myId || out.containsKey(id) || u.name.isEmpty) return;
      out[id] = make(id, u.name, u.avatar, false, null);
    });
  }
  final list = out.values.toList()
    ..sort((a, b) {
      if (a.mark.online != b.mark.online) return a.mark.online ? -1 : 1;
      final at = a.lastTalk, bt = b.lastTalk;
      if (at != bt) {
        if (at == null) return 1;
        if (bt == null) return -1;
        return bt.compareTo(at);
      }
      return a.name.compareTo(b.name);
    });
  return list;
}

/// Dải "Ai đang hoạt động" (chốt 01/12): đang hoạt động trước, rồi người vừa
/// rời < 60 phút; trong mỗi nhóm theo lần nhắn gần nhất; tối đa [max].
List<ChatActivePerson> chatActiveStrip(
  List<ChatActivePerson> all, {
  DateTime? clock,
  int max = 20,
}) {
  final now = clock ?? DateTime.now();
  return all
      .where((p) => p.mark.online || p.awayMinutes(now) != null)
      .take(max)
      .toList();
}
