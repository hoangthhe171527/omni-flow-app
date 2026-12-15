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
import 'package:omni_app/modules/kpi/kpi.dart';
import 'package:omni_app/security/permissions/resource_access.dart';
import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/data/ap_refurb_api.dart';
import 'package:omni_app/modules/plans/data/plans_api.dart';
import 'package:omni_app/modules/plans/domain/ap_refurb.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/plans/presentation/acoustic_page.dart';
import 'package:omni_app/modules/plans/presentation/widgets/ap_board_sheets.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/data/tasks_api.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// Màn Đàn cơ (artifact b4642aac, duyệt 14/12; thanh KPI thay ô tìm 15/12):
/// chip giai đoạn có số khớp, trang mở ở giai đoạn 2, lọc theo KHÁCH (không
/// theo thợ),
/// chip 0 cây mờ, Xác nhận chỉ cho quản lý, tấm chi tiết tick việc con, tạo
/// việc vào giai đoạn đầu, xem cây cũ hơn 30 ngày, Cài đặt bảng lưu một lượt.
///
/// Hàng viên trượt vẽ hai lớp (nền giữ chỗ + chữ); lớp chữ dựng sau → `.last`.
Finder chip(String label) => find.widgetWithText(OmniPill, label).last;

const _sections = [
  PlanSection(
    id: 's1',
    name: 'Chưa làm',
    progressBy: SectionProgressBy.count,
    progressMin: 0,
    progressMax: 0,
  ),
  PlanSection(
    id: 's2',
    name: 'Đang làm',
    progressBy: SectionProgressBy.count,
    progressMin: 1,
    progressMax: 9,
    extra: {'ap_role': 'doing'},
  ),
  PlanSection(id: 's3', name: 'Xong', progressBy: SectionProgressBy.all),
  PlanSection(id: 's4', name: 'Đã duyệt', approval: true, visibleDays: 30),
];

