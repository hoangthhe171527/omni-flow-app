import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/core/config/app_config.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/core/module/extra_segment.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/customers/application/customers_providers.dart';
import 'package:omni_app/modules/customers/data/customers_api.dart';
import 'package:omni_app/modules/customers/customers_module.dart';
import 'package:omni_app/modules/customers/routes.dart';
import 'package:omni_app/modules/customers/domain/customer.dart';
import 'package:omni_app/modules/customers/presentation/customer_form_page.dart';
import 'package:omni_app/modules/customers/presentation/customers_page.dart';
import 'package:omni_app/modules/opportunities/application/opportunities_providers.dart';
import 'package:omni_app/modules/opportunities/data/opportunities_api.dart';
import 'package:omni_app/modules/opportunities/domain/opportunity.dart';
import 'package:omni_app/modules/opportunities/domain/pipeline_catalog.dart';
import 'package:omni_app/modules/opportunities/presentation/opportunities_segment.dart';
import 'package:omni_app/modules/settings/application/appearance_providers.dart';
import 'package:omni_app/modules/opportunities/presentation/widgets/stage_strip.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/permissions/access_scope.dart';
import 'package:omni_app/security/permissions/resource_access.dart';
import 'package:omni_app/security/session/sales_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../../support/fixed_background.dart';

class _FakeApi implements CustomersApi {
  final queries = <Map<String, dynamic>>[];
  Customer? created;
  DuplicateMatch? duplicate;
  int createCalls = 0;

  @override
  Future<Map<String, int>> accountCounts(Map<String, dynamic> query) async => {
    'all': 2,
    'debt': 1,
  };

  @override
  Future<Paged<Customer>> accounts({
    Map<String, dynamic> query = const {},
    int page = 1,
    int perPage = 20,
  }) async {
    queries.add(query);
    return Paged(
      items: [
        for (final (id, name) in [('a', 'An Nguyễn'), ('b', 'Bình Trần')])
          Customer.fromJson({
            'id': id,
            'display_name': name,
            'primary_contact_phone': '0901',
            'metadata': {'source': 'zalo'},
          }),
      ],
      pagination: const ApiPagination(
        currentPage: 1,
        lastPage: 1,
        perPage: 20,
        total: 2,
      ),
    );
  }

  @override
  Future<DuplicateMatch?> checkDuplicate({
    String? phone,
    String? email,
  }) async => duplicate;

