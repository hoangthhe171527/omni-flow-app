import 'dart:async';

import 'package:dio/dio.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/chat/data/chat_call_api.dart';
import 'package:omni_app/modules/chat/domain/call_ports.dart';
import 'package:omni_app/modules/chat/domain/chat_call.dart';

const meId = 'u-me';
const peerId = 'u-lan';
const myDevice = 'app-me-1';

Map<String, dynamic> callJson({
  String id = 'c1',
  String status = 'ringing',
  String caller = meId,
  String callee = peerId,
  String? ringingAt,
  String? answeredAt,
  String? accepted,
  String? callerDevice,
  int duration = 0,
  String? reason,
}) => {
  'id': id,
  'room_id': 'r1',
  'caller_id': caller,
  'callee_id': callee,
  'caller': {'id': caller, 'name': caller == meId ? 'Tôi' : 'Trần Thị Lan'},
  'callee': {'id': callee, 'name': callee == meId ? 'Tôi' : 'Trần Thị Lan'},
  'status': status,
  'ringing_at': ringingAt,
  'answered_at': answeredAt,
  'ended_at': null,
  'duration_s': duration,
  'end_reason': reason,
  'accepted_device_id': accepted,
  'caller_device_id': callerDevice,
  'created_at': '2026-12-02T03:00:00Z',
};

ChatCall callOf({
  String id = 'c1',
  String status = 'ringing',
  String caller = meId,
  String callee = peerId,
  bool rang = false,
  String? accepted,
  String? callerDevice,
  int duration = 0,
  String? reason,
}) => ChatCall.tryParse(
  callJson(
    id: id,
    status: status,
    caller: caller,
    callee: callee,
    ringingAt: rang ? '2026-12-02T03:00:01Z' : null,
    answeredAt: status == 'active' ? '2026-12-02T03:00:05Z' : null,
    accepted: accepted,
    callerDevice: callerDevice,
    duration: duration,
    reason: reason,
  ),
)!;

/// API gọi thoại giả: ghi lại mọi lượt, trả theo cấu hình.
class FakeCallApi extends ChatCallApi {
  FakeCallApi() : super(ApiClient(Dio()));

  final log = <String>[];
  ChatCall? activeCall;
  Object? activeError;
  Object? startError;
  Object? acceptError;
  ChatCall Function(String roomId)? onStart;
  ChatCall Function(String id)? onAccept;
  Completer<void>? startGate;

  @override
  Future<List<ChatIceServer>> ice() async {
    log.add('ice');
    return fallbackIceServers;
  }

  @override
  Future<ChatCall?> active() async {
    log.add('active');
    final err = activeError;
    if (err != null) throw err;
    return activeCall;
  }

  @override
  Future<ChatCall> start(String roomId, String deviceId) async {
    log.add('start:$roomId:$deviceId');
    final gate = startGate;
    if (gate != null) await gate.future;
    final err = startError;
    if (err != null) throw err;
    return onStart?.call(roomId) ?? callOf();
  }

  @override
  Future<ChatCall> ringing(String id, String deviceId) async {
    log.add('ringing:$id');
    return callOf(id: id, caller: peerId, callee: meId, rang: true);
  }

  @override
  Future<ChatCall> accept(String id, String deviceId) async {
    log.add('accept:$id:$deviceId');
    final err = acceptError;
    if (err != null) throw err;
    return onAccept?.call(id) ??
        callOf(
          id: id,
          status: 'active',
          caller: peerId,
          callee: meId,
          accepted: deviceId,
        );
  }

  @override
  Future<ChatCall> reject(String id) async {
    log.add('reject:$id');
    return callOf(id: id, status: 'rejected', caller: peerId, callee: meId);
  }

  @override
  Future<ChatCall> cancel(String id) async {
    log.add('cancel:$id');
    return callOf(id: id, status: 'cancelled');
  }

  @override
  Future<ChatCall> end(String id, {String reason = 'hangup'}) async {
    log.add('end:$id:$reason');
    return callOf(id: id, status: 'ended', reason: reason);
  }

  @override
  Future<void> heartbeat(String id, String deviceId) async {
    log.add('heartbeat:$id');
  }
}

RequestRejectedException conflict(String code) =>
    RequestRejectedException('409', code: '409', reason: code);

class FakeMic implements CallMic {
  bool enabled = true;
  bool disposed = false;

  @override
  void setEnabled(bool enabled) => this.enabled = enabled;

