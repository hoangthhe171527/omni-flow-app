import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/app/router/app_router.dart';
import 'package:omni_app/core/module/module_registry.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/auth/auth_module.dart';
import 'package:omni_app/modules/platform/data/platform_api.dart';
import 'package:omni_app/modules/platform/domain/platform_models.dart';
import 'package:omni_app/modules/platform/presentation/account_detail_page.dart';
import 'package:omni_app/modules/platform/presentation/company_detail_page.dart';
import 'package:omni_app/modules/platform/presentation/platform_page.dart';
import 'package:omni_app/modules/settings/presentation/forced_password_page.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Quản trị tổng trên app (artifact đã duyệt 07/12/2026).

Map<String, dynamic> _tenantJson(
  String id,
  String name, {
  String status = 'active',
  int members = 3,
  Map<String, dynamic>? lastBackup,
}) => {
  'id': id,
  'code': id,
  'name': name,
  'status': status,
  'member_count': members,
  'last_activity_at': null,
  'last_backup': lastBackup,
  'apps': [
    {'key': 'sales', 'name': 'Bán hàng'},
    {'key': 'stock', 'name': 'Kho'},
  ],
  'created_at': '2026-08-12T00:00:00Z',
};

Map<String, dynamic> _userJson(
  String id,
  String name, {
  String status = 'active',
  bool admin = false,
}) => {
  'id': id,
  'full_name': name,
  'email': '$id@x.vn',
  'phone': null,
  'status': status,
  'auth_source': 'local',
  'has_password': true,
  'is_platform_admin': admin,
  'active_sessions': 3,
  'last_used_at': null,
  'created_at': '2026-08-14T00:00:00Z',
  'companies': [
    {'tenant_id': 't1', 'name': 'Đàn Piano TNP', 'job_title': 'Quản lý'},
  ],
};

PlatformList<T> _list<T>(
  List<Map<String, dynamic>> rows,
  T Function(Map<String, dynamic>) map, {
  Map<String, dynamic>? counts,
  Map<String, dynamic>? summary,
}) => PlatformList.fromEnvelope(
  ApiEnvelope({
    'success': true,
    'data': rows,
    'pagination': {
      'current_page': 1,
      'per_page': 100,
      'total': rows.length,
      'last_page': 1,
    },
    'counts': ?counts,
    'summary': ?summary,
  }),
  map,
);

class _FakeApi implements PlatformApi {
  final calls = <String>[];
  List<Map<String, dynamic>> tenantRows = [];
  List<Map<String, dynamic>> userRows = [];
  List<Map<String, dynamic>> backupRows = [];
  Map<String, dynamic>? summary;
  String? lastUsersTenant;

  @override
  Future<PlatformList<PlatformTenant>> tenants({String? search}) async => _list(
    tenantRows,
    PlatformTenant.fromJson,
    counts: {'all': tenantRows.length},
  );

  @override
  Future<PlatformTenant> tenant(String id) async =>
      PlatformTenant.fromJson(tenantRows.firstWhere((t) => t['id'] == id));

  @override
  Future<PlatformTenant> suspendTenant(String id) async {
    calls.add('suspend:$id');
    return tenant(id);
  }

  @override
  Future<PlatformTenant> activateTenant(String id) async {
    calls.add('activate:$id');
    return tenant(id);
  }

  @override
  Future<void> deleteTenant(String id, String confirmName) async =>
      calls.add('delete:$id:$confirmName');

  @override
  Future<PlatformList<PlatformUser>> users({
    String? search,
    String? tenantId,
  }) async {
    lastUsersTenant = tenantId;
    return _list(
      userRows,
      PlatformUser.fromJson,
      counts: {'all': 318, 'active': 301, 'suspended': 4},
    );
  }

  @override
  Future<PlatformUser> user(String id) async =>
      PlatformUser.fromJson(userRows.firstWhere((u) => u['id'] == id));

  @override
  Future<PlatformUser> lockUser(String id) async {
    calls.add('lock:$id');
    return user(id);
  }