  @override
  Future<Customer> create(Customer draft) async {
    createCalls++;
    created = draft;
    return Customer.fromJson({
      'id': 'new-customer',
      'display_name': draft.name,
      'primary_contact_phone': draft.phone,
      'metadata': {'source': 'zalo'},
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  late _FakeApi api;
  setUp(() => api = _FakeApi());

  Widget host({
    bool canCreate = true,
    AccessScope scope = AccessScope.own,
    ResourceAccess? oppAccess,
    Map<String, bool> features = const {},
    int initialSegment = 0,
    GoRouter? router,
  }) => ProviderScope(
    overrides: [
      customersApiProvider.overrideWithValue(api),
      khachExtraSegmentProvider.overrideWithValue(opportunitiesKhachSegment),
      opportunitiesApiProvider.overrideWithValue(_FakeOppApi()),
      if (oppAccess != null)
        opportunityAccessProvider.overrideWithValue(oppAccess),
      customerAccessProvider.overrideWithValue(
        ResourceAccess(readScope: scope, canCreate: canCreate),
      ),
      backgroundProvider.overrideWith(FixedBackground.new),
      sessionProvider.overrideWithValue(
        Session(
          status: SessionStatus.authenticated,
          user: const SessionUser(id: 'u1', fullName: 'K', email: 'k@x.vn'),
          tenant: const SessionTenant(id: 't1', name: 'X'),
          policy: AccessPolicy(const {'tasks.write'}),
          features: features,
          salesPolicy: const SalesPolicy(
            customerTiers: [
              CustomerTierDef('vang', 'Vàng', 500000000),
              CustomerTierDef('thuong', 'Thường', 0),
            ],
          ),
        ),
      ),
    ],
    child: router != null
        ? MaterialApp.router(
            theme: OmniTheme.light(TargetPlatform.android),
            routerConfig: router,
          )
        : MaterialApp(
            theme: OmniTheme.light(TargetPlatform.android),
            home: CustomersPage(initialSegment: initialSegment),
          ),
  );

  const readAll = ResourceAccess(readScope: AccessScope.all);

  testWidgets(
    'có quyền + cờ bật → loại dữ liệu nằm trong bộ lọc; chọn "Cơ hội" '
    '→ dải giai đoạn',
    (t) async {
      await t.pumpWidget(host(oppAccess: readAll));
      await t.pumpAndSettle();
      expect(find.byType(OmniSegmented), findsNothing);
      expect(find.byKey(const Key('customer-filter-menu')), findsNothing);
      expect(find.text('An Nguyễn'), findsOneWidget);

      await t.tap(find.bySemanticsLabel('Bộ lọc'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('customer-filter-menu')), findsOneWidget);
      expect(find.text('Khách hàng · 2'), findsOneWidget);
      expect(find.text('Cơ hội · 7'), findsOneWidget);

      await t.tap(find.text('Cơ hội · 7'));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(StageStrip),
          matching: find.text('Báo giá'),
        ),
        findsOneWidget,
      );
      // Khối tổng (Đợt B) thay dòng "Đang mở · 7 · …".
      expect(find.text('7 cơ hội'), findsOneWidget);
      expect(find.text('An Nguyễn'), findsNothing);
      // Hàng tìm đổi theo đoạn.
      expect(find.byTooltip('Thêm khách'), findsNothing);

      await t.tap(find.bySemanticsLabel('Bộ lọc'));
      await t.pumpAndSettle();
      await t.tap(find.text('Khách hàng · 2'));
      await t.pumpAndSettle();
      expect(find.text('An Nguyễn'), findsOneWidget);
      expect(find.text('Báo giá'), findsNothing);
    },
  );

  testWidgets('initialSegment=1 (?seg=co-hoi) mở thẳng đoạn Cơ hội', (t) async {
    await t.pumpWidget(host(oppAccess: readAll, initialSegment: 1));
    await t.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(StageStrip),
        matching: find.text('Báo giá'),
      ),
      findsOneWidget,
    );
  });

  // Route thật của module: `?seg=co-hoi` phải tới đoạn Cơ hội.
  testWidgets('route /customers?seg=co-hoi mở đoạn Cơ hội, không có seg thì '
      'mở Khách hàng', (t) async {
    final route = const CustomersModule().routes().firstWhere(
      (r) => r.path == '/customers',
    );
    for (final (location, expectOpp) in [
      ('/customers?seg=co-hoi', true),
      ('/customers', false),
      ('/customers?seg=khac', false),
    ]) {
      final router = GoRouter(
        initialLocation: location,
        routes: [GoRoute(path: route.path, builder: route.builder)],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(host(oppAccess: readAll, router: router));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(StageStrip),
          matching: find.text('Báo giá'),
        ),
        expectOpp ? findsOneWidget : findsNothing,
      );
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('nút lọc và "Thêm khách" có vùng chạm 44 dù hình 36', (t) async {
    await t.pumpWidget(host());
    await t.pumpAndSettle();
    final icon = t.getCenter(find.byIcon(LucideIcons.slidersHorizontal));
    // 20px lệch tâm: ngoài hình 36 (bán kính 18), trong vùng chạm 44.
    await t.tapAt(icon + const Offset(20, 0));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('customer-filter-menu')), findsOneWidget);
    // "Thêm khách" là nút + góc phải dưới (hướng iOS chuẩn 26/11: mọi màn
    // dùng chung dấu +).
    final add = t.getSize(find.byType(OmniLiquidFab));
    expect(add.shortestSide, greaterThanOrEqualTo(44));
  });

  testWidgets('cờ opportunities tắt → không có thanh đoạn', (t) async {
    await t.pumpWidget(
      host(oppAccess: readAll, features: const {'opportunities': false}),
    );
    await t.pumpAndSettle();
    expect(find.byType(OmniSegmented), findsNothing);
    expect(find.text('An Nguyễn'), findsOneWidget);
  });

  testWidgets('không có quyền đọc cơ hội → không có thanh đoạn, kể cả '
      '?seg=co-hoi', (t) async {
    await t.pumpWidget(
      host(oppAccess: ResourceAccess.denied, initialSegment: 1),
    );
    await t.pumpAndSettle();
    expect(find.byType(OmniSegmented), findsNothing);
    expect(find.text('An Nguyễn'), findsOneWidget);
    expect(find.text('Báo giá'), findsNothing);
  });

  testWidgets('viên lọc có số của máy chủ; chọn Đang nợ → tab=debt', (t) async {
    await t.pumpWidget(host());
    await t.pumpAndSettle();
    expect(api.queries.last, {'sort': 'sales_12m'});
    expect(find.bySemanticsLabel(RegExp('Đang nợ, 1')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('customer-pill-debt')));
    await t.pumpAndSettle();
    expect(api.queries.last, {'tab': 'debt'});
    // Viên lọc không tính vào số trên nút lọc.
    expect(find.byKey(const Key('customer-filter-count')), findsNothing);
  });

  testWidgets('menu lọc: hạng của công ty và Của tôi', (t) async {
    await t.pumpWidget(host(scope: AccessScope.all));
    await t.pumpAndSettle();
    Finder count(String n) => find.descendant(
      of: find.byKey(const Key('customer-filter-count')),
      matching: find.text(n),
    );
    Future<void> pick(String key) async {
      if (find.byKey(const Key('customer-filter-menu')).evaluate().isEmpty) {
        await t.tap(find.bySemanticsLabel('Bộ lọc'));
        await t.pumpAndSettle();
      }
      await t.tap(find.byKey(ValueKey(key)));
      await t.pumpAndSettle();
    }

    await pick('customer-filter-tier-vang');
    expect(api.queries.last['tier'], 'vang');
    expect(count('1'), findsOneWidget);
    await pick('customer-filter-mine');
    expect(api.queries.last['sale'], 'u1');
    expect(api.queries.last['tier'], 'vang');
    expect(count('2'), findsOneWidget);
  });

  testWidgets('canCreate=false → không có nút Thêm khách', (t) async {
    await t.pumpWidget(host(canCreate: false));
    await t.pumpAndSettle();
    expect(find.byTooltip('Thêm khách'), findsNothing);
  });

  testWidgets('chạm dòng khách mở hồ sơ', (t) async {
    final router = GoRouter(
      initialLocation: '/customers',
      routes: [
        GoRoute(path: '/customers', builder: (_, _) => const CustomersPage()),
        GoRoute(
          path: '/customers/:id',
          name: CustomerRoutes.detail,
          builder: (_, s) => Text('hồ sơ ${s.pathParameters['id']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(host(router: router));
    await t.pumpAndSettle();
    await t.tap(find.text('Bình Trần'));
    await t.pumpAndSettle();
    expect(find.text('hồ sơ b'), findsOneWidget);
  });

  testWidgets('canCreate=true → có nút Thêm khách', (t) async {
    await t.pumpWidget(host());
    await t.pumpAndSettle();
    expect(find.byTooltip('Thêm khách'), findsOneWidget);
  });

  testWidgets('dấu + mở form đầy đủ tại chỗ và lưu không chuyển trang', (
    t,
  ) async {
    await t.pumpWidget(host());
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Thêm khách'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('customer-create-dialog')), findsOneWidget);
    expect(find.text('Thêm khách hàng'), findsOneWidget);
    expect(find.byType(CustomerFormPage), findsNothing);

    await t.enterText(find.byKey(const Key('customer-form-name')), 'Mai Anh');
    await t.enterText(
      find.byKey(const Key('customer-form-phone')),
      '0901234567',
    );
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('customer-form-save')));
    await t.pumpAndSettle();

    expect(api.created?.name, 'Mai Anh');
    expect(api.created?.phone, '0901234567');
    expect(find.byKey(const Key('customer-create-dialog')), findsNothing);
    expect(find.text('Đã thêm Mai Anh.'), findsOneWidget);
    expect(find.byType(CustomerFormPage), findsNothing);
  });

  testWidgets('form đầy đủ chặn tạo trùng và không mất dữ liệu khi chạm nền', (
    t,
  ) async {
    api.duplicate = const DuplicateMatch(id: 'existing', name: 'Khách đã có');
    await t.pumpWidget(host());
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Thêm khách'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('customer-form-name')), 'Khách mới');
    await t.enterText(
      find.byKey(const Key('customer-form-phone')),
      '0901234567',
    );
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();

    expect(find.textContaining('Số điện thoại này đã tồn tại'), findsOneWidget);
    expect(find.textContaining('Khách đã có'), findsOneWidget);
    final save = t.widget<FilledButton>(
      find.byKey(const Key('customer-form-save')),
    );
    expect(save.onPressed, isNull);

    await t.tapAt(const Offset(8, 500));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('customer-create-dialog')), findsOneWidget);
    expect(find.text('Khách mới'), findsOneWidget);
  });

  testWidgets('modal cân bốn cạnh và chứa đầy đủ trường khách hàng', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(host());
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Thêm khách'));
    await t.pumpAndSettle();

    final rect = t.getRect(find.byKey(const Key('customer-create-dialog')));
    expect(rect.left, 16);
    expect(390 - rect.right, 16);
    expect(rect.top, 16);
    expect(844 - rect.bottom, 16);
    expect(find.byKey(const Key('customer-form-name')), findsOneWidget);
    expect(find.byKey(const Key('customer-form-contact')), findsOneWidget);
    expect(find.byKey(const Key('customer-form-phone')), findsOneWidget);

    final rest = {
      'email': find.byKey(const Key('customer-form-email')),
      'địa chỉ': find.byKey(const Key('customer-form-address')),
      'ghi chú': find.byKey(const Key('customer-form-note')),
      'loại khách': find.byKey(const ValueKey('customer-form-kind-dealer')),
      'nguồn': find.text('Nguồn khách'),
      'trạng thái': find.text('Trạng thái'),
    };
    for (var i = 0; i < 12 && rest.isNotEmpty; i++) {
      rest.removeWhere((_, f) => f.evaluate().isNotEmpty);
      await t.drag(
        find.byType(ListView).last,
        const Offset(0, -220),
        warnIfMissed: false,
      );
      await t.pumpAndSettle();
    }
    expect(rest.keys, isEmpty);
  });

  testWidgets('double tap lưu chỉ tạo một khách hàng', (t) async {
    await t.pumpWidget(host());
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Thêm khách'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('customer-form-name')), 'Mai Anh');
    await t.enterText(
      find.byKey(const Key('customer-form-phone')),
      '0901234567',
    );
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();

    final save = find.byKey(const Key('customer-form-save'));
    await t.tap(save, warnIfMissed: false);
    await t.tap(save, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(api.createCalls, 1);
  });
}

