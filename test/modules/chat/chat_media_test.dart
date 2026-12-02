import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:omni_app/modules/chat/application/chat_media_controller.dart';
import 'package:omni_app/modules/chat/application/chat_providers.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/data/chat_api.dart';
import 'package:omni_app/modules/chat/domain/chat_media.dart';
import 'package:omni_app/modules/chat/presentation/chat_info_page.dart';
import 'package:omni_app/modules/chat/presentation/chat_media_page.dart';
import 'package:omni_app/modules/chat/presentation/chat_room_page.dart';
import 'package:omni_app/modules/chat/presentation/widgets/chat_media_parts.dart';
import 'package:omni_app/modules/chat/routes.dart';

import 'chat_fakes.dart';

/// 02/12/2026 10:18 giờ VN.
const _at = '2026-12-02T03:18:00Z';

Map<String, dynamic> _base(int seq, String suffix, String at, String? name) => {
  'id': 'm$seq:$suffix',
  'message_id': 'm$seq',
  'seq': seq,
  'sender': {'id': lan, 'name': name, 'avatar': null},
  'created_at': at,
};

Map<String, dynamic> imageJson(
  int seq, {
  String mime = 'image/jpeg',
  bool expired = false,
  int? duration,
  String at = _at,
}) => {
  ..._base(seq, 'a$seq', at, 'Trần Thị Lan'),
  'attachment': {
    'id': 'a$seq',
    'name': 'anh-$seq.jpg',
    'mime': mime,
    'size': 120000,
    'thumb_url': expired ? 'https://cdn.test/t$seq.jpg' : null,
    'url': expired ? null : 'https://cdn.test/a$seq.jpg',
    'expired': expired,
    'expires_at': null,
    'duration_s': duration,
    'width': null,
    'height': null,
  },
  'link': null,
};

Map<String, dynamic> fileJson(
  int seq,
  String name,
  int size, {
  bool expired = false,
  String at = _at,
}) => {
  ..._base(seq, 'f$seq', at, 'Trần Thị Lan'),
  'attachment': {
    'id': 'f$seq',
    'name': name,
    'mime': 'application/pdf',
    'size': size,
    'thumb_url': null,
    'url': expired ? null : 'https://cdn.test/$name',
    'expired': expired,
    'expires_at': null,
    'duration_s': null,
    'width': null,
    'height': null,
  },
  'link': null,
};

Map<String, dynamic> linkJson(
  int seq,
  String url,
  String host,
  String path, {
  String? title,
}) => {
  ..._base(seq, '0', _at, 'Trần Thị Lan'),
  'attachment': null,
  'link': {'url': url, 'host': host, 'path': path, 'title': title},
};

