import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/chat_call_api.dart';
import '../../domain/call_machine.dart';
import '../../domain/chat_call.dart';
import '../../domain/call_ports.dart';
import 'rtc_session.dart';

/// Ảnh chụp cho màn: trạng thái máy + các nút cục bộ.
class CallView {
  const CallView({
    this.state = CallState.idle,
    this.muted = false,
    this.speaker = false,
    this.minimized = false,
  });

  final CallState state;
  final bool muted;
  final bool speaker;

  /// Đã thu nhỏ (⌄): thanh xanh trên cùng thay màn gọi.
  final bool minimized;

  CallPhase get phase => state.phase;

  CallView copyWith({
    CallState? state,
    bool? muted,
    bool? speaker,
    bool? minimized,
  }) => CallView(
    state: state ?? this.state,
    muted: muted ?? this.muted,
    speaker: speaker ?? this.speaker,
    minimized: minimized ?? this.minimized,
  );
}

/// Điều phối một cuộc gọi trên máy này: nối máy trạng thái thuần
/// ([reduceCall]) với REST, realtime, WebRTC, chuông — cùng luật với web
/// `call-controller.ts`. Mọi I/O đi qua cổng ([CallAudio], [CallSignalJoin],
/// [CallRinger]) để bài kiểm thay bằng bản giả.
class ChatCallController extends StateNotifier<CallView> {
  ChatCallController({
    required ChatCallApi api,
    required CallAudio audio,
    required this.meId,
    required this.deviceId,
    required Stream<ChatCall> remote,
    required CallSignalJoin joinSignal,
    required CallRinger ringer,
    Stream<void>? resync,
    bool enabled = true,
    CallIncomingBridge bridge = const NoCallIncomingBridge(),
    DateTime Function()? clock,
  }) : _api = api,
       _audio = audio,
       _joinSignal = joinSignal,
       _ringer = ringer,
       _bridge = bridge,
       _clock = clock ?? DateTime.now,
       super(const CallView()) {
    // Cờ `chat_call` tắt / chưa đăng nhập: không nghe, không gọi mạng.
    if (!enabled) return;
    _remoteSub = remote.listen((call) => dispatch(CallRemote(call)));
    _resyncSub = resync?.listen((_) => unawaited(restore()));
    unawaited(restore());
  }

  static const heartbeatEvery = Duration(seconds: 10);
  static const reconnectLimit = Duration(seconds: 15);

  /// "Đang kết nối" lâu nhất: báo hiệu thất lạc thì WebRTC không bao giờ
  /// thông — không để đồng hồ chạy mãi trong im lặng.
  static const connectLimit = Duration(seconds: 30);
  static const endedClose = Duration(seconds: 2);

  final ChatCallApi _api;
  final CallAudio _audio;
  final CallSignalJoin _joinSignal;
  final CallRinger _ringer;
  final CallIncomingBridge _bridge;
  final DateTime Function() _clock;
  final String meId;
  final String deviceId;

  StreamSubscription<ChatCall>? _remoteSub;
  StreamSubscription<void>? _resyncSub;
  CallMic? _mic;
  RtcSession? _session;
  CallSignal? _signal;
  String? _mediaFor;

  /// Whisper tới trước khi phiên dựng xong (đang lấy ICE / mở micro): giữ
  /// lại rồi phát cho phiên — ICE của bên kia chỉ gửi một lần.
  final _early = <(String, Map<String, dynamic>)>[];
  String? _mineCallId;
  Timer? _heartbeat;
  Timer? _reconnectTimer;
  Timer? _connectTimer;
  Timer? _closeTimer;
  bool _disposed = false;

  CallState get call => state.state;

  // ---------- hành động người dùng ----------

  /// Khôi phục cuộc đang dở (`GET /chat/calls/active`): mở app, về tiền
  /// cảnh, socket nối lại.
  Future<void> restore() async {
    try {
      await checkActive();
    } on Object {
      // Gợi ý: lỗi mạng thì lượt sau (về tiền cảnh / nối lại) thử lại.
    }
  }