  @override
  Future<PlatformUser> unlockUser(String id) async {
    calls.add('unlock:$id');
    return user(id);
  }

  @override
  Future<String> temporaryPassword(String id) async {
    calls.add('temp:$id');
    return 'Kx7t-m4Pq-2Ra9';
  }

  @override
  Future<int> logoutAll(String id) async {
    calls.add('logout:$id');
    return 3;
  }

  @override
  Future<PlatformList<PlatformBackup>> backups() async =>
      _list(backupRows, PlatformBackup.fromJson, summary: summary);

  @override
  Future<void> createBackup(String tenantId) async =>
      calls.add('backup:$tenantId');
}

Session _session({bool admin = true, String userId = 'u-boss'}) => Session(
  status: SessionStatus.authenticated,
  user: SessionUser(id: userId, fullName: 'Trần Huy Hoàng', email: 'h@x.vn'),
  tenant: const SessionTenant(id: 't1', name: 'Đàn Piano TNP'),
  isPlatformAdmin: admin,
);

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('đọc JSON + định dạng', () {
    test('công ty: lỗi sao lưu / tạm ngưng vào "Cần xem"; ứng dụng bật', () {
      final failed = PlatformTenant.fromJson(
        _tenantJson(
          't1',
          'A',
          lastBackup: {
            'id': 'b1',
            'status': 'failed',
            'kind': 'auto',
            'size_bytes': null,
          },
        ),
      );
      final stopped = PlatformTenant.fromJson(
        _tenantJson('t2', 'B', status: 'suspended'),
      );
      final ok = PlatformTenant.fromJson(_tenantJson('t3', 'C'));
      expect(failed.needsAttention, isTrue);
      expect(stopped.needsAttention, isTrue);
      expect(ok.needsAttention, isFalse);
      expect(ok.apps, ['Bán hàng', 'Kho']);
    });

    test('dung lượng đủ số, tệp nhỏ không hiện 0', () {
      expect(PlatformFormat.mb(222298112), '212 MB');
      expect(PlatformFormat.mb(9856000), '9,4 MB');
      expect(PlatformFormat.mb(1024), '< 0,1 MB');
      expect(PlatformFormat.mb(null), '—');
    });

    test('sao lưu: chỉ bản lỗi tự động / bấm tay chạy lại được', () {
      PlatformBackup b(String kind, String status) => PlatformBackup.fromJson({
        'id': 'x',
        'tenant_id': 't',
        'tenant_name': 'T',
        'kind': kind,
        'status': status,
      });
      expect(b('auto', 'failed').canRetry, isTrue);
      expect(b('manual', 'failed').canRetry, isTrue);
      expect(b('before_delete', 'failed').canRetry, isFalse);
      expect(b('auto', 'done').canRetry, isFalse);
    });

    test('tài khoản: dòng phụ + cách đăng nhập', () {
      final u = PlatformUser.fromJson({
        ..._userJson('lan', 'Lan'),
        'auth_source': 'google',
        'companies': [
          {'tenant_id': 'a', 'name': 'A'},
          {'tenant_id': 'b', 'name': 'B'},
        ],
      });
      expect(u.listLine, 'lan@x.vn · 2 công ty');
      expect(u.signInLabel, 'Mật khẩu, Google');
    });
  });

  group('màn', () {
    late _FakeApi api;

    setUp(() => api = _FakeApi());

    Future<void> pump(WidgetTester t, Widget page, {Session? session}) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => page),
          GoRoute(
            path: '/platform',
            name: 'platform.home',
            builder: (_, s) => Scaffold(
              body: Text('đích:platform:${s.uri.queryParameters['tenant']}'),
            ),
          ),
          GoRoute(
            path: '/platform/companies/:id',
            name: 'platform.company',
            builder: (_, s) =>
                Scaffold(body: Text('đích:company:${s.pathParameters['id']}')),
          ),
          GoRoute(
            path: '/platform/accounts/:id',
            name: 'platform.account',
            builder: (_, s) =>
                Scaffold(body: Text('đích:account:${s.pathParameters['id']}')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            platformApiProvider.overrideWithValue(api),
            sessionProvider.overrideWithValue(session ?? _session()),
          ],
          child: MaterialApp.router(
            theme: OmniTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('không phải quản trị tổng: trạng thái không quyền', (t) async {
      await pump(t, const PlatformPage(), session: _session(admin: false));
      expect(find.text('Chỉ quản trị tổng vào được'), findsOneWidget);
    });

    testWidgets('Công ty: "Cần xem" đứng đầu, trạng thái bằng chữ', (t) async {
      api.tenantRows = [
        _tenantJson('ok', 'Đàn Piano TNP', members: 42),
        _tenantJson(
          'bad',
          'Điện máy Minh Phát',
          lastBackup: {'id': 'b', 'status': 'failed', 'kind': 'auto'},
        ),
        _tenantJson('try', 'Gỗ Việt', status: 'trial'),
      ];
      await pump(t, const PlatformPage());
      final attention = t
          .getTopLeft(find.byKey(const ValueKey('platform-group-Cần xem')))
          .dy;
      final using = t
          .getTopLeft(find.byKey(const ValueKey('platform-group-Đang dùng')))
          .dy;
      expect(attention, lessThan(using));
      expect(find.text('Lỗi sao lưu'), findsOneWidget);
      expect(find.textContaining('42 thành viên'), findsOneWidget);
      await t.tap(find.text('Điện máy Minh Phát'));
      await t.pumpAndSettle();
      expect(find.text('đích:company:bad'), findsOneWidget);
    });

    testWidgets(
      'Tài khoản: Đã khoá đứng đầu, số nhóm theo máy chủ, lọc công ty',
      (t) async {
        api.userRows = [
          _userJson('lan', 'Nguyễn Thị Lan'),
          _userJson('tuan', 'Lê Minh Tuấn', status: 'suspended'),
          _userJson('u-boss', 'Trần Huy Hoàng', admin: true),
        ];
        await pump(
          t,
          const PlatformPage(
            initialTab: PlatformTab.accounts,
            tenantId: 't1',
            tenantName: 'Đàn Piano TNP',
          ),
        );
        expect(api.lastUsersTenant, 't1');
        expect(find.text('Thành viên của Đàn Piano TNP'), findsOneWidget);
        final locked = t
            .getTopLeft(find.byKey(const ValueKey('platform-users-suspended')))
            .dy;
        final active = t
            .getTopLeft(find.byKey(const ValueKey('platform-users-active')))
            .dy;
        expect(locked, lessThan(active));
        expect(find.text('301'), findsOneWidget);
        expect(find.text('Bạn'), findsOneWidget);
      },
    );

    testWidgets(
      'Sao lưu: tóm tắt, chạm bản lỗi → hỏi → chạy lại; Tạo sao lưu',
      (t) async {
        api.summary = {
          'auto_last_24h': 24,
          'auto_done_last_24h': 23,
          'auto_failed_last_24h': 1,
          'keep_per_tenant': 14,
          'before_delete_days': 90,
          'storage': 's3',
        };
        api.backupRows = [
          {
            'id': 'b1',
            'tenant_id': 'mp',
            'tenant_name': 'Điện máy Minh Phát',
            'kind': 'auto',
            'status': 'failed',
            'error': 'hết thời gian',
            'created_at': '2026-12-06T19:00:00Z',
          },
          {
            'id': 'b2',
            'tenant_id': 'tnp',
            'tenant_name': 'Đàn Piano TNP',
            'kind': 'manual',
            'status': 'done',
            'size_bytes': 222298112,
            'requested_by_name': 'Hoàng',
            'created_at': '2026-12-06T19:00:00Z',
          },
        ];
        await pump(t, const PlatformPage(initialTab: PlatformTab.backups));
        expect(find.text('24 giờ qua: 23/24 công ty xong'), findsOneWidget);
        expect(find.textContaining('lưu S3'), findsOneWidget);
        expect(find.text('212 MB'), findsOneWidget);
        expect(find.textContaining('bấm tay · Hoàng'), findsOneWidget);
        await t.tap(find.textContaining('chạm để chạy lại'));
        await t.pumpAndSettle();
        await t.tap(find.text('Chạy lại').last);
        await t.pumpAndSettle();
        expect(api.calls, contains('backup:mp'));
        expect(
          find.byKey(const ValueKey('platform-backup-create')),
          findsOneWidget,
        );
      },
    );

    testWidgets('Chi tiết công ty: tạm ngưng hỏi lại; xoá phải gõ đúng tên', (
      t,
    ) async {
      api.tenantRows = [_tenantJson('tnp', 'Đàn Piano TNP', members: 42)];
      await pump(t, const CompanyDetailPage(tenantId: 'tnp'));
      expect(find.text('Ứng dụng bật'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('platform-company-suspend')));
      await t.pumpAndSettle();
      expect(find.textContaining('42 thành viên bị chặn'), findsOneWidget);
      expect(api.calls, isEmpty);
      await t.tap(find.text('Tạm ngưng').last);
      await t.pumpAndSettle();
      expect(api.calls, ['suspend:tnp']);

      await t.tap(find.byKey(const ValueKey('platform-company-delete')));
      await t.pumpAndSettle();
      final confirm = find.byKey(const ValueKey('platform-delete-confirm'));
      expect(t.widget<FilledButton>(confirm).onPressed, isNull);
      await t.enterText(
        find.byKey(const ValueKey('platform-delete-name')),
        'Đàn Piano',
      );
      await t.pump();
      expect(t.widget<FilledButton>(confirm).onPressed, isNull);
      await t.enterText(
        find.byKey(const ValueKey('platform-delete-name')),
        'Đàn Piano TNP',
      );
      await t.pump();
      await t.tap(confirm);
      await t.pumpAndSettle();
      expect(api.calls, contains('delete:tnp:Đàn Piano TNP'));
    });

    testWidgets(
      'Chi tiết tài khoản: mật khẩu tạm hiện một lần, chỉ "Tôi đã lưu" đóng',
      (t) async {
        api.userRows = [_userJson('lan', 'Nguyễn Thị Lan')];
        await pump(t, const AccountDetailPage(userId: 'lan'));
        await t.tap(find.byKey(const ValueKey('platform-account-temp')));
        await t.pumpAndSettle();
        await t.tap(find.text('Tạo mật khẩu tạm'));
        await t.pumpAndSettle();
        expect(api.calls, ['temp:lan']);
        expect(find.text('Kx7t-m4Pq-2Ra9'), findsOneWidget);
        // Thử đóng bằng nút quay lại hệ thống: sheet vẫn còn.
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.text('Kx7t-m4Pq-2Ra9'), findsOneWidget);
        await t.tap(find.text('Tôi đã lưu'));
        await t.pumpAndSettle();
        expect(find.text('Kx7t-m4Pq-2Ra9'), findsNothing);
      },
    );

    testWidgets('chính mình / quản trị tổng khác: không có nhóm Bảo mật', (
      t,
    ) async {
      api.userRows = [_userJson('u-boss', 'Trần Huy Hoàng', admin: true)];
      await pump(t, const AccountDetailPage(userId: 'u-boss'));
      expect(find.text('Đây là tài khoản của bạn.'), findsOneWidget);
      expect(find.byKey(const ValueKey('platform-account-lock')), findsNothing);
    });
  });

  group('mật khẩu tạm bắt buộc', () {
    testWidgets('cờ bật → mọi đường về màn đổi mật khẩu, không thoát được', (
      t,
    ) async {
      t.view.physicalSize = const Size(390, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final container = ProviderContainer(
        overrides: [
          modulesProvider.overrideWithValue(const [AuthModule()]),
          sessionProvider.overrideWith(
            (ref) => _session().copyWith(mustChangePassword: true),
          ),
        ],
      );
      addTearDown(container.dispose);
      final router = container.read(routerProvider);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      router.go('/more');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 120));
      }
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        ForcedPasswordPage.path,
      );
      expect(find.byType(ForcedPasswordPage), findsOneWidget);
      expect(find.text('Đăng xuất'), findsOneWidget);
    });
  });
}
