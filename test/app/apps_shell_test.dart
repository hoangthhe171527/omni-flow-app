import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/app/router/app_router.dart';
import 'package:omni_app/core/module/module_registry.dart';
import 'package:omni_app/core/module/module_route.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/core/module/omni_module.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/core/storage/preferences_store.dart';
import 'package:omni_app/security/guard/access_requirement.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Khung ứng dụng (cờ `app_shell`): màn Chọn ứng dụng sau khi chọn công ty,
/// thanh dưới theo ứng dụng. Cờ tắt hoặc API cũ thì app y như trước.
/// Mục thanh tab theo nhãn đọc màn hình (nhãn có thể kèm số: "Hộp thư, 3").
/// Thanh tab chỉ icon (phong cách iOS 25/11/2026) nên không tìm được qua chữ;
/// `testWidgets` bật ngữ nghĩa sẵn.
Finder _tab(String name) =>
    find.bySemanticsLabel(RegExp('^${RegExp.escape(name)}(,|\$)'));

void main() {
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  const allCaps = {appsManifestCapability, 'kho', 'nhap_khau'};
  const admin = {'dashboard.read', 'tasks.read', 'kho.read'};

  Session session({
    Set<String> permissions = admin,
    bool shell = true,
    Set<String> caps = allCaps,
    bool? tabBar = true,
  }) => Session(
    status: SessionStatus.authenticated,
    user: const SessionUser(id: 'u1', fullName: 'Lan', email: 'lan@a.vn'),
    tenant: const SessionTenant(id: 't1', name: 'Công ty Sao Mai'),
    policy: AccessPolicy(permissions),
    // `app_tab_bar` (duyệt 04/12/2026): null = API cũ không gửi khoá.
    features: {appShellFeature: shell, 'app_tab_bar': ?tabBar},
    apiCapabilities: caps,
  );

  ProviderContainer containerFor(Session s, {AppManifest? manifest}) =>
      ProviderContainer(
        overrides: [
          modulesProvider.overrideWithValue(const [_FakeModule()]),
          // Bài này kiểm khung CHIA ỨNG DỤNG; bản khai báo giả ít mục nên tắt
          // menu gọn (kiểm riêng ở `compact_menu_test.dart`).
          compactMenuMaxProvider.overrideWithValue(0),
          sharedPreferencesProvider.overrideWithValue(prefs),
          sessionProvider.overrideWithValue(s),
          appManifestProvider.overrideWith(
            (ref) async =>
                sessionWantsAppShell(s) ? manifest ?? _manifest : null,
          ),
        ],
      );

  /// SplashPage quay spinner không ngừng — bơm khoảng cố định thay vì settle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<String> boot(WidgetTester tester, ProviderContainer c) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await c.read(appManifestProvider.future);
    final router = c.read(routerProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          routerConfig: router,
          debugShowCheckedModeBanner: false,
        ),
      ),
    );
    await settle(tester);
    return router.routerDelegate.currentConfiguration.uri.toString();
  }

  group('bố cục từ bản khai báo', () {
    test('Kho: 4 mục đầu theo bản khai báo, còn lại vào Thêm', () {
      final c = containerFor(session());
      addTearDown(c.dispose);
      return c.read(appManifestProvider.future).then((_) {
        final layout = c.read(appShellLayoutProvider)!;
        expect(layout.entries.map((a) => a.key), ['home', 'stock']);
        final stock = layout.byKey('stock')!;
        // K4 (Bản Chính đợt 6D): thấy `nk_lots` thì Lô hàng của Kho ẩn.
        expect(stock.tabs.map((i) => i.key), [
          'inventory_stock',
          'kho_suppliers',
          'inventory_reservations',
          'inventory_delivered',
        ]);
        // `kho_stock` trùng màn với `inventory_stock` (khoá cũ giữ cho app cũ
        // trên store) → chỉ một lần; `kho_catalog` chưa có màn app → bỏ.
        // Tồn lâu là thẻ của Tồn kho, không nằm trong menu.
        expect(stock.more.map((i) => i.key), ['kho_new_goods', 'nk_lots']);
        expect(
          [
            for (final g in stock.tabGroups) [for (final i in g) i.key],
          ],
          [
            ['inventory_stock', 'kho_aged'],
          ],
        );
        expect(stock.hasMore, isTrue);
        // Bán hàng chỉ có "Tồn kho" (lối vào thứ hai) — không đủ để hiện ô.
        expect(layout.byKey('sales'), isNull);
      });
    });

    test('API thiếu khả năng của màn thì mục đó không vẽ', () async {
      final c = containerFor(session(caps: {appsManifestCapability, 'kho'}));
      addTearDown(c.dispose);
      await c.read(appManifestProvider.future);
      final layout = c.read(appShellLayoutProvider)!;
      // Không thấy Nhập khẩu: Lô hàng giữ ở Kho (K4).
      expect(layout.byKey('stock')!.all.map((i) => i.key), [
        'inventory_lots',
        'inventory_stock',
        'kho_suppliers',
        'inventory_reservations',
        'inventory_delivered',
        'kho_new_goods',
      ]);
      // Màn đã có chỗ trong bản khai báo không trôi về Bàn làm việc.
      expect(
        layout.home.all.map((i) => i.entry.routeName),
        isNot(contains('import.lots')),
      );

      final noKho = containerFor(session(caps: {appsManifestCapability}));
      addTearDown(noKho.dispose);
      await noKho.read(appManifestProvider.future);
      expect(noKho.read(appShellLayoutProvider)!.byKey('stock'), isNull);
    });

    test('ứng dụng công ty tắt thì không có ô', () async {
      final c = containerFor(
        session(),
        manifest: AppManifest.fromJson({
          ..._manifestJson,
          'apps': [
            for (final a in _manifestJson['apps'] as List)
              {...a as Map<String, dynamic>, 'enabled': a['key'] != 'stock'},
          ],
        }),
      );
      addTearDown(c.dispose);
      await c.read(appManifestProvider.future);
      expect(c.read(appShellLayoutProvider)!.entries.map((a) => a.key), [
        'home',
      ]);
    });

    test(
      'hidden_items ẩn mục được liệt kê mà không đẩy về Bàn làm việc',
      () async {
        final c = containerFor(
          session(),
          manifest: AppManifest.fromJson({
            ..._manifestJson,
            'hidden_items': ['inventory_stock', 'kho_stock'],
          }),
        );
        addTearDown(c.dispose);
        await c.read(appManifestProvider.future);
        final layout = c.read(appShellLayoutProvider)!;
        final stock = layout.byKey('stock')!;
        expect(stock.all.map((i) => i.key), isNot(contains('inventory_stock')));
        expect(stock.all.map((i) => i.key), isNot(contains('kho_stock')));
        expect(
          layout.home.all.map((i) => i.key),
          isNot(contains('inventory_stock')),
        );
      },
    );

    test('mục nhóm settings (cài đặt của ứng dụng) chỉ có trên web', () async {
      final c = containerFor(
        session(),
        manifest: AppManifest.fromJson({
          ..._manifestJson,
          'apps': [
            for (final a in _manifestJson['apps'] as List)
              {
                ...a as Map<String, dynamic>,
                'items': [
                  for (final i in a['items'] as List)
                    (i as Map<String, dynamic>)['key'] == 'nk_lots'
                        ? {...i, 'group': 'settings'}
                        : i,
                ],
              },
          ],
        }),
      );
      addTearDown(c.dispose);
      await c.read(appManifestProvider.future);
      final layout = c.read(appShellLayoutProvider)!;
      final keys = [
        for (final app in layout.entries)
          for (final i in app.all) i.key,
      ];
      // Không lên ứng dụng nào, cũng không trôi về Bàn làm việc.
      expect(keys, isNot(contains('nk_lots')));
      expect(keys, isNot(contains('import.lots')));
    });

    test(
      'vai không cho dùng Bàn làm việc (home_enabled: false) thì không có ô đó',
      () async {
        final c = containerFor(
          session(),
          manifest: AppManifest.fromJson({
            ..._manifestJson,
            'home_enabled': false,
          }),
        );
        addTearDown(c.dispose);
        await c.read(appManifestProvider.future);
        expect(c.read(appShellLayoutProvider)!.entries.map((a) => a.key), [
          'stock',
        ]);
      },
    );

    test('vào thẳng: cờ bật thì landing là /apps, tắt hoặc API cũ như cũ', () {
      String landing(Session s) {
        final c = containerFor(s);
        addTearDown(c.dispose);
        return landingPath(c.read(Provider<Ref>((ref) => ref)));
      }

      expect(landing(session()), '/apps?resume=1');
      expect(landing(session(shell: false)), '/home');
      expect(landing(session(caps: {'kho'})), '/home');
    });
  });

  group('luồng thật qua router', () {
    testWidgets('nhiều ô: ra màn Chọn ứng dụng; vào Kho thấy 4 mục + Thêm', (
      tester,
    ) async {
      final c = containerFor(session());
      addTearDown(c.dispose);

      expect(await boot(tester, c), '/apps?resume=1');
      expect(find.text('Bàn làm việc'), findsOneWidget);
      expect(find.text('Kho'), findsOneWidget);
      expect(find.text('Công ty Sao Mai'), findsOneWidget);
      // Hướng "Quỹ đạo" (duyệt 26/11/2026): ô chữ viết tắt cạnh tên công ty,
      // ô tìm ghim ở đáy tầm ngón cái, quỹ đạo mờ không logo ở góc trên phải.
      expect(find.text('SM'), findsOneWidget);
      expect(
        tester.getRect(find.byKey(const ValueKey('apps-search'))).bottom,
        greaterThan(844 * 0.85),
      );
      expect(find.byType(OmniOrbit), findsOneWidget);
      expect(find.byType(OmniBrandMark), findsNothing);
      // Ô ứng dụng 58 nằm gọn trong bề ngang 390.
      final tile = tester.getRect(find.byKey(const ValueKey('app-tile-stock')));
      expect(tile.right, lessThanOrEqualTo(390));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('app-tile-stock')));
      await settle(tester);

      expect(find.text('page Tồn kho'), findsOneWidget);
      for (final label in [
        // Tên đầy đủ đọc màn hình của từng mục tab (thanh chỉ còn icon).
        'Tồn kho',
        'Nhà cung cấp',
        'Kiểm kê',
        'Hàng đã giao',
        'Thêm',
      ]) {
        expect(_tab(label), findsWidgets, reason: label);
      }
      // Thanh dưới tự chọn cũ ("Tất cả") không dùng khi khung bật.
      expect(_tab('Tất cả'), findsNothing);
      expect(find.byKey(const ValueKey('app-drawer-button')), findsOneWidget);

      // Mục thứ 3 là màn con (branch bản sao) — vẫn nằm trong khung.
      await tester.tap(_tab('Nhà cung cấp'));
      await settle(tester);
      expect(find.text('page Nhà cung cấp'), findsOneWidget);
      expect(_tab('Thêm'), findsOneWidget);

      // Thêm: sheet nhóm lồng chứa các mục còn lại.
      await tester.tap(_tab('Thêm'));
      await settle(tester);
      expect(find.byKey(const ValueKey('app-more-kho_new_goods')), findsOne);
      await tester.tap(find.byKey(const ValueKey('app-more-kho_new_goods')));
      await settle(tester);
      expect(find.text('page Hàng mới'), findsOneWidget);

      // Nút ứng dụng mở ngăn; "Tất cả ứng dụng" neo ở đáy cột phải.
      await tester.tap(find.byKey(const ValueKey('app-drawer-button')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('app-drawer-all-apps')));
      await settle(tester);
      expect(find.byKey(const ValueKey('app-tile-home')), findsOneWidget);
    });

    testWidgets(
      'mở lại: vào thẳng ứng dụng dùng lần trước; nút lưới vẫn ra lưới',
      (tester) async {
        final c = containerFor(session());
        addTearDown(c.dispose);
        await c.read(lastAppStoreProvider).write('stock');

        expect(await boot(tester, c), isNot(startsWith('/apps')));
        expect(find.text('page Tồn kho'), findsOneWidget);
        expect(find.byKey(const ValueKey('app-tile-home')), findsNothing);

        // Chủ động mở màn Ứng dụng từ ngăn: hiện lưới, không tự nhảy lại.
        await tester.tap(find.byKey(const ValueKey('app-drawer-button')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('app-drawer-all-apps')));
        await settle(tester);
        expect(find.byKey(const ValueKey('app-tile-home')), findsOneWidget);
      },
    );

    testWidgets(
      'mở lại: nhớ theo người + công ty; ứng dụng đã mất thì ra lưới',
      (tester) async {
        final c = containerFor(session());
        addTearDown(c.dispose);
        // Ghi cho công ty khác và một ứng dụng không còn trong lưới.
        await prefs.setString('omni.apps.last_app.u1.t2', 'stock');
        await c.read(lastAppStoreProvider).write('finance');

        expect(await boot(tester, c), '/apps?resume=1');
        expect(find.byKey(const ValueKey('app-tile-home')), findsOneWidget);
      },
    );

    testWidgets('mục trong Thêm cần xử lý: ô Thêm có chấm đỏ', (tester) async {
      final c = containerFor(
        session(caps: {...allCaps, 'kho.dot3a'}),
        manifest: _manifestAdjust,
      );
      addTearDown(c.dispose);
      await boot(tester, c);
      await tester.tap(find.byKey(const ValueKey('app-tile-stock')));
      await settle(tester);
      expect(
        c.read(appShellLayoutProvider)!.byKey('stock')!.more.map((i) => i.key),
        contains('kho_adjust'),
      );
      expect(find.bySemanticsLabel('Thêm, có mục cần xử lý'), findsOneWidget);
      // Hết phiếu chờ: chấm tắt.
      c.read(_adjustPending.notifier).state = 0;
      await settle(tester);
      expect(find.bySemanticsLabel('Thêm, có mục cần xử lý'), findsNothing);
      expect(_tab('Thêm'), findsOneWidget);
    });

    group('cờ app_tab_bar tắt (artifact app-0412)', () {
      Future<ProviderContainer> bootStock(
        WidgetTester tester, {
        bool? tabBar = false,
      }) async {
        final c = containerFor(
          session(caps: {...allCaps, 'kho.dot3a'}, tabBar: tabBar),
          manifest: _manifestAdjust,
        );
        addTearDown(c.dispose);
        await boot(tester, c);
        await tester.tap(find.byKey(const ValueKey('app-tile-stock')));
        await settle(tester);
        return c;
      }

      // Header gọn (duyệt 09/12/2026): không còn ☰ riêng — chấm "cần xử lý"
      // nằm trên ô màu của nút ứng dụng.
      testWidgets('ẩn thanh tab, ô ứng dụng mang chấm đỏ; hết việc thì tắt', (
        tester,
      ) async {
        final c = await bootStock(tester);
        expect(_tab('Thêm'), findsNothing);
        expect(find.byKey(const ValueKey('shell-menu-button')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('app-drawer-button')),
            matching: find.byKey(const ValueKey('shell-menu-dot')),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'mở menu, có mục cần xử lý$')),
          findsOneWidget,
        );
        c.read(_adjustPending.notifier).state = 0;
        await settle(tester);
        expect(find.byKey(const ValueKey('shell-menu-dot')), findsNothing);
      });

      testWidgets('API cũ không gửi khoá: cũng ẩn thanh tab', (tester) async {
        await bootStock(tester, tabBar: null);
        expect(_tab('Thêm'), findsNothing);
        expect(find.byKey(const ValueKey('shell-menu-dot')), findsOneWidget);
      });

      testWidgets('cờ bật: thanh tab như cũ, chấm ở tab', (tester) async {
        await bootStock(tester, tabBar: true);
        expect(_tab('Thêm'), findsOneWidget);
        expect(find.byKey(const ValueKey('shell-menu-dot')), findsNothing);
      });

      // Ngăn một cột (duyệt 09/12/2026): chấm ở dòng trang có việc, thấy
      // ngay khi mở ngăn (không cần chạm nhóm).
      testWidgets('nút ứng dụng mở ngăn: trang có việc mang chấm', (
        tester,
      ) async {
        await bootStock(tester);
        await tester.tap(find.byKey(const ValueKey('app-drawer-button')));
        await settle(tester);
        expect(find.byKey(const ValueKey('app-drawer')), findsOneWidget);
        Finder dotIn(String key) => find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(OmniUnreadDot),
        );
        expect(dotIn('app-drawer-item-kho_adjust'), findsOneWidget);
        expect(dotIn('app-drawer-item-inventory_reservations'), findsNothing);
        expect(dotIn('app-drawer-group-inbound'), findsNothing);
      });

      testWidgets('bấm nút ứng dụng hai lần nhanh: chỉ một ngăn', (
        tester,
      ) async {
        await bootStock(tester);
        final menu = find.byKey(const ValueKey('app-drawer-button'));
        await tester.tap(menu);
        await tester.tap(menu, warnIfMissed: false);
        await settle(tester);
        expect(find.byKey(const ValueKey('app-drawer')), findsOneWidget);
      });

      testWidgets('không khung ứng dụng: giữ thanh tab (không có ngăn)', (
        tester,
      ) async {
        final c = containerFor(session(shell: false, tabBar: false));
        addTearDown(c.dispose);
        await boot(tester, c);
        expect(find.byKey(const ValueKey('app-drawer-button')), findsNothing);
        expect(_tab('Tất cả'), findsOneWidget);
      });
    });

    testWidgets('màn có thẻ: Tồn kho · Tồn lâu đổi màn tại chỗ, menu giữ mục '
        'chủ (Bản Chính đợt 6D)', (tester) async {
      final c = containerFor(session());
      addTearDown(c.dispose);
      await c.read(lastAppStoreProvider).write('stock');
      await boot(tester, c);
      expect(find.text('page Tồn kho'), findsOneWidget);

      final tabs = find.byKey(const ValueKey('page-tabs'));
      expect(tabs, findsOneWidget);
      Finder inTabs(String t) =>
          find.descendant(of: tabs, matching: find.text(t));
      expect(inTabs('Tồn kho'), findsOneWidget);
      expect(inTabs('Tồn lâu'), findsOneWidget);

      await tester.tap(inTabs('Tồn lâu'));
      await settle(tester);
      expect(find.text('page Tồn lâu'), findsOneWidget);
      // Màn thẻ là gốc (không ‹), thanh dưới vẫn chọn Tồn kho.
      expect(find.byKey(const ValueKey('page-tabs')), findsOneWidget);
      expect(_tab('Tồn kho'), findsWidgets);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('page-tabs')),
          matching: find.text('Tồn kho'),
        ),
      );
      await settle(tester);
      expect(find.text('page Tồn kho'), findsOneWidget);

      // Màn không thuộc nhóm thẻ nào: không có thanh thẻ.
      await tester.tap(_tab('Nhà cung cấp'));
      await settle(tester);
      expect(find.text('page Nhà cung cấp'), findsOneWidget);
      expect(find.byKey(const ValueKey('page-tabs')), findsNothing);
    });

    testWidgets('chọn ô thì nhớ cho lần sau', (tester) async {
      final c = containerFor(session());
      addTearDown(c.dispose);
      await boot(tester, c);
      await tester.tap(find.byKey(const ValueKey('app-tile-stock')));
      await settle(tester);
      expect(prefs.getString('omni.apps.last_app.u1.t1'), 'stock');
    });

    testWidgets('một ô: vào thẳng ô đó; ngăn chỉ có chức năng, không lưới', (
      tester,
    ) async {
      final c = containerFor(session(permissions: {'kho.read'}));
      addTearDown(c.dispose);

      expect(await boot(tester, c), '/kho/stock');
      expect(find.text('page Tồn kho'), findsOneWidget);
      expect(_tab('Thêm'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('app-drawer-button')));
      await settle(tester);
      expect(find.byKey(const ValueKey('app-drawer')), findsOneWidget);
      expect(find.byKey(const ValueKey('app-drawer-all-apps')), findsNothing);
    });

    testWidgets('cờ tắt: như cũ — vào tab đầu, có "Tất cả"', (tester) async {
      final c = containerFor(session(shell: false));
      addTearDown(c.dispose);

      expect(await boot(tester, c), '/home');
      expect(_tab('Tất cả'), findsOneWidget);
      expect(find.byKey(const ValueKey('app-drawer-button')), findsNothing);
    });

    testWidgets('API thiếu capability apps.manifest: như cũ', (tester) async {
      final c = containerFor(
        session(caps: allCaps.difference({appsManifestCapability})),
      );
      addTearDown(c.dispose);

      expect(await boot(tester, c), '/home');
      expect(_tab('Tất cả'), findsOneWidget);
    });

    testWidgets('bản khai báo nói tắt (shell: false) thì /apps trả về như cũ', (
      tester,
    ) async {
      final c = containerFor(
        session(),
        manifest: AppManifest.fromJson({..._manifestJson, 'shell': false}),
      );
      addTearDown(c.dispose);

      expect(await boot(tester, c), '/home');
      expect(_tab('Tất cả'), findsOneWidget);
    });
  });
}

