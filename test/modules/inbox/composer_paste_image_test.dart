import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/inbox/domain/outbound_capabilities.dart';
import 'package:omni_app/modules/inbox/domain/pending_attachment.dart';
import 'package:omni_app/modules/inbox/presentation/widgets/message_composer.dart';

import '../../support/fake_clipboard_image.dart';

/// Hộp thư: dán ảnh / bàn phím chèn ảnh → khay chờ gửi, chỉ khi kênh nhận ảnh.
void main() {
  OutboundCapabilities caps({required OutboundMode image}) =>
      OutboundCapabilities(
        canSend: true,
        text: OutboundMode.native,
        image: image,
        file: OutboundMode.none,
        audio: OutboundMode.none,
        video: OutboundMode.none,
      );

  Future<List<List<PendingAttachment>>> pump(
    WidgetTester tester,
    FakeClipboardImage clipboard, {
    OutboundCapabilities? capabilities,
  }) async {
    final sends = <List<PendingAttachment>>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: OmniTheme.light(TargetPlatform.android),
        home: Scaffold(
          body: Column(
            children: [
              const Expanded(child: SizedBox.expand()),
              MessageComposer(
                onPickImages: (_) async => const [],
                onSend: (text, images, replyTo) async =>
                    sends.add(List.of(images)),
                capabilities: capabilities,
                clipboard: clipboard,
              ),
            ],
          ),
        ),
      ),
    );
    return sends;
  }

  Future<void> longPressInput(WidgetTester tester) async {
    await tester.longPress(find.byType(TextField));
    await tester.pumpAndSettle();
  }

  testWidgets('menu "Dán ảnh" → ảnh vào khay, gửi kèm tin', (tester) async {
    final clipboard = FakeClipboardImage(bytes: fakePng());
    final sends = await pump(
      tester,
      clipboard,
      capabilities: caps(image: OutboundMode.native),
    );

    await longPressInput(tester);
    await tester.tap(find.text('Dán ảnh'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Gửi'));
    await tester.pump();
    await tester.pump();
    final sent = sends.single.single;
    expect(sent.path, '/tmp/dan-anh-1.png');
    expect(sent.kind, PendingKind.image);
    expect(sent.size, 24);
    // Nén như trình chọn ảnh (inboxImagePickOptions mặc định).
    expect(clipboard.shrinkCalls.single.maxDimension, 2048);
    expect(clipboard.shrinkCalls.single.quality, 85);
  });

  testWidgets('kênh ảnh ≤ 1MB (Zalo OA) → nén 1600 / 75 như trình chọn', (
    tester,
  ) async {
    final clipboard = FakeClipboardImage(bytes: fakePng());
    await pump(
      tester,
      clipboard,
      capabilities: OutboundCapabilities(
        canSend: true,
        text: OutboundMode.native,
        image: OutboundMode.native,
        file: OutboundMode.none,
        audio: OutboundMode.none,
        video: OutboundMode.none,
        imageConstraints: const FileConstraints(
          nativeExtensions: ['jpg', 'png'],
          nativeMaxBytes: 1024 * 1024,
        ),
      ),
    );
    await longPressInput(tester);
    await tester.tap(find.text('Dán ảnh'));
    await tester.pumpAndSettle();

    expect(clipboard.shrinkCalls.single.maxDimension, 1600);
    expect(clipboard.shrinkCalls.single.quality, 75);
  });

  testWidgets('bộ nhớ tạm không có ảnh → không có "Dán ảnh"', (tester) async {
    await pump(tester, FakeClipboardImage(hasImage: false));
    await tester.enterText(find.byType(TextField), 'Chào anh');
    await longPressInput(tester);
    expect(find.text('Dán ảnh'), findsNothing);
  });

  testWidgets('kênh không nhận ảnh → không có "Dán ảnh", bàn phím không mời', (
    tester,
  ) async {
    final clipboard = FakeClipboardImage(bytes: fakePng());
    await pump(tester, clipboard, capabilities: caps(image: OutboundMode.none));
    await tester.enterText(find.byType(TextField), 'Chào anh');
    await longPressInput(tester);

    expect(find.text('Dán ảnh'), findsNothing);
    expect(clipboard.probes, 0);
    expect(
      tester
          .widget<TextField>(find.byType(TextField))
          .contentInsertionConfiguration,
      isNull,
    );
  });

  testWidgets('dán nhưng đọc ra null → báo, không thêm', (tester) async {
    final sends = await pump(tester, FakeClipboardImage());
    await longPressInput(tester);
    await tester.tap(find.text('Dán ảnh'));
    await tester.pumpAndSettle();

    expect(find.text('Bộ nhớ tạm không có ảnh.'), findsOneWidget);
    await tester.tap(find.byTooltip('Gửi'), warnIfMissed: false);
    await tester.pump();
    expect(sends, isEmpty, reason: 'không có ảnh, không có chữ');
  });

  testWidgets('bàn phím chèn ảnh → vào khay', (tester) async {
    final sends = await pump(tester, FakeClipboardImage());

    await tester.showKeyboard(find.byType(TextField));
    tester
        .state<EditableTextState>(find.byType(EditableText))
        .insertContent(
          KeyboardInsertedContent(
            mimeType: 'image/webp',
            uri: 'content://keyboard/1',
            data: Uint8List.fromList('RIFF0000WEBPVP8 '.codeUnits),
          ),
        );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Gửi'));
    await tester.pump();
    await tester.pump();
    expect(sends.single.single.path, '/tmp/dan-anh-1.webp');
  });

  testWidgets('bàn phím chèn ảnh quá 25MB → báo, không thêm', (tester) async {
    final clipboard = FakeClipboardImage();
    await pump(tester, clipboard);

    await tester.showKeyboard(find.byType(TextField));
    tester
        .state<EditableTextState>(find.byType(EditableText))
        .insertContent(
          KeyboardInsertedContent(
            mimeType: 'image/png',
            uri: 'content://keyboard/2',
            data: fakePng(25 * 1024 * 1024),
          ),
        );
    await tester.pumpAndSettle();

    expect(find.text('Ảnh vượt 25MB, không gửi được.'), findsOneWidget);
    expect(clipboard.written, isEmpty);
  });
}