void main() {
  late _FakeApi api;
  late _FakeTasks tasks;
  late _FakePlans plans;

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
    'assignee_names': ['Trần Văn Tâm'],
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

  ApBoard seed({bool points = false}) => ApBoard.fromJson({
    'data': [
      if (points)
        {
          ...row('a', 'YAMAHA YUS 3362878', stage: 'todo', done: 0),
          'ap': {
            'stage': 'todo',
            'done': 0,
            'total': 10,
            'points': {
              'value': 30,
              'source': 'kind',
              'kind': 'Grand',
              'kind_points': 30,
            },
          },
        }
      else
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
      if (points) ...{
        'points_rule': {
          'kinds': [
            {'name': 'Upright', 'points': 20},
            {'name': 'Grand', 'points': 30},
          ],
          'default_points': 5,
        },
        'can_edit_points': true,
      },
    },
  });

  Future<void> pump(
    WidgetTester tester, {
    bool manager = true,
    Plan plan = const Plan(id: 'p1', name: 'Đàn cơ'),
    List<Override> extra = const [],
    bool points = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api = _FakeApi(seed(points: points));
    tasks = _FakeTasks();
    plans = _FakePlans();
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
          plansApiProvider.overrideWithValue(plans),
          planProvider.overrideWith((ref, id) async => plan),
          planRealtimeSignalProvider.overrideWith(_Silent.new),
          ...extra,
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
    await tester.ensureVisible(chip(s.label));
    await tester.tap(chip(s.label));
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
    // Số trên chip = cây đang có ở giai đoạn đó.
    expect(
      find.descendant(of: chip('Đang làm'), matching: find.text('2')),
      findsOneWidget,
    );
  });

  testWidgets('một hàng mảnh: nút icon lọc khách + vạch "x/y cây"; không '
      'thẻ KPI, không bánh răng', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('ap-search')), findsNothing);
    expect(find.byKey(const Key('ap-filter')), findsOneWidget);
    expect(find.bySemanticsLabel('Lọc theo khách'), findsOneWidget);
    expect(find.byKey(const Key('ap-filter-dot')), findsNothing);
    // x = cây xong hết việc con (d) + đã xác nhận (e), y = cây trên bảng.
    expect(find.text('2/5 cây'), findsOneWidget);
    expect(find.byKey(const Key('ap-progress')), findsOneWidget);
    expect(find.byKey(const Key('board-kpi-bar')), findsNothing);
    expect(find.byKey(const Key('ap-settings')), findsNothing);
  });

  testWidgets('KPI bật: bảng vẫn không có thẻ KPI (xem ở Cài đặt)', (
    tester,
  ) async {
    const kpi = BoardKpi(
      period: '2026-12',
      planId: 'kp1',
      version: 2,
      unit: BoardUnit.points,
      achieved: 34,
      target: 60,
    );
    await pump(
      tester,
      extra: [
        boardKpiOnProvider.overrideWithValue(true),
        boardKpiProvider.overrideWith((ref, k) async => kpi),
      ],
    );
    expect(find.byKey(const Key('board-kpi-bar')), findsNothing);
    expect(find.text('/ 60 điểm'), findsNothing);
  });

  testWidgets('đầu danh sách "1–9 việc xong", điểm trên mỗi dòng cây', (
    tester,
  ) async {
    await pump(
      tester,
      plan: const Plan(
        id: 'p1',
        name: 'Đàn cơ',
        sections: _sections,
        boardMode: BoardMode.progress,
        defaultPoints: 10,
      ),
    );
    expect(find.byKey(const Key('ap-rule-s2')), findsOneWidget);
    expect(find.text('1–9 việc xong'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('ap-row-b')),
        matching: find.text('10 điểm'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Lọc: Huỷ đóng sheet, lọc cũ giữ nguyên', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('ap-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ap-cust-Emoji Music')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Huỷ'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ap-filter-apply')), findsNothing);
    expect(find.byKey(const Key('ap-tag-customer')), findsNothing);
    expect(find.byKey(const Key('ap-row-c')), findsOneWidget);
  });

  testWidgets('lọc không khớp ở trang đang xem: báo trống + Bỏ lọc', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('ap-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ap-cust-Emoji Music')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ap-filter-apply')));
    await tester.pumpAndSettle();
    await goStage(tester, ApStage.todo);
    expect(find.byKey(const Key('ap-empty-stage:todo')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ap-empty-clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ap-row-a')), findsOneWidget);
    expect(find.byKey(const Key('ap-tag-customer')), findsNothing);
  });

  testWidgets('lọc theo khách trong sheet Lọc; nhãn lọc dưới thanh KPI', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('ap-filter')));
    await tester.pumpAndSettle();
    // Danh sách khách lấy từ cây trên bảng, không có thợ.
    expect(find.byKey(const Key('ap-cust-Nguyễn Nam')), findsOneWidget);
    expect(find.byKey(const Key('ap-cust-Emoji Music')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ap-cust-Emoji Music')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ap-filter-apply')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ap-tag-customer')), findsOneWidget);
    expect(find.byKey(const Key('ap-filter-dot')), findsOneWidget);
    expect(find.byKey(const Key('ap-row-d')), findsOneWidget);
    expect(find.byKey(const Key('ap-page-stage:done')), findsOneWidget);
  });

  testWidgets('lọc Chưa có khách', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('ap-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('ap-cust-${ApFilter.noCustomer}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ap-filter-apply')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ap-row-c')), findsOneWidget);
    expect(find.byKey(const Key('ap-row-b')), findsNothing);
  });

  testWidgets('Cài đặt bảng: đổi tên giai đoạn + kiểu bảng, lưu một lượt '
      'giữ khoá server', (tester) async {
    await pump(
      tester,
      plan: const Plan(
        id: 'p1',
        name: 'Đàn cơ',
        sections: _sections,
        boardMode: BoardMode.progress,
      ),
    );
    // Mở từ Công việc › Cài đặt (Đợt C) — cùng sheet, bảng không còn nút.
    final saved = showApBoardSettings(
      tester.element(find.byKey(const Key('ap-pages'))),
      plan: const Plan(
        id: 'p1',
        name: 'Đàn cơ',
        sections: _sections,
        boardMode: BoardMode.progress,
      ),
      stageCounts: const {},
    );
    await tester.pumpAndSettle();
    expect(find.text('Cài đặt bảng'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ap-stage-s2')));
    await tester.pumpAndSettle();
    // Sửa giai đoạn là mặt đẩy trong CÙNG sheet (một sheet mỗi lúc).
    expect(find.text('Cài đặt bảng'), findsNothing);
    expect(find.byKey(const Key('ap-stage-back')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ap-stage-name')), 'Đang sửa');
    await tester.tap(find.byKey(const Key('ap-stage-done')));
    await tester.pumpAndSettle();
    expect(find.text('Cài đặt bảng'), findsOneWidget);
    await tester.tap(find.text('Tự do'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ap-settings-save')));
    await tester.pumpAndSettle();
    expect(plans.boards, hasLength(1));
    final (mode, sections) = plans.boards.single;
    expect(mode, BoardMode.free);
    expect(sections.map((s) => s.id), ['s1', 's2', 's3', 's4']);
    expect(sections[1].name, 'Đang sửa');
    expect(sections[1].toJson(1), {
      'ap_role': 'doing',
      'id': 's2',
      'name': 'Đang sửa',
      'order': 1,
      'progress_by': 'count',
      'progress_min': 1,
      'progress_max': 9,
    });
    expect(await saved, isTrue);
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

  testWidgets('tạo việc: tên trống báo lỗi; tạo xong về giai đoạn đầu', (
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
    // Đội chưa tính KPI theo điểm: không ô Điểm, không gửi `points`.
    expect(api.createdPoints, [null]);
    expect(find.text('Đã tạo · nằm ở giai đoạn đầu'), findsOneWidget);
    expect(find.byKey(const Key('ap-row-a')), findsOneWidget);
  });

  // Artifact Dt3vr79U9HmHjf2wyY7GZf (duyệt 15/12/2026): bỏ chọn Thợ; điểm
  // điền sẵn theo loại đàn, 0 điểm báo đỏ, chỉ người quản lý KPI thấy.
  testWidgets('tạo việc: điểm điền sẵn theo loại, 0 điểm chặn gửi', (
    tester,
  ) async {
    await pump(tester, points: true);
    await tester.tap(find.byKey(const Key('ap-create')));
    await tester.pumpAndSettle();
    expect(find.text('Thợ'), findsNothing);
    expect(find.text('Loại khác'), findsOneWidget);
    OmniStepper stepper() => tester.widget<OmniStepper>(
      find.byKey(const Key('ap-create-points-stepper')),
    );
    expect(stepper().value, 5);
    await tester.tap(find.byKey(const Key('ap-create-kind-Grand')));
    await tester.pumpAndSettle();
    expect(stepper().value, 30);
    await tester.enterText(
      find.byKey(const Key('ap-create-title')),
      'KAWAI GL10 2440012',
    );
    stepper().onChanged!(0);
    await tester.pumpAndSettle();
    expect(find.text('Cây 0 điểm không được tính KPI.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ap-create-submit')));
    await tester.pumpAndSettle();
    expect(api.created, isEmpty);
    stepper().onChanged!(32);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ap-create-submit')));
    await tester.pumpAndSettle();
    expect(api.created, [('KAWAI GL10 2440012', null)]);
    expect(api.createdPoints, [32]);
    // Thẻ cây ghi điểm KPI đội đang tính (`ap.points.value`).
    expect(
      tester.widget<Text>(find.byKey(const Key('ap-points-a'))).data,
      '30 điểm',
    );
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

class _FakePlans implements PlansApi {
  final boards = <(BoardMode, List<PlanSection>)>[];

  @override
  Future<Plan> updateBoard(
    String planId, {
    required BoardMode boardMode,
    required List<PlanSection> sections,
    BoardCover? cover,
  }) async {
    boards.add((boardMode, sections));
    return Plan(id: planId, name: 'Đàn cơ', sections: sections);
  }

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
  final createdPoints = <int?>[];
  final customerSets = <(String, String?)>[];
  final olderPages = <int>[];

  @override
  Future<ApBoard> board() async => data;

  @override
  Future<ApConfirmResult> confirm(List<String> taskIds) async {
    confirmed.add(taskIds);
    return (confirmed: taskIds.length, skippedReasons: const <String>[]);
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
    int? points,
  }) async {
    created.add((title, customerId));
    createdPoints.add(points);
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