final _manifestJson = <String, dynamic>{
  'shell': true,
  'home': ['dashboard', 'sales_actions', 'reminders', 'notifications'],
  'apps': [
    {
      'key': 'sales',
      'name': 'Bán hàng',
      'order': 0,
      'enabled': true,
      'items': [
        {'key': 'inbox', 'group': null},
        {'key': 'sales_stock', 'group': null},
        {'key': 'reports', 'group': 'reports'},
      ],
    },
    {
      'key': 'stock',
      'name': 'Kho',
      'order': 1,
      'enabled': true,
      'items': [
        // Như bản khai báo của API sau khi gỡ Kho cũ (03/12/2026): khoá
        // `inventory_*` giữ cho app cũ, xen với khoá `kho_*`.
        for (final k in [
          'inventory_lots',
          'inventory_stock',
          'kho_suppliers',
          'inventory_reservations',
          'kho_stock',
          'inventory_delivered',
          'kho_new_goods',
          'kho_aged',
          'nk_lots',
          'kho_catalog',
        ])
          {'key': k, 'group': null},
      ],
    },
    {
      'key': 'system',
      'name': 'Hệ thống',
      'order': 2,
      'enabled': true,
      'items': [
        {'key': 'channels', 'group': null},
      ],
    },
  ],
};

