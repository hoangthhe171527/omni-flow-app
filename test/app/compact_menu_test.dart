import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/app/router/app_router.dart';
import 'package:omni_app/app/shell/tab_bar_editor_sheet.dart';
import 'package:omni_app/core/module/module_registry.dart';
import 'package:omni_app/core/module/module_route.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/core/module/omni_module.dart';
import 'package:omni_app/core/storage/preferences_store.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/security/guard/access_requirement.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Menu gọn (duyệt 23/12/2026): người thấy ≤ 12 mục dùng 4 tab + "Tất cả",
/// nhiều hơn thì chia ứng dụng như quản trị.
Finder _tab(String name) =>
    find.bySemanticsLabel(RegExp('^${RegExp.escape(name)}(,|\$)'));

const _hr = {'hr'};
const _worker = {'work', ..._hr};

void main() {
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  ProviderContainer containerFor({
    required Set<String> permissions,
    Set<String> hidden = const {},
    int? max,
    Future<AppManifest?> Function(Ref ref)? manifest,
  }) {
    final session = Session(
      status: SessionStatus.authenticated,
      user: const SessionUser(id: 'u1', fullName: 'Lan', email: 'lan@a.vn'),
      tenant: const SessionTenant(id: 't1', name: 'Công ty Sao Mai'),
      policy: AccessPolicy({'base', ...permissions}),
      features: const {appShellFeature: true},
      apiCapabilities: const {appsManifestCapability, 'chat', 'kho'},
    );
    final c = ProviderContainer(
      overrides: [
        modulesProvider.overrideWithValue(const [_FakeModule()]),
        sharedPreferencesProvider.overrideWithValue(prefs),
        sessionProvider.overrideWithValue(session),
        if (max != null) compactMenuMaxProvider.overrideWithValue(max),
        appManifestProvider.overrideWith(
          manifest ??
              (ref) async => AppManifest.fromJson({
                ..._manifestJson,
                'hidden_items': hidden.toList(),
              }),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<AppShellLayout> layoutOf(ProviderContainer c) async {
    await c.read(appManifestProvider.future);
    return c.read(appShellLayoutProvider)!;
  }

  Future<List<String>> tabsOf(ProviderContainer c) async {
    await layoutOf(c);
    return [for (final e in c.read(shellTabEntriesProvider)) tabLabelOf(e)];
  }

  Map<String, List<String>> groupsOf(AppShellLayout l) => {
    for (final a in l.entries) a.name: [for (final i in a.all) i.entry.label],
  };

  group('tab mặc định theo mục thật của từng người', () {
    test('thợ một đội: bảng của đội · Việc · Nhắn tin · Chấm công', () async {
      expect(
        await tabsOf(
          containerFor(
            permissions: _worker,
            hidden: {'ap_refurb', 'loose_tasks'},
          ),
        ),
        ['Đàn điện', 'Việc', 'Nhắn tin', 'Chấm công'],
      );
      expect(
        await tabsOf(
          containerFor(
            permissions: _worker,
            hidden: {'ep_refurb', 'loose_tasks'},
          ),
        ),
        ['Đàn cơ', 'Việc', 'Nhắn tin', 'Chấm công'],
      );
    });

    test('thợ hai đội: hai bảng · Việc · Chấm công', () async {
      expect(
        await tabsOf(
          containerFor(permissions: _worker, hidden: {'loose_tasks'}),
        ),
        ['Đàn cơ', 'Đàn điện', 'Việc', 'Chấm công'],
      );
    });

    test('chưa vào đội: Tổng quan đứng đầu, không có nhóm Xưởng', () async {
      final c = containerFor(
        permissions: _worker,
        hidden: {'ap_refurb', 'ep_refurb', 'loose_tasks'},
      );
      expect(await tabsOf(c), ['Tổng quan', 'Việc', 'Nhắn tin', 'Chấm công']);
      expect(groupsOf(await layoutOf(c)).keys, ['Bàn làm việc', 'Nhân sự']);
    });

    test('CSKH: Hộp thư · Khách · Việc · Nhắn tin', () async {
      expect(
        await tabsOf(
          containerFor(permissions: {'sales', ..._hr}, hidden: {'loose_tasks'}),
        ),
        ['Hộp thư', 'Khách', 'Việc', 'Nhắn tin'],
      );
    });

    test('đã tự chọn thì giữ lựa chọn, bỏ mục không còn được thấy', () async {
      await prefs.setStringList('nav_tab_routes', [
        'hr.clock',
        'plans.acoustic',
        'plans.loose',
      ]);
      final c = containerFor(
        permissions: _worker,
        hidden: {'ap_refurb', 'loose_tasks'},
      );
      await layoutOf(c);
      c.listen(shellTabEntriesProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(await tabsOf(c), ['Chấm công']);
    });
  });

  group('Việc lẻ', () {
    test('không thấy: không ở đâu cả, kể cả Bàn làm việc', () async {
      final l = await layoutOf(
        containerFor(permissions: _worker, hidden: {'loose_tasks'}),
      );
      expect(
        l.allItems.map((i) => i.entry.routeName),
        isNot(contains('plans.loose')),
      );
    });

    test('được thấy: ở Xưởng sau Đàn cơ, Đàn điện', () async {
      final l = await layoutOf(containerFor(permissions: _worker));
      expect(groupsOf(l)['Xưởng'], [
        'Đàn cơ',
        'Đàn điện',
        'Việc lẻ',
        'Việc đã lưu trữ',
      ]);
      expect(groupsOf(l)['Bàn làm việc'], isNot(contains('Việc lẻ')));
    });
  });

  group('ngưỡng 12 mục', () {
    test('đúng 12 mục còn gọn, 13 mục thì chia ứng dụng', () async {
      final l = await layoutOf(
        containerFor(permissions: {..._worker, 'sales'}),
      );
      final n = l.allItems.length;
      expect(
        (await layoutOf(
          containerFor(permissions: {..._worker, 'sales'}, max: n),
        )).compact,
        isTrue,
      );
      expect(
        (await layoutOf(
          containerFor(permissions: {..._worker, 'sales'}, max: n - 1),
        )).compact,
        isFalse,
      );
      expect(compactMenuMaxItems, 12);
    });
  });

  group('qua router thật', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    Future<void> boot(WidgetTester tester, ProviderContainer c) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await c.read(appManifestProvider.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp.router(routerConfig: c.read(routerProvider)),
        ),
      );
      await settle(tester);
    }

    testWidgets('vào thẳng bảng của đội, không lưới, không nút ứng dụng', (
      tester,
    ) async {
      final c = containerFor(
        permissions: _worker,
        hidden: {'ap_refurb', 'loose_tasks'},
      );
      await boot(tester, c);
      expect(find.text('page Đàn điện'), findsOneWidget);
      expect(find.byKey(const ValueKey('app-drawer-button')), findsNothing);
      for (final t in [
        'Đàn điện',
        'Việc của tôi',
        'Nhắn tin',
        'Chấm công',
        'Tất cả',
      ]) {
        expect(_tab(t), findsWidgets, reason: t);
      }
      // Tab là bản sao route (Đàn điện, Chấm công) vẫn đổi được.
      await tester.tap(_tab('Chấm công').last);
      await settle(tester);
      expect(find.text('page Chấm công'), findsOneWidget);

      // Vuốt phải không mở ngăn chức năng.
      await tester.fling(
        find.text('page Chấm công'),
        const Offset(300, 0),
        1200,
      );
      await settle(tester);
      expect(find.byKey(const ValueKey('app-drawer')), findsNothing);
    });

    // Gốc app đọc bản khai báo từ trước khi đăng nhập (được null); đăng nhập
    // xong nó tải LẠI và vẫn mang null cũ. Chưa có bản mới thì phải chờ, không
    // được coi là "khung tắt" rồi về Tổng quan.
    testWidgets('bản khai báo đang tải lại sau đăng nhập: chờ, không về Tổng '
        'quan', (tester) async {
      final signedIn = StateProvider<bool>((_) => false);
      final c = containerFor(
        permissions: _worker,
        manifest: (ref) async {
          if (!ref.watch(signedIn)) return null;
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return AppManifest.fromJson({
            ..._manifestJson,
            'hidden_items': ['ap_refurb', 'loose_tasks'],
          });
        },
      );
      c.listen(appManifestProvider, (_, _) {});
      await c.read(appManifestProvider.future);
      c.read(signedIn.notifier).state = true;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp.router(routerConfig: c.read(routerProvider)),
        ),
      );
      await settle(tester);
      expect(find.text('page Đàn điện'), findsOneWidget);
    });

    testWidgets('"Tất cả": nhóm theo ứng dụng, không lộ bảng đội khác', (
      tester,
    ) async {
      final c = containerFor(
        permissions: _worker,
        hidden: {'ap_refurb', 'loose_tasks'},
      );
      await boot(tester, c);
      await tester.tap(_tab('Tất cả').last);
      await settle(tester);
      for (final g in ['Bàn làm việc', 'Xưởng', 'Nhân sự']) {
        expect(find.text(g.toUpperCase()), findsOneWidget, reason: g);
      }
      expect(find.byKey(const ValueKey('plans.electric')), findsOneWidget);
      expect(find.byKey(const ValueKey('plans.acoustic')), findsNothing);
      expect(find.byKey(const ValueKey('plans.loose')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('plans.archived')));
      await settle(tester);
      expect(find.text('page Việc đã lưu trữ'), findsOneWidget);
    });

    testWidgets('Sửa menu: chỉ có mục người đó thấy, thêm bớt được', (
      tester,
    ) async {
      final c = containerFor(
        permissions: _worker,
        hidden: {'ap_refurb', 'loose_tasks'},
      );
      tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await c.read(appManifestProvider.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: Scaffold(body: TabBarEditor())),
        ),
      );
      await settle(tester);
      expect(find.text('Đàn điện'), findsWidgets);
      expect(find.text('Đàn cơ'), findsNothing);
      expect(find.text('Việc lẻ'), findsNothing);
      expect(find.text('XƯỞNG'), findsOneWidget);
    });

    testWidgets('mở bảng đội khác từ liên kết: vẫn trong khung', (
      tester,
    ) async {
      final c = containerFor(
        permissions: _worker,
        hidden: {'ap_refurb', 'loose_tasks'},
      );
      await boot(tester, c);
      c.read(routerProvider).go('/a/work/acoustic');
      await settle(tester);
      expect(_tab('Tất cả'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}

final _manifestJson = <String, dynamic>{
  'shell': true,
  'home': ['dashboard', 'sales_actions', 'reminders', 'notifications', 'chat'],
  'apps': [
    {
      'key': 'sales',
      'name': 'Bán hàng',
      'order': 0,
      'items': [
        for (final k in ['inbox', 'customers', 'documents']) {'key': k},
      ],
    },
    {
      'key': 'work',
      'name': 'Xưởng',
      'order': 2,
      'items': [
        for (final k in ['ap_refurb', 'ep_refurb', 'archived_tasks'])
          {'key': k},
      ],
    },
    {
      'key': 'hr',
      'name': 'Nhân sự',
      'order': 5,
      'items': [
        for (final k in [
          'hr_timesheet',
          'hr_requests',
          'hr_clock',
          'hr_payslip',
        ])
          {'key': k},
      ],
    },
  ],
};

class _FakeModule extends OmniModule {
  const _FakeModule();

  @override
  String get id => 'fake';

  @override
  String get title => 'Fake';

  static const _screens = <(String, String, String, String, bool)>[
    // đường dẫn, route, tên, quyền, có mục điều hướng
    ('/home', 'dashboard.home', 'Tổng quan', 'base', true),
    ('/tasks', 'tasks.list', 'Việc của tôi', 'base', true),
    ('/notifications', 'notifications.centre', 'Thông báo', 'base', true),
    ('/chat', 'chat.list', 'Nhắn tin', 'base', true),
    ('/kpi', 'kpi.home', 'KPI', 'base', true),
    ('/inbox', 'inbox.list', 'Hộp thư', 'sales', true),
    ('/customers', 'customers.list', 'Khách', 'sales', true),
    ('/documents', 'plans.documents', 'Tài liệu', 'sales', false),
    ('/work/acoustic', 'plans.acoustic', 'Đàn cơ', 'work', false),
    ('/work/electric', 'plans.electric', 'Đàn điện', 'work', false),
    ('/work/loose', 'plans.loose', 'Việc lẻ', 'work', true),
    ('/work/archived', 'plans.archived', 'Việc đã lưu trữ', 'work', true),
    ('/hr/timesheet', 'hr.timesheet', 'Công tháng', 'hr', true),
    ('/hr/requests', 'hr.requests', 'Đơn từ', 'hr', true),
    ('/hr/clock', 'hr.clock', 'Chấm công', 'hr', true),
    ('/hr/payslip', 'hr.payslip', 'Phiếu lương', 'hr', true),
  ];

  @override
  List<ModuleRoute> routes() => [
    for (final (path, name, title, perm, _) in _screens)
      ModuleRoute(
        path: path,
        name: name,
        access: AccessRequirement.any([perm]),
        builder: (_, _) => Scaffold(
          appBar: OmniTopBar(semanticsTitle: title),
          body: Center(child: Text('page $title')),
        ),
      ),
  ];

  @override
  List<ModuleNavEntry> navEntries() => [
    for (final (i, (_, name, title, perm, nav)) in _screens.indexed)
      if (nav)
        ModuleNavEntry(
          moduleId: id,
          label: title,
          icon: LucideIcons.circle,
          selectedIcon: LucideIcons.circle,
          routeName: name,
          area: NavArea.work,
          order: i,
          access: AccessRequirement.any([perm]),
        ),
  ];
}
