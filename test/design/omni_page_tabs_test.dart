import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/nav/shell_tab_routes.dart';
import 'package:omni_app/design/components/components.dart';

/// Thẻ đầu màn (Bản Chính đợt 6D): chỉ có khi khung ứng dụng khai nhóm thẻ
/// cho màn; chạm thẻ là đổi màn qua khung (không đẩy lớp).
void main() {
  const tabs = [
    ShellPageTab('kho.nxt', 'Nhập–xuất–tồn'),
    ShellPageTab('kho.card', 'Thẻ kho'),
    ShellPageTab('kho.flow', 'Luồng hàng'),
  ];

  Widget host(String route, {void Function(String)? open, bool shell = true}) {
    final page = Builder(
      builder: (context) => Scaffold(
        appBar: OmniAppBar(title: 'Màn', tabs: OmniPageTabs.of(context, route)),
      ),
    );
    return MaterialApp(
      home: shell
          ? ShellTabRoutes(
              routes: const {'kho.nxt'},
              pageTabs: {for (final t in tabs) t.routeName: tabs},
              openTab: open,
              child: page,
            )
          : page,
    );
  }

  testWidgets('màn trong nhóm: đủ thẻ, chạm thẻ khác gọi đổi màn', (
    tester,
  ) async {
    final opened = <String>[];
    await tester.pumpWidget(host('kho.card', open: opened.add));
    expect(find.byKey(const ValueKey('page-tabs')), findsOneWidget);
    for (final t in tabs) {
      expect(find.text(t.label), findsOneWidget);
    }
    await tester.tap(find.text('Luồng hàng'));
    await tester.tap(find.text('Thẻ kho'));
    expect(opened, ['kho.flow'], reason: 'chạm thẻ đang mở thì không làm gì');
  });

  testWidgets('không khung / màn ngoài nhóm: không có thẻ', (tester) async {
    await tester.pumpWidget(host('kho.card', shell: false));
    expect(find.byKey(const ValueKey('page-tabs')), findsNothing);
    await tester.pumpWidget(host('kho.stock'));
    expect(find.byKey(const ValueKey('page-tabs')), findsNothing);
  });

  test('thanh trên chừa chỗ cho dải thẻ', () {
    const bare = OmniTopBar(semanticsTitle: 'A');
    const withTabs = OmniTopBar(
      semanticsTitle: 'A',
      tabs: OmniPageTabs(tabs: tabs, index: 0),
    );
    expect(withTabs.preferredSize.height - bare.preferredSize.height, 36 + 8);
  });
}
