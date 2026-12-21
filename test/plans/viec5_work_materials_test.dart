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
import 'package:omni_app/modules/plans/application/work_services_providers.dart';
import 'package:omni_app/modules/plans/data/work_materials_api.dart';
import 'package:omni_app/modules/plans/domain/work_materials.dart';
import 'package:omni_app/modules/plans/domain/work_services.dart';
import 'package:omni_app/modules/plans/presentation/work_material_move_page.dart';
import 'package:omni_app/modules/plans/presentation/work_materials_page.dart';
import 'package:omni_app/modules/plans/routes.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/domain/task_unit_option.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// VIEC-5 — Vật tư xưởng: danh sách (tồn đỏ khi sắp hết, tiền chỉ với
/// `kho.cost`), Gần đây, Ghi vật tư Nhập / Xuất (lỗi tại máy như web, 422
/// dưới ô, khoá sổ), Sửa vật tư + Nhập thêm, Idempotency-Key, mục menu.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  const today = '2026-12-08';
  const all = {'kho.read', 'kho.write', 'kho.cost', 'work.services'};
  late _FakeApi api;

  Future<void> pump(
    WidgetTester tester,
    String start, {
    String? locked,
    Set<String> perms = all,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(
          path: '/work/materials',
          builder: (_, _) => const WorkMaterialsPage(),
          routes: [
            GoRoute(
              path: PlanRoutes.materialInPath,
              builder: (_, s) => WorkMaterialMovePage(
                isIn: true,
                materialId: s.uri.queryParameters['id'],
              ),
            ),
            GoRoute(
              path: PlanRoutes.materialOutPath,
              builder: (_, s) => WorkMaterialMovePage(
                isIn: false,
                materialId: s.uri.queryParameters['id'],
              ),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workMaterialsApiProvider.overrideWithValue(api),
          workTodayProvider.overrideWithValue(today),
          workLockedThroughProvider.overrideWith((ref) async => locked),
          workMoneyAccountsProvider.overrideWith(
            (ref) async => const [
              WorkMoneyAccount(id: 'ma-vcb', name: 'Vietcombank'),
              WorkMoneyAccount(id: 'ma-cash', name: 'Tiền mặt cửa hàng'),
            ],
          ),
          taskUnitSearchProvider.overrideWith(
            (ref, q) async => const [
              TaskUnitOption(
                id: 'ku-2',
                maker: 'YAMAHA',
                model: 'U3H',
                serial: '2076942',
              ),
            ],
          ),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              user: const SessionUser(
                id: 'u-me',
                fullName: 'Tôi',
                email: 'a@b',
              ),
              policy: AccessPolicy(perms),
              apiCapabilities: const {'kho.materials'},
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

  Finder form() => find
      .descendant(
        of: find.byKey(const ValueKey('mat-form')),
        matching: find.byType(Scrollable),
      )
      .first;

  setUp(() => api = _FakeApi());

  group('tính toán', () {
    test('đọc API, lọc bỏ dấu + Sắp hết, sắp xếp ổn định', () {
      final d = WorkMaterialsData.fromJson(_page());
      expect(d.stats.value, 3940000);
      expect(d.inStock.map((m) => m.id), ['mt-1', 'mt-2', 'mt-3']);
      expect(d.materials.first.detail, 'Tối thiểu 10 · 85.000đ / cuộn');
      expect(filterMaterials(d.materials, q: 'ni bua').map((m) => m.id), [
        'mt-2',
      ]);
      expect(filterMaterials(d.materials, lowOnly: true).map((m) => m.id), [
        'mt-1',
        'mt-4',
      ]);
      expect(
        filterMaterials(
          d.materials,
          sort: MaterialSort.qtyDesc,
        ).map((m) => m.id),
        ['mt-3', 'mt-2', 'mt-1', 'mt-4'],
      );
      // Không kho.cost: API không gửi tiền → dòng phụ không có giá.
      final noCost = WorkMaterial.fromJson(const {
        'id': 'x',
        'name': 'Keo',
        'unit': 'chai',
        'qty': 1,
        'min': 0,
      });
      expect(noCost.detail, 'Tối thiểu —');
      expect(noCost.low, isFalse);
    });

    test('lượt gần đây: nơi dùng như web, nhóm theo ngày', () {
      final d = WorkMaterialsData.fromJson(_page());
      expect(d.moves.map((m) => m.subtitle), [
        'Nhập · Nhạc cụ Tiến Đạt · Tuấn',
        'Xuất · YAMAHA U3H · 2076942 · Tuấn',
        'Xuất · PDV-0042 · Lê Thu Hà · Tuấn',
        'Xuất · Việc khác của xưởng · Tuấn',
      ]);
      expect(d.moves.first.title, 'Nỉ búa Đức × 6');
      final g = groupMaterialMoves(d.moves, today);
      expect(g.map((x) => x.title), ['Hôm nay · 08/12', 'Thứ Bảy · 05/12']);
      expect(g.first.moves, hasLength(2));
    });

    test('thân gửi và lỗi tại máy đúng tập ô web / API', () {
      expect(
        materialInBody(
          name: ' Búa Abel ',
          unit: '',
          min: 2,
          qty: 4,
          date: today,
          money: false,
        ),
        {
          'name': 'Búa Abel',
          'unit': 'cái',
          'min': 2,
          'qty': 4,
          'date': today,
          'place': null,
          'note': null,
        },
      );
      final withMoney = materialInBody(
        materialId: 'mt-1',
        qty: 1,
        date: today,
        money: true,
        price: 85000,
        accountId: 'ma-cash',
      );
      expect(withMoney['material_id'], 'mt-1');
      expect(withMoney.containsKey('name'), isFalse);
      expect((withMoney['price'], withMoney['account_id']), (85000, 'ma-cash'));
      final m = WorkMaterialsData.fromJson(_page()).materials.first;
      expect(materialOutErrors(material: m, qty: 9, use: MaterialUse.unit), {
        'qty': 'Dây đàn số 14 chỉ còn 4 cuộn.',
        'unit_id': 'Chọn cây đàn trong kho.',
      });
      expect(materialOutValue(m, 2), 170000);
      expect(
        materialOutBody(
          materialId: 'mt-1',
          qty: 2,
          date: today,
          use: MaterialUse.service,
          unitId: 'ku-2',
          serviceId: 'svc-1',
        ),
        {
          'material_id': 'mt-1',
          'qty': 2,
          'date': today,
          'use': 'service',
          'unit_id': null,
          'service_id': 'svc-1',
          'warranty_claim_id': null,
          'note': null,
        },
      );
    });
  });

  group('Vật tư xưởng (viec-vattu, viec-vattu-gan-day)', () {
    testWidgets('danh sách: hai ô tiền, tồn đủ số, Sắp hết, khay hai nút', (
      tester,
    ) async {
      await pump(tester, '/work/materials');
      expect(find.text('Vật tư xưởng'), findsOneWidget);
      expect(find.text('Giá trị tồn'), findsOneWidget);
      expect(find.text('3.940.000đ'), findsOneWidget);
      expect(find.text('Đã dùng tháng này'), findsOneWidget);
      expect(find.text('4 cuộn'), findsOneWidget);
      expect(find.text('340.000đ'), findsOneWidget);
      expect(find.text('Tối thiểu 10 · 85.000đ / cuộn'), findsOneWidget);
      expect(find.byKey(const ValueKey('mat-in')), findsOneWidget);
      expect(find.byKey(const ValueKey('mat-out')), findsOneWidget);
      await tester.tap(find.text('Sắp hết'));
      await tester.pumpAndSettle();
      expect(find.text('Nỉ búa Đức'), findsNothing);
      expect(find.text('Dây đàn số 14'), findsOneWidget);
      expect(find.text('Búa đàn Abel'), findsOneWidget);
    });

    testWidgets('Gần đây: nhập xanh, xuất ghi rõ cây / phiếu / việc khác', (
      tester,
    ) async {
      await pump(tester, '/work/materials');
      await tester.tap(find.text('Gần đây'));
      await tester.pumpAndSettle();
      expect(find.text('HÔM NAY · 08/12'), findsOneWidget);
      expect(find.text('Nỉ búa Đức × 6'), findsOneWidget);
      expect(find.text('1.260.000đ'), findsOneWidget);
      expect(find.text('Xuất · PDV-0042 · Lê Thu Hà · Tuấn'), findsOneWidget);
      expect(find.byIcon(LucideIcons.arrowDownToLine), findsOneWidget);
      expect(find.byIcon(LucideIcons.arrowUpFromLine), findsNWidgets(3));
    });

    testWidgets('không kho.cost: không ô tiền; không kho.write: không khay', (
      tester,
    ) async {
      api.money = false;
      await pump(tester, '/work/materials', perms: const {'kho.read'});
      expect(find.text('Giá trị tồn'), findsNothing);
      expect(find.text('340.000đ'), findsNothing);
      expect(find.text('Tối thiểu 10'), findsOneWidget);
      expect(find.byKey(const ValueKey('mat-dock')), findsNothing);
      // Chạm dòng không mở Sửa vật tư.
      await tester.tap(find.text('Dây đàn số 14'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mat-edit-sheet')), findsNothing);
    });

    testWidgets('không kho.read: báo chưa có quyền, không gọi API', (
      tester,
    ) async {
      await pump(tester, '/work/materials', perms: const {'tasks.read'});
      expect(find.byKey(const ValueKey('mat-denied')), findsOneWidget);
      expect(api.listed, 0);
    });
  });

  group('Ghi vật tư (viec-vattu-nhap, viec-vattu-ghi)', () {
    testWidgets('nhập vật tư mới: thiếu tên báo dưới ô; đủ thì gửi đúng ô', (
      tester,
    ) async {
      await pump(tester, '/work/materials/nhap');
      expect(find.text('Ghi vật tư'), findsOneWidget);
      // Mặc định chọn vật tư đầu như web; chuyển sang "+ Vật tư mới".
      await tester.tap(find.byKey(const ValueKey('mat-f-material')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('work-picker-none')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('mat-f-qty')), '4');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mat-submit')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('mat-f-name-field')),
          matching: find.text('Ghi tên vật tư.'),
        ),
        findsOneWidget,
      );
      expect(api.calls, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('mat-f-name')),
        'Búa đàn quãng cao',
      );
      await tester.enterText(find.byKey(const ValueKey('mat-f-unit')), 'bộ');
      await tester.pumpAndSettle();
      expect(find.text('Nhập 4 bộ'), findsOneWidget);
      final account = find.byKey(const ValueKey('mat-f-account'));
      await tester.scrollUntilVisible(account, 200, scrollable: form());
      await tester.drag(form(), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(account);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tiền mặt cửa hàng'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('mat-f-note')),
        'Hàng đặt riêng',
      );
      await tester.tap(find.byKey(const ValueKey('mat-submit')));
      await tester.pumpAndSettle();
      expect(api.calls, ['receive']);
      expect(api.lastBody, {
        'name': 'Búa đàn quãng cao',
        'unit': 'bộ',
        'min': 0,
        'qty': 4,
        'date': today,
        'place': null,
        'note': 'Hàng đặt riêng',
        'price': 0,
        'account_id': 'ma-cash',
      });
    });

    testWidgets(
      'xuất: quá tồn + thiếu cây báo dưới ô; phiếu dịch vụ gửi đúng',
      (tester) async {
        await pump(tester, '/work/materials/xuat');
        expect(find.text('Dây đàn số 14 · còn 4 cuộn'), findsOneWidget);
        await tester.enterText(find.byKey(const ValueKey('mat-f-qty')), '9');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('mat-submit')));
        await tester.pumpAndSettle();
        expect(find.text('Dây đàn số 14 chỉ còn 4 cuộn.'), findsOneWidget);
        expect(find.text('Chọn cây đàn trong kho.'), findsOneWidget);
        expect(api.calls, isEmpty);

        await tester.enterText(find.byKey(const ValueKey('mat-f-qty')), '2');
        await tester.pumpAndSettle();
        expect(
          find.text('Giá trị 170.000đ theo giá vốn bình quân'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('mat-use-service')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('mat-f-service')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('PDV-0042 · Lê Thu Hà'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('mat-submit')));
        await tester.pumpAndSettle();
        expect(api.calls, ['issue']);
        expect(api.lastBody?['use'], 'service');
        expect(api.lastBody?['service_id'], 'svc-0042');
        expect(api.lastBody?['unit_id'], isNull);
        expect(api.lastBody?['qty'], 2);
      },
    );

    testWidgets('xuất cho cây: chọn cây; 422 của API hiện dưới ô Ngày', (
      tester,
    ) async {
      api.issueError = const ValidationException(
        'x',
        errors: {
          'date': ['Sổ đã khóa đến hết tháng 11/2026.'],
        },
      );
      await pump(tester, '/work/materials/xuat');
      await tester.enterText(find.byKey(const ValueKey('mat-f-qty')), '1');
      await tester.tap(find.byKey(const ValueKey('mat-f-unit')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('work-unit-search')),
        'U3H',
      );
      // Ô tìm chờ 250 ms rồi mới tìm.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('work-unit-ku-2')));
      await tester.pumpAndSettle();
      expect(find.text('YAMAHA U3H · 2076942'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mat-submit')));
      await tester.pumpAndSettle();
      expect(api.lastBody?['unit_id'], 'ku-2');
      expect(api.lastBody?['use'], 'unit');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('mat-f-date')),
          matching: find.text('Sổ đã khóa đến hết tháng 11/2026.'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('tháng đã khoá sổ: câu khoá sổ dưới ô ngày, nút khoá', (
      tester,
    ) async {
      await pump(tester, '/work/materials/nhap', locked: '2026-12');
      expect(
        find.textContaining('Sổ đã khóa đến hết tháng 12/2026'),
        findsOneWidget,
      );
      final btn = tester.widget<FilledButton>(
        find.byKey(const ValueKey('mat-submit')),
      );
      expect(btn.onPressed, isNull);
    });
  });

  group('Sửa vật tư (viec-vattu-sua)', () {
    testWidgets('lưu: 422 tên trùng dưới ô Tên; Nhập thêm mở Nhập chọn sẵn', (
      tester,
    ) async {
      api.updateError = const ValidationException(
        'x',
        errors: {
          'name': ['Đã có vật tư tên này.'],
        },
      );
      await pump(tester, '/work/materials');
      await tester.tap(find.text('Dây đàn số 14'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mat-edit-sheet')), findsOneWidget);
      expect(
        find.text('Tồn 4 cuộn · 85.000đ / cuộn · 340.000đ'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('mat-edit-name')),
        'Nỉ búa Đức',
      );
      await tester.tap(find.byKey(const ValueKey('mat-edit-save')));
      await tester.pumpAndSettle();
      expect(api.calls, ['update']);
      expect(api.lastBody, {'name': 'Nỉ búa Đức', 'unit': 'cuộn', 'min': 10});
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('mat-edit-name-field')),
          matching: find.text('Đã có vật tư tên này.'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('mat-edit-receive')));
      await tester.pumpAndSettle();
      expect(find.text('Ghi vật tư'), findsOneWidget);
      expect(find.text('Dây đàn số 14 · còn 4 cuộn'), findsOneWidget);
    });
  });

  test(
    'Idempotency-Key: nhập, xuất, sửa gửi khoá; khoá mới mỗi lượt',
    () async {
      final seen = <String, String?>{};
      final dio = Dio(BaseOptions(baseUrl: 'http://x.local'))
        ..httpClientAdapter = _Capture(seen);
      final real = WorkMaterialsApi(ApiClient(dio));
      await real.receive({'material_id': 'mt-1', 'qty': 1, 'date': today});
      await real.issue({'material_id': 'mt-1', 'qty': 1, 'date': today});
      await real.update('mt-1', {'name': 'Dây'});
      for (final k in [
        'POST /kho/materials/in',
        'POST /kho/materials/out',
        'PUT /kho/materials/mt-1',
      ]) {
        expect(seen[k], matches(RegExp(r'^[0-9a-f-]{36}$')), reason: k);
      }
      expect(seen.values.toSet(), hasLength(3));
      expect(idempotencyHeader, 'Idempotency-Key');
    },
  );

  test('menu Công việc: Vật tư xưởng bật, ô lẻ của nhóm Vật tư', () {
    expect(appItemSpecs['work_materials']?.routeName, PlanRoutes.materials);
    expect(appItemSpecs['work_materials']?.capabilities, ['kho.materials']);
    expect(appItemSpecs['work_materials']?.label, 'Vật tư xưởng');
    expect(tabLabels['plans.materials'], 'Vật tư');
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
        items: [
          item('work_services'),
          item('work_deliveries'),
          item('work_materials'),
          item('documents'),
        ],
      ),
    );
    expect(rail.map((e) => e.label), ['Dịch vụ', 'Vật tư xưởng', 'Tài liệu']);
    expect(rail[1].isGroup, isFalse);
    expect(rail[1].single.key, 'work_materials');
  });
}

Map<String, dynamic> _page({bool money = true}) {
  Map<String, dynamic> mat(
    String id,
    String name,
    String unit,
    int min,
    int qty,
    int avg,
  ) => {
    'id': id,
    'name': name,
    'unit': unit,
    'min': min,
    'qty': qty,
    if (money) ...{'avg': avg, 'value': qty * avg},
    'low': qty <= min,
  };
  Map<String, dynamic> mv(
    String id,
    String name,
    String kind,
    int qty,
    int value,
    String date, {
    String? place,
    String? unitLabel,
    String? serviceLabel,
    String? use,
  }) => {
    'id': id,
    'material_id': 'mt-x',
    'name': name,
    'kind': kind,
    'qty': qty,
    if (money) 'value': value,
    'date': date,
    'place': place,
    'use': use,
    'unit_label': unitLabel,
    'service_label': serviceLabel,
    'by_name': 'Tuấn',
  };
  return {
    'materials': [
      mat('mt-1', 'Dây đàn số 14', 'cuộn', 10, 4, 85000),
      mat('mt-2', 'Nỉ búa Đức', 'tấm', 5, 12, 210000),
      mat('mt-3', 'Chốt chỉnh dây', 'cái', 50, 180, 6000),
      mat('mt-4', 'Búa đàn Abel', 'bộ', 2, 0, 1250000),
    ],
    'moves': [
      mv(
        'mv-4',
        'Nỉ búa Đức',
        'in',
        6,
        1260000,
        '2026-12-08',
        place: 'Nhạc cụ Tiến Đạt',
      ),
      mv(
        'mv-3',
        'Nỉ búa Đức',
        'out',
        2,
        420000,
        '2026-12-08',
        use: 'unit',
        unitLabel: 'YAMAHA U3H · 2076942',
      ),
      mv(
        'mv-2',
        'Chốt chỉnh dây',
        'out',
        20,
        120000,
        '2026-12-05',
        use: 'service',
        serviceLabel: 'PDV-0042 · Lê Thu Hà',
      ),
      mv('mv-1', 'Chốt chỉnh dây', 'out', 3, 18000, '2026-12-05', use: 'other'),
    ],
    'stats': {
      'count': 4,
      if (money) 'value': 3940000,
      'low': 2,
      if (money) 'used_month': 558000,
    },
    'services': [
      {'id': 'svc-0044', 'label': 'PDV-0044 · Nguyễn Hoàng Long'},
      {'id': 'svc-0042', 'label': 'PDV-0042 · Lê Thu Hà'},
    ],
  };
}

class _FakeApi extends WorkMaterialsApi {
  _FakeApi() : super(ApiClient(Dio()));

  bool money = true;
  int listed = 0;
  final calls = <String>[];
  Map<String, Object?>? lastBody;
  Object? issueError;
  Object? updateError;

  @override
  Future<WorkMaterialsData> list() async {
    listed++;
    return WorkMaterialsData.fromJson(_page(money: money));
  }

  @override
  Future<MaterialMove> receive(Map<String, Object?> body) async {
    calls.add('receive');
    lastBody = body;
    return const MaterialMove(id: 'mv-new', name: 'Búa', qty: 4);
  }

  @override
  Future<MaterialMove> issue(Map<String, Object?> body) async {
    calls.add('issue');
    lastBody = body;
    if (issueError != null) throw issueError!;
    return const MaterialMove(id: 'mv-new', name: 'Dây', isIn: false, qty: 2);
  }

  @override
  Future<WorkMaterial> update(String id, Map<String, Object?> body) async {
    calls.add('update');
    lastBody = body;
    if (updateError != null) throw updateError!;
    return WorkMaterial(id: id, name: '${body['name']}');
  }
}

/// Ghi lại `Idempotency-Key` của từng lượt gửi; trả `{data:{id}}`.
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
        'data': {'id': 'mv-1', 'name': 'Dây'},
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
