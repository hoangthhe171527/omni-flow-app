import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/application/chat_rooms_controller.dart';
import 'package:omni_app/modules/chat/application/chat_thread_controller.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';
import 'package:omni_app/modules/chat/presentation/widgets/chat_album.dart';
import 'package:omni_app/modules/chat/presentation/widgets/chat_bubble.dart';
import 'package:omni_app/modules/chat/presentation/widgets/chat_composer.dart';

import 'chat_fakes.dart';

ChatAttachment _img(
  int i, {
  String mime = 'image/jpeg',
  String type = 'image',
  bool expired = false,
  ChatUploadPhase? phase,
  String? local,
}) => ChatAttachment(
  id: 'a$i',
  name: 'anh-$i.jpg',
  url: expired || phase != null ? '' : 'https://cdn.test/anh-$i.jpg',
  type: type,
  mime: mime,
  size: 1,
  thumbUrl: expired ? 'https://cdn.test/t-$i.jpg' : '',
  expired: expired,
  phase: phase,
  localPath: local,
);

Finder _sem(String label) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == label,
);

Widget _app(Widget child) => MaterialApp(
  theme: OmniTheme.light(TargetPlatform.android),
  home: Scaffold(body: Center(child: child)),
);

/// Trình xem có vòng chờ ảnh (test không mạng) — không pumpAndSettle.
Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('bố cục album (rộng 260, khe 2)', () {
    test('1 ảnh: một ô 4:3', () {
      final l = chatAlbumLayout(1);
      expect(l.cells, hasLength(1));
      expect(l.size, const Size(260, 195));
    });

    test('2 ảnh: 2 cột vuông', () {
      final l = chatAlbumLayout(2);
      expect(l.cells.map((c) => c.rect.width), [129, 129]);
      expect(l.size.height, 129);
      expect(l.cells[1].rect.left, 131);
    });

    test('3 ảnh: 1 lớn trái + 2 nhỏ', () {
      final l = chatAlbumLayout(3);
      expect(l.cells[0].rect, const Rect.fromLTWH(0, 0, 129, 260));
      expect(l.cells[1].rect, const Rect.fromLTWH(131, 0, 129, 129));
      expect(l.cells[2].rect, const Rect.fromLTWH(131, 131, 129, 129));
    });

    test('4 ảnh: 2×2', () {
      final l = chatAlbumLayout(4);
      expect(l.cells, hasLength(4));
      expect(l.size, const Size(260, 260));
      expect(l.cells[3].rect.topLeft, const Offset(131, 131));
    });

    test('5 ảnh: 2 trên + 3 dưới', () {
      final l = chatAlbumLayout(5);
      expect(l.cells.take(2).map((c) => c.rect.width), [129, 129]);
      expect(l.cells.skip(2).every((c) => c.rect.top == 131), isTrue);
      expect(l.cells[4].rect.right, closeTo(260, .001));
    });

    test('6 ảnh: 3×2', () {
      final l = chatAlbumLayout(6);
      expect(l.cells, hasLength(6));
      expect(l.cells[2].rect.right, closeTo(260, .001));
      expect(l.cells[5].rect.top, closeTo(l.cells[0].rect.height + 2, .001));
    });

    test('9 ảnh: vẫn 6 ô', () {
      expect(chatAlbumLayout(9).cells, hasLength(6));
      expect(chatAlbumLayout(10).cells, hasLength(6));
    });
  });

  group('ô album', () {
    testWidgets('9 ảnh: ô cuối phủ "+4"; 6 ảnh: không phủ', (t) async {
      await t.pumpWidget(
        _app(
          ChatAlbum(
            media: [for (var i = 0; i < 9; i++) _img(i)],
            outbound: true,
          ),
        ),
      );
      expect(find.byKey(const Key('chat-album-more')), findsOneWidget);
      expect(find.text('+4'), findsOneWidget);
      expect(t.getSize(find.byKey(const Key('chat-album'))).width, 260);

      await t.pumpWidget(
        _app(
          ChatAlbum(
            media: [for (var i = 0; i < 6; i++) _img(i)],
            outbound: true,
          ),
        ),
      );
      expect(find.byKey(const Key('chat-album-more')), findsNothing);
    });

    testWidgets(
      'bo góc: 18 mọi góc; khối cuối cụm → góc đuôi 6 (đi: dưới-phải, '
      'đến: dưới-trái)',
      (t) async {
        BorderRadius radius() =>
            t
                    .widget<ClipRRect>(find.byKey(const Key('chat-album')))
                    .borderRadius
                as BorderRadius;
        const r18 = Radius.circular(18);
        const r6 = Radius.circular(6);
        for (final (outbound, tail, expected) in [
          (true, false, BorderRadius.all(r18)),
          (false, false, BorderRadius.all(r18)),
          (
            true,
            true,
            const BorderRadius.only(
              topLeft: r18,
              topRight: r18,
              bottomLeft: r18,
              bottomRight: r6,
            ),
          ),
          (
            false,
            true,
            const BorderRadius.only(
              topLeft: r18,
              topRight: r18,
              bottomLeft: r6,
              bottomRight: r18,
            ),
          ),
        ]) {
          await t.pumpWidget(
            _app(
              ChatAlbum(
                media: [for (var i = 0; i < 9; i++) _img(i)],
                outbound: outbound,
                tail: tail,
              ),
            ),
          );
          expect(radius(), expected, reason: 'outbound=$outbound tail=$tail');
        }
      },
    );

    testWidgets('video có huy hiệu ▶', (t) async {
      await t.pumpWidget(
        _app(
          ChatAlbum(
            media: [
              _img(0),
              _img(1, mime: 'video/mp4', type: 'file'),
            ],
            outbound: false,
          ),
        ),
      );
      expect(find.byKey(const Key('chat-album-video')), findsOneWidget);
    });

    testWidgets('ô lỗi: "Thử lại" gọi đúng tệp đó; ô đang tải có thanh', (
      t,
    ) async {
      final retried = <ChatAttachment>[];
      final media = [
        _img(0),
        _img(1, phase: ChatUploadPhase.failed, local: '/x/1.jpg'),
        _img(2, phase: ChatUploadPhase.uploading, local: '/x/2.jpg'),
        _img(3, phase: ChatUploadPhase.waiting, local: '/x/3.jpg'),
      ];
      await t.pumpWidget(
        _app(ChatAlbum(media: media, outbound: true, onRetry: retried.add)),
      );
      expect(find.byKey(const Key('chat-album-retry')), findsOneWidget);
      expect(find.byKey(const Key('chat-album-progress')), findsOneWidget);
      await t.tap(find.byKey(const Key('chat-album-retry')));
      expect(retried.single.localPath, '/x/1.jpg');
    });

    testWidgets('ô hết hạn: mây gạch, vẫn ảnh nhỏ, chạm không mở', (t) async {
      final opened = <int>[];
      await t.pumpWidget(
        _app(
          ChatAlbum(
            media: [_img(0), _img(1, expired: true)],
            outbound: false,
            onOpen: opened.add,
          ),
        ),
      );
      expect(find.byKey(const Key('chat-album-expired')), findsOneWidget);
      final pic = t.widget<Image>(
        find.descendant(
          of: find.byKey(const ValueKey('chat-album-tile-1')),
          matching: find.byType(Image),
        ),
      );
      expect((pic.image as NetworkImage).url, 'https://cdn.test/t-1.jpg');
      await t.tap(find.byKey(const ValueKey('chat-album-tile-1')));
      expect(opened, isEmpty);
      await t.tap(find.byKey(const ValueKey('chat-album-tile-0')));
      expect(opened, [0]);
    });
  });

  testWidgets('bong bóng 5 ảnh + chữ: MỘT album, chữ dưới; mở ô 3 → "3 / 5", '
      'vuốt → "4 / 5", có dải ảnh nhỏ + người gửi', (t) async {
    final m = ChatMessage(
      id: 'm1',
      roomId: 'r1',
      seq: 1,
      senderId: lan,
      senderName: 'Văn Thành',
      kind: 'file',
      body: 'Đàn U3H về xưởng',
      attachments: [for (var i = 0; i < 5; i++) _img(i)],
      createdAt: DateTime.now(),
    );
    await t.pumpWidget(_app(ChatBubble(message: m, outbound: false, myId: me)));
    expect(find.byKey(const Key('chat-album')), findsOneWidget);
    expect(
      t.getRect(find.text('Đàn U3H về xưởng')).top,
      greaterThan(t.getRect(find.byKey(const Key('chat-album'))).bottom),
    );

    await t.tap(find.byKey(const ValueKey('chat-album-tile-2')));
    await _settle(t);
    expect(find.byKey(const ValueKey('omni-image-viewer')), findsOneWidget);
    expect(find.text('3 / 5'), findsOneWidget);
    expect(find.byKey(const Key('omni-image-viewer-strip')), findsOneWidget);
    expect(find.text('Văn Thành'), findsOneWidget);

    await t.fling(find.byType(PageView), const Offset(-600, 0), 1500);
    await _settle(t);
    expect(find.text('4 / 5'), findsOneWidget);
  });

  group('tải lên theo ô (controller)', () {
    test('một ảnh lỗi: tin lỗi, ô đó "failed"; Thử lại chỉ tải lại ảnh đó, '
        'cùng client_message_id', () async {
      final api = FakeChatApi();
      api.roomList = [api.theRoom];
      final hub = ChatRealtimeHub();
      addTearDown(hub.dispose);
      final c = ChatThreadController(
        api: api,
        roomId: 'r1',
        myId: me,
        myName: 'Tôi',
        hub: hub,
        rooms: ChatRoomsController(api, hub),
        newId: () => 'cid-1',
      );
      addTearDown(c.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      api.failUploadOnce.add('/p/2.jpg');
      c.send(
        files: [
          for (var i = 1; i <= 3; i++)
            ChatLocalFile(path: '/p/$i.jpg', name: '$i.jpg', image: true),
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(api.uploads, ['/p/1.jpg', '/p/2.jpg', '/p/3.jpg']);
      expect(api.sends, isEmpty);
      final pending = c.state.messages.last;
      expect(pending.sendState, ChatSendState.failed);
      expect(pending.attachments.map((a) => a.phase), [
        null,
        ChatUploadPhase.failed,
        null,
      ]);

      c.retryFile('cid-1', '/p/2.jpg');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(api.uploads, ['/p/1.jpg', '/p/2.jpg', '/p/3.jpg', '/p/2.jpg']);
      expect(api.sends, ['cid-1']);
      expect(api.lastAttachmentIds, [
        'att-/p/1.jpg',
        'att-/p/2.jpg',
        'att-/p/3.jpg',
      ]);
    });
  });

  group('khay chờ gửi', () {
    Future<GlobalKey<ChatComposerState>> pumpComposer(
      WidgetTester t, {
      List<ChatCompose>? sent,
    }) async {
      final key = GlobalKey<ChatComposerState>();
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: OmniTheme.light(TargetPlatform.android),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ChatComposer(
                key: key,
                onSend: (c) => sent?.add(c),
                onEdit: (_, _) {},
                onPickFiles: (_) async => const [],
              ),
            ),
          ),
        ),
      );
      return key;
    }

    List<ChatLocalFile> pics(int n, {int from = 0}) => [
      for (var i = from; i < from + n; i++)
        ChatLocalFile(path: '/p/$i.jpg', name: '$i.jpg', image: true),
    ];

    testWidgets('thêm: ô 64 + đếm "x/10"; ✕ bỏ đúng ảnh (vùng chạm 44)', (
      t,
    ) async {
      final key = await pumpComposer(t);
      key.currentState!.addFiles(pics(3));
      await t.pump();
      expect(find.byKey(const Key('chat-tray')), findsOneWidget);
      expect(find.text('3/10'), findsOneWidget);
      expect(find.byKey(const Key('chat-tray-add')), findsOneWidget);
      final remove = find.byKey(const ValueKey('chat-tray-remove-1'));
      expect(t.getSize(remove), const Size(44, 44));
      await t.tap(remove);
      await t.pump();
      expect(find.text('2/10'), findsOneWidget);
      expect(_sem('Ảnh 2: 2.jpg'), findsOneWidget);
    });

    testWidgets('vượt 10: nhận 10 đầu, báo "Đã bỏ N ảnh", ẩn ô +', (t) async {
      final key = await pumpComposer(t);
      key.currentState!.addFiles(pics(4));
      await t.pump();
      key.currentState!.addFiles(pics(9, from: 4));
      await t.pump();
      expect(find.text('10/10'), findsOneWidget);
      expect(find.byKey(const Key('chat-tray-add')), findsNothing);
      expect(find.text('Tối đa 10 ảnh mỗi tin · Đã bỏ 3 ảnh'), findsOneWidget);
    });

    testWidgets('giữ kéo đổi thứ tự; gửi theo thứ tự mới', (t) async {
      final sent = <ChatCompose>[];
      final key = await pumpComposer(t, sent: sent);
      key.currentState!.addFiles(pics(3));
      await t.pump();
      final first = _sem('Ảnh 1: 0.jpg');
      final gesture = await t.startGesture(t.getCenter(first));
      await t.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(80, 0));
      await t.pump();
      await gesture.moveBy(const Offset(80, 0));
      await t.pump();
      await gesture.up();
      await t.pumpAndSettle();
      expect(_sem('Ảnh 1: 1.jpg'), findsOneWidget);

      await t.enterText(find.byType(TextField), 'ok');
      await t.pump();
      await t.tap(find.byKey(const Key('chat-send')));
      await t.pump();
      expect(sent.single.files.first.name, '1.jpg');
    });
  });
}