  /// Như [restore] nhưng trả cuộc máy chủ đang giữ (null = không có) và NÉM
  /// khi lỗi mạng — màn hệ thống cần phân biệt "cuộc đã hết" với "chưa hỏi
  /// được" (lỗi mạng thì để chuông hệ thống tự hết giờ, không tắt oan).
  Future<ChatCall?> checkActive() async {
    final active = await _api.active();
    if (active != null && !_disposed) dispatch(CallRestore(active));
    return active;
  }

  // ---------- màn hệ thống (gọi thoại Đợt 3) ----------

  bool _incomingFor(String callId) {
    final s = call;
    return s.call?.id == callId &&
        (s.phase == CallPhase.incoming ||
            (s.phase == CallPhase.micBlocked && s.micFor == MicFor.accept));
  }

  /// Bấm Nhận ở màn hệ thống (CallKit / Android). Chưa biết cuộc (app vừa mở
  /// từ trạng thái tắt, socket chưa nối) → hỏi `/active` trước. Trả `false`
  /// khi không còn gì để nhận (đã huỷ / hết giờ) → màn hệ thống phải đóng.
  /// 409 `answered_elsewhere` đi đường [accept] cũ: kết thúc "Đang nói ở máy
  /// khác".
  Future<bool> acceptFromSystem(String callId) async {
    _log(
      'Nhận từ màn hệ thống $callId: device=$deviceId '
      'pha=${call.phase.name} cuộc=${call.call?.id}',
    );
    if (call.call?.id != callId) {
      try {
        await checkActive();
      } on Object {
        return false;
      }
    }
    if (_incomingFor(callId)) {
      await accept();
      return true;
    }
    // Đã nhận ở chính máy này (mở lại app giữa cuộc) → đang dựng lại âm thanh.
    return call.call?.id == callId && callNeedsMedia(call.phase);
  }

  /// Bấm Từ chối ở màn hệ thống.
  void rejectFromSystem(String callId) {
    if (_incomingFor(callId)) {
      hangup();
    } else {
      unawaited(_quiet(_api.reject(callId)));
    }
  }

  /// Bấm kết thúc ở màn hệ thống (cuộc đang nói).
  void hangupFromSystem(String callId) {
    if (call.call?.id == callId) hangup();
  }

  /// Tắt / bật tiếng từ màn hệ thống.
  void setMutedFromSystem(String callId, bool muted) {
    if (call.call?.id == callId && state.muted != muted) toggleMute();
  }

  /// Màn hệ thống đổ chuông [callId] → tắt "ting" trong app (socket đưa
  /// cuộc tới trước push).
  void silenceRingerFor(String callId) {
    if (_incomingFor(callId)) _ringer.stop();
  }

  /// Gọi người kia trong phòng 1-1. Xin micro TRƯỚC khi gọi (bị chặn → không
  /// làm phiền người kia).
  Future<void> dial(String roomId, ChatCallParty? peer) async {
    if (callBusy(call)) return;
    dispatch(CallDial(roomId, peer));
    if (!await _ensureMic()) {
      if (call.phase == CallPhase.dialing) dispatch(const CallMicDenied());
      return;
    }
    if (call.phase != CallPhase.dialing || call.roomId != roomId) {
      unawaited(_releaseMic()); // huỷ trong lúc xin micro
      return;
    }
    try {
      final created = await _api.start(roomId, deviceId);
      _mineCallId = created.id;
      if (call.phase == CallPhase.dialing || call.phase == CallPhase.ringing) {
        dispatch(CallDialOk(created));
      } else if (call.call?.id != created.id) {
        // Đã bấm huỷ khi POST đang bay: huỷ / kết thúc cuộc vừa tạo.
        if (created.status == ChatCallStatus.ringing) {
          unawaited(_quiet(_api.cancel(created.id)));
        } else if (created.status == ChatCallStatus.active) {
          unawaited(_quiet(_api.end(created.id)));
        }
      }
    } on Object catch (e) {
      dispatch(CallFail(chatCallErrorOf(e)));
    }
  }

