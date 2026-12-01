import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/realtime/pusher_protocol.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:omni_app/modules/chat/application/chat_presence.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/domain/chat_format.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';

import 'chat_fakes.dart';

/// "Ai đang hoạt động" (tuong-tac-api §8, artifact duyệt 01/12/2026).
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));
  const channel = 'presence-tenant.t1.chat';

  group('Chữ trạng thái', () {
    final now = DateTime.utc(2026, 12, 1, 5); // 12:00 giờ VN
    String p(Duration ago, {bool online = false}) => ChatFormat.presence(
      online: online,
      lastSeenAt: now.subtract(ago),
      clock: now,
    );

    test('đang hoạt động · phút · giờ · hôm qua · ngày · quá 7 ngày', () {
      expect(p(Duration.zero, online: true), 'Đang hoạt động');
      expect(p(const Duration(seconds: 20)), 'Hoạt động 1 phút trước');
      expect(p(const Duration(minutes: 5)), 'Hoạt động 5 phút trước');
      expect(p(const Duration(hours: 2)), 'Hoạt động 2 giờ trước');
      expect(p(const Duration(hours: 26)), 'Hoạt động hôm qua');
      expect(p(const Duration(days: 3)), 'Hoạt động 3 ngày trước');
      expect(p(const Duration(days: 7)), 'Hoạt động 7 ngày trước');
      expect(p(const Duration(days: 8)), '');
      expect(ChatFormat.presence(online: false, clock: now), '');
    });

    test('viên "N phút" chỉ khi rời dưới 60 phút', () {
      int? m(Duration ago, {bool online = false}) => ChatFormat.awayMinutes(
        online: online,
        lastSeenAt: now.subtract(ago),
        clock: now,
      );
      expect(m(const Duration(minutes: 6)), 6);
      expect(m(const Duration(seconds: 10)), 1);
      expect(m(const Duration(minutes: 60)), isNull);
      expect(m(const Duration(minutes: 3), online: true), isNull);
    });
  });

  group('Bộ điều khiển', () {
    late FakeChatApi api;
    late _FakeClient client;
    late ChatRealtimeHub hub;

    Future<ChatPresenceController> make(WidgetTester t, {DateTime? at}) async {
      api = FakeChatApi();
      client = _FakeClient();
      hub = ChatRealtimeHub();
      final c = ChatPresenceController(
        api: api,
        client: client,
        channel: channel,
        hub: hub,
        myId: me,
        watchLifecycle: false,
        clock: () => at ?? DateTime.now(),
      );
      await t.pump();
      return c;
    }

    void here(List<String> ids) =>
        client.send(PusherProtocol.subscriptionSucceeded, {
          'presence': {
            'ids': ids,
            'hash': {
              for (final id in ids) id: {'id': id, 'name': 'Người $id'},
            },
          },
        });

    testWidgets('vào kênh + ping ngay, rồi mỗi 60 s', (t) async {
      final c = await make(t);
      expect(client.joined, [channel]);
      expect(api.pings, 1);
      await t.pump(const Duration(seconds: 125));
      expect(api.pings, 3);
      expect(c.state.tick, 2);
      c.dispose();
    });

    testWidgets('here thay ảnh chụp API; mình không tính', (t) async {
      final c = await make(t);
      expect(c.state.mark(lan, snapshotOnline: true).online, isTrue);
      here([lan, me]);
      expect(c.state.live, isTrue);
      expect(c.state.mark(lan).online, isTrue);
      expect(c.state.mark(hung, snapshotOnline: true).online, isFalse);
      expect(c.state.online, {lan});
      c.dispose();
    });

    testWidgets('rời: giữ "đang hoạt động" thêm 20 s rồi ghi lần cuối thấy', (
      t,
    ) async {
      final c = await make(t);
      here([lan]);
      client.send(PusherProtocol.memberRemoved, {'user_id': lan});
      await t.pump(const Duration(seconds: 19));
      expect(c.state.mark(lan).online, isTrue);
      await t.pump(const Duration(seconds: 2));
      expect(c.state.mark(lan).online, isFalse);
      expect(c.state.mark(lan).lastSeenAt, isNotNull);
      c.dispose();
    });

    testWidgets('vào lại trong 20 s: không nhấp nháy', (t) async {
      final c = await make(t);
      here([lan]);
      client.send(PusherProtocol.memberRemoved, {'user_id': lan});
      await t.pump(const Duration(seconds: 10));
      client.send(PusherProtocol.memberAdded, {
        'user_id': lan,
        'user_info': {'name': 'Lan'},
      });
      await t.pump(const Duration(seconds: 30));
      expect(c.state.mark(lan).online, isTrue);
      expect(c.state.seen, isEmpty);
      c.dispose();
    });

    testWidgets(
      'chat.me.updated tắt → rời kênh, xoá dấu; bật → vào lại + ping',
      (t) async {
        final c = await make(t);
        here([lan]);
        hub.emit(const ChatEvent('me.updated', {'show_presence': false}));
        await t.pump();
        expect(client.left, [channel]);
        expect(c.state.on, isFalse);
        expect(c.state.mark(lan, snapshotOnline: true).online, isFalse);
        final pings = api.pings;
        await t.pump(const Duration(seconds: 120));
        expect(api.pings, pings, reason: 'ẩn thì không ping');
        hub.emit(const ChatEvent('me.updated', {'show_presence': true}));
        await t.pump();
        expect(client.joined, [channel, channel]);
        expect(api.pings, pings + 1);
        c.dispose();
      },
    );

    testWidgets('vào nền (paused) → away + rời kênh; quay lại → vào + ping', (
      t,
    ) async {
      final c = await make(t);
      c.onLifecycle(AppLifecycleState.inactive);
      expect(api.aways, 0);
      c.onLifecycle(AppLifecycleState.paused);
      await t.pump();
      expect(api.aways, 1);
      expect(client.left, [channel]);
      await t.pump(const Duration(minutes: 3));
      expect(api.pings, 1, reason: 'ở nền thì không ping');
      c.onLifecycle(AppLifecycleState.resumed);
      await t.pump();
      expect(client.joined.length, 2);
      expect(api.pings, 2);
      c.dispose();
    });

    testWidgets('công tắc: đổi ngay; lỗi thì trả về cũ', (t) async {
      final c = await make(t);
      api.failNextSetPresence = const NetworkException('mất mạng');
      Object? error;
      c.setVisible(false).catchError((Object e) => error = e);
      expect(c.state.visible, isFalse);
      await t.pump();
      expect(error, isA<NetworkException>());
      expect(c.state.visible, isTrue);
      c.setVisible(false);
      await t.pump();
      expect(api.presenceSets, [false, false]);
      expect(c.state.visible, isFalse);
      c.dispose();
    });

    testWidgets('API cũ (404 ở /chat/me): không vào kênh, không ping', (
      t,
    ) async {
      api = FakeChatApi()
        ..presenceError = const NotFoundException('Không tìm thấy');
      client = _FakeClient();
      final c = ChatPresenceController(
        api: api,
        client: client,
        channel: channel,
        myId: me,
        watchLifecycle: false,
      );
      await t.pump(const Duration(minutes: 2));
      expect(c.state.supported, isFalse);
      expect(client.joined, isEmpty);
      expect(api.pings, 0);
      c.dispose();
    });

    testWidgets('kênh bị từ chối → dùng ảnh chụp API', (t) async {
      final c = await make(t);
      here([lan]);
      client.send(PusherProtocol.subscriptionError, const {});
      expect(c.state.live, isFalse);
      expect(c.state.mark(hung, snapshotOnline: true).online, isTrue);
      c.dispose();
    });
  });

  group('Dải', () {
    test('đang hoạt động trước, rồi vừa rời; theo lần nhắn; bỏ người cũ', () {
      final now = DateTime.now();
      final presence = const ChatPresenceState();
      final people = [
        ChatPerson(id: 'a', name: 'An', lastSeenAt: now),
        const ChatPerson(id: 'b', name: 'Bình', online: true),
        ChatPerson(
          id: 'c',
          name: 'Chi',
          lastSeenAt: now.subtract(const Duration(hours: 2)),
        ),
        const ChatPerson(id: me, name: 'Tôi', online: true),
        const ChatPerson(id: lan, name: 'Trần Thị Lan', online: true),
      ];
      final all = chatPeopleWithPresence(
        people: people,
        rooms: [roomOf(id: 'dm', type: 'direct')],
        presence: presence,
        myId: me,
      );
      final strip = chatActiveStrip(all, clock: now);
      expect(strip.map((p) => p.id), [lan, 'b', 'a']);
      expect(strip.first.roomId, 'dm');
      expect(all.map((p) => p.id), [lan, 'b', 'a', 'c']);
    });

    test('ẩn trạng thái → dải rỗng', () {
      final all = chatPeopleWithPresence(
        people: const [ChatPerson(id: 'b', name: 'Bình', online: true)],
        rooms: const [],
        presence: const ChatPresenceState(visible: false),
      );
      expect(chatActiveStrip(all), isEmpty);
    });
  });
}

class _FakeClient extends RealtimeClient {
  _FakeClient()
    : super(
        config: const RealtimeConfig(key: '', host: '', port: 0, useTls: false),
        authorizer: (_, _) async => '',
      );

  final joined = <String>[];
  final left = <String>[];
  void Function(RealtimeEvent)? _listener;

  void send(String event, Map<String, dynamic> data) =>
      _listener?.call(RealtimeEvent(channel: '', event: event, data: data));

  @override
  void Function() subscribe(
    String channel,
    void Function(RealtimeEvent event) onEvent,
  ) {
    joined.add(channel);
    _listener = onEvent;
    return () {
      left.add(channel);
      _listener = null;
    };
  }
}
