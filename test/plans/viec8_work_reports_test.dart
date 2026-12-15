import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/app/apps/app_rail.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/net/idempotency.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/plans/application/work_services_providers.dart';
import 'package:omni_app/modules/plans/data/work_reports_api.dart';
import 'package:omni_app/modules/plans/domain/org_unit.dart';
import 'package:omni_app/modules/plans/domain/workshop_reports.dart';
import 'package:omni_app/modules/plans/presentation/work_allocation_page.dart';
import 'package:omni_app/modules/plans/presentation/work_productivity_page.dart';
import 'package:omni_app/modules/plans/routes.dart';
import 'package:omni_app/modules/team/team.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// VIEC-8 — nhóm Báo cáo của ứng dụng Công việc: Năng suất xưởng, Phân bổ
/// chi phí tân trang (cách chia, chốt / mở chốt), mục menu. Tiến độ, Nhóm
/// làm việc, Mốc thưởng đã bỏ (artifact Dt3vr79U9HmHjf2wyY7GZf, 15/12/2026).
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  const today = '2026-12-08';
  const all = {
    'tasks.read',
    'tasks.projects.manage.all',
    'kho.read',
    'kho.cost',
    'hr.payroll.lock',
    'organization.org_units.read',
    'organization.org_units.create',
    'organization.org_units.update',
    'membership.members.read',
    'system_options.read',
    'system_options.write',
    'tenant.tenants.update',
  };

  late _FakeApi api;

  setUp(() {
    api = _FakeApi();
  });

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Set<String> perms = all,
    bool teamKpi = false,
    String start = '/p',
  }) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: start,
      routes: [GoRoute(path: '/p', builder: (_, _) => page)],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workReportsApiProvider.overrideWithValue(api),
          workTodayProvider.overrideWithValue(today),
          teamDirectoryProvider.overrideWith((ref) async => _people),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              user: const SessionUser(
                id: 'u-me',
                fullName: 'Tôi',
                email: 'a@b',
              ),
              policy: AccessPolicy(perms),
              features: {'kpi_team_v2': teamKpi},
              apiCapabilities: const {
                'tasks.points',
                'kho.productivity',
                'kho.allocation',
              },
            ),
          ),
        ],
        child: MaterialApp.router(
          theme: OmniTheme.light(TargetPlatform.iOS),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // ------------------------------------------------------------ tính toán

  group('tính toán', () {
    test(
      'Năng suất: tháng cũ ở trên; Phân bổ: đọc + cảnh báo đúng chữ web',
      () {
        final p = ProductivityReport.fromJson(_prodJson());
        expect(p.months.map((m) => m.month), ['2026-11', '2026-12']);
        expect(avgDaysHint(p.current.acoustic), 'Trung bình 11,5 ngày mỗi cây');
        expect(avgCostText(p.current.acoustic), '3.420.000đ');
        expect(avgCostText(const ProductivityCell()), '—');

        final v = AllocView.fromJson(_allocJson());
        expect(v.total, 84600000);
        expect(v.poolOf('acoustic'), 52300000);
        expect(v.doneUnits, 3);
        expect(v.acoustic.items.first.title, 'YAMAHA U1 · 2210457');
        expect(
          allocWarningText(v.warnings.first, v.month),
          'Bảng lương tháng 11/2026 chưa duyệt nên tiền lương đang là số tạm '
          'tính. Nên duyệt bảng lương rồi mới chốt.',
        );
      },
    );

    test('Nhóm làm việc: cờ trong metadata, leader_scope mặc định bật', () {
      final u = OrgUnit.fromJson(const {
        'id': 't1',
        'name': 'Đội đàn cơ',
        'type': 'team',
        'member_ids': ['a'],
        'metadata': {'leader_user_id': 'a', 'use_inbox': true},
      });
      expect(u.leaderUserId, 'a');
      expect((u.useSales, u.useInbox, u.leaderScope), (false, true, true));
    });

    test('Idempotency-Key: cách chia, chốt, mở chốt gửi khoá riêng', () async {
      final seen = <String, String?>{};
      final dio = Dio(BaseOptions(baseUrl: 'http://x.local'))
        ..httpClientAdapter = _Capture(seen);
      final real = WorkReportsApi(ApiClient(dio));
      await real.saveAllocOptions(const AllocOptions(co: 'eq'));
      await real.lockAllocation('2026-11');
      await real.unlockAllocation('2026-11');
      for (final k in [
        'PUT /kho/workshop/allocation/options',
        'POST /kho/workshop/allocation/2026-11/lock',
        'POST /kho/workshop/allocation/2026-11/unlock',
      ]) {
        expect(seen[k], matches(RegExp(r'^[0-9a-f-]{36}$')), reason: k);
      }
      expect(seen.values.toSet(), hasLength(3));
      expect(idempotencyHeader, 'Idempotency-Key');
    });
  });

  group('Năng suất xưởng', () {
    testWidgets('bốn ô đúng chữ web, bảng tháng cũ ở trên', (tester) async {
      await pump(tester, const WorkProductivityPage());
      expect(find.text('Đàn cơ xong tháng này'), findsOneWidget);
      expect(find.text('Trung bình 11,5 ngày mỗi cây'), findsOneWidget);
      expect(find.text('Chi phí trung bình đàn cơ'), findsOneWidget);
      expect(find.text('11 cây'), findsOneWidget);
      final nov = tester.getTopLeft(
        find.byKey(const ValueKey('prod-month-2026-11')),
      );
      final dec = tester.getTopLeft(
        find.byKey(const ValueKey('prod-month-2026-12')),
      );
      expect(nov.dy, lessThan(dec.dy));
    });

    testWidgets('không kho.cost: không ô / cột chi phí', (tester) async {
      await pump(
        tester,
        const WorkProductivityPage(),
        perms: {...all}..remove('kho.cost'),
      );
      expect(find.text('Chi phí trung bình đàn cơ'), findsNothing);
      expect(find.text('Chi phí TB'), findsNothing);
    });
  });

  // -------------------------------------------------------------- Phân bổ

  group('Phân bổ chi phí tân trang', () {
    testWidgets('tạm tính + cảnh báo; Chốt hỏi lại kèm tiền, số cây', (
      tester,
    ) async {
      await pump(tester, const WorkAllocationPage());
      expect(find.text('Chưa chốt · đang tạm tính'), findsOneWidget);
      expect(find.text('84.600.000đ'), findsWidgets);
      expect(find.textContaining('Bảng lương tháng 12/2026'), findsOneWidget);
      expect(find.text('YAMAHA U1 · 2210457'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('alloc-lock')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('84.600.000đ cộng vào chi phí tân trang của 3 cây'),
        findsOneWidget,
      );
      await tester.tap(find.text('Chốt phân bổ').last);
      await tester.pumpAndSettle();
      expect(api.calls, contains('lock:2026-12'));
      expect(find.text('Đã chốt phân bổ'), findsOneWidget);
    });

    testWidgets('đã chốt: Mở chốt hỏi lại', (tester) async {
      api.locked = true;
      await pump(tester, const WorkAllocationPage());
      await tester.tap(find.byKey(const ValueKey('alloc-unlock')));
      await tester.pumpAndSettle();
      expect(find.text('Mở chốt phân bổ tháng 12/2026?'), findsOneWidget);
      await tester.tap(find.text('Mở chốt').last);
      await tester.pumpAndSettle();
      expect(api.calls, contains('unlock:2026-12'));
    });

    testWidgets('Cách chia: áp mọi tháng chưa chốt; 422 dưới nhóm', (
      tester,
    ) async {
      api.optionsError = const ValidationException(
        'Dữ liệu không hợp lệ',
        errors: {
          'cats': ['Nhóm chi phí không còn.'],
        },
      );
      await pump(tester, const WorkAllocationPage());
      await tester.tap(find.byKey(const ValueKey('alloc-options')));
      await tester.pumpAndSettle();
      expect(find.text('Áp cho mọi tháng chưa chốt'), findsOneWidget);
      await tester.tap(find.text('Chia đều mỗi cây'));
      await tester.tap(find.byKey(const ValueKey('alloc-cat-eg-vc')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('alloc-opt-save')));
      await tester.pumpAndSettle();
      expect(api.lastOptions?.co, 'eq');
      expect(api.lastOptions?.cats, ['eg-dien', 'eg-vc']);
      expect(find.text('Nhóm chi phí không còn.'), findsOneWidget);
    });

    testWidgets('thiếu quyền kỳ lương: nói cần quyền, không gọi mạng', (
      tester,
    ) async {
      await pump(
        tester,
        const WorkAllocationPage(),
        perms: {...all}..remove('hr.payroll.lock'),
      );
      expect(find.byKey(const ValueKey('alloc-denied')), findsOneWidget);
      expect(api.calls, isEmpty);
    });

    testWidgets('không hr.payroll.lock nhưng xem được: không nút chốt', (
      tester,
    ) async {
      await pump(
        tester,
        const WorkAllocationPage(),
        perms: {...all, 'hr.payroll.read'}..remove('hr.payroll.lock'),
      );
      expect(find.byKey(const ValueKey('alloc-dock')), findsNothing);
    });
  });

  // ------------------------------------------------------------------ menu

  test('menu Công việc: không Tiến độ; Báo cáo 2 trang; Cài đặt cuối', () {
    // Bản khai báo cũ còn `work_reports`: không spec nên không vẽ.
    expect(appItemSpecs.containsKey('work_reports'), isFalse);
    expect(appItemSpecs['work_productivity']?.capabilities, [
      'kho.productivity',
    ]);
    expect(appItemSpecs['work_allocation']?.capabilities, ['kho.allocation']);
    expect(appItemSpecs['work_settings']?.routeName, PlanRoutes.workSettings);
    expect(settingsInAppMenu, contains('work_settings'));
    ShellItem item(String key) => ShellItem(
      key: key,
      entry: ModuleNavEntry(
        moduleId: 't',
        label: appItemSpecs[key]!.label ?? key,
        icon: LucideIcons.circle,
        selectedIcon: LucideIcons.circle,
        routeName: appItemSpecs[key]!.routeName,
        area: NavArea.work,
      ),
    );
    final rail = railEntriesOf(
      ShellApp(
        key: 'work',
        name: 'Công việc',
        icon: LucideIcons.circle,
        items: [item('ap_refurb'), item('work_settings'), item('documents')],
        reports: [item('work_productivity'), item('work_allocation')],
      ),
    );
    expect(
      [for (final e in rail) e.label],
      ['Đàn cơ', 'Tài liệu', 'Báo cáo', 'Cài đặt công việc'],
    );
    expect(rail[2].items.map((i) => i.entry.label), [
      'Năng suất xưởng',
      'Phân bổ chi phí tân trang',
    ]);
    expect(rail.last.divider, isTrue);
  });
}

const _people = [
  TeamMember(membershipId: 'm1', userId: 'u-me', name: 'Tôi'),
  TeamMember(
    membershipId: 'm2',
    userId: 'u-ha',
    name: 'Hằng Ni',
    email: 'hangni@viomni.vn',
  ),
  TeamMember(membershipId: 'm3', userId: 'u-tu', name: 'Tuấn'),
  TeamMember(membershipId: 'm4', userId: 'u-mi', name: 'Minh'),
];

Map<String, dynamic> _prodJson() => {
  'months': [
    {
      'month': '2026-12',
      'acoustic': {'done': 6, 'avg_days': 11.5, 'avg_cost': 3420000},
      'electric': {'done': 14, 'avg_days': 2.1, 'avg_cost': 620000},
    },
    {
      'month': '2026-11',
      'acoustic': {'done': 9, 'avg_days': 12.8, 'avg_cost': 3150000},
      'electric': {'done': 21, 'avg_days': 2.1, 'avg_cost': 590000},
    },
  ],
  'current': {
    'month': '2026-12',
    'acoustic': {'done': 6, 'avg_days': 11.5, 'avg_cost': 3420000},
    'electric': {'done': 14, 'avg_days': 2.1, 'avg_cost': 620000},
  },
  'waiting': 11,
};

Map<String, dynamic> _allocJson({
  String month = '2026-11',
  bool locked = false,
  Map<String, dynamic>? opt,
}) => {
  'month': month,
  'locked': locked
      ? {'at': '2026-12-01T03:00:00Z', 'by': 'u-me', 'by_name': 'Tôi'}
      : null,
  'opt':
      opt ??
      {
        'co': 'pts',
        'cats': ['eg-dien'],
      },
  'groups': [
    {'id': 'eg-dien', 'name': 'Điện nước xưởng'},
    {'id': 'eg-vc', 'name': 'Vận chuyển'},
  ],
  'pool': {
    'labor': {'acoustic': 44800000, 'electric': 27200000},
    'mat': {'acoustic': 1900000, 'electric': 1100000},
    'exp': {'acoustic': 5600000, 'electric': 4000000},
    'people': {'acoustic': 5, 'electric': 3},
  },
  'total': 84600000,
  'acoustic': {
    'n': 2,
    'pool': 52300000,
    'avg': 6535000,
    'items': [
      {
        'unit_id': 'u1',
        'name': 'YAMAHA U1',
        'serial': '2210457',
        'finished_at': '2026-11-24T03:00:00Z',
        'points': 6,
        'share': 7840000,
        'cost': 9120000,
      },
      {
        'unit_id': 'u2',
        'name': 'KAWAI KU-1',
        'serial': '1093312',
        'finished_at': '2026-11-27T03:00:00Z',
        'points': 4,
        'share': 5230000,
        'cost': 6010000,
      },
    ],
  },
  'electric': {
    'n': 1,
    'pool': 32300000,
    'avg': 1540000,
    'items': [
      {
        'unit_id': 'e1',
        'name': 'ROLAND HP704',
        'serial': 'Z0391177',
        'finished_at': '2026-11-12T03:00:00Z',
        'points': null,
        'share': 1540000,
        'cost': 2310000,
      },
    ],
  },
  'warnings': locked
      ? const []
      : [
          {'code': 'payroll_draft'},
        ],
};

class _FakeApi extends WorkReportsApi {
  _FakeApi() : super(ApiClient(Dio()));

  final calls = <String>[];
  bool locked = false;
  AllocOptions? lastOptions;
  Object? optionsError;

  @override
  Future<ProductivityReport> productivity() async {
    calls.add('productivity');
    return ProductivityReport.fromJson(_prodJson());
  }

  @override
  Future<AllocView> allocation(String month) async {
    calls.add('alloc:$month');
    return AllocView.fromJson(_allocJson(month: month, locked: locked));
  }

  @override
  Future<AllocOptions> saveAllocOptions(AllocOptions opt) async {
    lastOptions = opt;
    if (optionsError != null) throw optionsError!;
    return opt;
  }

  @override
  Future<AllocView> lockAllocation(String month) async {
    calls.add('lock:$month');
    locked = true;
    return AllocView.fromJson(_allocJson(month: month, locked: true));
  }

  @override
  Future<AllocView> unlockAllocation(String month) async {
    calls.add('unlock:$month');
    locked = false;
    return AllocView.fromJson(_allocJson(month: month));
  }
}

/// Ghi lại `Idempotency-Key` của từng lượt gửi.
class _Capture implements HttpClientAdapter {
  _Capture(this.seen);

  final Map<String, String?> seen;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path.replaceFirst(RegExp(r'^.*?/kho'), '/kho');
    seen['${options.method} $path'] =
        options.headers[idempotencyHeader] as String?;
    return ResponseBody.fromString(
      jsonEncode({
        'success': true,
        'data': {'month': '2026-11', 'co': 'eq', 'cats': <String>[]},
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