  Future<void> accept() async {
    final s = call;
    final c = s.call;
    final incoming =
        s.phase == CallPhase.incoming ||
        (s.phase == CallPhase.micBlocked && s.micFor == MicFor.accept);
    if (c == null || !incoming) return;
    _ringer.stop();
    if (!await _ensureMic()) {
      dispatch(const CallMicDenied());
      return;
    }
    if (call.call?.id != c.id) return;
    _mineCallId = c.id;
    dispatch(const CallAccept());
    _log('gửi accept ${c.id} device=$deviceId');
    try {
      final next = await _api.accept(c.id, deviceId);
      _log(
        'accept ${c.id} -> ${next.status} '
        'accepted_device=${next.acceptedDeviceId}',
      );
      dispatch(CallRemote(next));
    } on Object catch (e) {
      _log('accept ${c.id} lỗi: ${chatCallErrorOf(e).name}');
      dispatch(CallFail(chatCallErrorOf(e)));
    }
  }

  /// Kết thúc / huỷ / từ chối tuỳ pha.
  void hangup() {
    final s = call;
    final id = s.call?.id;
    if (id != null) {
      if (s.phase == CallPhase.dialing || s.phase == CallPhase.ringing) {
        unawaited(_quiet(_api.cancel(id)));
      } else if (s.phase == CallPhase.incoming ||
          (s.phase == CallPhase.micBlocked && s.micFor == MicFor.accept)) {
        unawaited(_quiet(_api.reject(id)));
      } else if (callNeedsMedia(s.phase)) {
        _log('end $id (hangup, pha=${s.phase.name})');
        unawaited(_quiet(_api.end(id)));
      }
    }
    dispatch(const CallHangup());
  }

  /// "Thử lại" sau khi bật quyền micro trong Cài đặt.
  void retryMic() {
    final s = call;
    if (s.phase != CallPhase.micBlocked) return;
    if (s.micFor == MicFor.accept) {
      unawaited(accept());
      return;
    }
    final roomId = s.roomId;
    final peer = s.peer;
    state = state.copyWith(state: CallState.idle);
    if (roomId != null) unawaited(dial(roomId, peer));
  }

  /// "Để sau" của tấm micro, hoặc đóng màn kết thúc sớm.
  void dismiss() {
    if (call.phase == CallPhase.micBlocked) {
      hangup();
    } else {
      dispatch(const CallClose());
    }
  }

  Future<void> openSettings() => _audio.openSettings().catchError((_) {});

  void toggleMute() {
    final muted = !state.muted;
    _session?.setMuted(muted);
    _mic?.setEnabled(!muted);
    state = state.copyWith(muted: muted);
  }

  void toggleSpeaker() {
    final on = !state.speaker;
    unawaited(_audio.setSpeaker(on).catchError((_) {}));
    state = state.copyWith(speaker: on);
  }

  void minimize() {
    if (call.phase == CallPhase.idle || call.phase == CallPhase.incoming) {
      return;
    }
    state = state.copyWith(minimized: true);
  }

  void expand() => state = state.copyWith(minimized: false);

  // ---------- nội bộ ----------

  CallCtx _ctx() => CallCtx(
    meId: meId,
    deviceId: deviceId,
    now: _clock(),
    mineCallId: _mineCallId,
  );

  void dispatch(CallEvent e) {
    if (_disposed) return;
    final prev = call;
    final next = reduceCall(prev, e, _ctx());
    if (identical(next, prev)) return;
    var view = state.copyWith(state: next);
    // Cuộc mới / cuộc đến luôn mở to; hết cuộc thì về mặc định.
    if (next.phase == CallPhase.incoming || next.phase == CallPhase.idle) {
      view = view.copyWith(minimized: false);
    }
    if (next.phase == CallPhase.idle || next.phase == CallPhase.elsewhere) {
      view = view.copyWith(muted: false, speaker: false);
    }
    state = view;
    _effects(prev, next, e);
  }

