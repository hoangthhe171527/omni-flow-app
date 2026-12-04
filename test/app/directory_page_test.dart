import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/app/perf/performance_controller.dart';
import 'package:omni_app/app/shell/directory_page.dart';
import 'package:omni_app/app/shell/tab_icons.dart';
import 'package:omni_app/core/module/module_registry.dart';
import 'package:omni_app/core/module/module_route.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/core/module/omni_module.dart';
import 'package:omni_app/core/storage/preferences_store.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/core/theme/theme_mode_controller.dart';
import 'package:omni_app/design/tokens/tokens.dart';
import 'package:omni_app/modules/settings/settings_module.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _unread = Provider<int>((ref) => 12);
final _overdue = Provider<int>((ref) => 3);

ModuleNavEntry _entry(
  String label,
  NavArea area, {
  ProviderListenable<int>? badge,
  NavBadgeTone tone = NavBadgeTone.unread,
  NavBadgeDisplay display = NavBadgeDisplay.count,
  String? subtitle,
}) => ModuleNavEntry(
  moduleId: label,
  label: label,
  subtitle: subtitle,
  routeName: 'route.$label',
  icon: LucideIcons.circle,
  selectedIcon: LucideIcons.circle,
  area: area,
  badge: badge,
  badgeTone: tone,
  badgeDisplay: display,
);

class _FakeModule extends OmniModule {
  const _FakeModule();

  @override
  String get id => 'fake';

  @override
  String get title => 'Fake';

  @override
  List<ModuleRoute> routes() => const [];

  @override
  List<ModuleNavEntry> navEntries() => [
    _entry(
      'Việc của tôi',
      NavArea.work,
      badge: _overdue,
      tone: NavBadgeTone.alert,
    ),
    _entry(
      'Hộp thư',
      NavArea.communication,
      badge: _unread,
      display: NavBadgeDisplay.dot,
    ),
    _entry('Khách hàng', NavArea.sales),
    _entry('Nhân viên', NavArea.admin),
    _entry(
      'Quyền của tôi',
      NavArea.account,
      subtitle: 'Xem những gì bạn được phép làm',
    ),
  ];
}

class _NoAdminModule extends _FakeModule {
  const _NoAdminModule();

  @override
  List<ModuleNavEntry> navEntries() => [
    for (final e in super.navEntries())
      if (e.area != NavArea.admin) e,
  ];
}

class _FiveSalesModule extends OmniModule {
  const _FiveSalesModule();

  @override
  String get id => 'five-sales';

  @override
  String get title => 'Five sales';

  @override
  List<ModuleRoute> routes() => const [];

  @override
  List<ModuleNavEntry> navEntries() => [
    for (var index = 1; index <= 5; index++)
      _entry('Bán hàng $index', NavArea.sales),
  ];
}

class _LongLabelModule extends OmniModule {
  const _LongLabelModule();

  static const labels = [
    'Kênh kết nối',
    'Việc của tôi',
    'Tổng hợp chi phí',
    'Thông báo',
    'Khách',
  ];

  @override
  String get id => 'long-labels';

  @override
  String get title => 'Long labels';

  @override
  List<ModuleRoute> routes() => const [];

  @override
  List<ModuleNavEntry> navEntries() => [
    for (final label in labels) _entry(label, NavArea.sales),
  ];
}

const _session = Session(
  status: SessionStatus.authenticated,
  user: SessionUser(id: 'u', fullName: 'Trần Huy Hoàng', email: 'h@x.vn'),
  tenant: SessionTenant(id: 't-1', name: 'Xưởng đàn Hoàng Gia'),
  policy: AccessPolicy({}),
);

