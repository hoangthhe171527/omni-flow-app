// Ảnh chụp màn THẬT cho Quản trị tổng (app) — soát bằng mắt so với artifact đã
// duyệt 07/12/2026 (BSNogY7uCn793zc9zBzHHL), không phải bài kiểm hồi quy (tag
// `screenshots`, bị bỏ qua mặc định). Chạy tay:
//
//   flutter test test/_screenshots/quan_tri_tong_golden_test.dart \
//     --run-skipped --update-goldens [--dart-define=GOLDEN_VARIANT=toi]
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/platform/data/platform_api.dart';
import 'package:omni_app/modules/platform/domain/platform_models.dart';
import 'package:omni_app/modules/platform/presentation/account_detail_page.dart';
import 'package:omni_app/modules/platform/presentation/company_detail_page.dart';
import 'package:omni_app/modules/platform/presentation/platform_page.dart';
import 'package:omni_app/modules/settings/application/appearance_providers.dart';
import 'package:omni_app/modules/settings/presentation/forced_password_page.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../support/fixed_background.dart';

const _variant = String.fromEnvironment('GOLDEN_VARIANT');
final _dark = _variant.contains('toi');
final _suffix = _variant.isEmpty ? '' : '-$_variant';

Future<void> _loadAppFont() async {
  final loader = FontLoader('Be Vietnam Pro');
  for (final f in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/BeVietnamPro-$f.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
  // Icon Lucide: font của gói, tìm qua package_config (không viết cứng đường
  // dẫn máy). Thiếu font thì icon thành ô vuông trong ảnh.
  final config =
      jsonDecode(File('.dart_tool/package_config.json').readAsStringSync())
          as Map<String, dynamic>;
  for (final p in (config['packages'] as List).cast<Map<String, dynamic>>()) {
    if (p['name'] != 'lucide_icons_flutter') continue;
    // rootUri không có '/' cuối: thiếu nó thì resolve bỏ mất thư mục gói.
    final raw = p['rootUri'] as String;
    final root = Uri.parse(raw.endsWith('/') ? raw : '$raw/');
    final dir = root.isAbsolute
        ? root
        : File('.dart_tool/package_config.json').absolute.uri.resolveUri(root);
    final font = File.fromUri(dir.resolve('assets/lucide.ttf'));
    if (font.existsSync()) {
      final icons = FontLoader('packages/lucide_icons_flutter/Lucide')
        ..addFont(Future.value(ByteData.view(font.readAsBytesSync().buffer)));
      await icons.load();
    }
  }
}

final _now = DateTime.now().toUtc();
String _ago(Duration d) => _now.subtract(d).toIso8601String();

Map<String, dynamic> _t(
  String id,
  String name,
  int members, {
  String status = 'active',
  Map<String, dynamic>? backup,
  Duration seen = const Duration(minutes: 5),
}) => {
  'id': id,
  'code': id,
  'name': name,
  'status': status,
  'member_count': members,
  'last_activity_at': _ago(seen),
  'last_backup': backup,
  'apps': [
    for (final n in ['Bán hàng', 'Kho', 'Công việc', 'Tài chính', 'Nhân sự'])
      {'key': n, 'name': n},
  ],
  'created_at': '2026-08-12T00:00:00Z',
};

final _tenants = [
  _t(
    'minh-phat',
    'Điện máy Minh Phát',
    19,
    backup: {'id': 'bx', 'status': 'failed', 'kind': 'auto'},
    seen: const Duration(hours: 2),
  ),
  _t('hoa-sen', 'Mỹ phẩm Hoa Sen', 11, status: 'suspended'),
  _t(
    'tnp-piano',
    'Đàn Piano TNP',
    42,
    backup: {
      'id': 'b-tnp',
      'status': 'done',
      'kind': 'auto',
      'size_bytes': 224395264,
      'created_at': _ago(const Duration(hours: 3)),
      'finished_at': _ago(const Duration(hours: 3)),
    },
  ),
  _t('sunrise-eco', 'Sunrise Eco', 28, seen: const Duration(hours: 1)),
  _t('go-viet', 'Nội thất Gỗ Việt', 6, status: 'trial'),
];

Map<String, dynamic> _u(
  String id,
  String name,
  String email, {
  String status = 'active',
  bool admin = false,
  List<List<String>> companies = const [
    ['Đàn Piano TNP', 'Quản lý bán hàng'],
  ],
}) => {
  'id': id,
  'full_name': name,
  'email': email,
  'phone': id == 'lan' ? '0912 345 678' : null,
  'status': status,
  'auth_source': id == 'lan' ? 'google' : 'local',
  'has_password': true,
  'is_platform_admin': admin,
  'active_sessions': 3,
  'last_used_at': _ago(const Duration(minutes: 10)),
  'created_at': '2026-08-14T00:00:00Z',
  'companies': [
    for (final c in companies)
      {'tenant_id': c[0], 'name': c[0], 'job_title': c[1]},
  ],
};

final _users = [
  _u(
    'tuan',
    'Lê Minh Tuấn',
    'tuan.le@minhphat.vn',
    status: 'suspended',
    companies: const [
      ['Điện máy Minh Phát', 'Nhân viên'],
    ],
  ),
  _u(
    'lan',
    'Nguyễn Thị Lan',
    'lan.nguyen@tnp.vn',
    companies: const [
      ['Đàn Piano TNP', 'Quản lý bán hàng'],
      ['Sunrise Eco', 'Nhân viên'],
    ],
  ),
  _u('kiet', 'Phạm Văn Kiệt', 'kiet.pham@gmail.com'),
  _u(
    'u-boss',
    'Trần Huy Hoàng',
    'hoang@sunriseieco.vn',
    admin: true,
    companies: const [
      ['Đàn Piano TNP', 'Chủ'],
      ['Sunrise Eco', 'Chủ'],
      ['Điện máy Minh Phát', 'Chủ'],
      ['Gỗ Việt', 'Chủ'],
    ],
  ),
  _u('ha', 'Võ Thanh Hà', 'ha.vo@hoasen.vn', status: 'pending_verification'),
];

final _backups = [
  {
    'id': 'b1',
    'tenant_id': 'minh-phat',
    'tenant_name': 'Điện máy Minh Phát',
    'kind': 'auto',
    'status': 'failed',
    'error': 'hết thời gian',
    'created_at': _ago(const Duration(hours: 3)),
  },
  {
    'id': 'b2',
    'tenant_id': 'tnp-piano',
    'tenant_name': 'Đàn Piano TNP',
    'kind': 'manual',
    'status': 'running',
    'requested_by_name': 'Hoàng',
    'created_at': _ago(const Duration(minutes: 4)),
  },
  {
    'id': 'b3',
    'tenant_id': 'tnp-piano',
    'tenant_name': 'Đàn Piano TNP',
    'kind': 'auto',
    'status': 'done',
    'size_bytes': 222298112,
    'created_at': _ago(const Duration(hours: 3)),
  },
  {
    'id': 'b4',
    'tenant_id': 'sunrise-eco',
    'tenant_name': 'Sunrise Eco',
    'kind': 'auto',
    'status': 'done',
    'size_bytes': 100663296,
    'created_at': _ago(const Duration(hours: 3)),
  },
];

PlatformList<T> _page<T>(
  List<Map<String, dynamic>> rows,
  T Function(Map<String, dynamic>) map, {
  Map<String, dynamic>? counts,
  Map<String, dynamic>? summary,
}) => PlatformList.fromEnvelope(
  ApiEnvelope({
    'success': true,
    'data': rows,
    'pagination': {'current_page': 1, 'last_page': 1, 'total': rows.length},
    'counts': ?counts,
    'summary': ?summary,
  }),
  map,
);

class _Api implements PlatformApi {
  @override
  Future<PlatformList<PlatformTenant>> tenants({String? search}) async =>
      _page(_tenants, PlatformTenant.fromJson, counts: {'all': 24});

  @override
  Future<PlatformTenant> tenant(String id) async =>
      PlatformTenant.fromJson(_tenants.firstWhere((t) => t['id'] == id));

  @override
  Future<PlatformList<PlatformUser>> users({
    String? search,
    String? tenantId,
  }) async => _page(
    _users,
    PlatformUser.fromJson,
    counts: {
      'all': 318,
      'active': 301,
      'suspended': 4,
      'pending_verification': 13,
    },
  );

  @override
  Future<PlatformUser> user(String id) async =>
      PlatformUser.fromJson(_users.firstWhere((u) => u['id'] == id));

  @override
  Future<PlatformList<PlatformBackup>> backups() async => _page(
    _backups,
    PlatformBackup.fromJson,
    summary: {
      'auto_last_24h': 24,
      'auto_done_last_24h': 23,
      'auto_failed_last_24h': 1,
      'keep_per_tenant': 14,
      'before_delete_days': 90,
      'storage': 's3',
    },
  );

  @override
  Future<String> temporaryPassword(String id) async => 'Kx7t-m4Pq-2Ra9';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() async {
    await _loadAppFont();
    await initializeDateFormatting('vi_VN');
  });

  Widget app(Widget home) => ProviderScope(
    overrides: [
      backgroundProvider.overrideWith(() => FixedBackground(null)),
      platformApiProvider.overrideWithValue(_Api()),
      sessionProvider.overrideWithValue(
        const Session(
          status: SessionStatus.authenticated,
          user: SessionUser(
            id: 'u-boss',
            fullName: 'Trần Huy Hoàng',
            email: 'hoang@sunriseieco.vn',
          ),
          isPlatformAdmin: true,
        ),
      ),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _dark
          ? OmniTheme.dark(TargetPlatform.iOS)
          : OmniTheme.light(TargetPlatform.iOS),
      locale: const Locale('vi'),
      home: home,
    ),
  );

  /// Màn đẩy vào (có ‹) như người dùng mở từ danh sách.
  Widget pushed(Widget page) => Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => page)),
          child: const Text('mở'),
        ),
      ),
    ),
  );

  Future<void> shoot(
    WidgetTester t,
    Widget w,
    String name, {
    Future<void> Function()? act,
  }) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(w);
    await t.pumpAndSettle();
    if (act != null) await act();
    await t.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/qtt-$name$_suffix.png'),
    );
    // Gỡ cây: provider tự huỷ (hẹn đọc lại sao lưu sau 10 giây không treo).
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 15));
  }

  testWidgets(
    'cong ty',
    (t) => shoot(
      t,
      app(pushed(const PlatformPage())),
      'cong-ty',
      act: () => t.tap(find.text('mở')),
    ),
  );

  testWidgets(
    'chi tiet cong ty',
    (t) => shoot(
      t,
      app(pushed(const CompanyDetailPage(tenantId: 'tnp-piano'))),
      'chi-tiet-cong-ty',
      act: () => t.tap(find.text('mở')),
    ),
  );

  testWidgets(
    'xoa cong ty',
    (t) => shoot(
      t,
      app(pushed(const CompanyDetailPage(tenantId: 'tnp-piano'))),
      'xoa-cong-ty',
      act: () async {
        await t.tap(find.text('mở'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('platform-company-delete')));
        await t.pumpAndSettle();
        await t.enterText(
          find.byKey(const ValueKey('platform-delete-name')),
          'Đàn Piano TNP',
        );
      },
    ),
  );

  testWidgets(
    'tai khoan',
    (t) => shoot(
      t,
      app(pushed(const PlatformPage(initialTab: PlatformTab.accounts))),
      'tai-khoan',
      act: () => t.tap(find.text('mở')),
    ),
  );

  testWidgets(
    'chi tiet tai khoan',
    (t) => shoot(
      t,
      app(pushed(const AccountDetailPage(userId: 'lan'))),
      'chi-tiet-tai-khoan',
      act: () => t.tap(find.text('mở')),
    ),
  );

  testWidgets(
    'mat khau tam',
    (t) => shoot(
      t,
      app(pushed(const AccountDetailPage(userId: 'lan'))),
      'mat-khau-tam',
      act: () async {
        await t.tap(find.text('mở'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('platform-account-temp')));
        await t.pumpAndSettle();
        await t.tap(find.text('Tạo mật khẩu tạm'));
      },
    ),
  );

  testWidgets(
    'sao luu',
    (t) => shoot(
      t,
      app(pushed(const PlatformPage(initialTab: PlatformTab.backups))),
      'sao-luu',
      act: () async {
        await t.tap(find.text('mở'));
        // Có bản đang chạy → màn tự đọc lại sau 10 giây; chụp trước đó.
        await t.pump(const Duration(milliseconds: 600));
      },
    ),
  );

  testWidgets(
    'doi mat khau bat buoc',
    (t) => shoot(t, app(const ForcedPasswordPage()), 'doi-mat-khau'),
  );
}
