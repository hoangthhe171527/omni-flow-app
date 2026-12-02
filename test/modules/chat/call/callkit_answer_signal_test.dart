import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:omni_app/modules/chat/application/call/call_controller.dart';
import 'package:omni_app/modules/chat/application/call/system_call_coordinator.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/domain/call_machine.dart';
import 'package:omni_app/modules/chat/domain/call_ports.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'call_fakes.dart';

/// Lỗi prod 02/12: iPhone khoá màn, app ở nền đã lâu → socket Reverb TẠM NGẮT
/// (`pause()` của vỏ app sau 60 s ở nền — hẹn giờ này cũng bắn ngay khi push
/// VoIP đánh thức app vừa bị iOS treo). Bấm Nhận trên CallKit: `accept` tới
/// máy chủ (REST), nhưng app vẫn ở nền (không `resumed`) nên không ai nối lại
/// socket → kênh `private-chat.call.{id}` không ký được → offer của web không
/// tới, answer không đi; web đứng "Đang kết nối…" (ICE `new`).
///
/// Bài này dùng [RealtimeClient] + [ChatRealtimeHub] THẬT (socket giả), cùng
/// controller + bộ điều phối CallKit thật.
void main() {
  const config = RealtimeConfig(
    key: 'k',
    host: 'ws.test',
    port: 443,
    useTls: true,
  );

  late List<_FakeSocket> sockets;
  late RealtimeClient client;
  late ChatRealtimeHub hub;
  late FakeCallApi api;
  late FakeSystemCallUi ui;
  late SystemCallCoordinator co;
  late ChatCallController controller;

  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> handshake(_FakeSocket s) async {
    s.emit({
      'event': 'pusher:connection_established',
      'data': jsonEncode({'socket_id': '1.${sockets.length}'}),
    });
    await settle();
  }

  void subscribed(_FakeSocket s, String channel) => s.emit({
    'event': 'pusher_internal:subscription_succeeded',
    'channel': channel,
    'data': '{}',
  });

  Future<void> setUpApp({bool paused = true}) async {
    sockets = [];
    client = RealtimeClient(
      config: config,
      socketFactory: (_) {
        final s = _FakeSocket();
        sockets.add(s);
        return s;
      },
      authorizer: (channel, socketId) async => 'k:sig-$channel',
      enableWatchdog: false,
    );
    hub = ChatRealtimeHub(
      client: client,
      userId: meId,
      isForeground: () => false,
    );
    await settle();
    await handshake(sockets.single);
    expect(client.isConnected, isTrue);

    // Ở nền > 60 s: vỏ app tạm ngắt socket (chưa có cuộc gọi nào).
    if (paused) {
      await client.pause();
      expect(client.isPaused, isTrue);
    }

    api = FakeCallApi();
    ui = FakeSystemCallUi();
    co = SystemCallCoordinator(
      ui: ui,
      controller: () => controller,
      inForeground: () => false,
    );
    controller = ChatCallController(
      api: api,
      audio: FakeAudio(),
      meId: meId,
      deviceId: myDevice,
      remote: hub.calls,
      resync: hub.reconnects,
      joinSignal: hub.joinCall,
      ringer: FakeRinger(),
      bridge: co,
    );
    co.start();
    await settle();
  }

  Future<void> tearDownApp() async {
    if (controller.mounted) controller.dispose();
    co.dispose();
    hub.dispose();
    await client.disconnect();
  }

  test('Nhận trên CallKit khi socket đang tạm ngắt (app ở nền) → nối '
      'lại socket, ký kênh cuộc gọi, nhận offer và GỬI answer', () async {
    await setUpApp();
    api.activeCall = callOf(caller: peerId, callee: meId, rang: true);
    api.log.clear();

    ui.emit(const SystemCallAccepted('c1'));
    await settle();

    expect(api.log, contains('accept:c1:$myDevice'));
    expect(controller.call.phase, CallPhase.connecting);
    expect(controller.call.role, CallRole.callee);

    // Báo hiệu cần socket: phải mở kết nối mới dù app vẫn ở nền.
    expect(
      sockets,
      hasLength(2),
      reason: 'socket tạm ngắt không được nối lại → kênh cuộc gọi chết',
    );
    final live = sockets.last;
    await handshake(live);
    final subs = live.sent.where((f) => f.contains('pusher:subscribe'));
    expect(subs.join(), contains('private-chat.call.c1'));
    subscribed(live, 'private-chat.call.c1');
    await settle();

    // Web gửi offer (whisper) — app phải trả answer trên cùng kênh.
    live.emit({
      'event': 'client-offer',
      'channel': 'private-chat.call.c1',
      'data': jsonEncode({'sdp': 'sdp-web', 'from_device': 'web-admin'}),
    });
    await settle();
    await Future<void>.delayed(const Duration(milliseconds: 300));

    final answers = live.sent
        .map((f) => jsonDecode(f) as Map<String, dynamic>)
        .where((f) => f['event'] == 'client-answer')
        .toList();
    expect(answers, hasLength(1));
    expect(answers.single['channel'], 'private-chat.call.c1');
    expect(api.log.where((l) => l.startsWith('end:')), isEmpty);

    await tearDownApp();
  });

  test('socket báo connected nhưng CHẾT LẶNG (iOS treo app < 60 s): kênh '
      'cuộc gọi không được ký trong 3 s → ép nối lại socket mới, ký lại, nhận '
      'offer và gửi answer', () async {
    await setUpApp(paused: false);
    final dead = sockets.single;
    api.activeCall = callOf(caller: peerId, callee: meId, rang: true);

    ui.emit(const SystemCallAccepted('c1'));
    await settle();
    expect(controller.call.phase, CallPhase.connecting);
    // Socket cũ nhận lệnh ký kênh nhưng không bao giờ trả lời.
    expect(
      dead.sent.where((f) => f.contains('pusher:subscribe')).join(),
      contains('private-chat.call.c1'),
    );
    expect(sockets, hasLength(1));

    await Future<void>.delayed(const Duration(milliseconds: 3300));
    await settle();
    expect(sockets, hasLength(2), reason: 'quá 3 s chưa ký → nối lại');
    expect(dead.closed, isTrue);

    final live = sockets.last;
    await handshake(live);
    expect(
      live.sent.where((f) => f.contains('pusher:subscribe')).join(),
      contains('private-chat.call.c1'),
    );
    subscribed(live, 'private-chat.call.c1');
    await settle();
    live.emit({
      'event': 'client-offer',
      'channel': 'private-chat.call.c1',
      'data': jsonEncode({'sdp': 'sdp-web', 'from_device': 'web-admin'}),
    });
    await settle();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(live.sent.where((f) => f.contains('"client-answer"')), hasLength(1));

    // Đã ký: không nối lại thêm.
    await Future<void>.delayed(const Duration(milliseconds: 3300));
    expect(sockets, hasLength(2));
    await tearDownApp();
  });

  test('cuộc đến qua socket khi đang tạm ngắt: kênh báo hiệu vẫn nối '
      'lại khi bắt đầu đường âm thanh', () async {
    await setUpApp();
    // Không qua CallKit: cuộc được khôi phục (`/active` active, máy nhận =
    // mình) — vd mở lại app giữa cuộc mà socket còn tạm ngắt.
    api.activeCall = callOf(
      status: 'active',
      caller: peerId,
      callee: meId,
      accepted: myDevice,
    );
    await controller.restore();
    await settle();
    expect(controller.call.phase, CallPhase.reconnecting);
    expect(sockets, hasLength(2));
    await tearDownApp();
  });
}

class _FakeSocket implements WebSocketChannel {
  final _incoming = StreamController<dynamic>.broadcast();
  late final _sink = _FakeSink(_incoming);

  List<String> get sent => _sink.sent;
  bool get closed => _sink.closed;

  void emit(Map<String, dynamic> frame) {
    if (!_incoming.isClosed) _incoming.add(jsonEncode(frame));
  }

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSink implements WebSocketSink {
  _FakeSink(this._incoming);

  final StreamController<dynamic> _incoming;
  final List<String> sent = [];
  bool closed = false;

  @override
  void add(dynamic data) => sent.add(data as String);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    closed = true;
    if (!_incoming.isClosed) await _incoming.close();
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
