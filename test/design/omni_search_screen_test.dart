import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/core/search/omni_fold.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/design/theme/omni_theme.dart';

/// Thanh tìm chung kiểu Messenger (duyệt 01/12/2026, `tim-kiem.html`).
void main() {
  const names = ['Thu Hà', 'Thanh Lan', 'Hải Đăng', 'Minh', 'Đức Anh'];

  late ScrollController scroll;
  late List<String> opened;

  setUp(() {
    scroll = ScrollController();
    opened = [];
  });
  tearDown(() => scroll.dispose());

  OmniSearchItem<String> item(int i) => OmniSearchItem<String>(
    id: '$i',
    title: names[i % names.length],
    subtitle: 'Dòng $i',
    value: names[i % names.length],
    wordStart: true,
  );

  Widget host({
    bool reduce = false,
    Future<List<OmniSearchGroup<String>>> Function(String)? remote,
  }) => MaterialApp(
    theme: OmniTheme.light(),
    builder: (context, app) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
      child: app!,
    ),
    home: OmniSearchScreen<String>(
      id: 'test',
      onOpen: (it) => opened.add(it.id),
      suggestions: () => [item(0), item(1)],
      local: (q) => [
        OmniSearchGroup('Người', [
          for (var i = 0; i < names.length; i++)
            if (omniMatches(names[i], q, wordStart: true)) item(i),
        ]),
      ],
      remote: remote,
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: OmniTopBar(
          semanticsTitle: 'Nhắn tin',
          showBell: false,
          bottom: OmniSearchBottom(
            hint: 'Tìm người, nhóm',
            debounce: Duration.zero,
            onChanged: (_) {},
          ),
        ),
        body: OmniTopBarOverlap.wrap(
          child: ListView.builder(
            key: const ValueKey('base-list'),
            controller: scroll,
            itemCount: 60,
            itemBuilder: (_, i) =>
                SizedBox(height: 56, child: Text('Hàng gốc $i')),
          ),
        ),
      ),
    ),
  );

  Future<void> enter(WidgetTester t) async {
    await t.tap(find.byType(TextField));
    await t.pumpAndSettle();
  }

  testWidgets('chạm: Huỷ hiện, ô trượt lên 56, tiêu đề mờ; Huỷ: về chỗ cũ', (
    t,
  ) async {
    await t.pumpWidget(host());
    final restTop = t.getRect(find.byType(TextField)).top;
    expect(find.text('Huỷ'), findsNothing);

    await enter(t);
    expect(find.text('Huỷ'), findsOneWidget);
    expect(find.byKey(const ValueKey('omni-search-layer')), findsOneWidget);
    expect(t.getRect(find.byType(TextField)).top, closeTo(restTop - 56, 0.5));
    final title = t.widget<Opacity>(
      find
          .ancestor(of: find.text('Nhắn tin'), matching: find.byType(Opacity))
          .first,
    );
    expect(title.opacity, 0);

    await t.tap(find.byKey(const ValueKey('omni-search-cancel')));
    await t.pumpAndSettle();
    expect(find.text('Huỷ'), findsNothing);
    expect(find.byKey(const ValueKey('omni-search-layer')), findsNothing);
    expect(t.getRect(find.byType(TextField)).top, closeTo(restTop, 0.5));
  });

  testWidgets('danh sách gốc giữ nguyên chỗ cuộn qua một lượt tìm', (t) async {
    await t.pumpWidget(host());
    scroll.jumpTo(400);
    await t.pump();

    await enter(t);
    await t.enterText(find.byType(TextField), 'ha');
    await t.pumpAndSettle();
    // Danh sách gốc vẫn trong cây trong lúc tìm.
    expect(
      find.byKey(const ValueKey('base-list'), skipOffstage: false),
      findsOneWidget,
    );

    await t.tap(find.byKey(const ValueKey('omni-search-cancel')));
    await t.pumpAndSettle();
    expect(scroll.offset, 400);
  });

  testWidgets('gõ: lọc không dấu, đầu từ, tô đậm; không thấy = một câu', (
    t,
  ) async {
    await t.pumpWidget(host());
    await enter(t);
    // Chưa gõ: Gợi ý theo màn.
    expect(find.text('GỢI Ý'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'ha');
    await t.pump();
    expect(find.byKey(const ValueKey('omni-search-row-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('omni-search-row-2')), findsOneWidget);
    // "Thanh Lan" không khớp đầu từ.
    expect(find.byKey(const ValueKey('omni-search-row-1')), findsNothing);

    await t.enterText(find.byType(TextField), 'zzz');
    await t.pump();
    expect(find.byKey(const ValueKey('omni-search-none')), findsOneWidget);
    expect(find.text('Không thấy kết quả cho “zzz”.'), findsOneWidget);
  });

  testWidgets('Tìm gần đây: chỉ thứ đã mở; Chỉnh sửa → ✕ từng mục', (t) async {
    await t.pumpWidget(host());
    await enter(t);
    expect(find.text('TÌM GẦN ĐÂY'), findsNothing);

    await t.enterText(find.byType(TextField), 'duc');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('omni-search-row-4')));
    await t.pump();
    expect(opened, ['4']);

    await t.tap(find.byKey(const ValueKey('omni-search-cancel')));
    await t.pumpAndSettle();
    await enter(t);
    expect(find.text('TÌM GẦN ĐÂY'), findsOneWidget);
    expect(find.byKey(const ValueKey('omni-search-recent-4')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('omni-search-recent-4')));
    expect(opened, ['4', '4']);

    await t.tap(find.byKey(const ValueKey('omni-search-recent-edit')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('omni-search-recent-remove-4')));
    await t.pump();
    expect(find.text('TÌM GẦN ĐÂY'), findsNothing);
  });

  testWidgets(
    'máy chủ: chờ 300 ms, khung xương rồi nhóm phụ ≤ 3 + Xem tất cả',
    (t) async {
      final asked = <String>[];
      await t.pumpWidget(
        host(
          remote: (q) async {
            asked.add(q);
            return [
              OmniSearchGroup('Trên máy chủ', [
                for (var i = 10; i < 16; i++)
                  OmniSearchItem<String>(id: '$i', title: 'Hà $i'),
              ]),
            ];
          },
        ),
      );
      await enter(t);
      await t.enterText(find.byType(TextField), 'h');
      await t.pump(const Duration(milliseconds: 400));
      expect(asked, isEmpty, reason: 'dưới 2 ký tự không gọi máy chủ');

      await t.enterText(find.byType(TextField), 'ha');
      await t.pump();
      expect(find.byKey(const ValueKey('omni-search-loading')), findsOneWidget);
      await t.pump(const Duration(milliseconds: 310));
      await t.pump();
      expect(asked, ['ha']);
      expect(find.byKey(const ValueKey('omni-search-row-12')), findsOneWidget);
      expect(find.byKey(const ValueKey('omni-search-row-13')), findsNothing);

      await t.tap(find.byKey(const ValueKey('omni-search-more-Trên máy chủ')));
      await t.pump();
      await t.dragUntilVisible(
        find.byKey(const ValueKey('omni-search-row-15')),
        find.byKey(const ValueKey('omni-search-results')),
        const Offset(0, -100),
      );
      expect(find.byKey(const ValueKey('omni-search-row-15')), findsOneWidget);
    },
  );

  testWidgets('giảm chuyển động: ô không trượt, lớp tìm vẫn hiện', (t) async {
    await t.pumpWidget(host(reduce: true));
    final restTop = t.getRect(find.byType(TextField)).top;
    await enter(t);
    expect(t.getRect(find.byType(TextField)).top, restTop);
    expect(find.byKey(const ValueKey('omni-search-layer')), findsOneWidget);
    expect(find.text('Huỷ'), findsOneWidget);
  });

  testWidgets('✕ trong ô: xoá chữ, ô vẫn focus', (t) async {
    await t.pumpWidget(host());
    await enter(t);
    await t.enterText(find.byType(TextField), 'ha');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('omni-search-clear')));
    await t.pump();
    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, isEmpty);
    expect(
      field.focusNode?.hasFocus ?? FocusManager.instance.primaryFocus != null,
      isTrue,
    );
    expect(find.text('Huỷ'), findsOneWidget);
  });

  group('OmniSearchField', () {
    Widget plain(Widget child) => MaterialApp(
      theme: OmniTheme.light(),
      home: Scaffold(
        body: Center(child: SizedBox(width: 360, child: child)),
      ),
    );

    testWidgets('viên 38, bo tròn hẳn, hàng 44; gợi ý thẳng', (t) async {
      await t.pumpWidget(
        plain(OmniSearchField(hint: 'Tìm', onChanged: (_) {})),
      );
      expect(t.getSize(find.byType(OmniSearchField)).height, 44);
      expect(
        t.getSize(find.byKey(const ValueKey('omni-search-pill'))).height,
        38,
      );
      final icon = t.widget<Icon>(find.byIcon(LucideIcons.search));
      expect(icon.size, 18);
    });

    testWidgets('nút lọc: đang lọc = viên mực có số', (t) async {
      await t.pumpWidget(
        plain(
          OmniSearchBottom(
            hint: 'Tìm',
            onChanged: (_) {},
            onFilter: () {},
            activeFilters: 2,
          ),
        ),
      );
      expect(find.byType(OmniSearchFilterButton), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });
  });
}
