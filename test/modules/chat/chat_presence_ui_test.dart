import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:omni_app/modules/chat/application/chat_providers.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/data/chat_api.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';
import 'package:omni_app/modules/chat/presentation/chat_list_page.dart';
import 'package:omni_app/modules/chat/presentation/chat_room_page.dart';
import 'package:omni_app/modules/chat/routes.dart';

import 'chat_fakes.dart';

/// Giao diện "Ai đang hoạt động" (artifact duyệt 01/12/2026).
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  final opened = <String>[];

  Future<void> pump(
    WidgetTester t,
    Widget home, {
    required FakeChatApi api,
    Brightness brightness = Brightness.light,
  }) async {
    opened.clear();
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => home),
        GoRoute(
          path: '/chat/:id',
          name: ChatRoutes.room,
          builder: (_, s) {
            opened.add(s.pathParameters['id']!);
            return const Scaffold(body: Text('phòng'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          chatApiProvider.overrideWithValue(api),
          chatPermsProvider.overrideWithValue(
            const ChatPerms(available: true, canUse: true),
          ),
          chatMeProvider.overrideWithValue((id: me, name: 'Tôi')),
          chatRealtimeHubProvider.overrideWith((ref) {
            final hub = ChatRealtimeHub();
            ref.onDispose(hub.dispose);
            return hub;
          }),
          realtimeStatusProvider.overrideWith(
            (ref) => Stream.value(RealtimeStatus.disabled),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(brightness: brightness),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  FakeChatApi apiWithPeople() {
    final now = DateTime.now();
    return FakeChatApi()
      ..roomList = [
        roomOf(id: 'dm', type: 'direct', peerOnline: true),
        roomOf(id: 'g', name: 'Xưởng lên dây'),
      ]
      ..peopleList = [
        const ChatPerson(id: lan, name: 'Trần Thị Lan', online: true),
        ChatPerson(
          id: hung,
          name: 'Phạm Văn Hùng',
          lastSeenAt: now.subtract(const Duration(minutes: 5)),
        ),
        ChatPerson(
          id: 'u-tuan',
          name: 'Lê Minh Tuấn',
          lastSeenAt: now.subtract(const Duration(hours: 3)),
        ),
      ];
  }

  testWidgets('dải: đang hoạt động + viên "5 phút"; người cũ không vào', (
    t,
  ) async {
    await pump(t, const ChatListPage(), api: apiWithPeople());
    expect(find.byKey(const Key('chat-active-strip')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-active-$lan')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-active-$hung')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-active-u-tuan')), findsNothing);
    expect(find.text('5 phút'), findsOneWidget);
    // Hàng viên lọc ngay DƯỚI dải (ô tìm → dải → viên → danh sách).
    expect(find.text('Tất cả'), findsOneWidget);
    expect(find.text('Chưa đọc'), findsOneWidget);
    final stripBottom = t
        .getRect(find.byKey(const Key('chat-active-strip')))
        .bottom;
    final pillsTop = t.getRect(find.byKey(const Key('chat-list-filter'))).top;
    expect(pillsTop, greaterThanOrEqualTo(stripBottom - 0.5));
    expect(pillsTop - stripBottom, lessThan(12));
  });

  testWidgets('lọc Chưa đọc / Nhóm: ẩn dải, viên lên sát ô tìm', (t) async {
    await pump(t, const ChatListPage(), api: apiWithPeople());
    final pillsTopAll = t
        .getRect(find.byKey(const Key('chat-list-filter')))
        .top;
    await t.tap(find.byKey(const Key('chat-filter-groups')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('chat-active-strip')), findsNothing);
    expect(
      t.getRect(find.byKey(const Key('chat-list-filter'))).top,
      lessThan(pillsTopAll),
    );
    expect(find.text('Xưởng lên dây'), findsOneWidget);
    await t.tap(find.byKey(const Key('chat-filter-all')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('chat-active-strip')), findsOneWidget);
  });

  testWidgets('chạm dải: có phòng thì mở, chưa có thì tạo rồi mở', (t) async {
    final api = apiWithPeople();
    await pump(t, const ChatListPage(), api: api);
    await t.tap(find.byKey(const ValueKey('chat-active-$lan')));
    await t.pumpAndSettle();
    expect(opened, ['dm']);
    expect(api.directOpens, isEmpty);
    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('chat-active-$hung')));
    await t.pumpAndSettle();
    expect(api.directOpens, [hung]);
    expect(opened.last, 'dm-$hung');
  });

  testWidgets('không ai hoạt động / đã tắt: ẩn hẳn dải', (t) async {
    final api = FakeChatApi()..roomList = [roomOf(id: 'g')];
    await pump(t, const ChatListPage(), api: api);
    expect(find.byKey(const Key('chat-active-strip')), findsNothing);

    final hidden = apiWithPeople()..presenceVisible = false;
    await pump(t, const ChatListPage(), api: hidden);
    expect(find.byKey(const Key('chat-active-strip')), findsNothing);
    expect(find.byKey(const ValueKey('omni-avatar-online')), findsNothing);
  });

  testWidgets('dòng 1-1 có chấm; nút + mở thẳng "Nhóm mới"', (t) async {
    await pump(t, const ChatListPage(), api: apiWithPeople());
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-row-dm')),
        matching: find.byKey(const ValueKey('omni-avatar-online')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-row-g')),
        matching: find.byKey(const ValueKey('omni-avatar-online')),
      ),
      findsNothing,
    );
    await t.tap(find.byKey(const Key('chat-new')));
    await t.pumpAndSettle();
    expect(find.text('Nhóm mới'), findsWidgets);
    expect(find.textContaining('Tạo nhóm'), findsOneWidget);
  });

  testWidgets('chạm ô tìm: Đang hoạt động / Không hoạt động', (t) async {
    await pump(t, const ChatListPage(), api: apiWithPeople());
    await t.tap(find.byKey(const Key('chat-search')));
    await t.pumpAndSettle();
    expect(find.text('ĐANG HOẠT ĐỘNG · 1'), findsOneWidget);
    expect(find.text('KHÔNG HOẠT ĐỘNG'), findsOneWidget);
    expect(find.text('3 giờ trước'), findsOneWidget);
  });

  testWidgets('đầu phòng 1-1: "Đang hoạt động"; nhóm vẫn "N người"', (t) async {
    final api = FakeChatApi(room: roomOf(type: 'direct', peerOnline: true));
    await pump(t, const ChatRoomPage(roomId: 'r1'), api: api);
    expect(find.text('Đang hoạt động'), findsOneWidget);

    final seen = FakeChatApi(
      room: roomOf(
        type: 'direct',
        peerSeen: DateTime.now().subtract(const Duration(hours: 2)),
      ),
    );
    await pump(t, const ChatRoomPage(roomId: 'r1'), api: seen);
    expect(find.text('Hoạt động 2 giờ trước'), findsOneWidget);

    await pump(t, const ChatRoomPage(roomId: 'r1'), api: FakeChatApi());
    expect(find.text('3 người'), findsOneWidget);
  });

  testWidgets('tối: dải vẽ được, chấm vẫn có', (t) async {
    await pump(
      t,
      const ChatListPage(),
      api: apiWithPeople(),
      brightness: Brightness.dark,
    );
    expect(find.byKey(const ValueKey('omni-avatar-online')), findsWidgets);
    expect(t.takeException(), isNull);
  });
}
