import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/customers/application/customers_providers.dart';
import 'package:omni_app/modules/customers/data/customers_api.dart';
import 'package:omni_app/modules/customers/domain/customer.dart';
import 'package:omni_app/security/permissions/resource_access.dart';
import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/data/ap_refurb_api.dart';
import 'package:omni_app/modules/plans/domain/ap_refurb.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/plans/presentation/acoustic_page.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/data/tasks_api.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// Màn Đàn cơ theo tiến độ (artifact AuGua6MUetXQumFHGXDf8Z): chip chặng có
/// số, trang mở ở Đang làm, lọc riêng mỗi chặng, Xác nhận chỉ cho quản lý,
/// tấm chi tiết tick việc con, tạo việc vào Chưa làm, xem cây cũ hơn 30 ngày.
Finder chip(ApStage s) => find.widgetWithText(OmniPill, s.label);

void main() {
  late _FakeApi api;
  late _FakeTasks tasks;

  Map<String, dynamic> row(
    String id,
    String title, {
    required String stage,
    required int done,
    int total = 10,
    String? customer,
    String? order,
    String? due,
  }) => {
    'id': id,
    'title': title,
    'status': stage == 'confirmed' ? 'done' : 'todo',
    'due_date': ?due,
    'checklist': [
      for (var i = 0; i < total; i++)
        {'id': '$id-s$i', 'title': 'Bước ${i + 1}', 'done': i < done},
    ],
    'ap': {
      'stage': stage,
      'done': done,
      'total': total,
      'customer': customer,
      'customer_source': customer == null
          ? null
          : order != null
          ? 'order'
          : 'customer',
      'customer_id': customer == null || order != null ? null : 'k-$id',
      'order': order == null ? null : {'code': order},
    },
  };

  ApBoard seed() => ApBoard.fromJson({
    'data': [
      row('a', 'YAMAHA YUS 3362878', stage: 'todo', done: 0),
      row(
        'b',
        'KAWAI BL51 K101294',
        stage: 'doing',
        done: 7,
        customer: 'Nguyễn Nam',
        due: '2026-01-02',
      ),
      row('c', 'YAMAHA U3H 1820311', stage: 'doing', done: 3),
      row(
        'd',
        'KAWAI KS2F 732104',
        stage: 'done',
        done: 10,
        customer: 'Emoji Music',
        order: 'DH-2026-0139',
      ),
      row('e', 'YAMAHA U3M 4211063', stage: 'confirmed', done: 10),
    ],
    'meta': {
      'project_id': 'p1',
      'counts': {
        'todo': 1,
        'doing': 2,
        'near': 0,
        'done': 1,
        'confirmed': 1,
        'confirmed_older': 1,
      },
      'recent_days': 30,
    },
  });

  Future<void> pump(WidgetTester tester, {bool manager = true}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api = _FakeApi(seed());
    tasks = _FakeTasks();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const ApBoardPage(planId: 'p1', title: 'Đàn cơ'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apRefurbApiProvider.overrideWithValue(api),
          customersApiProvider.overrideWithValue(_FakeCustomers()),
          customerAccessProvider.overrideWithValue(
            const ResourceAccess(canCreate: true),
          ),
          tasksApiProvider.overrideWithValue(tasks),
          planProvider.overrideWith(
            (ref, id) async => const Plan(id: 'p1', name: 'Đàn cơ'),
          ),
          planRealtimeSignalProvider.overrideWith(_Silent.new),
          taskAccessProvider.overrideWithValue(
            TaskAccess.of(
              AccessPolicy({
                'tasks.read',
                'tasks.write',
                if (manager) TaskPermissions.manageAllProjects,
              }),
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

  Future<void> goStage(WidgetTester tester, ApStage s) async {
    await tester.ensureVisible(chip(s));
    await tester.tap(chip(s));
    await tester.pumpAndSettle();
  }

  testWidgets('mở ở Đang làm: dòng gọn có khách, Chưa có khách, Trễ', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(const Key('ap-row-b')), findsOneWidget);
    expect(find.byKey(const Key('ap-row-c')), findsOneWidget);
    expect(find.text('Nguyễn Nam', findRichText: true), findsNothing);
    final b = find.byKey(const Key('ap-row-b'));
    expect(
      find.descendant(
        of: b,
        matching: find.textContaining('Trễ', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('ap-row-c')),
        matching: find.text('Chưa có khách', findRichText: true),
      ),
      findsOneWidget,
    );
    // Số trên chip theo API.
    expect(
      find.descendant(of: chip(ApStage.doing), matching: find.text('2')),
      findsOneWidget,
    );
  });

  testWidgets('lọc riêng mỗi chặng, không dấu', (tester) async {
    await pump(tester);
    await tester.enterText(find.byKey(const Key('ap-filter-doing')), 'nguyen');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ap-row-b')), findsOneWidget);
    expect(find.byKey(const Key('ap-row-c')), findsNothing);
    await tester.enterText(find.byKey(const Key('ap-filter-doing')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ap-empty-doing')), findsOneWidget);
  });

  testWidgets('quản lý Xác nhận cây Đã hoàn thiện', (tester) async {
    await pump(tester);
    await goStage(tester, ApStage.done);
    await tester.tap(find.byKey(const Key('ap-confirm-d')));
    await tester.pumpAndSettle();
    expect(api.confirmed, [
      ['d'],
    ]);
    expect(find.text('Đã xác nhận 1 cây'), findsOneWidget);
  });

  testWidgets('thợ (không quản lý) không thấy Xác nhận', (tester) async {
    await pump(tester, manager: false);
    await goStage(tester, ApStage.done);
    expect(find.byKey(const Key('ap-row-d')), findsOneWidget);
    expect(find.byKey(const Key('ap-confirm-d')), findsNothing);
  });

  testWidgets('tấm chi tiết: tick việc con, cây nhảy chặng', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('ap-row-b')));
    await tester.pumpAndSettle();
    expect(find.text('Đang làm · 7/10'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ap-step-b-s7')));
    await tester.pumpAndSettle();
    expect(tasks.ticks, [('b', 'b-s7', true)]);
    expect(find.text('Sắp hoàn thiện · 8/10'), findsOneWidget);
    expect(find.text('Đã chuyển sang Sắp hoàn thiện'), findsOneWidget);
  });

  testWidgets('đã xác nhận: việc con khoá, có Mở lại', (tester) async {
    await pump(tester);
    await goStage(tester, ApStage.confirmed);
    await tester.tap(find.byKey(const Key('ap-row-e')));
    await tester.pumpAndSettle();
    expect(find.text('Việc con bị khoá. Bấm Mở lại để sửa.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ap-step-e-s0')));
    await tester.pumpAndSettle();
    expect(tasks.ticks, isEmpty);
    await tester.tap(find.byKey(const Key('ap-sheet-reopen')));
    await tester.pumpAndSettle();
    expect(api.reopened, ['e']);
  });

  testWidgets('tạo việc: tên trống báo lỗi; tạo xong về Chưa làm', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('ap-create')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ap-create-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Nhập tên đàn.'), findsOneWidget);
    expect(api.created, isEmpty);
    await tester.enterText(
      find.byKey(const Key('ap-create-title')),
      'YAMAHA U3E 2290113',
    );
    expect(find.text('Không bắt buộc'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ap-create-customer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('customer-picker-k1')));
    await tester.pumpAndSettle();
    expect(find.text('Phạm Thu Hà'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ap-create-submit')));
    await tester.pumpAndSettle();
    expect(api.created, [('YAMAHA U3E 2290113', 'k1')]);
    expect(find.text('Đã tạo · nằm ở Chưa làm'), findsOneWidget);
    expect(find.byKey(const Key('ap-row-a')), findsOneWidget);
  });

  testWidgets('tấm chi tiết: chọn khách từ danh sách, bỏ chọn được', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('ap-row-b')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ap-sheet-customer')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customer-picker-create')), findsOneWidget);
    await tester.tap(find.byKey(const Key('customer-picker-k1')));
    await tester.pumpAndSettle();
    expect(api.customerSets, [('b', 'k1')]);
    expect(find.text('Đã lưu khách'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ap-sheet-customer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('customer-picker-clear')));
    await tester.pumpAndSettle();
    expect(api.customerSets.last, ('b', null));
  });

  testWidgets('cây thuộc đơn: khách theo đơn, khoá, không mở ô chọn', (
    tester,
  ) async {
    await pump(tester);
    await goStage(tester, ApStage.done);
    await tester.tap(find.byKey(const Key('ap-row-d')));
    await tester.pumpAndSettle();
    expect(
      find.text('Theo đơn DH-2026-0139 · đổi khách ở đơn'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('ap-sheet-customer')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customer-picker-create')), findsNothing);
    expect(api.customerSets, isEmpty);
  });

  testWidgets('Đã xác nhận: Xem cũ hơn 30 ngày tải trang cây cũ', (
    tester,
  ) async {
    await pump(tester);
    await goStage(tester, ApStage.confirmed);
    await tester.tap(find.byKey(const Key('ap-older')));
    await tester.pumpAndSettle();
    expect(api.olderPages, [1]);
    expect(find.byKey(const Key('ap-older-old1')), findsOneWidget);
    expect(find.text('Đã hết cây cũ'), findsOneWidget);
  });
}

class _FakeCustomers implements CustomersApi {
  @override
  Future<Paged<Customer>> list({
    Map<String, dynamic> query = const {},
    int page = 1,
    int perPage = 20,
  }) async => Paged(
    items: [
      Customer.fromJson({'id': 'k1', 'display_name': 'Phạm Thu Hà'}),
      Customer.fromJson({'id': 'k2', 'display_name': 'Nguyễn Nam'}),
    ],
    pagination: const ApiPagination.empty(),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Silent extends PlanRealtimeSignal {
  @override
  int build() => 0;
}

class _FakeApi implements ApRefurbApi {
  _FakeApi(this.data);

  final ApBoard data;
  final confirmed = <List<String>>[];
  final reopened = <String>[];
  final created = <(String, String?)>[];
  final customerSets = <(String, String?)>[];
  final olderPages = <int>[];

  @override
  Future<ApBoard> board() async => data;

  @override
  Future<ApConfirmResult> confirm(List<String> taskIds) async {
    confirmed.add(taskIds);
    return (
      confirmed: taskIds.length,
      skippedReasons: const <String>[],
      kpiCounted: true,
      kpiReason: null,
    );
  }

  @override
  Future<void> reopen(String taskId, {String reason = ''}) async =>
      reopened.add(taskId);

  @override
  Future<void> setCustomer(String taskId, String? customerId) async =>
      customerSets.add((taskId, customerId));

  @override
  Future<String> create({
    required String title,
    String? customerId,
    List<String> assigneeIds = const [],
  }) async {
    created.add((title, customerId));
    return 'new';
  }

  @override
  Future<({List<ApRow> rows, int total})> older({int page = 1}) async {
    olderPages.add(page);
    return (
      rows: [
        ApRow.fromJson({
          'id': 'old1',
          'title': 'YAMAHA U1E 1013576',
          'status': 'done',
          'ap': {'stage': 'confirmed', 'done': 10, 'total': 10},
        }),
      ],
      total: 1,
    );
  }
}

class _FakeTasks implements TasksApi {
  final ticks = <(String, String, bool)>[];

  @override
  Future<Task> setSubtaskDone(
    String taskId,
    String subtaskId, {
    required bool done,
    String? clientRequestId,
  }) async {
    ticks.add((taskId, subtaskId, done));
    // Việc b: 7/10 → tick bước 8.
    return Task(
      id: taskId,
      title: 'x',
      subtasks: [
        for (var i = 0; i < 10; i++)
          Subtask(
            id: '$taskId-s$i',
            title: 'Bước ${i + 1}',
            done: i < 7 || '$taskId-s$i' == subtaskId && done,
          ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
