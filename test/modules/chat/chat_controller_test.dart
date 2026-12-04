import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/modules/chat/application/chat_providers.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/application/chat_rooms_controller.dart';
import 'package:omni_app/modules/chat/application/chat_thread_controller.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';

import 'chat_fakes.dart';

/// Luật đồng bộ của Nhắn tin (omni-flow-docs/api/chat-noi-bo/01-api §4–§5): không bao giờ
/// hai bong bóng, bù hụt theo seq, gửi lại giữ `client_message_id`, không tự
/// gửi lại, người bị bớt mất phòng.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  late FakeChatApi api;
  late ChatRealtimeHub hub;
  var ids = 0;

  ChatThreadController thread({ChatRoomsController? rooms}) =>
      ChatThreadController(
        api: api,
        roomId: 'r1',
        myId: me,
        myName: 'Tôi',
        hub: hub,
        rooms: rooms,
        readDebounce: const Duration(milliseconds: 10),
        newId: () => 'cid-${++ids}',
      );

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 30));

  setUp(() {
    api = FakeChatApi();
    hub = ChatRealtimeHub();
    ids = 0;
  });

  tearDown(() => hub.dispose());

  ChatEvent created(Map<String, dynamic> m) =>
      ChatEvent('message.created', {'room_id': m['room_id'], 'message': m});

  test('tải phòng + tin, sắp theo seq', () async {
    final c = thread();
    await settle();
    expect(c.state.loading, isFalse);
    expect(c.state.messages.map((m) => m.seq), [1, 2, 3]);
    c.dispose();
  });

  test(
    'echo realtime của tin tôi gửi + phản hồi POST → MỘT bong bóng',
    () async {
      final c = thread();
      await settle();
      final cid = c.send(body: 'Xin chào');
      // Echo tới TRƯỚC phản hồi POST (sự kiện qua hàng đợi có thể nhanh hơn).
      hub.emit(
        created(msgJson(4, sender: me, body: 'Xin chào', clientId: cid)),
      );
      await settle();
      final mine = c.state.messages.where((m) => m.body == 'Xin chào').toList();
      expect(mine, hasLength(1));
      expect(mine.single.isPending, isFalse);
      expect(mine.single.seq, 4);
      c.dispose();
    },
  );

  test('cùng sự kiện tới hai lần → một tin', () async {
    final c = thread();
    await settle();
    final e = created(msgJson(4));
    hub
      ..emit(e)
      ..emit(e);
    await settle();
    expect(c.state.messages.where((m) => m.id == 'm4'), hasLength(1));
    c.dispose();
  });

  test(
    'message.updated chỉ đổi cảm xúc → bong bóng nhận ngay, gỡ thì mất',
    () async {
      final c = thread();
      await settle();
      Map<String, dynamic> react(List<String> users) => {
        'key': 'love',
        'emoji': '❤️',
        'user_ids': users,
        'count': users.length,
      };
      ChatEvent updated(List<Map<String, dynamic>> reactions) => ChatEvent(
        'message.updated',
        {'room_id': 'r1', 'message': msgJson(2, reactions: reactions)},
      );
      hub.emit(
        updated([
          react([lan]),
        ]),
      );
      await settle();
      var m2 = c.state.messages.firstWhere((m) => m.id == 'm2');
      expect(m2.reactions.single.count, 1);
      hub.emit(
        updated([
          react([lan, hung]),
        ]),
      );
      await settle();
      m2 = c.state.messages.firstWhere((m) => m.id == 'm2');
      expect(m2.reactions.single.count, 2);
      hub.emit(updated(const []));
      await settle();
      m2 = c.state.messages.firstWhere((m) => m.id == 'm2');
      expect(m2.reactions, isEmpty);
      c.dispose();
    },
  );

  test('sự kiện phòng khác bị bỏ qua', () async {
    final c = thread();
    await settle();
    hub.emit(created(msgJson(9, room: 'r2')));
    await settle();
    expect(c.state.messages.map((m) => m.seq), [1, 2, 3]);
    c.dispose();
  });

  test('seq nhảy (3 → 6) → bù hụt after_seq=3, đủ 4, 5, 6', () async {
    final c = thread();
    await settle();
    api.store.addAll([msg(4), msg(5), msg(6)]);
    hub.emit(created(msgJson(6)));
    await settle();
    expect(api.afterCalls, contains(3));
    expect(c.state.messages.map((m) => m.seq), [1, 2, 3, 4, 5, 6]);
    c.dispose();
  });

  test('nối lại socket → bù từ seq cuối', () async {
    final c = thread();
    await settle();
    api.store.add(msg(4));
    hub.emit(const ChatEvent(ChatEvent.reconnected));
    await settle();
    expect(api.afterCalls, [3]);
    expect(c.state.lastSeq, 4);
    c.dispose();
  });

  test('cuộn lên → before_seq = seq nhỏ nhất đang có', () async {
    api = FakeChatApi(messages: [msg(1), msg(2), msg(3)])..latestLimit = 2;
    final c = thread();
    await settle();
    expect(c.state.messages.map((m) => m.seq), [2, 3]);
    expect(c.state.hasOlder, isTrue);
    await c.loadOlder();
    expect(api.beforeCalls, [2]);
    expect(c.state.messages.map((m) => m.seq), [1, 2, 3]);
    c.dispose();
  });

  test(
    'gửi lỗi → bong bóng lỗi; Gửi lại giữ client_message_id; không tự gửi lại',
    () async {
      final c = thread();
      await settle();
      api.failNextSend = const NetworkException('Không có kết nối mạng.');
      final cid = c.send(body: 'Phiếu thu');
      await settle();
      final failed = c.state.messages.last;
      expect(failed.sendState, ChatSendState.failed);
      expect(failed.clientMessageId, cid);
      expect(api.sends, [cid]);

      // Mạng về (nối lại) KHÔNG tự gửi lại.
      hub.emit(const ChatEvent(ChatEvent.reconnected));
      await settle();
      expect(api.sends, [cid]);

      c.retry(cid);
      await settle();
      expect(api.sends, [cid, cid]);
      final sent = c.state.messages
          .where((m) => m.body == 'Phiếu thu')
          .toList();
      expect(sent, hasLength(1));
      expect(sent.single.sendState, ChatSendState.sent);
      c.dispose();
    },
  );

  test('Bỏ bong bóng lỗi → biến mất', () async {
    final c = thread();
    await settle();
    api.failNextSend = const NetworkException('x');
    final cid = c.send(body: 'Bỏ đi');
    await settle();
    c.discard(cid);
    expect(c.state.messages.any((m) => m.clientMessageId == cid), isFalse);
    c.dispose();
  });

  test('đánh dấu đã đọc khi màn hiện (gộp), không khi ẩn', () async {
    api = FakeChatApi(room: roomOf(lastRead: 1));
    final c = thread();
    await settle();
    expect(api.reads, isEmpty, reason: 'chưa hiện thì chưa đọc');
    c.setVisible(true);
    await settle();
    expect(api.reads, [3]);
    hub
      ..emit(created(msgJson(4)))
      ..emit(created(msgJson(5)));
    await settle();
    expect(api.reads, [3, 5], reason: 'hai tin liền nhau gộp một lượt');
    c.dispose();
  });

  test('member.removed → phòng thành đã rời (chỉ đọc)', () async {
    final c = thread();
    await settle();
    hub.emit(
      const ChatEvent('member.removed', {'room_id': 'r1', 'user_id': me}),
    );
    await settle();
    expect(c.state.left, isTrue);
    c.dispose();
  });

  test(
    'member.removed: removed_by người khác → "được mời ra"; tự rời → không',
    () async {
      final c = thread();
      await settle();
      hub.emit(
        const ChatEvent('member.removed', {
          'room_id': 'r1',
          'user_id': me,
          'removed_by': lan,
        }),
      );
      await settle();
      expect(c.state.removedByOther(me), isTrue);
      c.dispose();

      final d = thread();
      await settle();
      hub.emit(
        const ChatEvent('member.removed', {
          'room_id': 'r1',
          'user_id': me,
          'removed_by': me,
        }),
      );
      await settle();
      expect(d.state.left, isTrue);
      expect(d.state.removedByOther(me), isFalse);
      d.dispose();
    },
  );

  test('gửi khi đã bị bớt (403 CHAT_NOT_MEMBER) → đã rời', () async {
    final c = thread();
    await settle();
    api.failNextSend = const ForbiddenException(
      'Bạn không ở trong nhóm.',
      reason: ChatErrors.notMember,
    );
    c.send(body: 'Còn ai không');
    await settle();
    expect(c.state.left, isTrue);
    c.dispose();
  });

  test('cờ tắt (403 FEATURE_DISABLED) → disabled', () async {
    api.roomError = const ForbiddenException(
      'Tính năng đã tắt',
      reason: ChatErrors.featureDisabled,
    );
    final c = thread();
    await settle();
    expect(c.state.disabled, isTrue);
    c.dispose();
  });

  test('whisper typing hiện tên, tự tắt sau TTL', () async {
    final c = ChatThreadController(
      api: api,
      roomId: 'r1',
      myId: me,
      hub: hub,
      typingTtl: const Duration(milliseconds: 20),
    );
    await settle();
    // Không có client thật: gọi thẳng đường whisper qua sự kiện.
    c.debugWhisper('typing', {'user_id': lan, 'name': 'Trần Thị Lan'});
    expect(c.state.typing, {lan: 'Trần Thị Lan'});
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(c.state.typing, isEmpty);
    c.dispose();
  });

  group('danh sách phòng', () {
    test(
      'room.bumped cập nhật chưa đọc + tin cuối, đưa phòng lên đầu',
      () async {
        api.roomList = [
          roomOf(id: 'a', seq: 5, lastRead: 5),
          roomOf(id: 'b', seq: 2, lastRead: 2),
        ];
        final rooms = ChatRoomsController(api, hub);
        await settle();
        hub.emit(
          ChatEvent('room.bumped', {
            'room_id': 'b',
            'seq': 3,
            'unread': 1,
            'muted': false,
            'last_message': {
              'id': 'm3',
              'sender_id': lan,
              'sender_name': 'Trần Thị Lan',
              'kind': 'text',
              'preview': 'Mới',
              'recalled': false,
            },
            'last_message_at': DateTime.now()
                .add(const Duration(minutes: 1))
                .toUtc()
                .toIso8601String(),
          }),
        );
        await settle();
        expect(rooms.state.rooms.first.id, 'b');
        expect(rooms.state.rooms.first.unread, 1);
        expect(rooms.state.rooms.first.lastMessage?.preview, 'Mới');
        rooms.dispose();
      },
    );

    test('member.removed → bỏ phòng khỏi danh sách', () async {
      api.roomList = [roomOf(id: 'a'), roomOf(id: 'b')];
      final rooms = ChatRoomsController(api, hub);
      await settle();
      hub.emit(
        const ChatEvent('member.removed', {'room_id': 'a', 'user_id': me}),
      );
      await settle();
      expect(rooms.state.rooms.map((r) => r.id), ['b']);
      rooms.dispose();
    });

    test('ghim xếp trên, theo lúc ghim', () async {
      api.roomList = [roomOf(id: 'a'), roomOf(id: 'p', pinned: true)];
      final rooms = ChatRoomsController(api, hub);
      await settle();
      expect(rooms.state.rooms.first.id, 'p');
      rooms.dispose();
    });

    test('đọc trên máy này tắt chấm đỏ ngay', () async {
      api.roomList = [roomOf(id: 'r1', seq: 5, lastRead: 2)];
      final rooms = ChatRoomsController(api, hub);
      await settle();
      expect(rooms.state.rooms.single.unread, 3);
      rooms.markReadLocal('r1', 5);
      expect(rooms.state.rooms.single.unread, 0);
      rooms.dispose();
    });
  });

  test('huy hiệu: đọc lại /unread-count khi room.bumped (gộp)', () async {
    api.unread = 2;
    final unread = UnreadChatController(
      api,
      hub,
      debounce: const Duration(milliseconds: 5),
    );
    await settle();
    expect(unread.state, 2);
    api.unread = 5;
    hub
      ..emit(const ChatEvent('room.bumped', {'room_id': 'a'}))
      ..emit(const ChatEvent('room.bumped', {'room_id': 'b'}));
    await settle();
    expect(unread.state, 5);
    expect(api.unreadCalls, 2, reason: 'hai sự kiện gộp một lượt đọc');
    unread.dispose();
  });
}