class _FakeOppApi extends OpportunitiesApi {
  _FakeOppApi() : super(ApiClient(Dio()));

  @override
  Future<PipelineCatalog> pipelines() async => PipelineCatalog.fromJson({
    'default': 'ban_le',
    'pipelines': [
      {
        'code': 'ban_le',
        'label': 'Bán lẻ',
        'is_default': true,
        'stages': [
          {
            'code': 'tu_van',
            'label': 'Tư vấn',
            'outcome': 'open',
            'sort_order': 1,
          },
          {
            'code': 'bao_gia',
            'label': 'Báo giá',
            'outcome': 'open',
            'sort_order': 2,
          },
          {
            'code': 'da_mua',
            'label': 'Đã mua',
            'outcome': 'won',
            'sort_order': 3,
          },
        ],
      },
    ],
  });

  @override
  Future<PipelineSummary> summary({
    String? pipeline,
    bool mine = false,
    String? search,
  }) async => PipelineSummary.fromJson({
    'count_by_stage': {'tu_van': 4, 'bao_gia': 3, 'da_mua': 5},
    'value_by_stage': {'bao_gia': 1000000},
  });

  @override
  Future<Paged<Opportunity>> list({
    String? stageCode,
    String? status,
    String? pipeline,
    bool mine = false,
    String? search,
    String? customerId,
    int page = 1,
    int perPage = AppConfig.defaultPerPage,
  }) async => Paged(
    items: [
      Opportunity.fromJson({
        'id': 'o1',
        'title': 'Đàn U3',
        'opportunity_stage': 'tu_van',
        'opportunity_status': 'OPEN',
      }),
    ],
    pagination: const ApiPagination(
      currentPage: 1,
      lastPage: 1,
      perPage: 20,
      total: 7,
    ),
  );
}
