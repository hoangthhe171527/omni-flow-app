import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/router/swipe_back.dart';

/// Vuốt trái → phải ở trang đầu của một PageView thì thoát ra ngoài; đang ở
/// trang sau thì chỉ lướt về trang trước (không thoát).
void main() {
  Future<({PageController pages, List<int> exits})> pump(
    WidgetTester tester, {
    ScrollPhysics? physics,
    bool enabled = true,
  }) async {
    final pages = PageController();
    addTearDown(pages.dispose);
    final exits = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SwipeEdgeExit(
          enabled: enabled,
          onExit: () => exits.add(pages.page!.round()),
          child: PageView(
            controller: pages,
            physics: physics,
            children: [
              for (var i = 0; i < 3; i++)
                Center(key: Key('page-$i'), child: Text('Trang $i')),
            ],
          ),
        ),
      ),
    );
    return (pages: pages, exits: exits);
  }

  Future<void> swipeRight(WidgetTester tester, {double dx = 160}) async {
    await tester.dragFrom(const Offset(195, 400), Offset(dx, 0));
    await tester.pumpAndSettle();
  }

  for (final (name, physics) in [
    ('Android (kẹp mép)', const ClampingScrollPhysics()),
    ('iOS (nảy mép)', const BouncingScrollPhysics()),
  ]) {
    testWidgets('$name: trang đầu vuốt từ giữa → thoát', (tester) async {
      final r = await pump(tester, physics: physics);
      await swipeRight(tester);
      expect(r.exits, [0]);
    });

    testWidgets('$name: trang sau vuốt → về trang trước, không thoát', (
      tester,
    ) async {
      final r = await pump(tester, physics: physics);
      r.pages.jumpToPage(1);
      await tester.pumpAndSettle();
      // Kéo quá nửa trang → về trang trước; kéo tiếp quá đầu vẫn không thoát
      // vì lượt kéo không bắt đầu ở mép.
      await swipeRight(tester, dx: 600);
      expect(r.exits, isEmpty);
      expect(r.pages.page, 0);
    });
  }

  testWidgets('kéo ngắn dưới ngưỡng không thoát', (tester) async {
    final r = await pump(tester, physics: const ClampingScrollPhysics());
    await swipeRight(tester, dx: SwipeEdgeExit.threshold - 30);
    expect(r.exits, isEmpty);
  });

  testWidgets('tắt (enabled: false) thì không thoát', (tester) async {
    final r = await pump(tester, enabled: false);
    await swipeRight(tester);
    expect(r.exits, isEmpty);
  });
}
