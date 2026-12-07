import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:omni_app/core/storage/preferences_store.dart';
import 'package:omni_app/core/storage/storage_keys.dart';
import 'package:omni_app/design/components/omni_avatar.dart';
import 'package:omni_app/modules/chat/application/chat_providers.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/application/chat_search_controller.dart';
import 'package:omni_app/modules/chat/application/chat_sounds.dart';
import 'package:omni_app/modules/chat/application/chat_thread_controller.dart';
import 'package:omni_app/modules/chat/data/chat_api.dart';
import 'package:omni_app/modules/chat/domain/chat_emoji.dart';
import 'package:omni_app/modules/chat/domain/chat_format.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';
import 'package:omni_app/modules/chat/domain/chat_stickers.dart';
import 'package:omni_app/modules/chat/presentation/chat_room_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_fakes.dart';

/// Tương tác Nhắn tin (thiết kế "Tương tác Nhắn tin", API tuong-tac-api):
/// đang soạn, trạng thái tin, emoji to, bảng emoji / nhãn dán, cảm xúc tự
/// do, âm thanh, tìm trong hội thoại.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('Tin chỉ emoji', () {
    test('đếm cụm emoji; có chữ / số là 0', () {
      expect(ChatEmojiTable.emojiOnlyCount('👍'), 1);
      expect(ChatEmojiTable.emojiOnlyCount('👍🎉'), 2);
      expect(ChatEmojiTable.emojiOnlyCount(' 👍 🎉 🔥 '), 3);
      expect(ChatEmojiTable.emojiOnlyCount('👍🎉🔥❤️'), 4);
      expect(ChatEmojiTable.emojiOnlyCount('👨‍👩‍👧'), 1);
      expect(ChatEmojiTable.emojiOnlyCount('🇻🇳'), 1);
      expect(ChatEmojiTable.emojiOnlyCount('1️⃣'), 1);
      expect(ChatEmojiTable.emojiOnlyCount('👍🏽'), 1);
      expect(ChatEmojiTable.emojiOnlyCount('ok 👍'), 0);
      expect(ChatEmojiTable.emojiOnlyCount('1'), 0);
      expect(ChatEmojiTable.emojiOnlyCount(''), 0);
    });

    test('tìm emoji không dấu', () {
      expect(ChatEmojiTable.search('cam on'), contains('🙏'));
      expect(ChatEmojiTable.search('đàn'), contains('🎹'));
      expect(ChatEmojiTable.search('zzzkhongco'), isEmpty);
    });
  });

  group('Chữ', () {
    test('đang soạn: 1-1, nhóm 1 / 2 / từ 3 người', () {
      expect(ChatFormat.typing(['Lan'], group: false), 'đang soạn…');
      expect(ChatFormat.typing(['Lan'], group: true), 'Lan đang soạn…');
      expect(
        ChatFormat.typing(['Lan', 'Hùng'], group: true),
        'Lan và Hùng đang soạn…',
      );
      expect(
        ChatFormat.typing(['Lan', 'Hùng', 'Đức'], group: true),
        'Lan và 2 người đang soạn…',
      );
      expect(ChatFormat.typing(const [], group: true), '');
    });

    test('khoá cảm xúc: 6 nhanh về khoá cũ, emoji khác giữ nguyên', () {
      expect(ChatReactions.keyFor('👍'), 'like');
      expect(ChatReactions.keyFor('😡'), 'angry');
      expect(ChatReactions.keyFor('🔥'), '🔥');
      expect(ChatReactions.emojiOf('🔥'), '🔥');
    });

    test('tin nhãn dán: đọc {pack,id}; thu hồi = không còn ảnh', () {
      final m = ChatMessage.fromJson(
        msgJson(4, sticker: {'pack': 'meo', 'id': 'meo-02'}),
      );
      expect(m.kind, 'sticker');
      expect(m.isSticker, isTrue);
      expect(ChatStickers.find(m.sticker)?.label, 'Cảm ơn');
      expect(ChatFormat.messagePreview(m), 'Nhãn dán');
      final gone = ChatMessage.fromJson({
        ...msgJson(5, kind: 'sticker', recalled: true),
        'sticker': null,
      });
      expect(gone.isSticker, isFalse);
      expect(ChatStickers.find(const ChatStickerRef(pack: 'x', id: 'y')), null);
    });

    test('thành viên: last_read_at; read.updated cũ hơn không lùi giờ', () {
      final at = DateTime.utc(2026, 12, 1, 3, 31);
      final mem = ChatMember.fromJson({
        'user_id': lan,
        'name': 'Lan',
        'last_read_seq': 4,
        'last_read_at': at.toIso8601String(),
      });
      expect(mem.lastReadAt, at);
      final later = DateTime.utc(2026, 12, 1, 3, 40);
      expect(mem.withRead(5, at: later).lastReadAt, later);
      expect(mem.withRead(3, at: later).lastReadAt, at);
    });
  });

  group('Luồng (controller)', () {
    late FakeChatApi api;
    late _SpyHub hub;
    var ids = 0;
    var sentSounds = 0;
    final incoming = <ChatMessage>[];

    ChatThreadController thread() => ChatThreadController(
      api: api,
      roomId: 'r1',
      myId: me,
      myName: 'Tôi',
      hub: hub,
      readDebounce: const Duration(milliseconds: 10),
      newId: () => 'cid-${++ids}',
      onSent: () => sentSounds++,
      onIncoming: incoming.add,
    );

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 30));

    setUp(() {
      api = FakeChatApi();
      hub = _SpyHub();
      ids = 0;
      sentSounds = 0;
      incoming.clear();
    });
    tearDown(() => hub.dispose());

    test(
      'gửi nhãn dán: API nhận {pack,id}, một bong bóng, kêu "vút"',
      () async {
        final c = thread();
        await settle();
        c.sendSticker(const ChatStickerRef(pack: 'meo', id: 'meo-05'));
        // Bong bóng chờ đã là nhãn dán.
        expect(c.state.messages.last.isSticker, isTrue);
        await settle();
        expect(
          api.sentStickers.single,
          const ChatStickerRef(pack: 'meo', id: 'meo-05'),
        );
        final mine = c.state.messages.where((m) => m.isSticker).toList();
        expect(mine, hasLength(1));
        expect(mine.single.isPending, isFalse);
        expect(sentSounds, 1);
        c.dispose();
      },
    );

    test('nhãn dán bị từ chối (422): bong bóng lỗi, không "vút"', () async {
      final c = thread();
      await settle();
      api.failNextSend = const ValidationException(
        'Nhãn dán không hợp lệ.',
        errors: {
          'sticker': ['Nhãn dán không hợp lệ.'],
        },
      );
      c.sendSticker(const ChatStickerRef(pack: 'meo', id: 'meo-99'));
      await settle();
      final last = c.state.messages.last;
      expect(last.sendState, ChatSendState.failed);
      expect(last.sendError, 'Nhãn dán không hợp lệ.');
      expect(sentSounds, 0);
      c.dispose();
    });

    test('typing-stop: ẩn ngay; gửi typing-stop một lần sau typing', () async {
      final c = thread();
      await settle();
      c.debugWhisper('typing', {'user_id': lan, 'name': 'Trần Thị Lan'});
      expect(c.state.typing, {lan: 'Trần Thị Lan'});
      c.debugWhisper('typing-stop', {'user_id': lan});
      expect(c.state.typing, isEmpty);

      c.typingStopped(); // chưa báo typing → không báo stop
      expect(hub.whispers, isEmpty);
      c.typed();
      c.typed(); // trong 3 s: không gửi lại
      c.typingStopped();
      c.typingStopped();
      expect(hub.whispers, ['typing', 'typing-stop']);
      c.typed(); // sau stop: báo ngay
      expect(hub.whispers.last, 'typing');
      c.dispose();
    });

    test(
      'kênh phòng chưa ký xong → phím kế tiếp gửi typing ngay (không chờ 3 s)',
      () async {
        final c = thread();
        await settle();
        hub.ready = false;
        c.typed(); // vừa mở phòng: kênh chưa sẵn sàng, whisper không đi
        expect(hub.whispers, isEmpty);
        c.typingStopped(); // chưa báo được typing → không báo stop
        hub.ready = true;
        c.typed(); // phím kế tiếp: gửi ngay
        expect(hub.whispers, ['typing']);
        c.dispose();
      },
    );

    test('tin của người đang soạn tới → ẩn ba chấm', () async {
      final c = thread();
      await settle();
      c.debugWhisper('typing', {'user_id': lan, 'name': 'Lan'});
      hub.emit(
        ChatEvent('message.created', {'room_id': 'r1', 'message': msgJson(4)}),
      );
      await settle();
      expect(c.state.typing, isEmpty);
      c.dispose();
    });

    test('read.updated mang at → giờ đã xem của thành viên', () async {
      final c = thread();
      await settle();
      hub.emit(
        const ChatEvent('read.updated', {
          'room_id': 'r1',
          'user_id': hung,
          'last_read_seq': 3,
          'at': '2026-12-01T03:31:00.000000Z',
        }),
      );
      await settle();
      final h = c.state.room!.members!.firstWhere((m) => m.userId == hung);
      expect(h.lastReadSeq, 3);
      expect(h.lastReadAt, DateTime.utc(2026, 12, 1, 3, 31));
      c.dispose();
    });

    test('thả emoji bất kỳ: khoá = chính emoji; chọn lại = gỡ', () async {
      final c = thread();
      await settle();
      final m = c.state.messages.first;
      await c.react(m, ChatReactions.keyFor('🔥'));
      expect(api.reacts.last, ('m1', '🔥', true));
      final after = c.state.messages.first;
      expect(after.reactions.single.key, '🔥');
      await c.react(after, '🔥');
      expect(api.reacts.last, ('m1', '🔥', false));
      c.dispose();
    });

    test('quá 12 loại: lỗi CHAT_REACTION_LIMIT tới chỗ gọi', () async {
      final c = thread();
      await settle();
      api.failNextReact = const ValidationException(
        'Tin đã đủ 12 loại cảm xúc.',
        reason: ChatErrors.reactionLimit,
      );
      expect(
        () => c.react(c.state.messages.first, '🥳'),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.reason,
            'reason',
            ChatErrors.reactionLimit,
          ),
        ),
      );
      c.dispose();
    });

    test('nhảy xa (around_seq) rồi về cuối', () async {
      api.store
        ..clear()
        ..addAll([for (var i = 1; i <= 100; i++) msg(i)]);
      api.latestLimit = 30;
      final c = thread();
      await settle();
      expect(c.state.firstSeq, 71);
      expect(await c.loadAround(10, limit: 10), isTrue);
      expect(api.aroundCalls, [10]);
      expect(c.state.hasNewer, isTrue);
      expect(c.state.messages.map((m) => m.seq), [
        6,
        7,
        8,
        9,
        10,
        11,
        12,
        13,
        14,
        15,
      ]);
      // Tin realtime của người khác chờ tới khi về cuối (không tạo lỗ).
      api.store.add(msg(101));
      hub.emit(
        ChatEvent('message.created', {
          'room_id': 'r1',
          'message': msgJson(101),
        }),
      );
      await settle();
      expect(c.state.messages.any((m) => m.seq == 101), isFalse);
      await c.loadNewer();
      expect(c.state.lastSeq, 101);
      expect(c.state.hasNewer, isFalse);
      c.dispose();
    });

    test(
      'bù hụt (không socket) báo tin mới của người khác cho âm thanh',
      () async {
        final c = thread();
        await settle();
        api.store.add(msg(4));
        await c.fillGap();
        expect(incoming.map((m) => m.seq), [4]);
        c.dispose();
      },
    );
  });

  group('Âm thanh', () {
    late _SpyPlayer player;
    late DateTime now;
    String? open;
    var list = false;
    var enabled = true;
    var foreground = true;
    final rooms = <String, ChatRoom>{};

    ChatSounds sounds() => ChatSounds(
      player: player,
      myId: me,
      enabled: () => enabled,
      openRoom: () => open,
      listVisible: () => list,
      roomOf: (id) => rooms[id],
      foreground: () => foreground,
      clock: () => now,
    );

    ChatMessage from(
      int seq, {
      String room = 'r1',
      String sender = lan,
      List<String> mentions = const [],
    }) => ChatMessage.fromJson(
      msgJson(seq, room: room, sender: sender, mentions: mentions),
    );

    setUp(() {
      player = _SpyPlayer();
      now = DateTime(2026, 12, 1, 10);
      open = 'r1';
      list = false;
      enabled = true;
      foreground = true;
      rooms
        ..clear()
        ..['r1'] = roomOf()
        ..['muted'] = roomOf(id: 'muted', muted: true);
    });

    test('tin tới phòng đang mở → ting; tin của mình / trùng → không', () {
      final s = sounds();
      s.incoming(from(4));
      now = now.add(const Duration(seconds: 3));
      s.incoming(from(4)); // cùng tin (echo + bù hụt)
      s.incoming(from(5, sender: me));
      expect(player.played, [ChatSound.incoming]);
    });

    test('tối đa 1 tiếng / 2 s', () {
      final s = sounds();
      s.incoming(from(4));
      now = now.add(const Duration(milliseconds: 1500));
      s.incoming(from(5));
      now = now.add(const Duration(milliseconds: 600));
      s.incoming(from(6));
      expect(player.played, hasLength(2));
    });

    test('phòng khác: chỉ kêu khi đang ở danh sách Nhắn tin', () {
      final s = sounds();
      s.incoming(from(4, room: 'r2'));
      expect(player.played, isEmpty);
      list = true;
      s.incoming(from(5, room: 'r2'));
      expect(player.played, [ChatSound.incoming]);
    });

    test('phòng tắt thông báo không kêu, trừ @nhắc mình', () {
      open = 'muted';
      final s = sounds();
      s.incoming(from(4, room: 'muted'));
      expect(player.played, isEmpty);
      s.incoming(from(5, room: 'muted', mentions: [me]));
      expect(player.played, [ChatSound.incoming]);
    });

    test('tắt "Âm thanh tin nhắn" / app ở nền: im', () {
      final s = sounds();
      enabled = false;
      s.incoming(from(4));
      s.sent();
      enabled = true;
      foreground = false;
      s.incoming(from(5));
      expect(player.played, isEmpty);
      foreground = true;
      s.sent();
      expect(player.played, [ChatSound.sent]);
    });

    test('công tắc mặc định bật, lưu theo máy', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = PreferencesStore(await SharedPreferences.getInstance());
      final setting = ChatSoundSetting(prefs);
      expect(setting.state, isTrue);
      await setting.set(false);
      expect(prefs.getBool(StorageKeys.chatSound, fallback: true), isFalse);
      expect(ChatSoundSetting(prefs).state, isFalse);
    });
  });

  group('Tìm (controller)', () {
    test('dưới 2 chữ: chưa tìm; lọc thì tìm không cần chữ', () async {
      final api = FakeChatApi(
        messages: [
          msg(1, body: 'Bộ búa'),
          msg(2, sender: me, body: 'búa mới'),
        ],
      );
      final c = ChatSearchController(api, 'r1');
      await c.search('b');
      expect(c.state.idle, isTrue);
      expect(api.searches, isEmpty);
      await c.filter(sender: me, kind: null);
      expect(api.searches.last.$1, '');
      expect(api.searchFilters.last, (me, null));
      expect(c.state.results.map((m) => m.id), ['m2']);
      await c.filter(sender: null, kind: ChatSearchKind.image);
      expect(api.searchFilters.last, (null, 'image'));
      c.dispose();
    });

    test('lỗi mạng → state.error, giữ câu tìm', () async {
      final api = FakeChatApi()
        ..failNextSearch = const NetworkException('Mất mạng');
      final c = ChatSearchController(api, 'r1');
      await c.search('tin');
      expect(c.state.error, isA<NetworkException>());
      expect(c.state.query, 'tin');
      c.dispose();
    });
  });

  group('Màn cuộc trò chuyện', () {
    late SharedPreferences prefs;

    Future<_SpyPlayer> pump(
      WidgetTester t,
      FakeChatApi api, {
      ChatRealtimeHub? hub,
      bool settle = true,
      bool reduceMotion = true,
    }) async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      final player = _SpyPlayer();
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            chatApiProvider.overrideWithValue(api),
            chatPermsProvider.overrideWithValue(
              const ChatPerms(available: true, canUse: true),
            ),
            chatMeProvider.overrideWithValue((id: me, name: 'Tôi')),
            chatRealtimeHubProvider.overrideWith((ref) {
              final h = hub ?? ChatRealtimeHub();
              ref.onDispose(h.dispose);
              return h;
            }),
            realtimeStatusProvider.overrideWith(
              (ref) => Stream.value(RealtimeStatus.disabled),
            ),
            sharedPreferencesProvider.overrideWithValue(prefs),
            chatSoundPlayerProvider.overrideWithValue(player),
          ],
          child: MaterialApp(
            home: const ChatRoomPage(roomId: 'r1'),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reduceMotion),
              child: child!,
            ),
          ),
        ),
      );
      if (settle) {
        await t.pumpAndSettle();
      } else {
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
      }
      return player;
    }

    ChatRoom direct({DateTime? lanReadAt, int lanRead = 3}) => roomOf(
      type: 'direct',
      members: [
        const ChatMember(
          userId: me,
          name: 'Tôi',
          role: 'member',
          lastReadSeq: 3,
        ),
        ChatMember(
          userId: lan,
          name: 'Trần Thị Lan',
          role: 'member',
          lastReadSeq: lanRead,
          lastReadAt: lanReadAt,
        ),
      ],
    );

    testWidgets('1 emoji → 56, 2–3 → 44 không bong bóng; 4 → bong bóng', (
      t,
    ) async {
      final api = FakeChatApi(
        messages: [
          msg(1, body: '👍'),
          msg(2, body: '👍🎉'),
          msg(3, body: '👍🎉🔥❤️'),
        ],
      );
      await pump(t, api);
      final big = t.widgetList<Text>(
        find.descendant(
          of: find.byKey(const Key('chat-big-emoji')),
          matching: find.byType(Text),
        ),
      );
      expect(big.map((x) => x.style?.fontSize), [56, 44]);
      expect(find.text('👍🎉🔥❤️'), findsOneWidget);
    });

    testWidgets('tin nhãn dán: ảnh 120, nhãn cho trình đọc', (t) async {
      final api = FakeChatApi(
        messages: [
          msg(1),
          ChatMessage.fromJson(
            msgJson(2, sticker: {'pack': 'meo', 'id': 'meo-02'}),
          ),
          msg(3),
        ],
      );
      await pump(t, api);
      expect(find.bySemanticsLabel('Nhãn dán: Cảm ơn'), findsOneWidget);
      final img = t.widget<Image>(
        find.descendant(
          of: find.byKey(const Key('chat-sticker')),
          matching: find.byType(Image),
        ),
      );
      expect((img.width, img.height), (120.0, 120.0));
    });

    testWidgets('1-1: Đã gửi → avatar người kia (nhãn Đã xem 10:31)', (
      t,
    ) async {
      final api = FakeChatApi(
        room: direct(lanRead: 2),
        messages: [
          msg(1),
          msg(2),
          msg(3, sender: me, body: 'Của tôi'),
        ],
      );
      await pump(t, api);
      expect(find.text('Đã gửi'), findsOneWidget);

      final readAt = DateTime.now().toUtc();
      api.theRoom = direct(lanRead: 3, lanReadAt: readAt);
      final c = ProviderScope.containerOf(t.element(find.byType(ChatRoomPage)));
      await c.read(chatThreadProvider('r1').notifier).load();
      await t.pumpAndSettle();
      expect(find.text('Đã xem ${ChatFormat.seenAt(readAt)}'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('chat-receipt')),
          matching: find.byType(OmniAvatar),
        ),
        findsOneWidget,
      );
      final label = 'Đã xem ${ChatFormat.seenAt(readAt)}';
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == label,
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      '1-1: người kia đã trả lời sau tin của tôi → không còn trạng thái',
      (t) async {
        final api = FakeChatApi(
          room: direct(lanRead: 3, lanReadAt: DateTime.now().toUtc()),
          messages: [
            msg(1, sender: me, body: 'Của tôi'),
            msg(2, sender: me, body: 'Của tôi nữa'),
            msg(3, body: 'Lan trả lời'),
          ],
        );
        await pump(t, api);
        expect(find.text('Đã gửi'), findsNothing);
        expect(find.textContaining('Đã xem'), findsNothing);
        expect(find.byKey(const Key('chat-receipt')), findsNothing);
      },
    );

    testWidgets('nhóm: avatar người đã xem → sheet Đã xem / Chưa xem', (
      t,
    ) async {
      final room = roomOf(
        members: const [
          ChatMember(userId: me, name: 'Tôi', role: 'owner', lastReadSeq: 3),
          ChatMember(
            userId: lan,
            name: 'Trần Thị Lan',
            role: 'member',
            lastReadSeq: 3,
          ),
          ChatMember(
            userId: hung,
            name: 'Phạm Văn Hùng',
            role: 'member',
            lastReadSeq: 3,
          ),
          ChatMember(
            userId: 'u-duc',
            name: 'Lê Minh Đức',
            role: 'member',
            lastReadSeq: 1,
          ),
        ],
      );
      final api = FakeChatApi(
        room: room,
        messages: [
          msg(1),
          msg(2),
          msg(3, sender: me, body: 'Xong chưa?'),
        ],
      );
      await pump(t, api);
      // Chỉ avatar người xem, không chữ "2 người đã xem".
      expect(find.text('2 người đã xem'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('chat-receipt')),
          matching: find.byType(OmniAvatar),
        ),
        findsNWidgets(2),
      );
      await t.tap(find.byKey(const Key('chat-receipt')));
      await t.pumpAndSettle();
      expect(find.text('ĐÃ XEM · 2'), findsOneWidget);
      expect(find.text('CHƯA XEM · 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-unseen-u-duc')), findsOneWidget);
    });

    testWidgets('đang soạn: đầu màn "Lan và 2 người…", ba chấm; stop ẩn ngay', (
      t,
    ) async {
      final api = FakeChatApi();
      await pump(t, api);
      final c = ProviderScope.containerOf(t.element(find.byType(ChatRoomPage)));
      final th = c.read(chatThreadProvider('r1').notifier);
      th.debugWhisper('typing', {'user_id': lan, 'name': 'Trần Thị Lan'});
      th.debugWhisper('typing', {'user_id': hung, 'name': 'Phạm Văn Hùng'});
      th.debugWhisper('typing', {'user_id': 'u-duc', 'name': 'Lê Minh Đức'});
      await t.pump();
      expect(find.text('Lan và 2 người đang soạn…'), findsOneWidget);
      expect(find.byKey(const Key('chat-typing')), findsOneWidget);
      th.debugWhisper('typing-stop', {'user_id': lan});
      th.debugWhisper('typing-stop', {'user_id': hung});
      th.debugWhisper('typing-stop', {'user_id': 'u-duc'});
      await t.pump();
      expect(find.byKey(const Key('chat-typing')), findsNothing);
      expect(find.text('3 người'), findsOneWidget);
    });

    testWidgets('☺ → bảng emoji: chèn emoji, ⌫ xoá một cụm, ⌨ quay lại', (
      t,
    ) async {
      await pump(t, FakeChatApi());
      await t.tap(find.byKey(const Key('chat-emoji-toggle')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('chat-emoji-panel')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('chat-emoji-😂')).first);
      await t.pump();
      final field = t.widget<TextField>(find.byKey(const Key('chat-input')));
      expect(field.controller!.text, '😂');
      // Gần đây nhớ theo máy.
      expect(prefs.getString(StorageKeys.chatRecentEmoji), '😂');
      await t.tap(find.byKey(const Key('chat-emoji-backspace')));
      await t.pump();
      expect(field.controller!.text, '');
      await t.tap(find.byKey(const Key('chat-emoji-toggle')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('chat-emoji-panel')), findsNothing);
    });

    testWidgets('Nhãn dán: chạm là gửi {kind:sticker}', (t) async {
      final api = FakeChatApi();
      await pump(t, api);
      await t.tap(find.byKey(const Key('chat-emoji-toggle')));
      await t.pumpAndSettle();
      await t.tap(find.text('Nhãn dán'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('chat-sticker-meo-05')));
      await t.pumpAndSettle();
      expect(
        api.sentStickers.single,
        const ChatStickerRef(pack: 'meo', id: 'meo-05'),
      );
      expect(prefs.getString(StorageKeys.chatRecentStickers), 'meo/meo-05');
      final art = t.widget<Semantics>(find.byKey(const Key('chat-sticker')));
      expect(art.properties.label, 'Nhãn dán: Xong');
    });

    testWidgets('nhấn giữ → "+" → thả 🔥; đủ 12 loại → câu riêng', (t) async {
      final api = FakeChatApi();
      await pump(t, api);
      await t.longPress(find.text('Tin 2'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('reaction-more')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('chat-emoji-search')), 'lửa');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('chat-emoji-🔥')));
      await t.pumpAndSettle();
      expect(api.reacts.last, ('m2', '🔥', true));

      api.failNextReact = const ValidationException(
        'Tin đã đủ 12 loại cảm xúc.',
        reason: ChatErrors.reactionLimit,
      );
      await t.longPress(find.text('Tin 3'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('reaction-choice-😮')));
      await t.pumpAndSettle();
      expect(
        find.text('Tin này đã đủ 12 loại cảm xúc. Chọn một loại đã có.'),
        findsOneWidget,
      );
    });

    testWidgets('tin tới phòng đang mở → ting; tắt âm thanh → im', (t) async {
      final hub = ChatRealtimeHub();
      final api = FakeChatApi();
      final player = await pump(t, api, hub: hub);
      hub.emit(
        ChatEvent('message.created', {'room_id': 'r1', 'message': msgJson(4)}),
      );
      await t.pumpAndSettle();
      expect(player.played, [ChatSound.incoming]);

      final c = ProviderScope.containerOf(t.element(find.byType(ChatRoomPage)));
      await c.read(chatSoundEnabledProvider.notifier).set(false);
      await t.pump(const Duration(seconds: 3));
      hub.emit(
        ChatEvent('message.created', {'room_id': 'r1', 'message': msgJson(5)}),
      );
      await t.pumpAndSettle();
      expect(player.played, [ChatSound.incoming]);
    });

    testWidgets('tìm: kéo đầu màn → ô tìm; gõ → 1/2, ˄ ˅; Huỷ về luồng', (
      t,
    ) async {
      final api = FakeChatApi(
        messages: [
          msg(1, body: 'Bộ búa cây U3'),
          msg(2, body: 'Tin giữa'),
          msg(3, body: 'búa Abel về chưa'),
        ],
      );
      await pump(t, api);
      await t.drag(find.text('Xưởng lên dây'), const Offset(0, 60));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('chat-search-field')), findsOneWidget);
      // Chưa gõ: gợi ý "Tin của" + chú thích không dấu.
      expect(find.byKey(const Key('chat-search-idle')), findsOneWidget);
      expect(
        find.text('Gõ từ 2 chữ. Không cần dấu: “bua” ra “búa”.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('chat-input')), findsNothing);

      await t.enterText(find.byKey(const Key('chat-search-field')), 'b');
      await t.pump(const Duration(milliseconds: 350));
      expect(api.searches, isEmpty); // dưới 2 chữ

      await t.enterText(find.byKey(const Key('chat-search-field')), 'búa');
      await t.pump(const Duration(milliseconds: 100));
      expect(api.searches, isEmpty); // còn chờ 300 ms
      await t.pump(const Duration(milliseconds: 250));
      await t.pumpAndSettle();
      expect(api.searches.last.$1, 'búa');
      expect(find.text('1/2'), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-hit-m3')), findsOneWidget);
      await t.tap(find.byKey(const Key('chat-search-older')));
      await t.pumpAndSettle();
      expect(find.text('2/2'), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-hit-m1')), findsOneWidget);
      await t.tap(find.byKey(const Key('chat-search-newer')));
      await t.pumpAndSettle();
      expect(find.text('1/2'), findsOneWidget);

      await t.tap(find.byKey(const Key('chat-search-cancel')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('chat-search-field')), findsNothing);
      expect(find.byKey(const Key('chat-input')), findsOneWidget);
    });

    testWidgets('tìm không có + lọc Ảnh: câu nói rõ + "Bỏ lọc Ảnh"', (t) async {
      final api = FakeChatApi();
      await pump(t, api);
      await t.drag(find.text('Xưởng lên dây'), const Offset(0, 60));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('chat-search-kind-image')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('chat-search-field')), 'bảo hành');
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(find.text('Không có ảnh khớp “bảo hành”'), findsOneWidget);
      expect(find.text('Đang lọc: Ảnh'), findsOneWidget);
      await t.tap(find.text('Bỏ lọc Ảnh'));
      await t.pumpAndSettle();
      expect(api.searchFilters.last, (null, null));
      expect(find.text('Không có tin khớp “bảo hành”'), findsOneWidget);
    });

    testWidgets('tìm lỗi mạng: "Chưa tìm được. Thử lại."', (t) async {
      final api = FakeChatApi()
        ..failNextSearch = const NetworkException('Mất mạng');
      await pump(t, api);
      await t.drag(find.text('Xưởng lên dây'), const Offset(0, 60));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('chat-search-field')), 'tin');
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(find.text('Chưa tìm được. Thử lại.'), findsOneWidget);
      await t.tap(find.text('Thử lại'));
      await t.pumpAndSettle();
      expect(find.text('1/3'), findsOneWidget);
    });
  });
}

class _SpyHub extends ChatRealtimeHub {
  final whispers = <String>[];

  /// `false` = kênh phòng chưa ký xong: whisper không đi.
  bool ready = true;

  @override
  bool whisper(String roomId, String event, Map<String, dynamic> data) {
    if (!ready) return false;
    whispers.add(event);
    return true;
  }
}

class _SpyPlayer implements ChatSoundPlayer {
  final played = <ChatSound>[];

  @override
  Future<void> play(ChatSound sound) async => played.add(sound);
}
