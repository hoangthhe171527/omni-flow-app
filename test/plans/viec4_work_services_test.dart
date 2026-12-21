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
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/core/net/idempotency.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/application/work_services_providers.dart';
import 'package:omni_app/modules/plans/data/work_services_api.dart';
import 'package:omni_app/modules/plans/domain/loose_tasks.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/plans/domain/work_deliveries.dart';
import 'package:omni_app/modules/plans/domain/work_services.dart';
import 'package:omni_app/modules/plans/presentation/deliveries_page.dart';
import 'package:omni_app/modules/plans/presentation/delivery_carriers_page.dart';
import 'package:omni_app/modules/plans/presentation/delivery_trip_page.dart';
import 'package:omni_app/modules/plans/presentation/loose_task_create_page.dart';
import 'package:omni_app/modules/plans/presentation/loose_tasks_page.dart';
import 'package:omni_app/modules/plans/presentation/work_service_page.dart';
import 'package:omni_app/modules/plans/presentation/work_services_page.dart';
import 'package:omni_app/modules/plans/routes.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';
import 'package:omni_app/modules/tasks/routes.dart';
import 'package:omni_app/modules/team/team.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// VIEC-4 — Việc lẻ, Phiếu dịch vụ, Giao hàng và lắp đặt: danh sách, tạo /
/// sửa / xoá / thu tiền phiếu (lỗi theo ô, 409 "Chưa xoá được", khoá sổ),
/// chuyến xe (lỗi dưới ô Ngày, chọn nhà xe mới), nhà xe thuê ngoài,
/// Idempotency-Key, mục menu Công việc.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  const today = '2026-12-08';
  late _FakeApi api;

  Future<void> pump(
    WidgetTester tester,
    String start, {
    String? locked,
    Set<String> perms = const {
      'tasks.read',
      'tasks.write',
      'tasks.projects.manage.all',
      'work.services',
      'work.deliveries',
    },
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(
          path: '/work/services',
          builder: (_, _) => const WorkServicesPage(),
          routes: [
            GoRoute(
              path: PlanRoutes.serviceCreatePath,
              builder: (_, _) => const WorkServicePage(),
            ),
            GoRoute(
              path: PlanRoutes.serviceDetailPath,
              builder: (_, s) => WorkServicePage(id: s.pathParameters['id']),
            ),
          ],
        ),
        GoRoute(
          path: '/work/deliveries',
          builder: (_, _) => const DeliveriesPage(),
          routes: [
            GoRoute(
              path: PlanRoutes.deliveryCarriersPath,
              builder: (_, _) => const DeliveryCarriersPage(),
            ),
            GoRoute(
              path: PlanRoutes.deliveryTripPath,
              builder: (_, s) => DeliveryTripPage(
                orderId: s.pathParameters['orderId']!,
                batchNo: int.tryParse(s.uri.queryParameters['dot'] ?? ''),
              ),
            ),
          ],
        ),
        GoRoute(
          path: '/work/loose',
          builder: (_, _) => const LooseTasksPage(),
          routes: [
            GoRoute(
              path: PlanRoutes.looseCreatePath,
              builder: (_, _) => const LooseTaskCreatePage(),
            ),
          ],
        ),
        GoRoute(
          path: '/plans/:id',
          name: PlanRoutes.board,
          builder: (_, s) => Text('bảng ${s.pathParameters['id']}'),
        ),
        GoRoute(
          path: '/tasks/:id',
          name: TaskRoutes.detail,
          builder: (_, s) => Text('việc ${s.pathParameters['id']}'),
        ),
        GoRoute(
          path: '/inventory/orders/:orderId',
          name: kWorkOrderDetailRoute,
          builder: (_, s) => Text('đơn ${s.pathParameters['orderId']}'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workServicesApiProvider.overrideWithValue(api),
          workTodayProvider.overrideWithValue(today),
          workLockedThroughProvider.overrideWith((ref) async => locked),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              user: const SessionUser(
                id: 'u-me',
                fullName: 'Tôi',
                email: 'a@b',
              ),
              policy: AccessPolicy(perms),
              apiCapabilities: const {'tasks.points'},
            ),
          ),
          teamMembersProvider.overrideWith((ref) async => const []),
          planTasksProvider.overrideWith(
            (ref, id) async => (tasks: _looseTasks(), truncated: false),
          ),
          planProvider.overrideWith(
            (ref, id) async => Plan.fromJson({
              'id': id,
              'name': 'Việc lẻ',
              'kind': 'loose_tasks',
              'owner_id': 'u-me',
              'default_points': 2,
              'sections': const [],
            }),
          ),
          looseSummaryProvider.overrideWith(
            (ref) async => const LooseSummary(
              open: 3,
              overdue: 1,
              doneMonth: 1,
              costMonth: 4350000,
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

  setUp(() => api = _FakeApi());

  group('Phiếu dịch vụ', () {
    testWidgets('danh sách: dải tiền một hàng, chờ thu tiền lên đầu', (
      tester,
    ) async {
      await pump(tester, '/work/services');
      expect(find.text('Doanh thu tháng này'), findsOneWidget);
      expect(find.text('Xong tháng này'), findsNothing);
      expect(find.text('9.350.000đ'), findsOneWidget);
      // Phiếu Xong chưa thu nằm ở nhóm "Chờ thu tiền" kèm tổng, trên ngày.
      await tester.tap(find.text('Tất cả'));
      await tester.pumpAndSettle();
      final unpaid = tester.getTopLeft(find.text('CHỜ THU TIỀN')).dy;
      final todayY = tester.getTopLeft(find.text('HÔM NAY · 08/12')).dy;
      expect(unpaid, lessThan(todayY));
      expect(find.text('Xong · chưa thu'), findsOneWidget);
      expect(find.byKey(const ValueKey('svc-create')), findsOneWidget);
    });

    testWidgets('không quyền ghi (API can.write false): không nút +', (
      tester,
    ) async {
      api.can = const ServiceCan();
      await pump(tester, '/work/services');
      expect(find.byKey(const ValueKey('svc-create')), findsNothing);
    });

    testWidgets('tạo phiếu: thiếu khách báo dưới ô, đủ thì gửi đúng ô', (
      tester,
    ) async {
      await pump(tester, '/work/services/tao-phieu');
      expect(find.text('Phiếu dịch vụ mới'), findsOneWidget);
      // Mặc định như API: Chỉnh âm, Mới.
      await tester.tap(find.byKey(const ValueKey('svc-save')));
      await tester.pumpAndSettle();
      expect(find.text('Chọn hoặc ghi tên khách.'), findsOneWidget);
      expect(api.calls, isNot(contains('create')));

      await tester.enterText(
        find.byKey(const ValueKey('svc-f-customer-name')),
        'Nguyễn Văn A',
      );
      await tester.tap(find.byKey(const ValueKey('svc-kind-repair')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('svc-save')));
      await tester.pumpAndSettle();
      expect(api.calls, contains('create'));
      expect(api.lastBody?['customer_name'], 'Nguyễn Văn A');
      expect(api.lastBody?['kind'], 'repair');
      expect(api.lastBody?['status'], 'new');
      expect(api.lastBody?['date'], today);
    });

    testWidgets('sửa phiếu: 422 hiện dưới đúng ô', (tester) async {
      api.updateError = const ValidationException(
        'x',
        errors: {
          'fee': ['Số tiền không hợp lệ.'],
        },
      );
      await pump(tester, '/work/services/s44');
      final form = find
          .descendant(
            of: find.byKey(const ValueKey('svc-form')),
            matching: find.byType(Scrollable),
          )
          .first;
      final pill = find.byKey(const ValueKey('svc-status-in_progress'));
      await tester.scrollUntilVisible(pill, 200, scrollable: form);
      // Ra khỏi khay đáy.
      await tester.drag(form, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(pill);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('svc-save')));
      await tester.pumpAndSettle();
      expect(api.calls, contains('update'));
      expect(api.lastBody?['status'], 'in_progress');
      final fee = find.byKey(const ValueKey('svc-f-fee'));
      await tester.scrollUntilVisible(fee, -200, scrollable: form);
      expect(
        find.descendant(of: fee, matching: find.text('Số tiền không hợp lệ.')),
        findsOneWidget,
      );
    });

    testWidgets('xoá phiếu: hỏi lại; API 409 → "Chưa xoá được" + câu API', (
      tester,
    ) async {
      api.deleteError = const RequestRejectedException(
        'Phiếu đã xuất vật tư, không xóa được.',
        code: '409',
      );
      await pump(tester, '/work/services/s42');
      await tester.tap(find.byKey(const ValueKey('svc-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('svc-delete')));
      await tester.pumpAndSettle();
      expect(find.text('Xóa phiếu PDV-0042?'), findsOneWidget);
      await tester.tap(find.text('Xóa'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('delete'));
      expect(find.text('Chưa xoá được phiếu PDV-0042'), findsOneWidget);
      expect(
        find.text('Phiếu đã xuất vật tư, không xóa được.'),
        findsOneWidget,
      );
    });

    testWidgets('thu tiền: phải chọn tài khoản; gửi tài khoản + ngày', (
      tester,
    ) async {
      await pump(tester, '/work/services/s42');
      expect(find.text('Thu tiền · 850.000đ'), findsOneWidget);
      expect(find.text('Vật tư đã dùng'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('svc-collect')));
      await tester.pumpAndSettle();
      expect(find.text('thu đủ một lần'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('svc-collect-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Chọn tài khoản nhận tiền.'), findsOneWidget);
      expect(api.calls, isNot(contains('collect')));

      await tester.tap(find.byKey(const ValueKey('svc-collect-account')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tiền mặt cửa hàng'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('svc-collect-submit')));
      await tester.pumpAndSettle();
      expect(api.calls, contains('collect'));
      expect(api.collected, ('s42', 'ma-cash', today));
    });

    testWidgets('thu tiền: tháng đã khoá sổ → câu khoá sổ, nút khoá', (
      tester,
    ) async {
      await pump(tester, '/work/services/s42', locked: '2026-12');
      await tester.tap(find.byKey(const ValueKey('svc-collect')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Sổ đã khóa đến hết tháng 12/2026'),
        findsOneWidget,
      );
      final btn = tester.widget<FilledButton>(
        find.byKey(const ValueKey('svc-collect-submit')),
      );
      expect(btn.onPressed, isNull);
    });
  });

  group('Giao hàng và lắp đặt', () {
    testWidgets('bảng: đủ tiêu đề, ô số, chuyến hôm nay, chưa hẹn trễ đỏ', (
      tester,
    ) async {
      await pump(tester, '/work/deliveries');
      expect(find.text('Giao hàng và lắp đặt'), findsOneWidget);
      expect(find.text('Cước xe tháng này'), findsOneWidget);
      expect(find.text('HÔM NAY · 08/12'), findsOneWidget);
      expect(find.text('CHƯA HẸN'), findsOneWidget);
      expect(find.text('Hẹn khách 05/12 · trễ 3 ngày'), findsOneWidget);
      expect(find.byKey(const ValueKey('dlv-carriers')), findsOneWidget);
    });

    testWidgets('chuyến: lỗi khoá sổ của API hiện dưới ô Ngày', (tester) async {
      api.saveError = const ValidationException(
        'x',
        errors: {
          'date': ['Sổ đã khóa đến hết tháng 11/2026.'],
        },
      );
      await pump(tester, '/work/deliveries');
      await tester.tap(find.byKey(const ValueKey('dlv-o-156')));
      await tester.pumpAndSettle();
      expect(find.text('Lê Thu Hà'), findsOneWidget);
      expect(find.byKey(const ValueKey('dlv-open-order')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('dlv-save')));
      await tester.pumpAndSettle();
      expect(api.calls, contains('saveDelivery'));
      final dateRow = find.byKey(const ValueKey('dlv-f-date'));
      expect(
        find.descendant(
          of: dateRow,
          matching: find.text('Sổ đã khóa đến hết tháng 11/2026.'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('đơn chia đợt: mỗi đợt một dòng, lưu đúng đợt', (tester) async {
      api.batchRows = [
        for (final no in [1, 2])
          DeliveryRow(
            orderId: 'o-200',
            code: 'DH-2026-0200',
            customerName: 'Vũ An',
            items: ['Món $no'],
            deliverOn: '2026-12-2$no',
            batchNo: no,
            batchCount: 3,
          ),
      ];
      await pump(tester, '/work/deliveries');
      expect(find.byKey(const ValueKey('dlv-o-200-1')), findsOneWidget);
      expect(
        find.textContaining('DH-2026-0200 · đợt 2/3', findRichText: true),
        findsOneWidget,
      );
      await pump(tester, '/work/deliveries/o-200?dot=2');
      expect(find.text('Món 2'), findsOneWidget);
      expect(find.text('Món 1'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('dlv-save')));
      await tester.pumpAndSettle();
      expect(api.savedOrder, 'o-200');
      expect(api.lastBody?['batch_no'], 2);
    });

    testWidgets('chuyến: chọn nhà xe mới bằng chữ gõ, gửi PUT đúng ô', (
      tester,
    ) async {
      await pump(tester, '/work/deliveries/o-139');
      await tester.tap(find.byKey(const ValueKey('dlv-f-carrier')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('carrier-search')),
        'Minh',
      );
      await tester.pumpAndSettle();
      expect(find.text('Nhà xe Minh Phát'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('carrier-use-typed')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('dlv-f-note')),
        'Tầng 4, không thang máy',
      );
      await tester.tap(find.byKey(const ValueKey('dlv-save')));
      await tester.pumpAndSettle();
      expect(api.savedOrder, 'o-139');
      expect(api.lastBody?['carrier'], 'Minh');
      expect(api.lastBody?['note'], 'Tầng 4, không thang máy');
      expect(api.lastBody?['date'], '2026-12-05');
    });

    testWidgets(
      'nhà xe thuê ngoài: bỏ dòng (không tay nắm), lưu cả danh sách',
      (tester) async {
        await pump(tester, '/work/deliveries/nha-xe');
        expect(find.byIcon(LucideIcons.gripVertical), findsNothing);
        await tester.tap(find.byKey(const ValueKey('carrier-remove-0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('carriers-save')));
        await tester.pumpAndSettle();
        expect(api.savedCarriers, ['Xe tải Minh Long', 'Vận tải Hoàng Hà']);
      },
    );
  });

  group('Việc lẻ', () {
    testWidgets('danh sách: ô số server, dòng có loại, cây, hạn quá đỏ', (
      tester,
    ) async {
      await pump(tester, '/work/loose');
      expect(find.text('Chi phí tháng này'), findsOneWidget);
      expect(find.text('4.350.000đ'), findsOneWidget);
      expect(find.text('Thay búa nốt La3'), findsOneWidget);
      expect(
        find.textContaining('Bảo hành · YAMAHA U1H 3301174'),
        findsOneWidget,
      );
      expect(find.text('Quá hạn, hạn 05/12'), findsOneWidget);
      // Lọc gọn (09/12/2026): loại việc nằm trong sheet Lọc, nút có chấm.
      expect(find.byKey(const ValueKey('omni-filter-dot')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('loose-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sửa chữa').last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(RegExp(r'^Xem \d+ việc$')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('omni-filter-dot')), findsOneWidget);
      expect(find.text('Thay búa nốt La3'), findsNothing);
      expect(find.text('Sửa pedal kêu'), findsOneWidget);
    });

    testWidgets('tạo việc: thiếu tên báo dưới ô; đủ thì POST đúng ô web', (
      tester,
    ) async {
      await pump(tester, '/work/loose/tao-viec');
      await tester.tap(find.byKey(const ValueKey('loose-new-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Cần nhập việc cần làm.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('loose-new-title')),
        'Thay búa nốt La3',
      );
      await tester.tap(find.byKey(const ValueKey('loose-new-kind-warranty')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('loose-new-submit')));
      await tester.pumpAndSettle();
      expect(api.looseBody?['title'], 'Thay búa nốt La3');
      expect(api.looseBody?['project_id'], 'p-loose');
      expect(api.looseBody?['loose_kind'], 'warranty');
      expect(api.looseBody?['status'], 'todo');
      expect(api.looseBody?['priority'], 'med');
    });
  });

  group('Idempotency-Key', () {
    test(
      'tạo phiếu, thu tiền, xoá, lưu chuyến gửi khoá; khoá mới mỗi lượt',
      () async {
        final seen = <String, String?>{};
        final dio = Dio(BaseOptions(baseUrl: 'http://x.local'))
          ..httpClientAdapter = _Capture(seen);
        final real = WorkServicesApi(ApiClient(dio));
        await real.createService({'customer_name': 'A'});
        await real.collect('s1', accountId: 'a', date: today);
        await real.deleteService('s1');
        await real.saveDelivery('o1', {'fare': 1});
        for (final k in [
          'POST /kho/services',
          'POST /kho/services/s1/collect',
          'DELETE /kho/services/s1',
          'PUT /kho/deliveries/o1',
        ]) {
          expect(seen[k], matches(RegExp(r'^[0-9a-f-]{36}$')), reason: k);
        }
        expect(seen.values.toSet(), hasLength(4));
        expect(idempotencyHeader, 'Idempotency-Key');
      },
    );
  });

  test('menu Công việc: Việc lẻ ở Tân trang, hai mục Dịch vụ cùng nhóm', () {
    expect(appItemSpecs['loose_tasks']?.routeName, PlanRoutes.loose);
    expect(appItemSpecs['work_services']?.routeName, PlanRoutes.services);
    expect(appItemSpecs['work_services']?.capabilities, ['kho.services']);
    expect(appItemSpecs['work_deliveries']?.capabilities, ['kho.deliveries']);
    expect(appItemSpecs['work_deliveries']?.label, 'Giao hàng và lắp đặt');
    ShellItem item(String key) => ShellItem(
      key: key,
      entry: ModuleNavEntry(
        moduleId: 't',
        label: key,
        icon: LucideIcons.circle,
        selectedIcon: LucideIcons.circle,
        routeName: appItemSpecs[key]!.routeName,
        area: NavArea.work,
      ),
    );
    final workRail = railEntriesOf(
      ShellApp(
        key: 'work',
        name: 'Công việc',
        icon: LucideIcons.circle,
        items: [item('ap_refurb'), item('ep_refurb'), item('loose_tasks')],
      ),
    );
    final stockRail = railEntriesOf(
      ShellApp(
        key: 'stock',
        name: 'Kho',
        icon: LucideIcons.circle,
        items: [item('work_services'), item('work_deliveries')],
      ),
    );
    expect(workRail.map((e) => e.label), ['Tân trang']);
    expect(workRail.first.items.map((i) => i.key), [
      'ap_refurb',
      'ep_refurb',
      'loose_tasks',
    ]);
    expect(stockRail.map((e) => e.label), ['Dịch vụ']);
    expect(stockRail.first.items.map((i) => i.key), [
      'work_services',
      'work_deliveries',
    ]);
    // Nhãn thanh tab vừa ô (≤ 9 ký tự).
    expect(tabLabels['plans.deliveries'], 'Giao lắp');
    expect(tabLabels['plans.services'], 'Dịch vụ');
  });
}

List<Task> _looseTasks() => [
  Task.fromJson({
    'id': 'l1',
    'title': 'Thay búa nốt La3',
    'status': 'doing',
    'loose_kind': 'warranty',
    'cost': 850000,
    'due_date': '2026-12-20',
    'unit': {
      'id': 'u1',
      'maker': 'YAMAHA',
      'model': 'U1H',
      'serial': '3301174',
    },
  }),
  Task.fromJson({
    'id': 'l2',
    'title': 'Đánh bóng nắp',
    'status': 'todo',
    'loose_kind': 'polish',
    'due_date': '2026-12-05',
  }),
  Task.fromJson({
    'id': 'l3',
    'title': 'Sửa pedal kêu',
    'status': 'doing',
    'loose_kind': 'repair',
    'cost': 1200000,
  }),
];

class _FakeApi extends WorkServicesApi {
  _FakeApi() : super(ApiClient(Dio()));

  ServiceCan can = const ServiceCan(write: true, manage: true, cost: true);
  final calls = <String>[];
  Map<String, Object?>? lastBody;
  Map<String, Object?>? looseBody;
  Object? updateError;
  Object? deleteError;
  Object? saveError;
  (String, String, String)? collected;
  String? savedOrder;
  List<String>? savedCarriers;

  final tickets = <ServiceTicket>[
    const ServiceTicket(
      id: 's44',
      code: 'PDV-0044',
      customerName: 'Nguyễn Hoàng Long',
      kind: ServiceKind.tuning,
      date: '2026-12-08',
      time: '09:00',
      status: ServiceStatus.scheduled,
      fee: 500000,
    ),
    const ServiceTicket(
      id: 's42',
      code: 'PDV-0042',
      customerName: 'Lê Thu Hà',
      kind: ServiceKind.maintenance,
      instrument: 'YAMAHA C3',
      date: '2026-12-07',
      time: '09:00',
      status: ServiceStatus.done,
      fee: 850000,
      materialCost: 120000,
    ),
  ];

  @override
  Future<ServicePage> services({
    required ServiceTab tab,
    String q = '',
    int page = 1,
  }) async => ServicePage(
    rows: [
      for (final t in tickets)
        if (tab == ServiceTab.all ||
            (tab == ServiceTab.open && t.status.open) ||
            (tab == ServiceTab.done && t.status == ServiceStatus.done))
          t,
    ],
    stats: const ServiceStats(
      open: 1,
      doneMonth: 11,
      revenueMonth: 9350000,
      unpaid: 1,
      unpaidAmount: 850000,
      done: 1,
      all: 2,
    ),
    people: const [ServicePerson(userId: 'u1', name: 'Tuấn')],
    can: can,
  );

  @override
  Future<ServiceTicket> service(String id) async =>
      tickets.firstWhere((t) => t.id == id);

  @override
  Future<ServiceTicket> createService(Map<String, Object?> body) async {
    calls.add('create');
    lastBody = body;
    return const ServiceTicket(id: 'new', code: 'PDV-0050');
  }

  @override
  Future<ServiceTicket> updateService(
    String id,
    Map<String, Object?> body,
  ) async {
    calls.add('update');
    lastBody = body;
    if (updateError != null) throw updateError!;
    return tickets.firstWhere((t) => t.id == id);
  }

  @override
  Future<void> deleteService(String id) async {
    calls.add('delete');
    if (deleteError != null) throw deleteError!;
  }

  @override
  Future<ServiceTicket> collect(
    String id, {
    required String accountId,
    required String date,
  }) async {
    calls.add('collect');
    collected = (id, accountId, date);
    return tickets.firstWhere((t) => t.id == id);
  }

  @override
  Future<List<WorkMoneyAccount>> moneyAccounts() async => const [
    WorkMoneyAccount(id: 'ma-vcb', name: 'Vietcombank'),
    WorkMoneyAccount(id: 'ma-cash', name: 'Tiền mặt cửa hàng'),
  ];

  /// Dòng của đơn chia đợt, thêm vào đầu tab Chờ giao.
  List<DeliveryRow> batchRows = const [];

  @override
  Future<DeliveryPage> deliveries({
    required DeliveryTab tab,
    int page = 1,
  }) async => DeliveryPage(
    rows: tab == DeliveryTab.done
        ? const []
        : [
            ...batchRows,
            const DeliveryRow(
              orderId: 'o-156',
              code: 'DH-2026-0156',
              customerName: 'Lê Thu Hà',
              items: ['ROLAND HP704', 'KAWAI CA48A'],
              date: '2026-12-08',
              time: '14:00',
              carrier: 'Nhà xe Minh Phát',
              fare: 1200000,
              status: DeliveryStatus.scheduled,
              expenseRecorded: true,
            ),
            const DeliveryRow(
              orderId: 'o-139',
              code: 'DH-2026-0139',
              customerName: 'Phạm Minh Đức',
              items: ['KAWAI KU-2'],
              deliverOn: '2026-12-05',
              overdue: true,
            ),
          ],
    stats: const DeliveryStats(
      pending: 2,
      unscheduled: 1,
      today: 1,
      fareMonth: 6800000,
    ),
    carriers: const [
      'Nhà xe Minh Phát',
      'Xe tải Minh Long',
      'Vận tải Hoàng Hà',
    ],
    can: const DeliveryCan(write: true, manage: true),
  );

  @override
  Future<void> saveDelivery(String orderId, Map<String, Object?> body) async {
    calls.add('saveDelivery');
    savedOrder = orderId;
    lastBody = body;
    if (saveError != null) throw saveError!;
  }

  @override
  Future<List<String>> saveCarriers(List<String> carriers) async {
    savedCarriers = carriers;
    return carriers;
  }

  @override
  Future<String> loosePlanId() async => 'p-loose';

  @override
  Future<String> createLooseTask(Map<String, Object?> body) async {
    looseBody = body;
    return 't-new';
  }
}

/// Ghi lại `Idempotency-Key` của từng lượt gửi; trả `{data:{}}`.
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
        'data': {'id': 's1', 'code': 'PDV-1'},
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
