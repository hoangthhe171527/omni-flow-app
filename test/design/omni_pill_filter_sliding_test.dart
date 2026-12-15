import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/design/components/components.dart';

/// Hàng viên có viên chọn trượt theo trang (Đàn cơ, 14/12): viên đo khung
/// chip lúc vẽ nên ôm đủ chip kể cả khi số đếm hiện ra sau (dữ liệu về), và
/// nằm giữa hai chip khi trang đang lướt dở.
void main() {
  final position = ValueNotifier<double>(1);
  tearDownAll(position.dispose);

  Widget host({int? tally}) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: OmniPillFilter(
          index: 1,
          position: position,
          onChanged: (_) {},
          items: [
            OmniPillFilterItem('Chưa làm', tally: tally),
            OmniPillFilterItem('Đang làm', tally: tally),
            OmniPillFilterItem('Sắp hoàn thiện', tally: tally),
          ],
        ),
      ),
    ),
  );

  // Lớp chữ dựng sau lớp nền giữ chỗ → `.last`.
  Rect chip(WidgetTester tester, String label) {
    final r = tester.getRect(find.widgetWithText(OmniPill, label).last);
    final stack = tester.getTopLeft(
      find
          .ancestor(
            of: find.byKey(const Key('pill-filter-thumb')),
            matching: find.byType(Stack),
          )
          .first,
    );
    return Rect.fromLTWH(
      r.left - stack.dx,
      r.top - stack.dy + (r.height - 34) / 2,
      r.width,
      34,
    );
  }

  testWidgets('số đếm hiện ra sau: viên chọn vẫn ôm đủ chip', (tester) async {
    position.value = 1;
    await tester.pumpWidget(host());
    final before = chip(tester, 'Đang làm');
    await tester.pumpWidget(host(tally: 4));
    await tester.pump();
    final after = chip(tester, 'Đang làm');
    expect(after.width, greaterThan(before.width));
    expect(
      find.byKey(const Key('pill-filter-thumb')),
      paints..rrect(
        rrect: RRect.fromRectAndRadius(after, const Radius.circular(17)),
      ),
    );
  });

  testWidgets('đang lướt nửa trang: viên nằm giữa hai chip', (tester) async {
    position.value = 1;
    await tester.pumpWidget(host(tally: 2));
    position.value = 1.5;
    await tester.pump();
    final a = chip(tester, 'Đang làm'), b = chip(tester, 'Sắp hoàn thiện');
    expect(
      find.byKey(const Key('pill-filter-thumb')),
      paints..rrect(
        rrect: RRect.fromRectAndRadius(
          Rect.lerp(a, b, .5)!,
          const Radius.circular(17),
        ),
      ),
    );
  });
}
