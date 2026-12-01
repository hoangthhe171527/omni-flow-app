import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/tokens/contrast.dart';
import 'package:omni_app/design/tokens/omni_colors.dart';
import 'package:omni_app/modules/chat/application/chat_providers.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/application/chat_rooms_controller.dart';
import 'package:omni_app/modules/chat/application/chat_thread_controller.dart';
import 'package:omni_app/modules/chat/data/chat_api.dart';
import 'package:omni_app/modules/chat/domain/chat_backgrounds.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';
import 'package:omni_app/modules/chat/presentation/chat_info_page.dart';
import 'package:omni_app/modules/chat/presentation/widgets/chat_backdrop.dart';
import 'package:omni_app/modules/chat/presentation/widgets/chat_bubble.dart';

import 'chat_fakes.dart';

/// Nền chat "Chỉ mình tôi" (artifact "Nền chat", duyệt 01/12/2026): danh
/// mục tĩnh, lưu lạc quan + hoàn tác, mã lạ → Mặc định, sự kiện realtime
/// hai dạng, tương phản cao → Mặc định.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('Danh mục', () {
    test('10 mã khớp API / web, không trùng', () {
      expect(ChatBackgrounds.all.map((b) => b.code), [
        'macdinh',
        'suong',
        'nga',
        'reu',
        'hoanghon',
        'bien',
        'oaihuong',
        'khuong',
        'phim',
        'not',
      ]);
    });

    test('null / rỗng / mã lạ → Mặc định; Tương phản cao → Mặc định', () {
      expect(ChatBackgrounds.of(null).code, 'macdinh');
      expect(ChatBackgrounds.of('').code, 'macdinh');
      expect(ChatBackgrounds.of('anh').code, 'macdinh');
      expect(ChatBackgrounds.of('khuong').code, 'khuong');
      expect(
        ChatBackgrounds.effective('khuong', highContrast: true).code,
        'macdinh',
      );
      expect(ChatBackgrounds.wire('macdinh'), isNull);
      expect(ChatBackgrounds.wire('bien'), 'bien');
    });

    Color over(Color top, Color under) => Color.alphaBlend(top, under);

    test('chữ phụ ≥ 4,5:1 ở điểm xấu nhất của mọi nền, Sáng lẫn Tối', () {
      final fails = <String>[];
      for (final b in ChatBackgrounds.all) {
        for (final dark in [false, true]) {
          final s = b.shade(dark: dark);
          final style = ChatBackdropStyle(background: b, dark: dark);
          final List<(Color, Color)> pairs;
          if (b.needsPill) {
            // Viên nền trên nền trơn và trên nét hoạ tiết đậm nhất.
            final unders = [s.stops.first, over(s.pattern!, s.stops.first)];
            pairs = [
              for (final u in unders) (style.pillInk, over(style.pillColor, u)),
            ];
          } else {
            final meta = dark
                ? OmniColors.darkMutedForeground
                : OmniColors.mutedForeground;
            pairs = [for (final c in s.stops) (meta, c)];
          }
          for (final (fg, bg) in pairs) {
            final r = contrastRatio(fg, bg);
            if (r < 4.5) fails.add('${b.code} ${dark ? 'tối' : 'sáng'} $r');
          }
        }
      }
      expect(fails, isEmpty);
    });

    test('phòng đọc my_background; khoá vắng ≠ null', () {
      expect(roomOf(background: 'phim').myBackground, 'phim');
      expect(roomOf().myBackground, isNull);
      expect(ChatRoom.backgroundIn({'room_id': 'r1'}), (false, null));
      expect(ChatRoom.backgroundIn({'my_background': null}), (true, null));
      expect(ChatRoom.backgroundIn({'my_background': 'not'}), (true, 'not'));
    });
  });

  group('API', () {
    test('PATCH /rooms/{id}/me gửi đúng {background}', () async {
      final adapter = _Capture({
        'data': {'id': 'r1', 'my_background': 'bien'},
      });
      final api = ChatApi(ApiClient(Dio()..httpClientAdapter = adapter));
      expect(await api.setBackground('r1', 'bien'), 'bien');
      expect(adapter.method, 'PATCH');
      expect(adapter.path, endsWith('/chat/rooms/r1/me'));
      expect(adapter.body, {'background': 'bien'});

      // Mặc định: gửi null thật (không bỏ khoá).
      adapter.reply = {
        'data': {'id': 'r1', 'my_background': null},
      };
      expect(await api.setBackground('r1', null), isNull);
      expect(adapter.body, {'background': null});
    });

    test('phản hồi thiếu my_background → giữ mã đã gửi', () async {
      final adapter = _Capture({
        'data': {'id': 'r1'},
      });
      final api = ChatApi(ApiClient(Dio()..httpClientAdapter = adapter));
      expect(await api.setBackground('r1', 'nga'), 'nga');
    });
  });

  group('Lưu lạc quan', () {
    late FakeChatApi api;
    late ChatRealtimeHub hub;

    setUp(() {
      api = FakeChatApi();
      api.roomList = [api.theRoom];
      hub = ChatRealtimeHub();
    });
    tearDown(() => hub.dispose());

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 30));

    Future<(ChatThreadController, ChatRoomsController)> open() async {
      final rooms = ChatRoomsController(api, hub);
      final c = ChatThreadController(
        api: api,
        roomId: 'r1',
        myId: me,
        myName: 'Tôi',
        hub: hub,
        rooms: rooms,
      );
      await settle();
      return (c, rooms);
    }

    test('chọn → đổi ngay, PATCH mã đã chọn; Mặc định → null', () async {
      final (c, rooms) = await open();
      api.backgroundGate = Completer<void>();
      final f = c.setBackground('khuong');
      // Chưa có phản hồi mà luồng + danh sách đã đổi.
      expect(c.state.room!.myBackground, 'khuong');
      expect(rooms.state.rooms.single.myBackground, 'khuong');
      api.backgroundGate!.complete();
      await f;
      expect(api.backgrounds, ['khuong']);
      expect(c.state.room!.myBackground, 'khuong');

      api.backgroundGate = null;
      await c.setBackground('macdinh');
      expect(api.backgrounds, ['khuong', null]);
      expect(c.state.room!.myBackground, isNull);
      c.dispose();
      rooms.dispose();
    });

    test('API lỗi → về nền cũ ở luồng + danh sách, ném lại để báo', () async {
      api.theRoom = roomOf(background: 'nga');
      api.roomList = [api.theRoom];
      final (c, rooms) = await open();
      api.failBackground = const NetworkException('Mất mạng');
      await expectLater(
        c.setBackground('not'),
        throwsA(isA<NetworkException>()),
      );
      expect(c.state.room!.myBackground, 'nga');
      expect(rooms.state.rooms.single.myBackground, 'nga');
      c.dispose();
      rooms.dispose();
    });

    test('đọc lại phòng giữa lúc đang lưu không nháy về nền cũ', () async {
      final (c, rooms) = await open();
      api.backgroundGate = Completer<void>();
      final f = c.setBackground('phim');
      hub.emit(
        const ChatEvent('room.updated', {
          'room_id': 'r1',
          'room': {'name': 'Tên mới'},
        }),
      );
      await settle();
      expect(c.state.room!.myBackground, 'phim');
      api.backgroundGate!.complete();
      await f;
      c.dispose();
      rooms.dispose();
    });
  });

  group('Realtime chat.room.updated', () {
    late FakeChatApi api;
    late ChatRealtimeHub hub;

    setUp(() {
      api = FakeChatApi();
      api.roomList = [api.theRoom];
      hub = ChatRealtimeHub();
    });
    tearDown(() => hub.dispose());

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 30));

    test('dạng chỉ {room_id, my_background}: chỉ đổi nền, giữ tên / chưa '
        'đọc / tin cuối, không đọc lại phòng', () async {
      final rooms = ChatRoomsController(api, hub);
      final c = ChatThreadController(
        api: api,
        roomId: 'r1',
        myId: me,
        myName: 'Tôi',
        hub: hub,
        rooms: rooms,
      );
      await settle();
      final before = rooms.state.rooms.single;
      final reads = api.roomCalls;

      hub.emit(
        const ChatEvent('room.updated', {
          'room_id': 'r1',
          'my_background': 'hoanghon',
        }),
      );
      await settle();

      final after = rooms.state.rooms.single;
      expect(after.myBackground, 'hoanghon');
      expect(after.name, before.name);
      expect(after.unread, before.unread);
      expect(after.memberCount, before.memberCount);
      expect(after.lastMessage?.preview, before.lastMessage?.preview);
      expect(c.state.room!.myBackground, 'hoanghon');
      expect(c.state.room!.name, before.name);
      expect(c.state.room!.members, isNotEmpty);
      expect(api.roomCalls, reads, reason: 'không cần đọc lại phòng');

      // Về Mặc định từ máy khác.
      hub.emit(
        const ChatEvent('room.updated', {
          'room_id': 'r1',
          'my_background': null,
        }),
      );
      await settle();
      expect(rooms.state.rooms.single.myBackground, isNull);
      expect(c.state.room!.myBackground, isNull);
      c.dispose();
      rooms.dispose();
    });

    test('dạng đầy đủ (đổi tên): giữ nền, đọc lại phòng', () async {
      api.theRoom = roomOf(background: 'reu');
      api.roomList = [api.theRoom];
      final rooms = ChatRoomsController(api, hub);
      final c = ChatThreadController(
        api: api,
        roomId: 'r1',
        myId: me,
        myName: 'Tôi',
        hub: hub,
        rooms: rooms,
      );
      await settle();
      final reads = api.roomCalls;
      hub.emit(
        const ChatEvent('room.updated', {
          'room_id': 'r1',
          'room': {'name': 'Xưởng mới', 'member_count': 4},
        }),
      );
      await settle();
      final r = rooms.state.rooms.single;
      expect(r.name, 'Xưởng mới');
      expect(r.memberCount, 4);
      expect(r.myBackground, 'reu');
      expect(c.state.room!.myBackground, 'reu');
      expect(api.roomCalls, reads + 1);
      c.dispose();
      rooms.dispose();
    });
  });

  group('Màn', () {
    Future<FakeChatApi> pump(
      WidgetTester t, {
      String? background,
      bool highContrast = false,
      bool dark = false,
      Widget? home,
    }) async {
      final api = FakeChatApi(room: roomOf(background: background));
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
              final h = ChatRealtimeHub();
              ref.onDispose(h.dispose);
              return h;
            }),
          ],
          child: MaterialApp(
            theme: ThemeData(
              brightness: dark ? Brightness.dark : Brightness.light,
            ),
            home: home ?? const ChatInfoPage(roomId: 'r1'),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: true, highContrast: highContrast),
              child: child!,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      return api;
    }

    testWidgets('Thông tin → Nền chat → chọn → xem trước → Đặt nền', (t) async {
      final api = await pump(t);
      final row = find.byKey(const Key('chat-info-background'));
      await t.scrollUntilVisible(row, 100);
      expect(
        find.descendant(of: row, matching: find.text('Mặc định')),
        findsOneWidget,
      );
      await t.tap(row);
      await t.pumpAndSettle();

      // Lưới 10 ô, Mặc định đang chọn có ✓.
      expect(find.byKey(const Key('chat-bg-grid')), findsOneWidget);
      expect(find.byKey(const Key('chat-bg-check')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('chat-bg-khuong')));
      await t.pumpAndSettle();
      expect(find.text('Xem trước'), findsOneWidget);
      // Tin thật của phòng trên nền hoạ tiết.
      expect(find.text('Tin 3'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('chat-backdrop-khuong')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('chat-meta-pill')), findsWidgets);

      await t.tap(find.byKey(const Key('chat-bg-apply')));
      await t.pumpAndSettle();
      expect(api.backgrounds, ['khuong']);
      expect(find.byKey(const Key('chat-bg-grid')), findsNothing);
      expect(
        find.descendant(of: row, matching: find.text('Khuông nhạc')),
        findsOneWidget,
      );
    });

    testWidgets('Huỷ ở xem trước: không lưu', (t) async {
      final api = await pump(t);
      final row = find.byKey(const Key('chat-info-background'));
      await t.scrollUntilVisible(row, 100);
      await t.tap(row);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('chat-bg-bien')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('chat-bg-cancel')));
      await t.pumpAndSettle();
      expect(api.backgrounds, isEmpty);
      expect(find.byKey(const Key('chat-bg-grid')), findsOneWidget);
    });

    testWidgets('lưu lỗi → toast + dòng về nền cũ', (t) async {
      final api = await pump(t, background: 'nga');
      api.failBackground = const NetworkException('Không kết nối được');
      final row = find.byKey(const Key('chat-info-background'));
      await t.scrollUntilVisible(row, 100);
      await t.tap(row);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('chat-bg-not')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('chat-bg-apply')));
      await t.pumpAndSettle();
      expect(api.backgrounds, ['not']);
      expect(
        find.descendant(of: row, matching: find.text('Ngà')),
        findsOneWidget,
      );
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
    });

    testWidgets('mã lạ từ API → dòng ghi Mặc định', (t) async {
      await pump(t, background: 'anh-cu');
      final row = find.byKey(const Key('chat-info-background'));
      await t.scrollUntilVisible(row, 100);
      expect(
        find.descendant(of: row, matching: find.text('Mặc định')),
        findsOneWidget,
      );
    });

    Widget thread() => Builder(
      builder: (context) => Scaffold(
        body: ChatBackdrop(
          code: 'phim',
          child: ListView(
            children: [
              const ChatDayStamp(text: '10:40'),
              ChatBubble(message: msg(1), outbound: false, myId: me),
            ],
          ),
        ),
      ),
    );

    testWidgets('luồng có nền: bong bóng nhận card + viền 0,5 (Sáng)', (
      t,
    ) async {
      await pump(t, home: thread());
      expect(find.byKey(const ValueKey('chat-backdrop-phim')), findsOneWidget);
      expect(find.byKey(const Key('chat-meta-pill')), findsOneWidget);
      final boxes = t
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((b) => b.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.color == OmniColors.card && d.border != null);
      expect(boxes, isNotEmpty);
    });

    testWidgets('Tối: bong bóng nhận giữ #2C2C2E, không viền', (t) async {
      await pump(t, home: thread(), dark: true);
      final boxes = t
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((b) => b.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.color == OmniColors.darkMuted);
      expect(boxes, isNotEmpty);
      expect(boxes.every((d) => d.border == null), isTrue);
    });

    testWidgets('Tương phản cao → Mặc định, không lớp nền', (t) async {
      await pump(t, home: thread(), highContrast: true);
      expect(find.byKey(const ValueKey('chat-backdrop-phim')), findsNothing);
      expect(find.byType(ChatBackdropScope), findsNothing);
      expect(find.byKey(const Key('chat-meta-pill')), findsNothing);
    });
  });
}

/// Bắt lượt gọi Dio: phương thức, đường dẫn, thân; trả [reply].
class _Capture implements HttpClientAdapter {
  _Capture(this.reply);

  Map<String, dynamic> reply;
  String? method;
  String? path;
  Object? body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    method = options.method;
    path = options.uri.path;
    final data = options.data;
    body = data is String ? jsonDecode(data) : data;
    return ResponseBody.fromString(
      jsonEncode(reply),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