  void _effects(CallState prev, CallState next, CallEvent e) {
    final wasIncoming = prev.phase == CallPhase.incoming;
    final isIncoming = next.phase == CallPhase.incoming;

    // Cuộc đến: báo máy chủ "đã đổ chuông", chuông + rung.
    if (isIncoming &&
        (!wasIncoming || prev.call?.id != next.call?.id) &&
        next.call != null) {
      final c = next.call!;
      unawaited(_quiet(_api.ringing(c.id, deviceId)));
      // Màn hệ thống đang đổ chuông cuộc này: chuông của nó là đủ.
      if (!_bridge.shownInApp(c)) _ringer.start(CallRing.incoming);
    }
    if (wasIncoming && !isIncoming) {
      _ringer.stop();
      final left = prev.call;
      if (left != null && next.phase != CallPhase.ended) {
        _bridge.dismiss(left.id);
      }
    }
    if (next.phase == CallPhase.active &&
        prev.phase != CallPhase.active &&
        prev.phase != CallPhase.reconnecting &&
        next.call != null) {
      _bridge.connected(next.call!.id);
    }

    // Chuông chờ phía người gọi khi máy bên kia đã đổ chuông.
    if (next.phase == CallPhase.ringing && prev.phase != CallPhase.ringing) {
      _ringer.start(CallRing.outgoing);
    }
    if (prev.phase == CallPhase.ringing && next.phase != CallPhase.ringing) {
      _ringer.stop();
    }

    // Đường âm thanh.
    final c = next.call;
    if (callNeedsMedia(next.phase) && c != null && _mediaFor != c.id) {
      unawaited(_startMedia(next));
    }
    if (callNeedsMedia(next.phase) && !callNeedsMedia(prev.phase)) {
      _startHeartbeat();
    }
    if (!callNeedsMedia(next.phase) &&
        (callNeedsMedia(prev.phase) || _mediaFor != null)) {
      _teardownMedia();
    }

    // Mất kết nối: người gọi khởi động lại ICE; quá 15 s thì kết thúc.
    if (next.phase == CallPhase.reconnecting &&
        prev.phase != CallPhase.reconnecting) {
      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(
        reconnectLimit,
        () => dispatch(const CallNetworkTimeout()),
      );
      if (next.role == CallRole.caller && _session != null) {
        unawaited(_session!.restart().catchError((_) {}));
      }
    }
    if (prev.phase == CallPhase.reconnecting &&
        next.phase != CallPhase.reconnecting) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
    }
    if (next.phase == CallPhase.connecting &&
        prev.phase != CallPhase.connecting) {
      _connectTimer?.cancel();
      _connectTimer = Timer(
        connectLimit,
        () => dispatch(const CallNetworkTimeout()),
      );
    }
    if (prev.phase == CallPhase.connecting &&
        next.phase != CallPhase.connecting) {
      _connectTimer?.cancel();
      _connectTimer = null;
    }
    if (e is CallNetworkTimeout && c != null) {
      _log(
        'end ${c.id} (network: ${prev.phase == CallPhase.connecting ? 'kết nối quá ${connectLimit.inSeconds} s' : 'kết nối lại quá ${reconnectLimit.inSeconds} s'})',
      );
      unawaited(_quiet(_api.end(c.id, reason: 'network')));
    }