class _FakeSession extends SessionController {
  @override
  Session build() => _session;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'nhóm theo ứng dụng như web: Thông báo ở Bàn làm việc, việc ở Công việc',
    () {
      final sections = buildDirectorySections(
        {
          NavArea.work: [
            _entry('Việc', NavArea.work),
            _entry('Dòng việc', NavArea.work),
          ],
          NavArea.communication: [
            _entry('Hộp thư', NavArea.communication),
            ModuleNavEntry(
              moduleId: 'notifications',
              label: 'Thông báo',
              routeName: 'notifications.centre',
              icon: LucideIcons.circle,
              selectedIcon: LucideIcons.circle,
              area: NavArea.communication,
            ),
          ],
          NavArea.account: [_entry('Quyền của tôi', NavArea.account)],
        },
        open: (_) {},
        query: '',
      );

      expect(sections.map((section) => section.label), [
        'Bàn làm việc',
        'Bán hàng',
        'Công việc',
      ]);
      expect(sections[0].tiles.map((tile) => tile.label), ['Thông báo']);
      expect(sections[1].tiles.map((tile) => tile.label), ['Hộp thư']);
      expect(sections[2].tiles.map((tile) => tile.label), [
        'Việc',
        'Dòng việc',
      ]);
    },
  );

  test(
    'Bàn làm việc: Tổng quan, Việc của tôi, Thông báo; cấu hình chỉ ở web',
    () {
      ModuleNavEntry routed(String label, String route, NavArea area) =>
          ModuleNavEntry(
            moduleId: label,
            label: label,
            routeName: route,
            icon: LucideIcons.circle,
            selectedIcon: LucideIcons.circle,
            area: area,
          );
      final sections = buildDirectorySections(
        {
          NavArea.work: [
            routed('Dòng việc', 'plans.timeline', NavArea.work),
            routed('Việc của tôi', 'tasks.list', NavArea.work),
            routed('Tổng quan', 'dashboard.home', NavArea.work),
          ],
          NavArea.communication: [
            routed('Thông báo', 'notifications.centre', NavArea.communication),
            routed('Kênh kết nối', 'channels.list', NavArea.communication),
          ],
          NavArea.finance: [
            routed('Sổ chi phí', 'finance.expenses', NavArea.finance),
            routed('Danh mục chi', 'finance.catalog', NavArea.finance),
          ],
        },
        open: (_) {},
        query: '',
      );
      expect(sections.map((section) => section.label), [
        'Bàn làm việc',
        'Công việc',
        'Tài chính',
      ]);
      expect(sections.first.tiles.map((tile) => tile.label), [
        'Tổng quan',
        'Việc của tôi',
        'Thông báo',
      ]);
      final all = [
        for (final section in sections)
          for (final tile in section.tiles) tile.label,
      ];
      expect(all, isNot(contains('Kênh kết nối')));
      expect(all, isNot(contains('Danh mục chi')));
    },
  );

  test('Tài chính riêng như web; Nhân viên về Nhân sự', () {
    final sections = buildDirectorySections(
      {
        NavArea.admin: [_entry('Nhân viên', NavArea.admin)],
        NavArea.finance: [
          _entry('Sổ chi phí', NavArea.finance),
          _entry('Tổng hợp chi phí', NavArea.finance),
        ],
      },
      open: (_) {},
      query: '',
    );

    expect(sections.map((section) => section.label), ['Tài chính', 'Nhân sự']);
    expect(sections.first.tiles.map((tile) => tile.label), [
      'Sổ chi phí',
      'Tổng hợp chi phí',
    ]);
  });

  Future<void> pump(
    WidgetTester tester, {
    OmniModule module = const _FakeModule(),
    bool reducedMotion = false,
    bool settle = true,
    Size size = const Size(390, 1600),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const DirectoryPage()),
        GoRoute(
          path: '/account',
          name: SettingsModule.account,
          builder: (_, _) => const Text('ACCOUNT'),
        ),
        GoRoute(
          path: '/notification-settings',
          name: SettingsModule.notifications,
          builder: (_, _) => const Text('NOTIFICATION SETTINGS'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modulesProvider.overrideWithValue([module]),
          sharedPreferencesProvider.overrideWithValue(prefs),
          sessionControllerProvider.overrideWith(_FakeSession.new),
        ],
        child: MaterialApp.router(
          theme: OmniTheme.light(),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reducedMotion,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  testWidgets('nhóm theo bố cục mới, cài đặt và trợ giúp ở cuối', (t) async {
    await pump(t);
    final labels = t
        .widgetList<Text>(
          find.descendant(
            of: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.header == true,
            ),
            matching: find.byType(Text),
          ),
        )
        .map((e) => e.data)
        // Logo của thanh trên cũng là header (chữ Viomni là Text.rich).
        .where((l) => l != null && l != 'Tất cả')
        .toList();
    // Đầu nhóm chữ HOA (spec phong cách iOS §3.4).
    expect(labels, [
      'BÁN HÀNG',
      'CÔNG VIỆC',
      'NHÂN SỰ',
      'CÀI ĐẶT ỨNG DỤNG',
      'TRỢ GIÚP',
    ]);
  });

  testWidgets('màn hẹp tự giảm còn 3 cột và không tràn', (t) async {
    await pump(
      t,
      module: const _FiveSalesModule(),
      size: const Size(320, 1600),
    );

    final firstRow = [
      'Bán hàng 1',
      'Bán hàng 2',
      'Bán hàng 3',
    ].map((label) => t.getCenter(find.text(label)).dy).toSet();
    expect(firstRow, hasLength(1));
    expect(
      t.getCenter(find.text('Bán hàng 4')).dy,
      greaterThan(firstRow.single),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('cỡ chữ lớn tự giảm cột, nhãn tối đa hai dòng', (t) async {
    await pump(t, module: const _FiveSalesModule(), textScale: 1.6);

    final firstRow = [
      'Bán hàng 1',
      'Bán hàng 2',
      'Bán hàng 3',
    ].map((label) => t.getCenter(find.text(label)).dy).toSet();
    expect(firstRow, hasLength(1));
    expect(
      t.getCenter(find.text('Bán hàng 4')).dy,
      greaterThan(firstRow.single),
    );
    expect(t.widget<Text>(find.text('Bán hàng 1')).maxLines, 2);
    expect(t.takeException(), isNull);
  });

  testWidgets('hàng cuối thiếu ô chỉ dựng số tile thật và ôm đúng hai hàng', (
    t,
  ) async {
    await pump(t, module: const _FiveSalesModule());

    final gridFinder = find.byKey(const Key('directory-tile-grid-0'));
    final grid = t.widget<Wrap>(gridFinder);
    expect(grid.children, hasLength(5));

    final firstRow = [
      'Bán hàng 1',
      'Bán hàng 2',
      'Bán hàng 3',
      'Bán hàng 4',
    ].map((label) => t.getCenter(find.text(label)).dy).toSet();
    expect(firstRow, hasLength(1));
    expect(
      t.getCenter(find.text('Bán hàng 5')).dy,
      greaterThan(firstRow.single),
    );

    // Ô là SizedBox con trực tiếp của Wrap — xa nhất trong lưới; nhãn hai
    // dòng cân (_BalancedLabel) có SizedBox riêng nằm gần chữ hơn.
    final firstTile = find
        .ancestor(
          of: find.text('Bán hàng 1'),
          matching: find.descendant(
            of: gridFinder,
            matching: find.byType(SizedBox),
          ),
        )
        .last;
    expect(
      t.getSize(gridFinder).height,
      moreOrLessEquals(t.getSize(firstTile).height * 2 + grid.runSpacing),
    );
  });

  testWidgets('toàn bộ ô là vùng chạm lớn hơn 44dp và badge không lệch icon', (
    t,
  ) async {
    await pump(t);

    final inboxInk = find
        .ancestor(of: find.text('Hộp thư'), matching: find.byType(InkWell))
        .first;
    final inboxSize = t.getSize(inboxInk);
    expect(inboxSize.width, greaterThanOrEqualTo(44));
    expect(inboxSize.height, greaterThanOrEqualTo(44));

    final iconCenters = ['Hộp thư', 'Khách hàng'].map((label) {
      final tile = find
          .ancestor(of: find.text(label), matching: find.byType(InkWell))
          .first;
      return t
          .getCenter(
            find.descendant(of: tile, matching: find.byType(Icon)).first,
          )
          .dy;
    }).toSet();
    expect(iconCenters, hasLength(1));
  });

  testWidgets('mọi ô: icon đặc màu mực, không ô nền (phương án C 26/11)', (
    t,
  ) async {
    await pump(t);
    final ink = OmniTheme.light().colorScheme.onSurface;
    final icons = t.widgetList<Icon>(find.byIcon(LucideIcons.circle)).toList();
    expect(icons, isNotEmpty);
    for (final icon in icons) {
      expect(icon.color, ink);
      expect(icon.size, 30);
    }
    // Không còn ô nền màu bọc icon.
    final tinted = find.ancestor(
      of: find.byIcon(LucideIcons.circle).first,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration! as BoxDecoration).color != null,
      ),
    );
    expect(tinted, findsNothing);
  });

  test('ô lưới dùng đúng icon đặc của thanh tab', () {
    final sections = buildDirectorySections(
      {
        NavArea.work: [
          ModuleNavEntry(
            moduleId: 'dashboard',
            area: NavArea.work,
            label: 'Tổng quan',
            icon: LucideIcons.chartColumn,
            selectedIcon: LucideIcons.chartColumn,
            routeName: 'dashboard.home',
          ),
        ],
      },
      open: (_) {},
      query: '',
    );
    expect(
      sections.expand((s) => s.tiles).single.icon,
      tabIcons['dashboard.home'],
    );
  });

  testWidgets('huy hiệu: mọi mục có việc là chấm đỏ, không ghi số (26/11)', (
    t,
  ) async {
    await pump(t);
    expect(find.byType(OmniCountBadge), findsNothing);
    expect(find.byType(OmniUnreadDot), findsNWidgets(2));
    expect(find.text('3'), findsNothing);
  });

  testWidgets('không còn thẻ hồ sơ / không gian / đăng xuất / xoá tài khoản', (
    t,
  ) async {
    await pump(t);
    expect(find.text('Trần Huy Hoàng'), findsNothing);
    expect(find.text('Không gian làm việc'), findsNothing);
    expect(find.text('Đăng xuất'), findsNothing);
    expect(find.text('Xoá tài khoản'), findsNothing);
  });

  testWidgets('tìm không dấu "giao dien" ra cả cài đặt', (t) async {
    await pump(t);
    await t.enterText(find.byType(TextField), 'giao dien');
    await t.pump(const Duration(milliseconds: 400)); // debounce của ô tìm
    await t.pumpAndSettle();
    expect(find.text('Giao diện'), findsOneWidget);
    expect(find.text('BÁN HÀNG'), findsNothing);
  });

  testWidgets('Giao diện đổi ngay tại chỗ: Máy / Sáng / Tối', (t) async {
    await pump(t);
    final container = ProviderScope.containerOf(
      t.element(find.byType(DirectoryPage)),
    );
    // Mặc định Tối (rà soát 26/11 mục 2).
    expect(container.read(themeModeProvider), ThemeMode.dark);
    await t.tap(find.text('Máy'));
    await t.pumpAndSettle();
    expect(container.read(themeModeProvider), ThemeMode.system);
    await t.tap(find.text('Tối'));
    await t.pumpAndSettle();
    expect(container.read(themeModeProvider), ThemeMode.dark);
    await t.tap(find.text('Sáng'));
    await t.pumpAndSettle();
    expect(container.read(themeModeProvider), ThemeMode.light);
  });

  testWidgets('không khớp → Không tìm thấy “…”', (t) async {
    await pump(t);
    await t.enterText(find.byType(TextField), 'zzz');
    await t.pump(const Duration(milliseconds: 400)); // debounce của ô tìm
    await t.pumpAndSettle();
    expect(find.text('Không tìm thấy “zzz”'), findsOneWidget);
  });

  testWidgets('Cài đặt thông báo mở route settings.notifications', (t) async {
    await pump(t);
    await t.tap(find.text('Thông báo'));
    await t.pumpAndSettle();
    expect(find.text('NOTIFICATION SETTINGS'), findsOneWidget);
  });

  testWidgets('ô là nút ngữ nghĩa có onTap, hộp thư chỉ nói có tin chưa đọc', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await pump(t);
    final node = t.getSemantics(
      find.bySemanticsLabel('Hộp thư, có tin chưa đọc'),
    );
    expect(node.label, 'Hộp thư, có tin chưa đọc');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();
  });

  testWidgets(
    'không có Nhân viên, không có mục nhân sự → không có nhóm Nhân sự',
    (t) async {
      await pump(t, module: const _NoAdminModule());
      expect(find.text('Nhân sự'), findsNothing);
    },
  );

  testWidgets('giảm chuyển động: không còn khung hoạt ảnh sau một pump', (
    t,
  ) async {
    await pump(t, reducedMotion: true, settle: false);
    await t.pump();
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('gõ tìm không phát lại hoạt ảnh hiện ô', (t) async {
    await pump(t);
    await t.enterText(find.byType(TextField), 'hop');
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 16));
    final fade = t.widget<FadeTransition>(
      find
          .ancestor(
            of: find.text('Hộp thư'),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(fade.opacity.value, 1.0);
  });

  testWidgets('Hiệu ứng: chọn Tối giản thì cả app bỏ làm mờ và nhớ lựa chọn', (
    tester,
  ) async {
    await pump(tester);
    final row = find.byKey(const Key('directory-perf-row'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Tự động · Đầy đủ'), findsOneWidget);

    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('perf-option-minimal')));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(tester.element(row));
    expect(container.read(effectivePerfTierProvider), OmniPerfTier.minimal);
    expect(find.text('Tối giản'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('omni.perf_preference'), 'minimal');
  });

  _searchFieldTests();

  test('hueOfArea theo bản mẫu', () {
    expect(hueOfArea(NavArea.communication), OmniHue.teal);
    expect(hueOfArea(NavArea.sales), OmniHue.orange);
    expect(hueOfArea(NavArea.work), OmniHue.blue);
    expect(hueOfArea(NavArea.admin), OmniHue.violet);
    expect(hueOfArea(NavArea.account), OmniHue.neutral);
  });

  // ĐỂ CUỐI: nạp phông thật cho cả tiến trình test của file — các bài phía
  // trên đo kích thước bằng phông thử mặc định.
  testWidgets('nhãn hai chữ trở lên xuống dòng cân, không bị cắt "…"', (
    t,
  ) async {
    // Phông thử mặc định mỗi ký tự rộng bằng cỡ chữ → "kết nối" 91px không
    // vừa ô 70px dù trên máy thật (Be Vietnam Pro) chỉ ~50px. Phải đo bằng
    // phông thật thì bài này mới có nghĩa.
    await t.runAsync(() async {
      final loader = FontLoader('Be Vietnam Pro');
      for (final f in ['Regular', 'Medium', 'SemiBold']) {
        final bytes = File(
          'assets/fonts/BeVietnamPro-$f.ttf',
        ).readAsBytesSync();
        loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      }
      await loader.load();
    });
    // Bản trước đo nhãn bằng style trơn (không gộp DefaultTextStyle) nên
    // khung thu quá hẹp: "Kênh kết n…", "Tổng hợp chi…".
    await pump(t, module: const _LongLabelModule());

    for (final label in _LongLabelModule.labels) {
      // Có nhãn trùng với mục của module khác (vd "Thông báo") → kiểm hết.
      for (final element in find.text(label).evaluate()) {
        final paragraph = element.renderObject! as RenderParagraph;
        expect(paragraph.didExceedMaxLines, isFalse, reason: label);
      }
    }
    // Nhãn vừa một dòng thì giữ một dòng, không bị ép xuống dòng.
    final short = t.renderObject<RenderParagraph>(find.text('Khách').first);
    expect(
      short
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 5),
          )
          .map((b) => b.top)
          .toSet(),
      hasLength(1),
    );
  });
}

void _searchFieldTests() {
  for (final (width, scale) in [(360.0, 1.0), (360.0, 1.3)]) {
    testWidgets('ô tìm cao 44, gõ chữ không tràn ($width, x$scale)', (t) async {
      t.view.physicalSize = Size(width, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            modulesProvider.overrideWithValue(const [_FakeModule()]),
            sharedPreferencesProvider.overrideWithValue(prefs),
            sessionControllerProvider.overrideWith(_FakeSession.new),
          ],
          child: MaterialApp.router(
            theme: OmniTheme.light(),
            routerConfig: GoRouter(
              routes: [
                GoRoute(path: '/', builder: (_, _) => const DirectoryPage()),
              ],
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      // Thanh tìm chung 01/12/2026: ô nhập thu gọn nằm trong viên 38, hàng
      // chạm của ô (OmniSearchField) cao 44 — đo hàng, không đo TextField.
      expect(t.getSize(find.byType(OmniSearchField)).height, 44);
      expect(
        t.getSize(find.byKey(const ValueKey('omni-search-pill'))).height,
        38,
      );
      await t.enterText(find.byType(TextField), 'Việc của tôi');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