/// Trình xem có vòng quay tải ảnh (không bao giờ "settle").
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('hợp đồng /media', () {
    test('đọc đủ khoá; attachment / link null; người gửi thiếu tên', () {
      final img = ChatMediaItem.fromJson(imageJson(5, duration: 42));
      expect(img.messageId, 'm5');
      expect(img.seq, 5);
      expect(img.link, isNull);
      expect(img.file!.url, 'https://cdn.test/a5.jpg');
      expect(img.file!.durationS, 42);
      expect(img.file!.width, isNull);
      expect(img.createdAt, DateTime.utc(2026, 12, 2, 3, 18));

      final exp = ChatMediaItem.fromJson(imageJson(6, expired: true));
      expect(exp.file!.expired, isTrue);
      expect(exp.file!.url, '');
      expect(exp.file!.thumbUrl, 'https://cdn.test/t6.jpg');
      expect(exp.file!.openable, isFalse);

      final link = ChatMediaItem.fromJson({
        ...linkJson(
          7,
          'https://ghn.vn/tra-cuu?ma=1',
          'ghn.vn',
          '/tra-cuu?ma=1',
        ),
        'sender': {'id': hung, 'name': null, 'avatar': null},
      });
      expect(link.file, isNull);
      expect(link.link!.label, 'ghn.vn/tra-cuu?ma=1');
      expect(link.sender, 'Thành viên');
    });

    test('chữ: dung lượng VN, tháng theo giờ VN, thời lượng, đuôi', () {
      expect(ChatMediaFormat.size(2516582), '2,4 MB');
      expect(ChatMediaFormat.size(50960793), '48,6 MB');
      expect(ChatMediaFormat.size(839680), '820 KB');
      expect(ChatMediaFormat.size(0), '');
      // 30/11 18:00 UTC = 01/12 01:00 giờ VN.
      expect(
        ChatMediaFormat.month(DateTime.utc(2026, 11, 30, 18)),
        'Tháng 12/2026',
      );
      expect(ChatMediaFormat.duration(42), '0:42');
      expect(ChatMediaFormat.duration(3725), '1:02:05');
      expect(
        ChatMediaFile.fromJson(const {'name': 'Bao-gia.docx'}).ext,
        'DOCX',
      );
    });
  });

  group('controller', () {
    test('trang đầu rồi trang sau gửi before = next_before', () async {
      final api = FakeChatApi()
        ..mediaPageSize = 2
        ..mediaJson[ChatMediaKind.file] = [
          fileJson(9, 'a.pdf', 1),
          fileJson(8, 'b.pdf', 1),
          fileJson(7, 'c.pdf', 1),
        ];
      final c = ChatMediaController(api, 'r1', ChatMediaKind.file);
      await Future<void>.delayed(Duration.zero);
      expect(c.state.items.map((i) => i.seq), [9, 8]);
      expect(c.state.nextBefore, 8);
      expect(api.mediaCalls.first, (ChatMediaKind.file, null, '', 60));
      await c.loadMore();
      expect(api.mediaCalls.last.$2, 8);
      expect(c.state.items.map((i) => i.seq), [9, 8, 7]);
      expect(c.state.hasMore, isFalse);
      c.dispose();
    });

    test('tìm gửi q (tệp); tab ảnh bỏ q', () async {
      final api = FakeChatApi()
        ..mediaJson[ChatMediaKind.file] = [
          fileJson(9, 'Bao-gia.pdf', 1),
          fileJson(8, 'Hop-dong.pdf', 1),
        ];
      final c = ChatMediaController(api, 'r1', ChatMediaKind.file);
      await c.search(' bao ');
      expect(api.mediaCalls.last.$3, 'bao');
      expect(c.state.items.single.file!.name, 'Bao-gia.pdf');

      final img = ChatMediaController(api, 'r1', ChatMediaKind.image);
      await img.search('bao');
      expect(api.mediaCalls.last.$3, '');
      c.dispose();
      img.dispose();
    });

    test('trang rỗng mà còn trang sau → nạp tiếp', () async {
      final api = _HopApi();
      final c = ChatMediaController(api, 'r1', ChatMediaKind.link);
      await Future<void>.delayed(Duration.zero);
      expect(api.befores, [null, 50]);
      expect(c.state.items, hasLength(1));
      c.dispose();
    });

    test('lỗi mạng → error; load lại → có dữ liệu', () async {
      final api = FakeChatApi()
        ..mediaError = const NetworkException('Mất mạng.');
      final c = ChatMediaController(api, 'r1', ChatMediaKind.image);
      await Future<void>.delayed(Duration.zero);
      expect(c.state.error, isA<NetworkException>());
      api
        ..mediaError = null
        ..mediaJson[ChatMediaKind.image] = [imageJson(3)];
      await c.load();
      expect(c.state.error, isNull);
      expect(c.state.items, hasLength(1));
      c.dispose();
    });
  });

  group('màn', () {
    Future<ProviderContainer> pump(
      WidgetTester t,
      Widget home,
      FakeChatApi api,
    ) async {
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

    /// Nút "mở" đẩy [page]; trả hàm đọc kết quả `pop`.
    Future<Object? Function()> pushed(
      WidgetTester t,
      FakeChatApi api,
      Widget page,
    ) async {
      Object? result;
      await pump(
        t,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await Navigator.of(
                  context,
                ).push<Object>(MaterialPageRoute(builder: (_) => page));
              },
              child: const Text('mở'),
            ),
          ),
        ),
        api,
      );
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      return () => result;
    }

    testWidgets('Ảnh và video: lưới, video có thời lượng, ảnh hết hạn mờ', (
      t,
    ) async {
      final api = FakeChatApi()
        ..mediaJson[ChatMediaKind.image] = [
          imageJson(10, mime: 'video/mp4', duration: 42),
          imageJson(9),
          imageJson(8, expired: true),
          imageJson(2, at: '2026-11-10T03:00:00Z'),
        ];
      await pump(t, const ChatMediaPage(roomId: 'r1'), api);
      expect(find.text('THÁNG 12/2026'), findsOneWidget);
      expect(find.text('THÁNG 11/2026'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('chat-media-tile-m9:a9')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('chat-media-video')), findsOneWidget);
      expect(find.text('0:42'), findsOneWidget);
      expect(find.byKey(const Key('chat-media-expired')), findsOneWidget);
      // Ảnh không có ô tìm.
      expect(find.byKey(const Key('chat-media-q')), findsNothing);
      expect(find.text('Bản gốc giữ 30 ngày trên máy chủ'), findsOneWidget);
    });

    testWidgets('trình xem mở đúng ô; "Đi tới tin nhắn" trả đúng tin', (
      t,
    ) async {
      final api = FakeChatApi()
        ..mediaJson[ChatMediaKind.image] = [
          imageJson(10, mime: 'video/mp4'),
          imageJson(9),
          imageJson(8),
          imageJson(7),
        ];
      final result = await pushed(t, api, const ChatMediaPage(roomId: 'r1'));
      await t.tap(find.byKey(const ValueKey('chat-media-tile-m8:a8')));
      await settle(t);
      expect(find.byKey(const ValueKey('omni-image-viewer')), findsOneWidget);
      // Video không vào trình xem: 3 ảnh, ô đã chạm là ảnh thứ 2.
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.text('Trần Thị Lan'), findsOneWidget);
      expect(find.text('02/12/2026 · 10:18'), findsOneWidget);
      expect(find.byKey(const Key('omni-image-viewer-save')), findsOneWidget);
      await t.tap(find.byKey(const Key('omni-image-viewer-action')));
      await settle(t);
      expect(result(), const ChatJumpTo('m8', 8));
    });

    testWidgets('Tệp: tên đủ, dung lượng VN, hết hạn ghi rõ; ⋯ → Đi tới tin', (
      t,
    ) async {
      final api = FakeChatApi()
        ..mediaJson[ChatMediaKind.file] = [
          fileJson(9, 'Bao-gia-thay-bua-Kawai-KU5-sau-tan-trang.pdf', 2516582),
          fileJson(4, 'Hop-dong-NK.pdf', 3984588, expired: true),
        ];
      final result = await pushed(
        t,
        api,
        const ChatMediaPage(roomId: 'r1', initialKind: ChatMediaKind.file),
      );
      expect(
        find.text('Bao-gia-thay-bua-Kawai-KU5-sau-tan-trang.pdf'),
        findsOneWidget,
      );
      expect(
        find.textContaining('2,4 MB · Trần Thị Lan · 02/12/2026'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Đã hết hạn trên máy chủ · 02/12/2026'),
        findsOneWidget,
      );
      expect(find.text('PDF'), findsNWidgets(2));
      await t.tap(find.byTooltip('Tuỳ chọn cho Hop-dong-NK.pdf'));
      await t.pumpAndSettle();
      // Hết hạn: không còn "Lưu về máy".
      expect(find.byKey(const Key('chat-media-save')), findsNothing);
      await t.tap(find.byKey(const Key('chat-media-goto')));
      await t.pumpAndSettle();
      expect(result(), const ChatJumpTo('m4', 4));
    });

    testWidgets('Tệp: gõ tìm → gửi q sau khi ngừng gõ', (t) async {
      final api = FakeChatApi()
        ..mediaJson[ChatMediaKind.file] = [
          fileJson(9, 'Bao-gia.pdf', 1),
          fileJson(8, 'Hop-dong.pdf', 1),
        ];
      await pump(
        t,
        const ChatMediaPage(roomId: 'r1', initialKind: ChatMediaKind.file),
        api,
      );
      expect(find.text('Tìm tên tệp'), findsOneWidget);
      await t.enterText(find.byKey(const Key('chat-media-q')), 'hop');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(api.mediaCalls.last.$3, 'hop');
      expect(find.text('Hop-dong.pdf'), findsOneWidget);
      expect(find.text('Bao-gia.pdf'), findsNothing);
    });

    testWidgets('Liên kết: tiêu đề nếu có, không thì host + đường dẫn', (
      t,
    ) async {
      final api = FakeChatApi()
        ..mediaJson[ChatMediaKind.link] = [
          linkJson(
            9,
            'https://docs.google.com/spreadsheets/d/1xK/edit',
            'docs.google.com',
            '/spreadsheets/d/1xK/edit',
            title: 'Kiểm kê Kho B',
          ),
          linkJson(8, 'https://ghn.vn/tra-cuu?ma=G', 'ghn.vn', '/tra-cuu?ma=G'),
        ];
      await pump(t, const ChatMediaPage(roomId: 'r1'), api);
      // Phông kiểm thử rộng: viên cuối nằm ngoài khung → cuộn hàng viên tới.
      await t.ensureVisible(find.text('Liên kết'));
      await t.tap(find.text('Liên kết'));
      await t.pumpAndSettle();
      expect(find.text('Tìm liên kết'), findsOneWidget);
      expect(find.text('Kiểm kê Kho B'), findsOneWidget);
      expect(
        find.textContaining(
          'docs.google.com/spreadsheets/d/1xK/edit · Trần Thị Lan · 02/12/2026',
        ),
        findsOneWidget,
      );
      expect(find.text('ghn.vn/tra-cuu?ma=G'), findsOneWidget);
      expect(
        find.textContaining('Trần Thị Lan · 02/12/2026'),
        findsNWidgets(2),
      );
    });

    testWidgets('trống từng mục: Gửi ảnh / Gửi tệp / Về cuộc trò chuyện', (
      t,
    ) async {
      final api = FakeChatApi();
      var result = await pushed(t, api, const ChatMediaPage(roomId: 'r1'));
      expect(find.text('Chưa có ảnh hay video'), findsOneWidget);
      await t.tap(find.text('Gửi ảnh'));
      await t.pumpAndSettle();
      expect(result(), const ChatComposeRequest(image: true));

      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      await t.tap(find.text('Tệp'));
      await t.pumpAndSettle();
      expect(find.text('Chưa có tệp'), findsOneWidget);
      await t.tap(find.text('Gửi tệp'));
      await t.pumpAndSettle();
      expect(result(), const ChatComposeRequest(image: false));

      result = await pushed(
        t,
        api,
        const ChatMediaPage(roomId: 'r1', initialKind: ChatMediaKind.link),
      );
      expect(find.text('Chưa có liên kết'), findsOneWidget);
      await t.tap(find.text('Về cuộc trò chuyện'));
      await t.pumpAndSettle();
      expect(result(), ChatRoutes.roomResult);
    });

    testWidgets('lỗi mạng → Chưa tải được + Thử lại', (t) async {
      final api = FakeChatApi()
        ..mediaError = const NetworkException('Mất mạng.');
      await pump(t, const ChatMediaPage(roomId: 'r1'), api);
      expect(find.text('Chưa tải được'), findsOneWidget);
      api
        ..mediaError = null
        ..mediaJson[ChatMediaKind.image] = [imageJson(3)];
      await t.tap(find.text('Thử lại'));
      await t.pumpAndSettle();
      expect(find.text('Chưa tải được'), findsNothing);
      expect(
        find.byKey(const ValueKey('chat-media-tile-m3:a3')),
        findsOneWidget,
      );
    });

    testWidgets('không còn là thành viên (404) → báo + về', (t) async {
      final api = FakeChatApi()
        ..mediaError = const NotFoundException('Không tìm thấy');
      await pushed(t, api, const ChatMediaPage(roomId: 'r1'));
      expect(find.byType(ChatMediaPage), findsNothing);
      expect(
        find.text('Bạn không còn trong cuộc trò chuyện này'),
        findsOneWidget,
      );
    });

    testWidgets('cuộn tới cuối → nạp trang sau theo next_before', (t) async {
      final api = FakeChatApi()
        ..mediaPageSize = 30
        ..mediaJson[ChatMediaKind.image] = [
          for (var s = 60; s >= 1; s--) imageJson(s),
        ];
      await pump(t, const ChatMediaPage(roomId: 'r1'), api);
      expect(api.mediaCalls, hasLength(1));
      await t.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await t.pumpAndSettle();
      expect(api.mediaCalls.last.$2, 31);
    });

    testWidgets('Thông tin: cả ba rỗng → không nhóm nào', (t) async {
      await pump(t, const ChatInfoPage(roomId: 'r1'), FakeChatApi());
      expect(find.byKey(const Key('chat-info-media-images')), findsNothing);
      expect(find.byKey(const Key('chat-info-media-files')), findsNothing);
      expect(find.byKey(const Key('chat-info-media-links')), findsNothing);
      expect(find.text('Xem tất cả'), findsNothing);
    });

    testWidgets('Thông tin: có tệp thì chỉ hiện TỆP (2 dòng)', (t) async {
      final api = FakeChatApi()
        ..mediaJson[ChatMediaKind.file] = [
          fileJson(9, 'a.pdf', 2516582),
          fileJson(8, 'b.pdf', 1),
          fileJson(7, 'c.pdf', 1),
        ];
      await pump(t, const ChatInfoPage(roomId: 'r1'), api);
      expect(find.byKey(const Key('chat-info-media-files')), findsOneWidget);
      expect(find.byKey(const Key('chat-info-media-images')), findsNothing);
      expect(find.byKey(const Key('chat-info-media-links')), findsNothing);
      expect(find.text('TỆP'), findsOneWidget);
      // 2 dòng gần nhất; dòng phụ gọn (không người gửi).
      expect(find.text('a.pdf'), findsOneWidget);
      expect(find.text('b.pdf'), findsOneWidget);
      expect(find.text('c.pdf'), findsNothing);
      expect(find.textContaining('2,4 MB · 02/12/2026'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('chat-info-media-all-file')),
        findsOneWidget,
      );
    });

    testWidgets('Thông tin: dải 4 ô; chạm ô → trình xem → Đi tới tin nhắn', (
      t,
    ) async {
      final api = FakeChatApi()
        ..mediaJson[ChatMediaKind.image] = [
          for (var s = 9; s >= 4; s--) imageJson(s),
        ];
      final result = await pushed(t, api, const ChatInfoPage(roomId: 'r1'));
      expect(find.byKey(const Key('chat-info-media-images')), findsOneWidget);
      expect(find.byType(ChatMediaTile), findsNWidgets(4));
      await t.tap(find.byKey(const ValueKey('chat-media-tile-m7:a7')));
      await settle(t);
      expect(find.text('3 / 4'), findsOneWidget);
      await t.tap(find.byKey(const Key('omni-image-viewer-action')));
      await settle(t);
      expect(result(), const ChatJumpTo('m7', 7));
    });

    testWidgets('Đi tới tin nhắn ở xa → nhảy bằng around_seq, tin hiện ra', (
      t,
    ) async {
      final api = FakeChatApi(
        messages: [
          for (var i = 1; i <= 400; i++)
            msg(i, body: i == 5 ? 'Báo giá cây U3H' : 'Tin $i'),
        ],
      )..latestLimit = 10;
      await pump(t, const ChatRoomPage(roomId: 'r1'), api);
      final state = t.state(find.byType(ChatRoomPage)) as dynamic;
      // ignore: avoid_dynamic_calls
      final f = state.focusOn('m5', 5) as Future<void>;
      await t.pumpAndSettle();
      await f;
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(api.aroundCalls, [5]);
      expect(find.text('Báo giá cây U3H'), findsOneWidget);
    });
  });
}

/// Trang đầu rỗng nhưng còn trang sau (q lọc hết một trang tin).
class _HopApi extends FakeChatApi {
  final befores = <int?>[];

  @override
  Future<ChatMediaBatch> media(
    String id, {
    required ChatMediaKind kind,
    int? before,
    String? q,
    int limit = 60,
  }) async {
    befores.add(before);
    if (before == null) return const ChatMediaBatch(items: [], nextBefore: 50);
    return ChatMediaBatch(
      items: [
        ChatMediaItem.fromJson(linkJson(49, 'https://a.vn/x', 'a.vn', '/x')),
      ],
    );
  }
}