    // Kết thúc: dọn và tự đóng sau 2 s.
    if (next.phase == CallPhase.ended && prev.phase != CallPhase.ended) {
      unawaited(_releaseMic());
      _ringer.stop();
      if (c != null) _bridge.ended(c.id);
      if (c != null && _mineCallId == c.id) _mineCallId = null;
      _closeTimer?.cancel();
      _closeTimer = Timer(endedClose, () => dispatch(const CallClose()));
    }
    if (next.phase == CallPhase.idle || next.phase == CallPhase.elsewhere) {
      if (prev.phase == CallPhase.dialing ||
          prev.phase == CallPhase.micBlocked) {
        unawaited(_releaseMic());
      }
    }
  }

  Future<bool> _ensureMic() async {
    if (_mic != null) return true;
    try {
      if (!await _audio.requestMicPermission()) return false;
      _mic = await _audio.openMic();
      return true;
    } on Object {
      return false;
    }
  }

  Future<void> _releaseMic() async {
    final m = _mic;
    _mic = null;
    await m?.dispose().catchError((_) {});
  }

  Future<void> _startMedia(CallState s) async {
    final c = s.call!;
    _mediaFor = c.id;
    final caller = (s.role ?? CallRole.caller) == CallRole.caller;
    _log(
      'bắt đầu âm thanh ${c.id}: vai=${caller ? 'caller' : 'callee'} '
      'device=$deviceId pha=${s.phase.name}',
    );
    _early.clear();
    _signal = _joinSignal(c.id, (name, data) {
      final session = _session;
      if (session == null) {
        if (_mediaFor == c.id) _early.add((name, data));
        return;
      }
      unawaited(session.handle(name, data).catchError((_) {}));
    });
    final results = await Future.wait<Object?>([
      _api.ice().catchError((_) => fallbackIceServers),
      _ensureMic(),
    ]);
    if (_mediaFor != c.id || !callNeedsMedia(call.phase)) return;
    final ice = results[0] as List<ChatIceServer>;
    final mic = _mic;
    if (results[1] != true || mic == null) {
      _log('end ${c.id} (failed: không mở được micro)');
      unawaited(_quiet(_api.end(c.id, reason: 'failed')));
      dispatch(const CallFail(ChatCallError.failed));
      return;
    }
    // Nhận từ CallKit: iOS trao phiên âm thanh qua CallKit (AppDelegate bật
    // chế độ tay cho WebRTC). setSpeaker(false) của flutter_webrtc tự gọi
    // setActive(YES) — giành phiên với CallKit → câm. Bỏ lượt đặt loa đầu;
    // người dùng bấm Loa sau đó vẫn đổi được.
    final systemAudio = _bridge.systemOwnsAudio(c.id);
    _log('đặt loa lúc vào cuộc: ${systemAudio ? 'bỏ (CallKit giữ)' : 'có'}');
    if (!systemAudio) {
      unawaited(_audio.setSpeaker(state.speaker).catchError((_) {}));
    }
    final session = RtcSession(
      caller: caller,
      deviceId: deviceId,
      iceServers: ice.isEmpty ? fallbackIceServers : ice,
      mic: mic,
      audio: _audio,
      peerDevice: caller ? c.acceptedDeviceId : null,
      send: (name, data) => _signal?.send(name, data),
      onState: (st) => dispatch(
        CallRtc(switch (st) {
          PeerLinkState.connected => RtcLink.connected,
          PeerLinkState.disconnected => RtcLink.disconnected,
          PeerLinkState.failed => RtcLink.failed,
        }),
      ),
    );
    _session = session;
    session.setMuted(state.muted);
    final early = List.of(_early);
    _early.clear();
    for (final (name, data) in early) {
      await session.handle(name, data).catchError((_) {});
    }
    if (caller) {
      // Vào lại sau khi mở lại app (`reconnecting`) → offer khởi động lại.
      await session
          .offer(iceRestart: call.phase == CallPhase.reconnecting)
          .catchError((_) {});
    }
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(heartbeatEvery, (_) {
      final id = call.call?.id;
      if (id != null && callNeedsMedia(call.phase)) {
        unawaited(_quiet(_api.heartbeat(id, deviceId)));
      }
    });
  }

  void _teardownMedia() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _connectTimer?.cancel();
    _connectTimer = null;
    _session?.close();
    _session = null;
    _signal?.leave();
    _signal = null;
    _mediaFor = null;
    _early.clear();
    unawaited(_releaseMic());
  }

  /// Log chẩn đoán gọi thoại (Xcode / logcat). Không in token, không in SDP.
  static void _log(String message) => debugPrint('[call] $message');

  static Future<void> _quiet(Future<Object?> f) async {
    try {
      await f;
    } on Object {
      // Máy chủ là trọng tài: lệnh hỏng thì sự kiện / nhịp 30 s tự đóng.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_remoteSub?.cancel());
    unawaited(_resyncSub?.cancel());
    final s = call;
    final id = s.call?.id;
    // Đăng xuất / đổi công ty giữa cuộc: kết thúc cho gọn (không treo người kia).
    if (id != null) {
      if (callNeedsMedia(s.phase)) {
        _log('end $id (hangup: controller bị huỷ — đăng xuất / đổi công ty)');
        unawaited(_quiet(_api.end(id)));
      } else if ((s.phase == CallPhase.dialing ||
              s.phase == CallPhase.ringing) &&
          s.role == CallRole.caller) {
        unawaited(_quiet(_api.cancel(id)));
      }
    }
    if (id != null) _bridge.ended(id);
    _teardownMedia();
    _ringer.stop();
    _closeTimer?.cancel();
    super.dispose();
  }
}
