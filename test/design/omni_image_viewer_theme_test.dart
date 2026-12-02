import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/design/components/omni_image_viewer.dart';
import 'package:omni_app/design/theme/omni_theme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + .05) / (lo + .05);
}

/// Trình xem ảnh là màn tối cố định: ở chế độ Sáng, ✕ và các nút vẫn sáng
/// trên nền đen (≥ 4.5:1), vùng chạm ≥ 44.
void main() {
  testWidgets('theme Sáng: ✕ / Lưu / Đi tới tin nhắn sáng trên nền đen', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: OmniTheme.light(),
        themeMode: ThemeMode.light,
        home: const OmniImageViewer(
          images: [
            OmniViewerImage(url: 'https://cdn.test/a.jpg', title: 'Lan'),
            OmniViewerImage(url: 'https://cdn.test/b.jpg', title: 'Lan'),
          ],
          actionLabel: 'Đi tới tin nhắn',
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }

    for (final icon in [
      LucideIcons.x,
      LucideIcons.download,
      LucideIcons.messageSquare,
    ]) {
      final f = find.byIcon(icon);
      expect(f, findsOneWidget);
      final color =
          t.widget<Icon>(f).color ??
          IconTheme.of(t.element(f)).color ??
          Colors.black;
      expect(
        _contrast(color, Colors.black),
        greaterThanOrEqualTo(4.5),
        reason: 'icon $icon phải sáng trên nền đen',
      );
    }

    final close = find.widgetWithIcon(IconButton, LucideIcons.x);
    final size = t.getSize(close);
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));

    final count = t.widget<Text>(
      find.byKey(const Key('omni-image-viewer-count')),
    );
    expect(_contrast(count.style!.color!, Colors.black), greaterThan(4.5));
  });
}