  @override
  Future<void> dispose() async => disposed = true;
}

class FakePeer implements CallPeer {
  void Function(Map<String, dynamic>)? ice;
  void Function(PeerLinkState)? link;
  final calls = <String>[];
  bool _remote = false;
  bool failNextRemote = false;
  int offers = 0;

  @override
  set onIceCandidate(void Function(Map<String, dynamic>)? cb) => ice = cb;

  @override
  set onLinkState(void Function(PeerLinkState)? cb) => link = cb;

  @override
  Future<void> addMic(CallMic mic) async => calls.add('addMic');

  @override
  Future<String> createOffer({bool iceRestart = false}) async {
    offers++;
    calls.add(iceRestart ? 'offer:restart' : 'offer');
    return 'sdp-offer-$offers';
  }

  @override
  Future<String> createAnswer() async {
    calls.add('answer');
    return 'sdp-answer';
  }

  @override
  Future<void> setRemote(String type, String sdp) async {
    if (failNextRemote) {
      failNextRemote = false;
      throw StateError('dtls');
    }
    calls.add('remote:$type:$sdp');
    _remote = true;
  }

  @override
  bool get hasRemote => _remote;

  @override
  Future<void> addIceCandidate(Map<String, dynamic> c) async =>
      calls.add('ice:${c['candidate']}');

  @override
  Future<void> close() async => calls.add('close');
}

class FakeAudio implements CallAudio {
  bool micAllowed = true;
  int permissionAsks = 0;
  int settingsOpened = 0;
  final speaker = <bool>[];
  final peers = <FakePeer>[];
  final mics = <FakeMic>[];

  FakePeer get peer => peers.last;

  @override
  Future<bool> requestMicPermission() async {
    permissionAsks++;
    return micAllowed;
  }

  @override
  Future<CallMic> openMic() async {
    final m = FakeMic();
    mics.add(m);
    return m;
  }

  @override
  CallPeer createPeer(List<ChatIceServer> iceServers) {
    final p = FakePeer();
    peers.add(p);
    return p;
  }

  @override
  Future<void> setSpeaker(bool on) async => speaker.add(on);

  @override
  Future<void> openSettings() async => settingsOpened++;
}

/// Kênh báo hiệu giả: ghi whisper đi, cho bài kiểm bơm whisper tới.
class FakeSignalHub {
  final sent = <(String, Map<String, dynamic>)>[];
  final joined = <String>[];
  final left = <String>[];
  void Function(String, Map<String, dynamic>)? _deliver;

  CallSignal join(
    String callId,
    void Function(String, Map<String, dynamic>) onSignal,
  ) {
    joined.add(callId);
    _deliver = onSignal;
    return _FakeSignal(this, callId);
  }

  void deliver(String name, Map<String, dynamic> data) =>
      _deliver?.call(name, data);

  List<String> get names => [for (final (n, _) in sent) n];
}

class _FakeSignal implements CallSignal {
  _FakeSignal(this.hub, this.id);

  final FakeSignalHub hub;
  final String id;

  @override
  void send(String name, Map<String, dynamic> data) =>
      hub.sent.add((name, data));

  @override
  void leave() => hub.left.add(id);
}

class FakeRinger implements CallRinger {
  final log = <String>[];

  @override
  void start(CallRing kind) => log.add('start:${kind.name}');

  @override
  void stop() => log.add('stop');
}

/// Màn gọi hệ thống giả (CallKit / Android) — gọi thoại Đợt 3.
class FakeSystemCallUi implements SystemCallUi {
  final _events = StreamController<SystemCallEvent>.broadcast();
  final shown = <SystemIncomingCall>[];
  final ended = <String>[];
  final connectedIds = <String>[];
  List<SystemActiveCall> active = const [];

  void emit(SystemCallEvent e) => _events.add(e);

  @override
  Stream<SystemCallEvent> get events => _events.stream;

  @override
  Future<void> showIncoming(SystemIncomingCall call) async => shown.add(call);

  @override
  Future<void> end(String callId) async => ended.add(callId);

  @override
  Future<void> connected(String callId) async => connectedIds.add(callId);

  @override
  Future<List<SystemActiveCall>> activeCalls() async => active;

  @override
  Future<String?> voipToken() async => null;
}

/// Màn khoá Android giả: ghi lần bật / tắt.
class FakeCallLockScreen implements CallLockScreen {
  final log = <bool>[];

  @override
  Future<void> showOverLock(bool on) async => log.add(on);
}
