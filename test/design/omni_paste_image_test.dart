import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/design/components/omni_paste_image.dart';

import '../support/fake_clipboard_image.dart';

/// Dán ảnh vào ô soạn — phần dùng chung (menu ngữ cảnh, kiểm byte, tệp tạm).
void main() {
  Future<OmniPastedImage> save(
    Uint8List? bytes, {
    required FakeClipboardImage source,
    int maxBytes = omniPasteImageMaxBytes,
  }) => omniSavePastedImage(
    bytes,
    source: source,
    maxDimension: 2048,
    quality: 85,
    maxBytes: maxBytes,
  );

  group('omniSavePastedImage — nén như trình chọn ảnh', () {
    test('truyền đúng tham số nén; có bản nén thì ghi bản nén .jpg', () async {
      final source = FakeClipboardImage()
        ..shrunk = (
          bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 1]),
          extension: 'jpg',
        );
      final image = await omniSavePastedImage(
        fakePng(100),
        source: source,
        maxDimension: 1600,
        quality: 75,
      );
      expect(source.shrinkCalls.single, (
        length: 108,
        maxDimension: 1600,
        quality: 75,
      ));
      expect(image.path, '/tmp/dan-anh-1.jpg');
      expect(image.size, 4);
    });

    test('ảnh gốc vượt trần nhưng bản nén dưới trần → nhận', () async {
      final source = FakeClipboardImage()
        ..shrunk = (
          bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 1]),
          extension: 'jpg',
        );
      final image = await save(fakePng(2048), source: source, maxBytes: 1024);
      expect(image.size, 4);
    });
  });

  group('omniPastedImageExtension', () {
    test('nhận theo byte đầu', () {
      expect(omniPastedImageExtension(fakePng()), 'png');
      expect(
        omniPastedImageExtension(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0])),
        'jpg',
      );
      expect(
        omniPastedImageExtension(Uint8List.fromList('GIF89a'.codeUnits)),
        'gif',
      );
      expect(
        omniPastedImageExtension(
          Uint8List.fromList('RIFF0000WEBPVP8 '.codeUnits),
        ),
        'webp',
      );
    });

    test('không rõ byte → theo MIME; không khớp → null', () {
      final junk = Uint8List.fromList([1, 2, 3, 4]);
      expect(omniPastedImageExtension(junk, mimeType: 'image/jpeg'), 'jpg');
      expect(omniPastedImageExtension(junk, mimeType: 'image/heic'), isNull);
      expect(omniPastedImageExtension(junk), isNull);
    });
  });

  group('omniSavePastedImage', () {
    test('ảnh hợp lệ → tệp tạm', () async {
      final source = FakeClipboardImage();
      final image = await save(fakePng(), source: source);
      expect(image.path, '/tmp/dan-anh-1.png');
      expect(image.name, 'dan-anh-1.png');
      expect(image.size, 24);
    });

    test('bytes null → báo không có ảnh, không ghi tệp', () async {
      final source = FakeClipboardImage();
      await expectLater(
        save(null, source: source),
        throwsA(
          isA<OmniPasteImageError>().having(
            (e) => e.message,
            'message',
            'Bộ nhớ tạm không có ảnh.',
          ),
        ),
      );
      expect(source.written, isEmpty);
    });

    test('ảnh quá lớn → báo vượt trần, không ghi tệp', () async {
      final source = FakeClipboardImage();
      await expectLater(
        save(fakePng(2 * 1024 * 1024), source: source, maxBytes: 1024 * 1024),
        throwsA(
          isA<OmniPasteImageError>().having(
            (e) => e.message,
            'message',
            'Ảnh vượt 1MB, không gửi được.',
          ),
        ),
      );
      expect(source.written, isEmpty);
    });

    test('sai định dạng → báo, không ghi tệp', () async {
      final source = FakeClipboardImage();
      await expectLater(
        save(Uint8List.fromList([1, 2, 3]), source: source),
        throwsA(isA<OmniPasteImageError>()),
      );
      expect(source.written, isEmpty);
    });
  });

  group('omniKeyboardImageInsertion', () {
    test('bật → mời bàn phím gửi png/jpeg/gif/webp; tắt → null', () {
      final config = omniKeyboardImageInsertion(
        enabled: true,
        onContent: (_) {},
      );
      expect(config!.allowedMimeTypes, [
        'image/png',
        'image/jpeg',
        'image/gif',
        'image/webp',
      ]);
      expect(
        omniKeyboardImageInsertion(enabled: false, onContent: (_) {}),
        isNull,
      );
    });
  });

  group('omniPasteImageMenu', () {
    setUp(() {
      // Bộ nhớ tạm có chữ → Flutter hiện mục Dán hệ thống.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.hasStrings') {
              return {'value': true};
            }
            return null;
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    Future<void> openMenu(
      WidgetTester tester, {
      required FakeClipboardImage source,
      bool enabled = true,
      VoidCallback? onPaste,
    }) async {
      final controller = TextEditingController(text: 'Xin chào');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: TextField(
                controller: controller,
                contextMenuBuilder: omniPasteImageMenu(
                  enabled: enabled,
                  source: source,
                  onPaste: onPaste ?? () {},
                ),
              ),
            ),
          ),
        ),
      );
      // Nhấn giữ lên chữ "Xin" (không phải khoảng trống cuối ô) → chọn từ,
      // menu có Cắt / Chép.
      await tester.longPressAt(
        tester.getTopLeft(find.byType(TextField)) + const Offset(16, 24),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('có ảnh → "Dán ảnh" cạnh Cắt/Chép/Dán; chạm → onPaste', (
      tester,
    ) async {
      var pasted = 0;
      await openMenu(
        tester,
        source: FakeClipboardImage(),
        onPaste: () => pasted++,
      );
      expect(find.text('Dán ảnh'), findsOneWidget);
      expect(find.text('Cut'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Paste'), findsOneWidget);

      await tester.tap(find.text('Dán ảnh'));
      await tester.pumpAndSettle();
      expect(pasted, 1);
      expect(find.text('Dán ảnh'), findsNothing, reason: 'menu đóng');
    });

    testWidgets('không có ảnh → không có "Dán ảnh", mục hệ thống còn', (
      tester,
    ) async {
      await openMenu(tester, source: FakeClipboardImage(hasImage: false));
      expect(find.text('Dán ảnh'), findsNothing);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Paste'), findsOneWidget);
    });

    testWidgets('tắt → không dò bộ nhớ tạm, không có "Dán ảnh"', (
      tester,
    ) async {
      final source = FakeClipboardImage();
      await openMenu(tester, source: source, enabled: false);
      expect(find.text('Dán ảnh'), findsNothing);
      expect(source.probes, 0);
    });
  });
}