final _manifest = AppManifest.fromJson(_manifestJson);

/// Số phiếu điều chỉnh chờ duyệt giả (huy hiệu của mục "Điều chỉnh kho").
final _adjustPending = StateProvider<int>((ref) => 2);

/// Bản khai báo có thêm `kho_adjust` trong Kho (Đợt 3a).
final _manifestAdjust = AppManifest.fromJson({
  ..._manifestJson,
  'apps': [
    for (final a
        in (_manifestJson['apps'] as List).cast<Map<String, dynamic>>())
      if (a['key'] == 'stock')
        {
          ...a,
          'items': [
            ...a['items'] as List,
            {'key': 'kho_adjust', 'group': null},
          ],
        }
      else
        a,
  ],
});

/// Trang giả có thanh thẻ như màn thật (`OmniPageTabs.of`, Bản Chính đợt 6D).
Widget _page(String title, [String? route]) => Builder(
  builder: (context) => Scaffold(
    appBar: OmniTopBar(
      semanticsTitle: title,
      tabs: route == null ? null : OmniPageTabs.of(context, route),
    ),
    body: Center(child: Text('page $title')),
  ),
);

const _inv = AccessRequirement.all(['kho.read']);

/// Router thật, trang giả: đủ route để dựng Bàn làm việc và Kho.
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
  }) => ModuleRoute(
    path: path,
    name: name,
    access: access,
    rootNavigator: root,
    builder: (_, _) => _page(title, name),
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
    _r('/kho/lots', 'kho.lots', 'Lô hàng'),
    _r('/kho/stock', 'kho.stock', 'Tồn kho'),
    _r('/kho/suppliers', 'kho.suppliers', 'Nhà cung cấp', root: true),
    _r('/kho/counts', 'kho.counts', 'Kiểm kê', root: true),
    _r('/kho/out', 'kho.out', 'Hàng đã giao', root: true),
    _r('/kho/aged', 'kho.aged', 'Tồn lâu', root: true),
    _r('/kho/new-goods', 'kho.newGoods', 'Hàng mới', root: true),
    _r('/import/lots', 'import.lots', 'Theo dõi lô', root: true),
    _r('/kho/adjustments', 'kho.adjust', 'Điều chỉnh kho', root: true),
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
    _e('import.lots', 'Theo dõi lô', ['kho.read'], order: 42),
    // Phiếu điều chỉnh chờ duyệt (Đợt 3a): huy hiệu "cần xử lý" → chấm ở
    // ô "Thêm" khi mục nằm trong "Thêm".
    ModuleNavEntry(
      moduleId: id,
      label: 'Điều chỉnh kho',
      icon: LucideIcons.circle,
      selectedIcon: LucideIcons.circle,
      routeName: 'kho.adjust',
      area: NavArea.sales,
      weight: NavWeight.secondary,
      order: 43,
      access: const AccessRequirement.any(['kho.read']),
      capabilities: const ['kho.dot3a'],
      badge: _adjustPending,
      badgeTone: NavBadgeTone.alert,
      badgeDisplay: NavBadgeDisplay.dot,
    ),
  ];
}
