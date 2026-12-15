import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/dio_provider.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/demo/demo_seed.dart';
import 'package:omni_app/demo/modules/kpi_demo.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/kpi/domain/kpi_format.dart';
import 'package:omni_app/modules/kpi/kpi_module.dart';
import 'package:omni_app/modules/settings/application/appearance_providers.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../../support/fixed_background.dart';

/// Kỳ hiện tại / trước theo giờ VN — máy chủ demo KPI tính theo giờ thật.
String get thisMonth =>
    KpiFormat.ym(DateTime.now().toUtc().add(const Duration(hours: 7)));
String get prevMonth => KpiFormat.shift(thisMonth, -1);

/// Định dạng ngày tiếng Việt (bootstrap làm ở app thật).
Future<void> kpiInit() => initializeDateFormatting('vi_VN');

const leaderPerms = {'kpi.self', 'kpi.read', 'kpi.manage'};

/// Máy chủ KPI demo (cùng dữ liệu với bản web demo), có thể chèn đường lỗi.
DemoRoutes kpiRoutes({Map<String, DemoResponse>? fail}) {
  final r = DemoRoutes();
  // Đường lỗi đăng ký TRƯỚC để khớp trước đường demo.
  fail?.forEach((path, res) => r.get(path, (_) => res));
  registerKpiDemo(r);
  return r;
}

DemoResponse status(int code) =>
    DemoResponse(code, {'success': false, 'message': 'Lỗi $code', 'code': 'X'});

/// Dựng một màn KPI (hoặc router [initial]) với phiên, cờ, máy chủ demo.
Widget kpiApp({
  Widget? home,
  String? initial,
  DemoRoutes? routes,
  Set<String> perms = leaderPerms,
  bool kpiOn = true,
  bool dark = true,
  double? textScale,
  Set<String> caps = const {'kpi.core'},
  List<Override> overrides = const [],
}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://demo.local'))
    ..httpClientAdapter = DemoApiAdapter(
      routes ?? kpiRoutes(),
      latency: Duration.zero,
    );
  Widget scaled(BuildContext context, Widget? child) => textScale == null
      ? child!
      : MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        );
  final theme = dark ? OmniTheme.dark() : OmniTheme.light();
  return ProviderScope(
    overrides: [
      dioProvider.overrideWithValue(dio),
      backgroundProvider.overrideWith(FixedBackground.new),
      sessionProvider.overrideWithValue(
        Session(
          status: SessionStatus.authenticated,
          membershipId: demoMembershipId,
          policy: AccessPolicy(perms),
          features: {'kpi': kpiOn},
          apiCapabilities: caps,
        ),
      ),
      ...overrides,
    ],
    child: initial == null
        ? MaterialApp(theme: theme, builder: scaled, home: home)
        : MaterialApp.router(
            theme: theme,
            builder: scaled,
            routerConfig: GoRouter(
              initialLocation: initial,
              routes: [
                for (final r in const KpiModule().routes())
                  GoRoute(path: r.path, name: r.name, builder: r.builder),
              ],
            ),
          ),
  );
}

/// Máy 390 × 844, DPR 1.
void phone(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

/// Chờ các lượt "mạng" demo (không pumpAndSettle: khung xương chạy mãi).
Future<void> settle(WidgetTester t, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

Finder rich(String text) => find.textContaining(text, findRichText: true);
