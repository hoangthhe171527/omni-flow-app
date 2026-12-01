import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:omni_app/modules/chat/application/chat_providers.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/application/chat_search_controller.dart';
import 'package:omni_app/modules/chat/application/chat_thread_controller.dart';
import 'package:omni_app/modules/chat/data/chat_api.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';
import 'package:omni_app/modules/chat/presentation/chat_info_page.dart';
import 'package:omni_app/modules/chat/presentation/chat_room_page.dart';
import 'package:omni_app/modules/chat/routes.dart';

import 'chat_fakes.dart';

/// Tìm tin trong phòng, cuộn tới tin cũ, quản trị nhóm (bớt người, chuyển
/// quyền), "phòng đang mở" cho push tiền cảnh.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 30));

  List<ChatMessage> many(int n) => [
    for (var i = 1; i <= n; i++)
      msg(i, body: i == 3 ? 'Giao cây Yamaha U3H' : 'Tin $i'),
  ];

  group('Tìm tin', () {
    test('tìm → mới nhất trước; trang sau gửi before_seq', () async {
      final api = FakeChatApi(
        messages: [
          msg(1, body: 'Giao cây'),
          msg(2, body: 'giao hàng'),
          msg(3, body: 'Khác'),
          msg(4, body: 'GIAO xe 2'),
        ],
      )..searchPageSize = 2;
      final c = ChatSearchController(api, 'r1');
      await c.search('giao');
      expect(c.state.results.map((m) => m.seq), [4, 2]);
      expect(c.state.hasMore, isTrue);
      await c.loadMore();
      expect(api.searches.last, ('giao', 2));
      expect(c.state.results.map((m) => m.seq), [4, 2, 1]);
      expect(c.state.hasMore, isFalse);
      c.dispose();
    });

    test('ô trống → xoá kết quả; không khớp → rỗng', () async {
      final c = ChatSearchController(FakeChatApi(), 'r1');
      await c.search('khong-co');
      expect(c.state.results, isEmpty);
      expect(c.state.loading, isFalse);
      await c.search('  ');
      expect(c.state.query, '');
      c.dispose();
    });

    test('ensureLoaded: nạp tin cũ (before_seq) tới khi có seq cần', () async {
      final api = FakeChatApi(messages: many(9))..latestLimit = 3;
      final hub = ChatRealtimeHub();
      final c = ChatThreadController(
        api: api,
        roomId: 'r1',
        myId: me,
        hub: hub,
      );
      await settle();
      expect(c.state.firstSeq, 7);
      expect(await c.ensureLoaded(3), isTrue);
      expect(api.beforeCalls, isNotEmpty);
      expect(c.state.messages.any((m) => m.seq == 3), isTrue);
      c.dispose();
      hub.dispose();
    });
  });

  group('màn', () {
    Future<ProviderContainer> pump(
      WidgetTester t,
      Widget home,
      FakeChatApi api, {
      String? photo = 'C:/tmp/anh-nhom.jpg',
    }) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final container = ProviderContainer(
        overrides: [
          chatApiProvider.overrideWithValue(api),
          chatPermsProvider.overrideWithValue(
            const ChatPerms(available: true, canUse: true),
          ),
          chatMeProvider.overrideWithValue((id: me, name: 'Tôi')),
          chatPickGroupPhotoProvider.overrideWithValue(() async => photo),
          chatRealtimeHubProvider.overrideWith((ref) {
            final hub = ChatRealtimeHub();
            ref.onDispose(hub.dispose);
            return hub;
          }),
          realtimeStatusProvider.overrideWith(
            (ref) => Stream.value(RealtimeStatus.disabled),
          ),
        ],
      );
      addTearDown(container.dispose);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: home),
        ),
      );
      await t.pumpAndSettle();
      return container;
    }

    testWidgets('mở phòng → "phòng đang mở" = phòng đó', (t) async {
      final c = await pump(t, const ChatRoomPage(roomId: 'r1'), FakeChatApi());
      expect(c.read(openChatRoomProvider), 'r1');
    });

    testWidgets('mở với tin cũ (chuông / tìm) → nạp tới seq, tin hiện ra', (
      t,
    ) async {
      final api = FakeChatApi(messages: many(40))..latestLimit = 10;
      await pump(
        t,
        const ChatRoomPage(roomId: 'r1', focusMessageId: 'm3', focusSeq: 3),
        api,
      );
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(api.beforeCalls, isNotEmpty);
      expect(find.text('Giao cây Yamaha U3H'), findsOneWidget);
    });

    testWidgets('Tìm tin từ Thông tin: về cuộc trò chuyện ở chế độ tìm', (
      t,
    ) async {
      final api = FakeChatApi(messages: many(5));
      Object? result;
      await pump(
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<Object>(
                MaterialPageRoute(
                  builder: (_) => const ChatInfoPage(roomId: 'r1'),
                ),
              );
            },
            child: const Text('mở'),
          ),
        ),
        api,
      );
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('chat-info-search')));
      await t.pumpAndSettle();
      expect(result, ChatRoutes.searchResult);
    });

    testWidgets('quản trị: chạm thành viên → Bớt / Chuyển quyền (hỏi lại)', (
      t,
    ) async {
      final api = FakeChatApi();
      await pump(t, const ChatInfoPage(roomId: 'r1'), api);
      await t.tap(find.byKey(const ValueKey('chat-member-$hung')));
      await t.pumpAndSettle();
      expect(find.text('Nhắn riêng'), findsOneWidget);
      expect(find.text('Chuyển quyền quản trị'), findsOneWidget);
      await t.tap(find.text('Bớt khỏi nhóm'));
      await t.pumpAndSettle();
      expect(find.textContaining('Bớt Phạm Văn Hùng'), findsOneWidget);
      expect(api.removed, isEmpty, reason: 'chưa xác nhận thì chưa bớt');
      await t.tap(find.text('Bớt khỏi nhóm').last);
      await t.pumpAndSettle();
      expect(api.removed, [hung]);

      await t.tap(find.byKey(const ValueKey('chat-member-$lan')));
      await t.pumpAndSettle();
      await t.tap(find.text('Chuyển quyền quản trị'));
      await t.pumpAndSettle();
      await t.tap(find.text('Chuyển quyền'));
      await t.pumpAndSettle();
      expect(api.owners, [lan]);
    });

    testWidgets('thành viên thường: chỉ "Nhắn riêng"', (t) async {
      final api = FakeChatApi()
        ..theRoom = ChatRoom.fromJson({
          'id': 'r1',
          'type': 'group',
          'name': 'Xưởng lên dây',
          'seq': 3,
          'last_read_seq': 3,
          'unread': 0,
          'my_role': 'member',
          'members': [
            {
              'user_id': me,
              'name': 'Tôi',
              'role': 'member',
              'last_read_seq': 3,
            },
            {
              'user_id': lan,
              'name': 'Trần Thị Lan',
              'role': 'owner',
              'last_read_seq': 3,
            },
          ],
        });
      await pump(t, const ChatInfoPage(roomId: 'r1'), api);
      expect(find.byKey(const Key('chat-info-add')), findsNothing);
      await t.tap(find.byKey(const ValueKey('chat-member-$lan')));
      await t.pumpAndSettle();
      expect(find.text('Nhắn riêng'), findsOneWidget);
      expect(find.text('Chuyển quyền quản trị'), findsNothing);
      expect(find.text('Bớt khỏi nhóm'), findsNothing);
    });

    ChatRoom withPhoto(String? url) => ChatRoom.fromJson({
      'id': 'r1',
      'type': 'group',
      'name': 'Xưởng lên dây',
      'avatar': url,
      'seq': 3,
      'last_read_seq': 3,
      'unread': 0,
      'my_role': 'owner',
      'members': [
        {'user_id': me, 'name': 'Tôi', 'role': 'owner', 'last_read_seq': 3},
        {
          'user_id': lan,
          'name': 'Trần Thị Lan',
          'role': 'member',
          'last_read_seq': 3,
        },
      ],
    });

    testWidgets('quản trị: chạm avatar → Chọn ảnh nhóm → tải tệp đã chọn', (
      t,
    ) async {
      final api = FakeChatApi()..theRoom = withPhoto(null);
      await pump(t, const ChatInfoPage(roomId: 'r1'), api);
      await t.tap(find.byKey(const Key('chat-photo')));
      await t.pumpAndSettle();
      expect(find.text('Chọn ảnh nhóm'), findsOneWidget);
      expect(find.text('Xoá ảnh'), findsNothing, reason: 'chưa có ảnh');
      await t.tap(find.text('Chọn ảnh nhóm'));
      await t.pumpAndSettle();
      expect(api.photos, ['C:/tmp/anh-nhom.jpg']);
    });

    testWidgets('huỷ chọn ảnh → không tải', (t) async {
      final api = FakeChatApi()..theRoom = withPhoto(null);
      await pump(t, const ChatInfoPage(roomId: 'r1'), api, photo: null);
      await t.tap(find.byKey(const Key('chat-photo')));
      await t.pumpAndSettle();
      await t.tap(find.text('Chọn ảnh nhóm'));
      await t.pumpAndSettle();
      expect(api.photos, isEmpty);
    });

    testWidgets('API từ chối ảnh (422) → toast câu của API', (t) async {
      final api = FakeChatApi()
        ..theRoom = withPhoto(null)
        ..failPhoto = const ValidationException('Ảnh nhóm tối đa 5 MB.');
      await pump(t, const ChatInfoPage(roomId: 'r1'), api);
      await t.tap(find.byKey(const Key('chat-photo')));
      await t.pumpAndSettle();
      await t.tap(find.text('Chọn ảnh nhóm'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Ảnh nhóm tối đa 5 MB.'), findsOneWidget);
      expect(api.photos, isEmpty);
    });

    testWidgets('có ảnh: Xoá ảnh hỏi lại rồi mới xoá', (t) async {
      final api = FakeChatApi()..theRoom = withPhoto('https://x/a.jpg');
      await pump(t, const ChatInfoPage(roomId: 'r1'), api);
      await t.tap(find.byKey(const Key('chat-photo')));
      await t.pumpAndSettle();
      expect(find.text('Đổi ảnh nhóm'), findsOneWidget);
      await t.tap(find.text('Xoá ảnh'));
      await t.pumpAndSettle();
      expect(api.photoRemovals, 0, reason: 'chưa xác nhận');
      await t.tap(find.text('Xoá ảnh').last);
      await t.pumpAndSettle();
      expect(api.photoRemovals, 1);
    });

    testWidgets('thành viên thường: avatar không chạm được', (t) async {
      final api = FakeChatApi()
        ..theRoom = ChatRoom.fromJson({
          ...{
            'id': 'r1',
            'type': 'group',
            'name': 'Xưởng lên dây',
            'seq': 3,
            'last_read_seq': 3,
            'unread': 0,
            'my_role': 'member',
          },
        });
      await pump(t, const ChatInfoPage(roomId: 'r1'), api);
      expect(find.byKey(const Key('chat-photo')), findsNothing);
    });
  });
}
