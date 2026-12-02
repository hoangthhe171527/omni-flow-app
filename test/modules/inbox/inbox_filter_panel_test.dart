import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/config/app_config.dart';
import 'package:omni_app/core/domain/channel.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/design/tokens/tokens.dart';
import 'package:omni_app/modules/inbox/application/inbox_providers.dart';
import 'package:omni_app/modules/inbox/data/inbox_api.dart';
import 'package:omni_app/modules/inbox/presentation/widgets/inbox_filter_bar.dart';
import 'package:omni_app/modules/inbox/domain/conversation.dart';
import 'package:omni_app/modules/inbox/domain/inbox_filter.dart';
import 'package:omni_app/modules/inbox/presentation/inbox_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Bộ lọc gom trong nút: đóng sẵn, bấm nút thì trượt xuống, số trên nút đếm
/// số bộ lọc đang bật, và quyền `inbox.read.own` không thấy mục theo người gán.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  late _FakeInboxApi api;

  setUp(() => api = _FakeInboxApi());

  Widget host({
    Set<String> permissions = const {'inbox.read', 'inbox.write'},
    bool reduceMotion = false,
    bool dark = false,
  }) => ProviderScope(
    overrides: [
      inboxApiProvider.overrideWithValue(api),
      realtimeClientProvider.overrideWithValue(
        RealtimeClient(
          config: const RealtimeConfig.disabled(),
          authorizer: (_, _) async => '',
        ),
      ),
      sessionProvider.overrideWithValue(
        Session(
          status: SessionStatus.authenticated,
          user: const SessionUser(id: 'u1', fullName: 'Kiệt', email: 'k@x.vn'),
          tenant: const SessionTenant(id: 't1', name: 'Xưởng đàn'),
          policy: AccessPolicy(permissions),
        ),
      ),
    ],
    child: MaterialApp(
      theme: dark
          ? OmniTheme.dark(TargetPlatform.android)
          : OmniTheme.light(TargetPlatform.android),
      builder: reduceMotion
          ? (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(disableAnimations: true),
              child: child!,
            )
          : null,
      home: const InboxPage(),
    ),
  );

  /// Gỡ trang TRƯỚC khi bài kiểm kết thúc: poll dự phòng là Timer.
  Future<void> closePage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  testWidgets(
    'viên ngoài: Tất cả · Chưa đọc (số) · Của tôi; Của tôi = giao cho tôi; '
    'phễu còn kênh / nhãn / Chưa gán, không số',
    (tester) async {
      final semantics = tester.ensureSemantics();
      api.facetsValue = const InboxFacets(
        unread: 5,
        channels: {'zalo': 3},
        labels: {'vip': 2},
      );
      await tester.pumpWidget(host());
      await tester.pump();
      await tester.pump();

      final pills = find.byKey(const Key('inbox-quick-pills'));
      expect(pills, findsOneWidget);
      for (final name in ['all', 'unread', 'mine']) {
        expect(find.byKey(ValueKey('inbox-pill-$name')), findsOneWidget);
      }
      // Chỉ "Chưa đọc" có số.
      final counts = find.descendant(
        of: pills,
        matching: find.byKey(const Key('omni-pill-count')),
      );
      expect(counts, findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('inbox-pill-unread')),
          matching: find.text('5'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('inbox-filter-count')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('inbox-pill-mine')));
      await tester.pump();
      await tester.pump();
      expect(api.lastListQuery['assignee'], 'u1');
      expect(api.lastListQuery['status'], 'open');
      // Viên đã tự hiện trạng thái: phễu không đếm nó.
      expect(find.byKey(const Key('inbox-filter-count')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('inbox-pill-unread')));
      await tester.pump();
      expect(api.lastListQuery['unread'], 1);

      await tester.tap(find.bySemanticsLabel('Bộ lọc'));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      final menu = find.byKey(const Key('inbox-filter-menu'));
      Finder inMenu(String text) =>
          find.descendant(of: menu, matching: find.text(text));
      expect(inMenu('KÊNH'), findsOneWidget);
      expect(inMenu('NHÃN'), findsOneWidget);
      expect(inMenu('vip'), findsOneWidget);
      expect(inMenu('Chưa gán'), findsOneWidget);
      expect(inMenu('Của tôi'), findsNothing, reason: 'đã ra ngoài viên');
      expect(inMenu('HIỂN THỊ'), findsNothing);

      await tester.tap(inMenu('vip'));
      await tester.pump();
      expect(api.lastListQuery['label'], 'vip');
      expect(api.lastListQuery['unread'], 1, reason: 'giữ viên đang chọn');
      final badge = find.byKey(const Key('inbox-filter-count'));
      expect(
        find.descendant(of: badge, matching: find.text('1')),
        findsOneWidget,
      );

      await closePage(tester);
      semantics.dispose();
    },
  );

  testWidgets('lọc viên ra rỗng: câu ngắn + "Xem tất cả" về Tất cả', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host());
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('inbox-pill-unread')));
    await tester.pump();
    await tester.pump();
    expect(find.text('Không có hội thoại chưa đọc'), findsOneWidget);
    await tester.tap(find.byKey(const Key('omni-pill-show-all')));
    await tester.pump();
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(InboxPage)),
    );
    expect(container.read(inboxFilterProvider).quick, InboxQuickFilter.all);
    expect(find.text('Hộp thư trống'), findsOneWidget);
    await closePage(tester);
    semantics.dispose();
  });

  testWidgets('chỉ inbox.read.own: không có Của tôi / Chưa gán', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host(permissions: const {'inbox.read.own'}));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Bộ lọc'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.text('Của tôi'), findsNothing);
    expect(find.text('Chưa gán'), findsNothing);
    await closePage(tester);
    semantics.dispose();
  });
  testWidgets('giảm chuyển động: menu lọc hiện ngay sau một pump', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host(reduceMotion: true));
    await tester.pump();
    await tester.pump(); // danh sách tải xong, vòng chờ không còn quay
    await tester.tap(find.bySemanticsLabel('Bộ lọc'));
    await tester.pump();
    expect(find.byKey(const Key('inbox-filter-menu')), findsOneWidget);
    expect(find.text('Chưa gán'), findsOneWidget);
    await closePage(tester);
    semantics.dispose();
  });

  testWidgets('menu lọc chia nhóm rõ và không ép nhãn vào một hàng', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(host(reduceMotion: true));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Bộ lọc'));
    await tester.pump();

    // Bảng lọc thống nhất (duyệt 26/11/2026): đầu "Lọc" + "Đặt lại", nhãn
    // nhóm chữ HOA, chip viên mực đặc; không còn nút ✕.
    final menu = find.byKey(const Key('inbox-filter-menu'));
    Finder inMenu(String text) =>
        find.descendant(of: menu, matching: find.text(text));
    expect(inMenu('Lọc'), findsOneWidget);
    expect(inMenu('Đặt lại'), findsOneWidget);
    expect(find.byTooltip('Đóng bộ lọc'), findsNothing);
    expect(inMenu('HIỂN THỊ'), findsNothing);
    expect(inMenu('KÊNH'), findsOneWidget);
    expect(inMenu('TÌNH TRẠNG'), findsOneWidget);
    expect(
      find.descendant(of: menu, matching: find.byType(OmniFilterPill)),
      findsWidgets,
    );

    for (final name in ['unassigned']) {
      final choice = find.byKey(ValueKey('inbox-filter-quick-$name'));
      expect(choice, findsOneWidget);
      expect(tester.getSize(choice).height, greaterThanOrEqualTo(44));
    }
    expect(tester.takeException(), isNull);

    await closePage(tester);
    semantics.dispose();
  });

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(InboxPage)));

  // Số trên nút đếm cả tài khoản kênh và nhãn; menu phải xoá được mọi thứ
  // nó đếm, không thì huy hiệu kẹt mãi một con số không gỡ được.
  testWidgets('Đặt lại trong menu đưa mọi mục được đếm về mặc định', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host(reduceMotion: true));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Bộ lọc'));
    await tester.pump();
    final clear = find.byKey(const Key('inbox-filter-clear'));
    TextButton clearButton() => tester.widget<TextButton>(clear);
    // "Đặt lại" luôn ở đầu bảng, mờ khi chưa bật bộ lọc nào.
    expect(clear, findsOneWidget);
    expect(clearButton().onPressed, isNull, reason: 'chưa bật bộ lọc nào');

    final container = containerOf(tester);
    container.read(inboxFilterProvider.notifier)
      ..setQuick(InboxQuickFilter.urgent)
      ..setChannel(Channel.zalo)
      ..setConnection('conn-1')
      ..setLabel('vip')
      ..setSearch('lan');
    await tester.pump();
    expect(container.read(inboxFilterProvider).activeCount, 4);

    await tester.tap(clear);
    await tester.pump();
    final filter = container.read(inboxFilterProvider);
    expect(filter.activeCount, 0);
    expect(filter, const InboxFilter(search: 'lan'), reason: 'giữ ô tìm');
    expect(find.byKey(const Key('inbox-filter-count')), findsNothing);
    expect(clearButton().onPressed, isNull);

    await closePage(tester);
    semantics.dispose();
  });

  // Gõ rồi bấm "Xoá bộ lọc" (đặt lại từ ngoài) trước khi hết 300ms: hẹn giờ
  // cũ không được đặt lại chữ vừa bị xoá.
  testWidgets('đặt lại từ ngoài huỷ lượt tìm đang chờ', (tester) async {
    await tester.pumpWidget(host(reduceMotion: true));
    await tester.pump();
    await tester.pump();

    final field = find.descendant(
      of: find.byType(InboxSearchRow),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, 'lan');
    await tester.pump(const Duration(milliseconds: 100));
    containerOf(tester).read(inboxFilterProvider.notifier).reset();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(containerOf(tester).read(inboxFilterProvider).search, '');
    expect(tester.widget<TextField>(field).controller!.text, '');

    await closePage(tester);
  });

  /// Hàng tìm + menu lọc dựng trần, không qua InboxPage: chỉ soi màu của
  /// chính thanh lọc và menu nó mở.
  Widget barHost(ThemeData theme) => ProviderScope(
    overrides: [
      inboxApiProvider.overrideWithValue(api),
      sessionProvider.overrideWithValue(
        Session(
          status: SessionStatus.authenticated,
          user: const SessionUser(id: 'u1', fullName: 'Kiệt', email: 'k@x.vn'),
          tenant: const SessionTenant(id: 't1', name: 'Xưởng đàn'),
          policy: AccessPolicy(const {'inbox.read', 'inbox.write'}),
        ),
      ),
    ],
    child: MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Builder(
          builder: (context) => InboxSearchRow(
            filtersOpen: false,
            onOpenFilters: (anchor) =>
                showInboxFilterMenu(context: context, anchor: anchor),
          ),
        ),
      ),
    ),
  );

  /// Dựng thanh lọc, bật một bộ lọc (để huy hiệu và chip chọn cùng hiện) rồi
  /// mở menu.
  Future<void> openBarMenu(WidgetTester tester, ThemeData theme) async {
    await tester.pumpWidget(barHost(theme));
    await tester.pumpAndSettle();
    ProviderScope.containerOf(
      tester.element(find.byType(InboxSearchRow)),
    ).read(inboxFilterProvider.notifier).setQuick(InboxQuickFilter.urgent);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Bộ lọc'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('inbox-filter-menu')), findsOneWidget);
  }

  /// Mọi màu nền / viền / bóng mà thanh lọc tự vẽ.
  List<Color> surfaceColors(WidgetTester tester, {Finder? within}) {
    final roots =
        within ??
        find.byWidgetPredicate(
          (w) =>
              w is InboxSearchRow ||
              w.key == const Key('inbox-quick-pills') ||
              w.key == const Key('inbox-filter-section-channel') ||
              w.key == const Key('inbox-filter-section-state'),
        );
    final colors = <Color>[];
    void decoration(Decoration? d) {
      if (d is! BoxDecoration) return;
      if (d.color != null) colors.add(d.color!);
      for (final shadow in d.boxShadow ?? const <BoxShadow>[]) {
        colors.add(shadow.color);
      }
      final border = d.border;
      if (border is Border) {
        for (final side in [
          border.top,
          border.right,
          border.bottom,
          border.left,
        ]) {
          if (side.style != BorderStyle.none) colors.add(side.color);
        }
      }
    }

    for (final w in tester.widgetList<Container>(
      find.descendant(of: roots, matching: find.byType(Container)),
    )) {
      decoration(w.decoration);
    }
    for (final w in tester.widgetList<DecoratedBox>(
      find.descendant(of: roots, matching: find.byType(DecoratedBox)),
    )) {
      decoration(w.decoration);
    }
    for (final m in tester.widgetList<Material>(
      find.descendant(of: roots, matching: find.byType(Material)),
    )) {
      if (m.color != null) colors.add(m.color!);
      final shape = m.shape;
      if (shape is RoundedRectangleBorder) colors.add(shape.side.color);
    }
    return colors;
  }

  testWidgets('giao diện tối: hàng tìm và menu lọc không có nền trắng', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openBarMenu(tester, OmniTheme.dark(TargetPlatform.android));
    expect(find.byKey(const Key('inbox-filter-count')), findsOneWidget);

    final colors = surfaceColors(tester);
    expect(colors, isNotEmpty);
    // Duyệt 26/11/2026 "viên mực đặc": ở chế độ tối chip ĐANG CHỌN là viên
    // trắng chữ đen — đúng một chip (Khẩn). Ngoài nó không mặt nào trắng tinh.
    // Quy tắc màu: mực/trắng = đang chọn. Ở tối, mặt trắng chỉ được nằm trong
    // chip đang chọn và nút lọc đang bật — không lọt vào nền menu / hàng tìm.
    bool white(Color c) => c.toARGB32() == 0xFFFFFFFF;
    final allowed =
        surfaceColors(
          tester,
          within: find.byType(OmniFilterPill),
        ).where(white).length +
        surfaceColors(
          tester,
          within: find.byType(OmniSearchFilterButton),
        ).where(white).length;
    expect(
      colors.where(white).length,
      allowed,
      reason: 'nền/viền trắng lọt vào giao diện tối',
    );
    expect(colors, isNot(contains(OmniColors.border)));
    expect(colors, isNot(contains(OmniColors.muted)));
    expect(colors, isNot(contains(OmniColors.accent)));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.style!.color, OmniColors.darkForeground);
    semantics.dispose();
  });

  testWidgets('giao diện tối: mặt phẳng của InboxPage không lọt màu sáng', (
    tester,
  ) async {
    await tester.pumpWidget(host(dark: true, reduceMotion: true));
    await tester.pump();
    await tester.pump();
    final colors = surfaceColors(tester, within: find.byType(InboxPage));
    expect(colors, isNotEmpty);
    bool white(Color c) => c.toARGB32() == 0xFFFFFFFF;
    // Viên lọc ĐANG CHỌN ở tối là trắng chữ đen (duyệt 02/12/2026) — chỗ
    // trắng duy nhất được phép.
    final pillWhites = surfaceColors(
      tester,
      within: find.byKey(const ValueKey('inbox-pill-all')),
    ).where(white);
    expect(
      colors.where(white).length,
      pillWhites.length,
      reason: 'nền trắng tinh lọt vào giao diện tối',
    );
    expect(colors, isNot(contains(OmniColors.border)));
    await closePage(tester);
  });

  testWidgets('giao diện sáng dùng đúng màu hệ thống', (tester) async {
    final semantics = tester.ensureSemantics();
    await openBarMenu(tester, OmniTheme.light(TargetPlatform.android));
    final colors = surfaceColors(tester);
    // Viên mực đặc (duyệt 26/11/2026): chip chọn nền mực, chưa chọn nền xám
    // nhạt; không còn nền xanh nhạt / viền primary.
    final scheme = OmniTheme.light(TargetPlatform.android).colorScheme;
    expect(colors, contains(scheme.onSurface));
    expect(colors, contains(scheme.surfaceContainerHighest));
    // Nút lọc đang bật: viên mực kèm số (không còn huy hiệu đỏ).
    expect(find.byKey(const Key('inbox-filter-count')), findsOneWidget);
    expect(colors, isNot(contains(OmniColors.accent)));
    expect(colors, isNot(contains(const Color(0x1F0B1A33))));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.style!.color, OmniColors.ink);
    semantics.dispose();
  });
  group('chip "Đã chặn" (Hộp thư mobile)', () {
    Future<void> openPanel(WidgetTester tester, Set<String> permissions) async {
      await tester.pumpWidget(host(permissions: permissions));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Bộ lọc'));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
    }

    testWidgets(
      'inbox.read + inbox.write: có chip, không số; chọn → blocked=1',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await openPanel(tester, const {'inbox.read', 'inbox.write'});
        expect(find.text('Đã chặn'), findsOneWidget);
        expect(find.textContaining('Đã chặn ·'), findsNothing);

        api.listCalls.clear();
        await tester.ensureVisible(find.text('Đã chặn'));
        await tester.pump();
        await tester.tap(find.text('Đã chặn'));
        await tester.pump();
        await tester.pump();
        expect(api.listCalls, isNotEmpty);
        // Danh sách chính: chỉ blocked=1, không status, KHÔNG lọc pinned (mục
        // ghim ẩn ở tab này, nên hội thoại ghim đã chặn phải hiện ở đây).
        for (final call in api.listCalls) {
          expect(call.query['blocked'], '1');
          expect(call.query.containsKey('status'), isFalse);
          expect(call.pinned, isNull);
        }
        await closePage(tester);
        semantics.dispose();
      },
    );

    testWidgets('sale .own có ghi: không có chip', (tester) async {
      final semantics = tester.ensureSemantics();
      await openPanel(tester, const {'inbox.read.own', 'inbox.write'});
      expect(find.text('Đã chặn'), findsNothing);
      await closePage(tester);
      semantics.dispose();
    });

    testWidgets('chỉ đọc: không có chip', (tester) async {
      final semantics = tester.ensureSemantics();
      await openPanel(tester, const {'inbox.read'});
      expect(find.text('Đã chặn'), findsNothing);
      await closePage(tester);
      semantics.dispose();
    });
  });
}

class _FakeInboxApi extends InboxApi {
  _FakeInboxApi() : super(ApiClient(Dio()));

  Map<String, dynamic> lastListQuery = const {};
  final listCalls = <({Map<String, dynamic> query, bool? pinned})>[];

  @override
  Future<CursorPaged<Conversation>> list({
    required Map<String, dynamic> query,
    String? before,
    int perPage = AppConfig.defaultPerPage,
    bool? pinned,
  }) async {
    lastListQuery = query;
    listCalls.add((query: query, pinned: pinned));
    return const CursorPaged(items: []);
  }

  InboxFacets facetsValue = const InboxFacets();

  @override
  Future<InboxFacets> facets(Map<String, dynamic> query) async => facetsValue;

  @override
  Future<List<String>> labels() async => const [];

  @override
  Future<InboxChanges> changes(String? after, {String? conversationId}) async =>
      const InboxChanges(cursor: 'cur', count: 0);
}
