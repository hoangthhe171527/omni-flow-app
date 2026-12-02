import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/chat/presentation/widgets/chat_composer.dart';

import '../../support/fake_clipboard_image.dart';

/// Nhắn tin: dán ảnh (menu ngữ cảnh) và bàn phím chèn ảnh → khay chờ gửi.
void main() {
  Future<List<ChatCompose>> pump(
    WidgetTester tester,
    FakeClipboardImage clipboard,
  ) async {
    final sent = <ChatCompose>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChatComposer(
              onSend: sent.add,
              onEdit: (_, _) {},
              onPickFiles: (_) async => const [],
              clipboard: clipboard,
            ),
          ),
        ),
      ),
    );
    return sent;
  }

  Future<void> longPressInput(WidgetTester tester) async {
    await tester.longPress(find.byKey(const Key('chat-input')));
    await tester.pumpAndSettle();
  }

  testWidgets('menu "Dán ảnh" → ảnh vào khay, gửi kèm tin', (tester) async {
    final clipboard = FakeClipboardImage(bytes: fakePng());
    final sent = await pump(tester, clipboard);

    await longPressInput(tester);
    await tester.tap(find.text('Dán ảnh'));
    await tester.pumpAndSettle();

    // Ảnh vào khay ô 64 (album), không còn viên tên tệp.
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Ảnh 1: dan-anh-1.png',
      ),
      findsOneWidget,
    );
    // Nén cùng tham số với trình chọn ảnh của Nhắn tin.
    expect(clipboard.shrinkCalls.single.maxDimension, kChatImageMaxDimension);
    expect(clipboard.shrinkCalls.single.quality, kChatImageQuality);
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    expect(sent.single.files.single.path, '/tmp/dan-anh-1.png');
    expect(sent.single.files.single.image, isTrue);
  });

  testWidgets('bộ nhớ tạm không có ảnh → không có "Dán ảnh"', (tester) async {
    await pump(tester, FakeClipboardImage(hasImage: false));
    await tester.enterText(find.byKey(const Key('chat-input')), 'Xin chào');
    await longPressInput(tester);
    expect(find.text('Dán ảnh'), findsNothing);
  });

  testWidgets('dán nhưng đọc ra null → báo, khay trống', (tester) async {
    await pump(tester, FakeClipboardImage());
    await longPressInput(tester);
    await tester.tap(find.text('Dán ảnh'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Bộ nhớ tạm không có ảnh.'), findsOneWidget);
    expect(find.textContaining('dan-anh'), findsNothing);
  });

  testWidgets('bàn phím chèn ảnh → vào khay', (tester) async {
    final clipboard = FakeClipboardImage();
    await pump(tester, clipboard);

    final field = find.byKey(const Key('chat-input'));
    final config = tester
        .widget<TextField>(field)
        .contentInsertionConfiguration;
    expect(config?.allowedMimeTypes, contains('image/gif'));

    await tester.showKeyboard(field);
    tester
        .state<EditableTextState>(find.byType(EditableText))
        .insertContent(
          KeyboardInsertedContent(
            mimeType: 'image/gif',
            uri: 'content://keyboard/1',
            data: Uint8List.fromList('GIF89a....'.codeUnits),
          ),
        );
    await tester.pumpAndSettle();

    // Ảnh vào khay ô 64 (album), không còn viên tên tệp.
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Ảnh 1: dan-anh-1.gif',
      ),
      findsOneWidget,
    );
  });

  testWidgets('bàn phím chèn ảnh quá 25MB → báo, khay trống', (tester) async {
    final clipboard = FakeClipboardImage();
    await pump(tester, clipboard);

    await tester.showKeyboard(find.byKey(const Key('chat-input')));
    tester
        .state<EditableTextState>(find.byType(EditableText))
        .insertContent(
          KeyboardInsertedContent(
            mimeType: 'image/png',
            uri: 'content://keyboard/2',
            data: fakePng(25 * 1024 * 1024),
          ),
        );
    await tester.pump();
    await tester.pump();

    expect(find.text('Ảnh vượt 25MB, không gửi được.'), findsOneWidget);
    expect(clipboard.written, isEmpty);
    expect(find.textContaining('dan-anh'), findsNothing);
  });
}
