import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/realtime/pusher_protocol.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Kênh presence `presence-tenant.{id}.chat` (tuong-tac-api §8.1): ký kèm
/// `channel_data`, nhận `here` / `joining` / `leaving` từ frame nội bộ của
/// Pusher, và bị từ chối (403) thì KHÔNG làm hỏng trạng thái kết nối.
void main() {
  const config = RealtimeConfig(
    key: 'k',
    host: 'ws.test',
    port: 443,
    useTls: true,
  );
  const channel = 'presence-tenant.t1.chat';
  const data = '{"user_id":"u-me","user_info":{"id":"u-me","name":"Tôi"}}';

  late _FakeSocket socket;

  Future<void> settle() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  RealtimeClient make({bool refuse = false}) {
    socket = _FakeSocket();
    final c = RealtimeClient(
      config: config,
      socketFactory: (_) => socket,
      enableWatchdog: false,
      authorizer: (ch, sid) async => 'k:sig-$ch',
      presenceAuthorizer: (ch, sid) async {
        if (refuse) throw StateError('403');
        return (auth: 'k:psig', channelData: data);
      },
    );
    addTearDown(c.disconnect);
    return c;
  }

  Future<void> handshake() async {
    socket.emit({
      'event': 'pusher:connection_established',
      'data': jsonEncode({'socket_id': '1.1'}),
    });
    await settle();
  }

  test('ký kèm channel_data nguyên văn', () async {
    final c = make();
    c.subscribe(channel, (_) {});
    await settle();
    await handshake();
    final sub = socket.sent
        .map((s) => jsonDecode(s) as Map<String, dynamic>)
        .firstWhere((f) => f['event'] == 'pusher:subscribe');
    expect(sub['data']['channel'], channel);
    expect(sub['data']['auth'], 'k:psig');
    expect(sub['data']['channel_data'], data);
  });

  test('here / joining / leaving tới người nghe', () async {
    final c = make();
    final got = <RealtimeEvent>[];
    c.subscribe(channel, got.add);
    await settle();
    await handshake();
    socket.emit({
      'event': PusherProtocol.subscriptionSucceeded,
      'channel': channel,
      'data': jsonEncode({
        'presence': {
          'ids': ['u-lan'],
          'hash': {
            'u-lan': {'id': 'u-lan', 'name': 'Lan'},
          },
          'count': 1,
        },
      }),
    });
    socket.emit({
      'event': PusherProtocol.memberAdded,
      'channel': channel,
      'data': jsonEncode({
        'user_id': 'u-hung',
        'user_info': {'name': 'Hùng'},
      }),
    });
    socket.emit({
      'event': PusherProtocol.memberRemoved,
      'channel': channel,
      'data': jsonEncode({'user_id': 'u-lan'}),
    });
    await settle();
    expect(got.map((e) => e.event), [
      PusherProtocol.subscriptionSucceeded,
      PusherProtocol.memberAdded,
      PusherProtocol.memberRemoved,
    ]);
    expect(got.first.data['presence']['hash']['u-lan']['name'], 'Lan');
    expect(c.subscribedChannels, contains(channel));
  });

  test('kênh private vẫn không nhận frame nội bộ', () async {
    final c = make();
    final got = <RealtimeEvent>[];
    c.subscribePrivate('user.u-me', got.add);
    await settle();
    await handshake();
    socket.emit({
      'event': PusherProtocol.subscriptionSucceeded,
      'channel': 'private-user.u-me',
      'data': '{}',
    });
    socket.emit({
      'event': PusherProtocol.memberAdded,
      'channel': 'private-user.u-me',
      'data': '{}',
    });
    await settle();
    expect(got, isEmpty);
  });

  test('bị từ chối: báo subscription_error, kết nối vẫn connected', () async {
    final c = make(refuse: true);
    final got = <String>[];
    c.subscribe(channel, (e) => got.add(e.event));
    await settle();
    await handshake();
    expect(got, [PusherProtocol.subscriptionError]);
    expect(c.status.value, RealtimeStatus.connected);
    expect(socket.sent.where((s) => s.contains('pusher:subscribe')), isEmpty);
  });
}

class _FakeSocket implements WebSocketChannel {
  final _incoming = StreamController<dynamic>.broadcast();
  final _sink = _FakeSink();

  List<String> get sent => _sink.sent;

  void emit(Map<String, dynamic> frame) => _incoming.add(jsonEncode(frame));

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSink implements WebSocketSink {
  final List<String> sent = [];

  @override
  void add(dynamic data) => sent.add(data as String);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
