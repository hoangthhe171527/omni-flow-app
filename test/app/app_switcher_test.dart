import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/app/apps/recent_screens.dart';
import 'package:omni_app/app/router/app_router.dart';
import 'package:omni_app/app/shell/tab_bar_editor_sheet.dart';
import 'package:omni_app/core/module/module_registry.dart';
import 'package:omni_app/core/module/module_route.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/core/module/omni_module.dart';
import 'package:omni_app/core/storage/preferences_store.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/security/guard/access_requirement.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Chuyển nhanh ứng dụng / chức năng (duyệt 01/12/2026, artifact
/// `chuyen-nhanh.html` tab App): nút ứng dụng ở thanh trên mở ngăn chức năng,
/// "Đổi ứng dụng" trong ngăn, "Gần đây" lưu tại máy, nhấn giữ ô cuối thanh
/// tab mở "Chọn ứng dụng", vuốt giữa màn: gốc tab mở ngăn, màn đẩy vào quay lại.
Finder _tab(String name) =>
    find.bySemanticsLabel(RegExp('^${RegExp.escape(name)}(,|\$)'));

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  const caps = {appsManifestCapability, 'kho'};
  const admin = {'dashboard.read', 'tasks.read', 'kho.read'};

  Session session({Set<String> permissions = admin, bool shell = true}) =>
      Session(
        status: SessionStatus.authenticated,
        user: const SessionUser(id: 'u1', fullName: 'Lan', email: 'lan@a.vn'),
        tenant: const SessionTenant(id: 't1', name: 'Công ty Sao Mai'),
        policy: AccessPolicy(permissions),
        // Thanh tab bật để thử ô cuối / nhấn giữ (cờ `app_tab_bar`).
        features: {appShellFeature: shell, 'app_tab_bar': true},
        apiCapabilities: caps,
      );

  ProviderContainer containerFor(Session s) => ProviderContainer(
    overrides: [
      modulesProvider.overrideWithValue(const [_FakeModule()]),
      sharedPreferencesProvider.overrideWithValue(prefs),
      sessionProvider.overrideWithValue(s),
      appManifestProvider.overrideWith(
        (ref) async => sessionWantsAppShell(s) ? _manifest : null,
      ),
    ],
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  /// Vào thẳng Kho (ứng dụng dùng lần trước) ở 390×844.
  Future<GoRouter> boot(
    WidgetTester tester,
    ProviderContainer c, {
    String? lastApp = 'stock',
    double textScale = 1,
    ThemeMode themeMode = ThemeMode.light,
  }) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await c.read(appManifestProvider.future);
    if (lastApp != null) await c.read(lastAppStoreProvider).write(lastApp);
    final router = c.read(routerProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          routerConfig: router,
          theme: OmniTheme.light(),
          darkTheme: OmniTheme.dark(),
          themeMode: themeMode,
          debugShowCheckedModeBanner: false,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await settle(tester);
    return router;
  }

  /// Ô / dòng của ngăn đang chọn (Semantics.selected).
  bool selected(WidgetTester tester, String key) =>
      tester
          .widget<Semantics>(
            find
                .descendant(of: _key(key), matching: find.byType(Semantics))
                .first,
          )
          .properties
          .selected ??
      false;

  Future<void> openDrawer(WidgetTester tester) async {
    await tester.tap(_key('app-drawer-button'));
    await settle(tester);
    expect(_key('app-drawer'), findsOneWidget);
  }

  group('ngăn chức năng', () {
    testWidgets('nút ứng dụng mở ngăn: đủ chức năng của Kho, màn đang xem ✓', (
      tester,
    ) async {
      final c = containerFor(session());
      addTearDown(c.dispose);
      await boot(tester, c);
      expect(find.text('page Lô hàng'), findsOneWidget);
      // Nút cũ ⊞ đã thay bằng nút ứng dụng (ô màu + tên + ⌄).
      expect(find.bySemanticsLabel('Kho, mở ngăn chức năng'), findsOneWidget);

      await openDrawer(tester);
      // Ngăn 86% bề ngang, hai cột: cột nhóm 84 + cột trang.
      final rect = tester.getRect(_key('app-drawer'));
      expect(rect.left, 0);
      expect(rect.width, closeTo(390 * .86, 1));
      // Cột nhóm như web (KHO-1): Nhập hàng (nhóm) · Tồn kho (nhóm: Tồn
      // kho + Kiểm kê) · Xuất hàng (ô lẻ — chỉ còn Hàng đã giao) · Tồn lâu.
      final cells = [
        'app-drawer-group-inbound',
        'app-drawer-group-stock',
        'app-drawer-item-inventory_delivered',
        'app-drawer-item-kho_aged',
      ];
      for (final k in cells) {
        expect(_key(k), findsOneWidget, reason: k);
      }
      final ys = [for (final k in cells) tester.getCenter(_key(k)).dy];
      expect(ys, orderedEquals([...ys]..sort()));
      expect(tester.getRect(_key(cells.first)).right, lessThan(rect.left + 84));
      // Cột trang mở sẵn nhóm chứa màn đang xem, màn đó được chọn.
      expect(find.text('Nhập hàng'), findsWidgets);
      expect(selected(tester, 'app-drawer-group-inbound'), isTrue);
      expect(selected(tester, 'app-drawer-item-inventory_lots'), isTrue);
      expect(selected(tester, 'app-drawer-item-kho_suppliers'), isFalse);
      expect(
        tester.getRect(_key('app-drawer-item-kho_suppliers')).left,
        greaterThan(rect.left + 84),
      );
      // Khoá `kho_stock` cùng màn với `inventory_stock`: không lặp.
      expect(_key('app-drawer-item-kho_stock'), findsNothing);
      expect(_key('app-drawer-switch'), findsOneWidget);

      // Chạm nhóm khác: cột trang đổi, ngăn vẫn mở.
      await tester.tap(_key('app-drawer-group-stock'));
      await settle(tester);
      expect(_key('app-drawer'), findsOneWidget);
      expect(_key('app-drawer-item-inventory_stock'), findsOneWidget);
      expect(_key('app-drawer-item-inventory_reservations'), findsOneWidget);
      expect(_key('app-drawer-item-inventory_lots'), findsNothing);
      expect(selected(tester, 'app-drawer-group-stock'), isTrue);
      expect(selected(tester, 'app-drawer-group-inbound'), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('chạm chức năng: tới màn đó, ngăn đóng', (tester) async {
      final c = containerFor(session());
      addTearDown(c.dispose);
      await boot(tester, c);
      await openDrawer(tester);
      await tester.tap(_key('app-drawer-group-stock'));
      await settle(tester);
      await tester.tap(_key('app-drawer-item-inventory_reservations'));
      await settle(tester);
      expect(_key('app-drawer'), findsNothing);
      expect(find.text('page Kiểm kê'), findsOneWidget);

      // Ô lẻ ở cột nhóm: chạm là mở luôn.
      await openDrawer(tester);
      await tester.tap(_key('app-drawer-item-inventory_delivered'));
      await settle(tester);
      expect(_key('app-drawer'), findsNothing);
      expect(find.text('page Hàng đã giao'), findsOneWidget);

      // Đứng ở ô lẻ: cột trang là "Gần đây", ô lẻ được chọn.
      await openDrawer(tester);
      expect(find.text('Gần đây'), findsOneWidget);
      expect(selected(tester, 'app-drawer-item-inventory_delivered'), isTrue);
      expect(_key('app-recent-stock-kho.counts'), findsOneWidget);
    });

    testWidgets('Đổi ứng dụng: lưới trong ngăn → chọn ô → chức năng của ô đó', (
      tester,
    ) async {
      final c = containerFor(session());
      addTearDown(c.dispose);
      await boot(tester, c);
      await openDrawer(tester);

      await tester.tap(_key('app-drawer-switch'));
      await settle(tester);
      expect(_key('app-switch-tile-home'), findsOneWidget);
      expect(_key('app-switch-tile-stock'), findsOneWidget);
      // Chỉ ô được quyền: Bán hàng chỉ có lối vào thứ hai → không có ô.
      expect(_key('app-switch-tile-sales'), findsNothing);
      expect(_key('app-drawer-all-apps'), findsOneWidget);
      expect(_key('app-drawer-item-inventory_lots'), findsNothing);

      await tester.tap(_key('app-switch-tile-home'));
      await settle(tester);
      expect(_key('app-drawer'), findsOneWidget, reason: 'ngăn vẫn mở');
      expect(_key('app-drawer-item-dashboard'), findsOneWidget);
      expect(_key('app-drawer-item-sales_actions'), findsOneWidget);
      expect(_key('app-drawer-item-inventory_lots'), findsNothing);

      await tester.tap(_key('app-drawer-item-sales_actions'));
      await settle(tester);
      expect(find.text('page Việc của tôi'), findsOneWidget);
      // Đã sang Bàn làm việc: thanh dưới là mục của nó, ứng dụng được nhớ.
      expect(_tab('Tổng quan'), findsWidgets);
      expect(_tab('Lô hàng'), findsNothing);
      expect(c.read(currentAppKeyProvider), homeAppKey);
      expect(prefs.getString('omni.apps.last_app.u1.t1'), homeAppKey);
    });

    testWidgets('đóng ngăn: ✕, chạm lớp tối, vuốt trái, nút Quay lại', (
      tester,
    ) async {
      final c = containerFor(session());
      addTearDown(c.dispose);
      await boot(tester, c);

      await openDrawer(tester);
      await tester.tap(_key('app-drawer-close'));
      await settle(tester);
      expect(_key('app-drawer'), findsNothing);

      await openDrawer(tester);
      await tester.tapAt(const Offset(370, 400));
      await settle(tester);
      expect(_key('app-drawer'), findsNothing);

      await openDrawer(tester);
      await tester.timedDrag(
        _key('app-drawer'),
        const Offset(-200, 0),
        const Duration(milliseconds: 200),
      );
      await settle(tester);
      expect(_key('app-drawer'), findsNothing);

      await openDrawer(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(_key('app-drawer'), findsNothing);
      // Quay lại chỉ đóng ngăn, không rời màn.
      expect(find.text('page Lô hàng'), findsOneWidget);
    });

    testWidgets('một ô: ngăn có chức năng, không có Đổi ứng dụng', (
      tester,
    ) async {
      final c = containerFor(session(permissions: {'kho.read'}));
      addTearDown(c.dispose);
      await boot(tester, c, lastApp: null);
      expect(find.text('page Lô hàng'), findsOneWidget);

      await openDrawer(tester);
      expect(_key('app-drawer-switch'), findsNothing);
      expect(_key('app-drawer-home'), findsOneWidget);
      expect(_key('app-drawer-group-stock'), findsOneWidget);
      await tester.tap(_key('app-drawer-close'));
      await settle(tester);

      // Nhấn giữ ô cuối: không có gì để chọn → không mở sheet.
      await tester.longPress(_tab('Thêm'));
      await settle(tester);
      expect(find.text('Chọn ứng dụng'), findsNothing);
    });
  });

  group('Gần đây', () {
    test(
      'ghi lên đầu, không trùng, tối đa 5, lưu theo người + công ty',
      () async {
        final c = containerFor(session());
        addTearDown(c.dispose);
        final notifier = c.read(recentScreensProvider.notifier);
        for (final r in ['a', 'b', 'c', 'd', 'e', 'f']) {
          await notifier.record('stock', r);
        }
        await notifier.record('stock', 'c');
        expect(c.read(recentScreensProvider).map((e) => e.route), [
          'c',
          'f',
          'e',
          'd',
          'b',
        ]);
        expect(prefs.getString('omni.apps.recent.u1.t1'), contains('"c"'));

        // Mở lại app: đọc lại từ máy.
        final again = containerFor(session());
        addTearDown(again.dispose);
        expect(again.read(recentScreensProvider).length, recentCapacity);
      },
    );

    test('bỏ màn đang xem, bỏ mục không còn quyền, tối đa 3', () async {
      final c = containerFor(session());
      addTearDown(c.dispose);
      await c.read(appManifestProvider.future);
      final layout = c.read(appShellLayoutProvider)!;
      final shown = visibleRecents(
        layout: layout,
        // `inventory.catalog`: màn Kho cũ đã gỡ, còn trong "Gần đây" đã lưu.
        recents: const [
          (app: 'stock', route: 'kho.stock'),
          (app: 'finance', route: 'finance.expenses'),
          (app: 'stock', route: 'kho.counts'),
          (app: homeAppKey, route: 'tasks.list'),
          (app: 'stock', route: 'inventory.catalog'),
          (app: 'stock', route: 'kho.lots'),
        ],
        currentRoute: 'kho.stock',
      );
      expect(shown.map((e) => e.$2.entry.routeName), [
        'kho.counts',
        'tasks.list',
        'kho.lots',
      ]);
    });

    testWidgets('ngăn hiện màn vừa mở ở ứng dụng khác, bỏ màn đang xem', (
      tester,
    ) async {
      final c = containerFor(session());
      addTearDown(c.dispose);
      await boot(tester, c);
      await openDrawer(tester);
      await tester.tap(_key('app-drawer-group-stock'));
      await settle(tester);
      await tester.tap(_key('app-drawer-item-inventory_reservations'));
      await settle(tester);
      // Sang Bàn làm việc qua ngăn.
      await openDrawer(tester);
      await tester.tap(_key('app-drawer-switch'));
      await settle(tester);
      await tester.tap(_key('app-switch-tile-home'));
      await settle(tester);
      await tester.tap(_key('app-drawer-item-dashboard'));
      await settle(tester);
      expect(find.text('page Tổng quan'), findsOneWidget);

      await openDrawer(tester);
      expect(_key('app-recent-stock-kho.counts'), findsOneWidget);
      expect(_key('app-recent-stock-kho.lots'), findsOneWidget);
      expect(_key('app-recent-home-dashboard.home'), findsNothing);

      // Chạm dòng Gần đây: về Kiểm kê, trong Kho.
      await tester.tap(_key('app-recent-stock-kho.counts'));
      await settle(tester);
      expect(find.text('page Kiểm kê'), findsOneWidget);
      expect(c.read(currentAppKeyProvider), 'stock');
    });
  });

  group('nhấn giữ ô cuối', () {
    testWidgets('"Thêm" → sheet Chọn ứng dụng; chọn ô là sang ứng dụng đó', (
      tester,
    ) async {
      final c = containerFor(session());
      addTearDown(c.dispose);
      await boot(tester, c);

      await tester.longPress(_tab('Thêm'));
      await settle(tester);
      expect(find.text('Chọn ứng dụng'), findsOneWidget);
      expect(_key('app-switch-tile-home'), findsOneWidget);
      expect(_key('app-switch-tile-stock'), findsOneWidget);
      // Không phải sheet "Thêm" (chạm thường mới mở sheet đó).
      expect(_key('app-more-inventory_delivered'), findsNothing);

      await tester.tap(_key('app-switch-tile-home'));
      await settle(tester);
      expect(find.text('Chọn ứng dụng'), findsNothing);
      expect(find.text('page Tổng quan'), findsOneWidget);
      expect(c.read(currentAppKeyProvider), homeAppKey);
    });

    testWidgets('"Sửa menu" ở màn Tất cả; nhấn giữ thanh không mở nữa', (
      tester,
    ) async {
      final c = containerFor(session(shell: false));
      addTearDown(c.dispose);
      await boot(tester, c, lastApp: null);
      expect(_tab('Tất cả'), findsOneWidget);

      // Màn "Tất cả" (danh bạ) có nút "Sửa menu" trên thanh trên.
      await tester.tap(_tab('Tất cả'));
      await settle(tester);
      // Nhấn giữ ô cuối không còn mở "Sửa menu" (và không có khung ứng dụng
      // thì cũng không có gì để chọn).
      await tester.longPress(_tab('Tất cả').last);
      await settle(tester);
      expect(find.byType(TabBarEditor), findsNothing);
      expect(find.text('Chọn ứng dụng'), findsNothing);

      await tester.tap(find.byTooltip('Sửa menu'));
      await settle(tester);
      expect(find.byType(TabBarEditor), findsOneWidget);
    });
  });

  // Vuốt ngang GIỮA màn (duyệt 05/12/2026): màn gốc tab → vuốt phải mở ngăn;
  // màn đẩy vào → quay lại; kéo ngang của widget con (dải chip) thắng trước.
  group('vuốt giữa màn', () {
    Future<void> swipe(WidgetTester tester, {double y = 420}) async {
      await tester.timedDragFrom(
        Offset(150, y),
        const Offset(200, 0),
        const Duration(milliseconds: 250),
      );
      await settle(tester);
    }

    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets('${platform.name}, màn gốc tab: vuốt phải mở ngăn', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          final c = containerFor(session());
          addTearDown(c.dispose);
          await boot(tester, c);
          await swipe(tester);
          expect(_key('app-drawer'), findsOneWidget);
          // Vuốt trái trên ngăn: đóng.
          await tester.timedDrag(
            _key('app-drawer'),
            const Offset(-200, 0),
            const Duration(milliseconds: 200),
          );
          await settle(tester);
          expect(_key('app-drawer'), findsNothing);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

      testWidgets('${platform.name}, màn đẩy vào: vuốt phải quay lại', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          final c = containerFor(session());
          addTearDown(c.dispose);
          final router = await boot(tester, c);
          router.go('/kho/lots/l1');
          await settle(tester);
          expect(find.text('page Chi tiết lô'), findsOneWidget);
          await swipe(tester);
          expect(_key('app-drawer'), findsNothing);
          expect(find.text('page Chi tiết lô'), findsNothing);
          expect(find.text('page Lô hàng'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

      testWidgets('${platform.name}: vuốt trên dải cuộn ngang không quay lại', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          final c = containerFor(session());
          addTearDown(c.dispose);
          final router = await boot(tester, c);
          router.go('/kho/lots/l1');
          await settle(tester);
          final strip = tester.getCenter(_key('strip'));
          await swipe(tester, y: strip.dy);
          expect(find.text('page Chi tiết lô'), findsOneWidget);
          expect(_key('app-drawer'), findsNothing);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  });

  group('chữ 1.3× ở 390, Sáng + Tối', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('ngăn, lưới, sheet không tràn — ${mode.name}', (
        tester,
      ) async {
        final c = containerFor(session());
        addTearDown(c.dispose);
        await boot(tester, c, textScale: 1.3, themeMode: mode);
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);

        await openDrawer(tester);
        expect(tester.takeException(), isNull);
        // Nền ngăn đặc = nền trang của theme.
        final panel = tester.widget<Material>(
          find
              .descendant(
                of: _key('app-drawer'),
                matching: find.byType(Material),
              )
              .first,
        );
        final theme = Theme.of(tester.element(_key('app-drawer')));
        expect(panel.color, theme.scaffoldBackgroundColor);
        expect(
          theme.brightness,
          mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
        );

        await tester.tap(_key('app-drawer-switch'));
        await settle(tester);
        expect(tester.takeException(), isNull);
        await tester.tap(_key('app-drawer-close'));
        await settle(tester);

        await tester.longPress(_tab('Thêm'));
        await settle(tester);
        expect(find.text('Chọn ứng dụng'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

final _manifest = AppManifest.fromJson({
  'shell': true,
  'home': ['dashboard', 'sales_actions', 'notifications'],
  'apps': [
    {
      'key': 'sales',
      'name': 'Bán hàng',
      'order': 0,
      'enabled': true,
      'items': [
        {'key': 'inbox'},
        {'key': 'sales_stock'},
      ],
    },
    {
      'key': 'stock',
      'name': 'Kho',
      'order': 1,
      'enabled': true,
      'items': [
        for (final k in [
          'inventory_lots',
          'inventory_stock',
          'kho_suppliers',
          'inventory_reservations',
          'kho_stock',
          'inventory_delivered',
          'kho_aged',
        ])
          {'key': k},
      ],
    },
  ],
});

Widget _page(String title, {bool strip = false}) => Scaffold(
  appBar: OmniTopBar(semanticsTitle: title, allowBack: true),
  body: Column(
    children: [
      // Dải cuộn ngang (như dải chip lọc): kéo ngang của nó thắng vuốt màn.
      if (strip)
        SizedBox(
          key: const ValueKey('strip'),
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (var i = 0; i < 20; i++)
                SizedBox(width: 90, child: Text('chip $i')),
            ],
          ),
        ),
      Expanded(child: Center(child: Text('page $title'))),
    ],
  ),
);

const _inv = AccessRequirement.all(['kho.read']);

class _FakeModule extends OmniModule {
  const _FakeModule();

  @override
  String get id => 'fake';

  @override
  String get title => 'Fake';

  ModuleRoute _r(
    String path,
    String name,
    String title, {
    AccessRequirement access = _inv,
    bool root = false,
    bool strip = false,
    List<ModuleRoute> children = const [],
  }) => ModuleRoute(
    path: path,
    name: name,
    access: access,
    rootNavigator: root,
    children: children,
    builder: (_, _) => _page(title, strip: strip),
  );

  @override
  List<ModuleRoute> routes() => [
    _r(
      '/home',
      'dashboard.home',
      'Tổng quan',
      access: const AccessRequirement.any(['dashboard.read']),
    ),
    _r(
      '/tasks',
      'tasks.list',
      'Việc của tôi',
      access: const AccessRequirement.any(['tasks.read']),
    ),
    _r(
      '/kho/lots',
      'kho.lots',
      'Lô hàng',
      children: [_r(':id', 'kho.lot', 'Chi tiết lô', strip: true)],
    ),
    _r('/kho/stock', 'kho.stock', 'Tồn kho'),
    _r('/kho/suppliers', 'kho.suppliers', 'Nhà cung cấp', root: true),
    _r('/kho/counts', 'kho.counts', 'Kiểm kê', root: true),
    _r('/kho/out', 'kho.out', 'Hàng đã giao', root: true),
    _r('/kho/aged', 'kho.aged', 'Tồn lâu', root: true),
  ];

  ModuleNavEntry _e(
    String route,
    String label,
    List<String> perms, {
    NavWeight weight = NavWeight.secondary,
    NavArea area = NavArea.sales,
    int order = 100,
  }) => ModuleNavEntry(
    moduleId: id,
    label: label,
    icon: LucideIcons.circle,
    selectedIcon: LucideIcons.circle,
    routeName: route,
    area: area,
    weight: weight,
    order: order,
    access: AccessRequirement.any(perms),
  );

  @override
  List<ModuleNavEntry> navEntries() => [
    _e(
      'dashboard.home',
      'Tổng quan',
      ['dashboard.read'],
      weight: NavWeight.primary,
      area: NavArea.work,
      order: 0,
    ),
    _e(
      'tasks.list',
      'Việc của tôi',
      ['tasks.read'],
      weight: NavWeight.primary,
      area: NavArea.work,
      order: 1,
    ),
    _e('kho.stock', 'Tồn kho', ['kho.read'], order: 40),
    _e('kho.lots', 'Lô hàng', ['kho.read'], order: 41),
  ];
}
