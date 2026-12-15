import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/app/shell/tab_icons.dart';
import 'package:omni_app/bootstrap.dart';
import 'package:omni_app/core/module/module_registry.dart';
import 'package:omni_app/modules/kpi/kpi.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

import 'kpi_harness.dart';

/// Lối vào KPI: mục "KPI" ở Bàn làm việc khi cờ `kpi` + API `kpi.core` +
/// quyền đủ. "Thưởng đội" cũ (`hr.kpi`) đã gỡ 15/12/2026: không bao giờ hiện.
void main() {
  setUpAll(kpiInit);

  ProviderContainer containerFor({
    required Set<String> perms,
    bool kpiOn = true,
    bool core = true,
  }) {
    final c = ProviderContainer(
      overrides: [
        modulesProvider.overrideWithValue(appModules),
        sessionProvider.overrideWithValue(
          Session(
            status: SessionStatus.authenticated,
            policy: AccessPolicy(perms),
            features: {'kpi': kpiOn, 'kpi_team_v2': true},
            apiCapabilities: {'kpi.team', if (core) 'kpi.core'},
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  List<String> routesOf(ProviderContainer c) =>
      c.read(visibleNavEntriesProvider).map((e) => e.routeName).toList();

  test('đủ cờ + API + quyền: "KPI" hiện, không có "Thưởng đội"', () {
    final c = containerFor(perms: {'kpi.self', 'kpi.team.self'});
    expect(routesOf(c), contains(KpiRoutes.my));
    expect(routesOf(c), isNot(contains('hr.kpi')));
  });

  test('API chưa có kpi.core: không có "KPI", "Thưởng đội" cũng không', () {
    final c = containerFor(perms: {'kpi.self', 'kpi.team.self'}, core: false);
    expect(routesOf(c), isNot(contains('hr.kpi')));
    expect(routesOf(c), isNot(contains(KpiRoutes.my)));
  });

  test('cờ kpi tắt: như API cũ', () {
    final c = containerFor(perms: {'kpi.self', 'kpi.team.self'}, kpiOn: false);
    expect(routesOf(c), isNot(contains('hr.kpi')));
    expect(routesOf(c), isNot(contains(KpiRoutes.my)));
  });

  test('chưa được cấp kpi.*: không có mục KPI nào', () {
    final c = containerFor(perms: {'kpi.team.self'});
    expect(routesOf(c), isNot(contains('hr.kpi')));
    expect(routesOf(c), isNot(contains(KpiRoutes.my)));
  });

  test('khung ứng dụng: "KPI" vào Bàn làm việc (API chưa xếp chỗ)', () {
    final c = containerFor(perms: {'kpi.self'});
    final layout = buildAppShellLayout(
      manifest: AppManifest.fromJson(const {
        'shell': true,
        'home': ['dashboard'],
        'apps': [],
      }),
      declared: c.read(declaredNavEntriesProvider),
      visible: c.read(visibleNavEntriesProvider),
      routes: {for (final r in c.read(moduleRoutesProvider)) r.name: r},
      allowed: (_) => true,
      supports: (_) => true,
    );
    final home = layout.home.items.map((i) => i.entry.routeName);
    expect(home, contains(KpiRoutes.my));
    final kpi = layout.home.items.firstWhere(
      (i) => i.entry.routeName == KpiRoutes.my,
    );
    expect(tabLabelOf(kpi.entry), 'KPI');
    expect(tabIconOf(kpi.entry), OmniFillIcons.target);
  });

  group('thẻ KPI ở trang chủ', () {
    testWidgets('vòng % + thưởng dự kiến, nhãn Tạm tính', (t) async {
      phone(t);
      await t.pumpWidget(
        kpiApp(
          home: const Scaffold(
            body: SingleChildScrollView(child: KpiHomeCard()),
          ),
        ),
      );
      await settle(t);
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('kpi-home-card')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('hoàn thành 97%')), findsOneWidget);
      expect(rich('6.500.000'), findsOneWidget);
      expect(find.text('Tạm tính'), findsOneWidget);
    });

    testWidgets('không có KPI dùng chung → không vẽ gì', (t) async {
      phone(t);
      await t.pumpWidget(
        kpiApp(home: const Scaffold(body: KpiHomeCard()), kpiOn: false),
      );
      await settle(t);
      expect(find.byKey(const ValueKey('kpi-home-card')), findsNothing);
    });
  });
}
