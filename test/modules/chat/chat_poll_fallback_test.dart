import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:omni_app/modules/chat/application/chat_providers.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/application/chat_rooms_controller.dart';
import 'package:omni_app/modules/chat/application/chat_thread_controller.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'chat_fakes.dart';

/// Lưới an toàn khi KHÔNG có socket (bản dựng thiếu `REALTIME_*`, Reverb từ
/// chối khoá, kênh `user.{id}` không ký được). Lỗi gốc 01/12/2026: bản phát
/// hành không mở socket nào, Nhắn tin đứng im — push tới nhưng màn đang mở
/// không hiện tin, và vì phòng đang mở không đánh dấu đọc, server vẫn đẩy push
/// của chính phòng đó sau 8 giây.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  const fast = Duration(milliseconds: 20);

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  RealtimeClient disabledClient() => RealtimeClient(
    config: const RealtimeConfig.disabled(),
    authorizer: (_, _) async => 'x',
    enableWatchdog: false,
  );

  group('ChatRealtimeHub hỏi lại theo nhịp', () {
    test('realtime tắt (bản dựng thiếu REALTIME_*) → phát poll, '
        'nhịp đầy mỗi 3 lượt', () async {
      final client = disabledClient();
      final hub = ChatRealtimeHub(
        client: client,
        userId: me,
        pollEvery: fast,
        isForeground: () => true,
      );
      addTearDown(hub.dispose);
      final got = <ChatEvent>[];
      hub.events.listen(got.add);

      expect(hub.polling, isTrue);
      await wait(130);
      final polls = got.where((e) => e.name == ChatEvent.poll).toList();
      expect(polls.length, greaterThanOrEqualTo(3));
      expect(polls.take(3).map((e) => e.data['full']), [false, false, true]);
    });

    test('ở nền thì không gọi mạng', () async {
      final hub = ChatRealtimeHub(
        client: disabledClient(),
        userId: me,
        pollEvery: fast,
        isForeground: () => false,
      );
      addTearDown(hub.dispose);
      final got = <ChatEvent>[];
      hub.events.listen(got.add);
      await wait(100);
      expect(got, isEmpty);
    });

    test('socket nối thì thôi hỏi; rớt thì hỏi lại; nối lại → reconnected '
        'và thôi hỏi', () async {
      final sockets = <_FakeSocket>[];
      final client = RealtimeClient(
        config: const RealtimeConfig(
          key: 'k',
          host: 'ws.test',
          port: 443,
          useTls: true,
        ),
        socketFactory: (_) {
          final s = _FakeSocket();
          sockets.add(s);
          return s;
        },
        authorizer: (channel, _) async => 'k:sig-$channel',
        enableWatchdog: false,
      );
      addTearDown(client.disconnect);
      final hub = ChatRealtimeHub(
        client: client,
        userId: me,
        pollEvery: fast,
        isForeground: () => true,
      );
      addTearDown(hub.dispose);
      final got = <String>[];
      hub.events.listen((e) => got.add(e.name));

      await wait(5);
      sockets.last.handshake();
      await wait(5);
      expect(client.isConnected, isTrue);
      expect(hub.polling, isFalse, reason: 'socket sống: không poll');
      await wait(80);
      expect(got.where((n) => n == ChatEvent.poll), isEmpty);

      // Socket chết (Reverb khởi động lại, mạng rớt).
      await sockets.last.drop();
      await wait(5);
      expect(hub.polling, isTrue);
      await wait(60);
      expect(got.where((n) => n == ChatEvent.poll), isNotEmpty);

      // Vòng nối lại (2 s) mở socket mới; bắt tay xong → bù hụt, thôi poll.
      await wait(2700);
      expect(sockets, hasLength(2));
      sockets.last.handshake();
      await wait(5);
      expect(got, contains(ChatEvent.reconnected));
      expect(hub.polling, isFalse);
    });
  });

  group('người nghe phản ứng với poll', () {
    late FakeChatApi api;
    late ChatRealtimeHub hub;

    setUp(() {
      api = FakeChatApi(room: roomOf(lastRead: 3));
      hub = ChatRealtimeHub();
    });
    tearDown(() => hub.dispose());

    test('phòng đang mở: poll → bù sau seq cuối, tin hiện MỘT lần, '
        'đánh dấu đọc ngay', () async {
      final c = ChatThreadController(
        api: api,
        roomId: 'r1',
        myId: me,
        hub: hub,
        readDebounce: const Duration(milliseconds: 5),
      );
      addTearDown(c.dispose);
      await wait(20);
      c.setVisible(true);
      await wait(20);

      // Tin mới tới server, không có sự kiện realtime nào.
      api.store.add(msg(4, body: 'Tin không qua socket'));
      hub.emit(const ChatEvent(ChatEvent.poll, {'full': false}));
      await wait(30);
      expect(api.afterCalls, [3]);
      expect(c.state.messages.map((m) => m.seq), [1, 2, 3, 4]);
      expect(api.reads, [4], reason: 'đọc trước cửa sổ đẩy 8 s của server');

      // Echo realtime đến muộn của chính tin đó → vẫn một bong bóng.
      hub.emit(
        ChatEvent('message.created', {'room_id': 'r1', 'message': msgJson(4)}),
      );
      await wait(10);
      expect(c.state.messages.where((m) => m.seq == 4), hasLength(1));
    });

    test(
      'phòng ẩn (app nền / màn khác đè): poll bù tin nhưng KHÔNG đọc',
      () async {
        final c = ChatThreadController(
          api: api,
          roomId: 'r1',
          myId: me,
          hub: hub,
          readDebounce: const Duration(milliseconds: 5),
        );
        addTearDown(c.dispose);
        await wait(20);
        api.store.add(msg(4));
        hub.emit(const ChatEvent(ChatEvent.poll, {'full': false}));
        await wait(30);
        expect(c.state.messages.map((m) => m.seq), contains(4));
        expect(api.reads, isEmpty, reason: 'không xem thì server phải đẩy');
      },
    );

    test('danh sách: nhịp đầy đọc lại lặng khi đang được xem, '
        'không khi không ai xem', () async {
      api.roomList = [roomOf(id: 'a', seq: 1, lastRead: 1)];
      final rooms = ChatRoomsController(api, hub);
      addTearDown(rooms.dispose);
      await wait(20);

      api.roomList = [roomOf(id: 'a', seq: 2, lastRead: 1)];
      hub.emit(const ChatEvent(ChatEvent.poll, {'full': true}));
      await wait(20);
      expect(rooms.state.rooms.single.unread, 0, reason: 'chưa ai xem');

      final loadings = <bool>[];
      final remove = rooms.addListener((s) => loadings.add(s.loading));
      addTearDown(remove);
      hub.emit(const ChatEvent(ChatEvent.poll, {'full': false}));
      await wait(20);
      expect(rooms.state.rooms.single.unread, 0, reason: 'nhịp thường bỏ qua');
      hub.emit(const ChatEvent(ChatEvent.poll, {'full': true}));
      await wait(20);
      expect(rooms.state.rooms.single.unread, 1);
      expect(loadings.where((l) => l), isEmpty, reason: 'không bật vòng xoay');
    });

    test('huy hiệu đọc lại ở nhịp đầy', () async {
      final unread = UnreadChatController(
        api,
        hub,
        debounce: const Duration(milliseconds: 5),
      );
      addTearDown(unread.dispose);
      await wait(20);
      api.unread = 4;
      hub.emit(const ChatEvent(ChatEvent.poll, {'full': false}));
      await wait(20);
      expect(unread.state, 0);
      hub.emit(const ChatEvent(ChatEvent.poll, {'full': true}));
      await wait(20);
      expect(unread.state, 4);
    });
  });
}

class _FakeSocket implements WebSocketChannel {
  final _incoming = StreamController<dynamic>.broadcast();
  late final _sink = _FakeSink(_incoming);

  void handshake() => _incoming.add(
    jsonEncode({
      'event': 'pusher:connection_established',
      'data': jsonEncode({'socket_id': '1.1'}),
    }),
  );

  Future<void> drop() => _incoming.close();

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

  @override
  void add(dynamic data) {}

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    if (!_incoming.isClosed) await _incoming.close();
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
