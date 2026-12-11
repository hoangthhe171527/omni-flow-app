import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_out_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/presentation/kho_unit_edit_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_unit_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_unit_photos_page.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// KHO-2 — trang cây (artifact `kho.src.html` kho-unit, kho-unit-more,
/// kho-unit-cost, kho-unit-photos, kho-unit-refurb, kho-unit-reopen,
/// kho-unit-remove, kho-unit-edit/edit2): giá vốn đủ, khay Gỡ khỏi đơn / Mở
/// đơn, ⋯ theo quyền API, ảnh đàn + hoàn tác, tân trang đàn điện, tạo việc,
/// Dành bán lẻ, form sửa đủ ô web.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('mô hình', () {
    test('chi tiết cây đọc giá vốn đủ, lô, hóa đơn, ảnh, NCC', () {
      final d = KhoUnitDetail.fromJson(_unit('u1'));
      expect(d.unit.costFull?.full, 21870000);
      expect(d.unit.costFull?.alloc, 1927000);
      expect(d.unit.photos.length, 2);
      expect(d.unit.invoice.label, 'Đã tạo');
      expect(d.lot?.code, 'EP 58');
      expect(d.lot?.closed, isTrue);
      expect(d.supplierName, 'Kyushu Gakki');
      expect(d.mainTask?.taskId, 't1');
    });

    test('đàn điện: mẫu tân trang trước, không có thì theo tên loại', () {
      const ep = KhoUnit(id: 'a', refurbTpl: 'electric');
      const ac = KhoUnit(id: 'b', refurbTpl: 'acoustic');
      const none = KhoUnit(id: 'c');
      expect(ep.isElectric('Piano cơ'), isTrue);
      expect(ac.isElectric('Piano điện'), isFalse);
      expect(none.isElectric('Piano Upright cũ'), isFalse);
      expect(none.isElectric('Piano cơ'), isFalse);
      expect(none.isElectric('Piano điện cũ'), isTrue);
    });

    test('việc Đàn điện: việc đang mở trước, rồi việc đã duyệt', () {
      final d = KhoUnitDetail.fromJson({
        'id': 'u',
        'work': [
          {
            'task_id': 'old',
            'title': 'x',
            'state': 'done',
            'ep': {'done': true},
          },
          {
            'task_id': 'open',
            'title': 'y',
            'state': 'todo',
            'ep': {'done': false},
          },
        ],
      });
      expect(d.epTask?.taskId, 'open');
    });

    test('lý do không đưa được vào tân trang', () {
      expect(
        const KhoRefurbResult(confirmed: true).reason,
        'Cây này đã tân trang xong. Bấm Mở lại tân trang để làm lại.',
      );
      expect(const KhoRefurbResult().reason, 'Cây này đã có việc tân trang.');
    });
  });

  Future<_Server> pump(
    WidgetTester t, {
    String id = 'u1',
    bool cost = true,
    bool adjust = true,
    bool sell = true,
    Set<String> tasks = const {'tasks.read'},
    _Server? server,
    Widget? home,
    bool invoices = false,
  }) async {
    t.view.physicalSize = const Size(390, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = server ?? _Server(adjust: adjust);
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = s;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          // Một máy chủ giả cho cả Kho (`/kho/*`, `/tasks/*`) lẫn Đơn hàng
          // (`/orders/*` — gỡ khỏi đơn đi qua InventoryApi).
          apiClientProvider.overrideWithValue(ApiClient(dio)),
          khoApiProvider.overrideWithValue(KhoApi(ApiClient(dio))),
          khoPermsProvider.overrideWithValue(
            KhoPerms(read: true, write: true, adjust: adjust, cost: cost),
          ),
          inventoryPermsProvider.overrideWithValue(
            InventoryPerms(read: true, reserve: sell, sell: sell),
          ),
          accessProvider.overrideWithValue(AccessPolicy(tasks)),
          inventoryTodayProvider.overrideWithValue(DateTime(2026, 12, 7)),
          // KHO-6: ghi hóa đơn (`kho.cost` + `kho.write`, `kho.invoices`).
          khoOutPermsProvider.overrideWithValue(
            KhoOutPerms(
              read: true,
              write: true,
              cost: cost,
              invoices: invoices,
              invoiceEdit: invoices && cost,
            ),
          ),
        ],
        child: MaterialApp(home: home ?? KhoUnitPage(unitId: id)),
      ),
    );
    await t.pumpAndSettle();
    return s;
  }

  Future<void> openMore(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('kho-unit-more')));
    await t.pumpAndSettle();
  }

  group('trang cây', () {
    testWidgets('KHO-6: dòng Hóa đơn VAT mở sheet tình trạng xuất hóa đơn', (
      t,
    ) async {
      await pump(t, invoices: true);
      final row = find.byKey(const ValueKey('kho-unit-invoice'));
      await t.ensureVisible(row);
      await t.tap(row);
      await t.pumpAndSettle();
      expect(find.text('Tình trạng xuất hóa đơn'), findsOneWidget);
      expect(find.text('YAMAHA U1H · 4410023'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-inv-no')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-inv-rate')), findsOneWidget);
    });

    testWidgets('KHO-6: không ghi được hóa đơn: dòng chỉ xem', (t) async {
      await pump(t);
      final row = t.widget<OmniGroupRow>(
        find.byKey(const ValueKey('kho-unit-invoice')),
      );
      expect(row.onTap, isNull);
    });

    testWidgets('giá vốn đủ chạm mở sheet đủ thành phần như web', (t) async {
      await pump(t);
      expect(find.text('28.900.000đ'), findsOneWidget);
      expect(find.text('Giá vốn đủ'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-unit-cost')));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('kho-cost-full')),
          matching: find.text('21.870.000đ'),
        ),
        findsOneWidget,
      );
      expect(find.text('Lô EP 58 đã chốt · giá vốn đã khóa'), findsOneWidget);
      for (final label in [
        'Giá vốn',
        'Chi phí tân trang',
        'Vật tư xưởng đã dùng',
        'Việc lẻ (vật tư, thuê ngoài)',
        'Phân bổ tân trang',
        'Giá Invoice (JPY)',
      ]) {
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('kho-cost-parts')),
            matching: find.text(label),
          ),
          findsOneWidget,
          reason: label,
        );
      }
      expect(find.text('17.493.000đ'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-cost-edit')), findsOneWidget);
    });

    testWidgets('thiếu kho.cost: không có giá vốn', (t) async {
      await pump(t, cost: false);
      expect(find.byKey(const ValueKey('kho-unit-cost')), findsNothing);
      expect(find.textContaining('Giá vốn'), findsNothing);
    });

    testWidgets('cây đang giữ: Giữ cho đơn + khay Gỡ khỏi đơn / Mở đơn', (
      t,
    ) async {
      await pump(t);
      expect(find.text('DH-2026-0143'), findsOneWidget);
      expect(find.text('Phạm Minh Đức'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-unit-remove')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-unit-open-order')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-unit-sell')), findsNothing);
      // Dòng trên trang: Tân trang, Hóa đơn VAT, Lịch sử.
      expect(find.text('Hóa đơn VAT'), findsOneWidget);
      expect(find.text('Đã tạo · Số 0001245'), findsOneWidget);
      expect(find.text('Lịch sử'), findsOneWidget);
    });

    testWidgets('không quyền bán: không có Gỡ khỏi đơn', (t) async {
      await pump(t, sell: false);
      expect(find.byKey(const ValueKey('kho-unit-remove')), findsNothing);
      expect(find.byKey(const ValueKey('kho-unit-open-order')), findsOneWidget);
    });

    testWidgets('Gỡ khỏi đơn: xem trước số rồi DELETE', (t) async {
      final s = await pump(t);
      await t.tap(find.byKey(const ValueKey('kho-unit-remove')));
      await t.pumpAndSettle();
      expect(s.gets, contains('/orders/o143/units/u1/removal'));
      expect(find.text('Gỡ YAMAHA U1H khỏi đơn DH-2026-0143?'), findsOneWidget);
      expect(find.text('−28.900.000đ'), findsOneWidget);
      expect(find.text('31.212.000đ thành 2.312.000đ'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-remove-deposit')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-remove-save')));
      await t.pumpAndSettle();
      expect(s.deletes, ['/orders/o143/units/u1']);
      expect(
        find.text('Đã gỡ YAMAHA U1H 4410023 · giá trị đơn còn 2.312.000đ'),
        findsOneWidget,
      );
    });

    testWidgets('Gỡ khỏi đơn bị chặn: câu của server, nút tắt', (t) async {
      final s = _Server(blocked: 'Đơn đã thu vượt giá trị còn lại.');
      await pump(t, server: s);
      await t.tap(find.byKey(const ValueKey('kho-unit-remove')));
      await t.pumpAndSettle();
      expect(find.text('Đơn đã thu vượt giá trị còn lại.'), findsOneWidget);
      final btn = t.widget<OutlinedButton>(
        find.byKey(const ValueKey('kho-remove-save')),
      );
      expect(btn.onPressed, isNull);
    });

    testWidgets('cây còn bán: khay Bán / Đặt trước', (t) async {
      await pump(t, id: 'u2');
      expect(find.byKey(const ValueKey('kho-unit-sell')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-unit-remove')), findsNothing);
    });
  });

  group('⋯ của cây', () {
    testWidgets('đủ mục theo quyền, ≤ 7, Tạo việc cuối', (t) async {
      await pump(t, id: 'u2', tasks: {'tasks.read', TaskPermissions.write});
      await openMore(t);
      final keys = [
        'kho-unit-edit',
        'kho-unit-photos',
        'kho-unit-transfer',
        'kho-unit-retail',
        'kho-unit-adjust',
        'kho-unit-task',
      ];
      for (final k in keys) {
        expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
      }
      expect(find.text('Lập phiếu điều chỉnh'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-unit-delete')), findsNothing);
      expect(
        t.getTopLeft(find.byKey(const ValueKey('kho-unit-task'))).dy,
        greaterThan(
          t.getTopLeft(find.byKey(const ValueKey('kho-unit-adjust'))).dy,
        ),
      );
    });

    testWidgets('không tasks.write: không Tạo việc; không adjust: chỉ xem', (
      t,
    ) async {
      await pump(t, id: 'u2', adjust: false);
      await openMore(t);
      expect(find.byKey(const ValueKey('kho-unit-task')), findsNothing);
      expect(find.byKey(const ValueKey('kho-unit-edit')), findsNothing);
      expect(find.byKey(const ValueKey('kho-unit-adjust')), findsNothing);
      expect(find.byKey(const ValueKey('kho-unit-photos')), findsOneWidget);
    });

    testWidgets('cây đang giữ: không Dành bán lẻ, không điều chỉnh', (t) async {
      await pump(t);
      await openMore(t);
      expect(find.byKey(const ValueKey('kho-unit-retail')), findsNothing);
      expect(find.byKey(const ValueKey('kho-unit-adjust')), findsNothing);
    });

    testWidgets('Dành bán lẻ: POST /kho/units-retail một cây', (t) async {
      final s = await pump(t, id: 'u2');
      await openMore(t);
      await t.tap(find.byKey(const ValueKey('kho-unit-retail')));
      await t.pumpAndSettle();
      expect(s.posts.single.$1, '/kho/units-retail');
      expect(s.posts.single.$2, {
        'ids': ['u2'],
        'retail_only': true,
      });
      expect(find.text('Đã dành CASIO AP-470 cho bán lẻ.'), findsOneWidget);
    });

    testWidgets('Tạo việc: bắt buộc tên → việc lẻ rồi gắn cây', (t) async {
      final s = await pump(
        t,
        id: 'u2',
        tasks: {'tasks.read', TaskPermissions.write},
      );
      await openMore(t);
      await t.tap(find.byKey(const ValueKey('kho-unit-task')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-task-save')));
      await t.pumpAndSettle();
      expect(find.text('Cần nhập việc cần làm.'), findsOneWidget);
      expect(s.posts, isEmpty);
      await t.enterText(
        find.byKey(const ValueKey('kho-task-title-input')),
        'Thay 2 búa mòn',
      );
      await t.tap(find.byKey(const ValueKey('kho-task-kind-polish')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-task-save')));
      await t.pumpAndSettle();
      expect(s.gets, contains('/tasks/loose/project'));
      expect(s.posts.single.$1, '/tasks');
      expect(s.posts.single.$2, {
        'title': 'Thay 2 búa mòn',
        'project_id': 'loose',
        'loose_kind': 'polish',
        'priority': 'med',
        'status': 'todo',
      });
      expect(s.puts.single.$1, '/tasks/t9/subject');
      expect(s.puts.single.$2, {'unit_id': 'u2'});
      expect(find.text('Đã tạo việc.'), findsOneWidget);
    });
  });

  group('tân trang đàn điện', () {
    testWidgets('chưa có việc: Đưa vào tân trang với yêu cầu đã chọn', (
      t,
    ) async {
      final s = await pump(
        t,
        id: 'u2',
        tasks: {'tasks.read', TaskPermissions.manageAllProjects},
      );
      await t.tap(find.byKey(const ValueKey('kho-unit-refurb')));
      await t.pumpAndSettle();
      expect(find.text('Đưa vào tân trang'), findsWidgets);
      await t.tap(find.byKey(const ValueKey('kho-refurb-k2')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-refurb-save')));
      await t.pumpAndSettle();
      expect(s.posts.single.$1, '/tasks/ep/from-units');
      expect(s.posts.single.$2, {
        'unit_ids': ['u2'],
        'requests': {'u2': 'k2'},
      });
      expect(
        find.text(
          'Đã đưa CASIO AP-470 vào danh sách tân trang đàn điện · '
          'Đóng kiện 2 đầu.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('không tạo được việc: lý do trong sheet, sheet ở lại', (
      t,
    ) async {
      final s = _Server(refurbConfirmed: true);
      await pump(
        t,
        id: 'u2',
        server: s,
        tasks: {'tasks.read', TaskPermissions.manageAllProjects},
      );
      await t.tap(find.byKey(const ValueKey('kho-unit-refurb')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-refurb-save')));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Cây này đã tân trang xong. Bấm Mở lại tân trang để làm lại.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('kho-refurb-save')), findsOneWidget);
    });

    testWidgets('không quản lý kế hoạch: dòng Tân trang không mở sheet', (
      t,
    ) async {
      await pump(t, id: 'u2');
      await t.tap(find.byKey(const ValueKey('kho-unit-refurb')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-refurb-save')), findsNothing);
    });

    testWidgets('việc đã duyệt: Mở lại tân trang, lý do không bắt buộc', (
      t,
    ) async {
      final s = await pump(
        t,
        id: 'u3',
        tasks: {'tasks.read', TaskPermissions.manageAllProjects},
      );
      await t.tap(find.byKey(const ValueKey('kho-unit-reopen')));
      await t.pumpAndSettle();
      expect(find.text('Mở lại để sửa'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('kho-reopen-note')),
        'Khách báo rè loa trái',
      );
      await t.tap(find.byKey(const ValueKey('kho-reopen-save')));
      await t.pumpAndSettle();
      expect(s.posts.single.$1, '/tasks/ep3/ep/reopen');
      expect(s.posts.single.$2, {'reason': 'Khách báo rè loa trái'});
    });
  });

  group('ảnh đàn', () {
    testWidgets('gỡ ảnh → lưu danh sách còn lại, Hoàn tác lưu lại cũ', (
      t,
    ) async {
      final s = await pump(t, home: const KhoUnitPhotosPage(unitId: 'u1'));
      expect(find.text('Ảnh đàn · 2'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-photo-camera')), findsOneWidget);
      await t.tap(find.byTooltip('Gỡ ảnh 1'));
      await t.pumpAndSettle();
      expect(s.puts.single.$1, '/kho/units/u1');
      final first = s.puts.single.$2! as Map;
      expect((first['photos'] as List).map((p) => (p as Map)['id']), ['p2']);
      expect(find.text('Đã gỡ ảnh.'), findsOneWidget);
      await t.tap(find.text('Hoàn tác'));
      await t.pumpAndSettle();
      final back = s.puts.last.$2! as Map;
      expect((back['photos'] as List).map((p) => (p as Map)['id']), [
        'p1',
        'p2',
      ]);
    });

    testWidgets('thiếu kho.adjust (theo API): chỉ xem, không thêm / gỡ', (
      t,
    ) async {
      await pump(t, adjust: false, home: const KhoUnitPhotosPage(unitId: 'u1'));
      expect(find.byKey(const ValueKey('kho-photo-0')), findsOneWidget);
      expect(find.byTooltip('Gỡ ảnh 1'), findsNothing);
      expect(find.byKey(const ValueKey('kho-photo-camera')), findsNothing);
    });
  });

  group('Nguyên kiện (Tạo đơn 9)', () {
    testWidgets('cây đang giữ cho đơn mở: công tắc ghi PATCH intact', (
      t,
    ) async {
      final s = _Server(orderLines: true);
      await pump(t, server: s);
      final row = find.byKey(const ValueKey('kho-unit-intact'));
      await t.ensureVisible(row);
      await t.pumpAndSettle();
      expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      final (path, body) = s.patches.single;
      expect(path, '/orders/o143/lines/ln-u1/intact');
      expect(body, {'intact': true});
      // Đọc lại từ máy chủ sau khi ghi.
      expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
    });

    testWidgets('đơn không trả dòng: không có công tắc', (t) async {
      await pump(t);
      expect(find.byKey(const ValueKey('kho-unit-intact')), findsNothing);
    });
  });

  group('Sửa thông tin cây (đủ ô web)', () {
    KhoUnit unit() => KhoUnitDetail.fromJson(_unit('u2')).unit;

    testWidgets('loại hàng, giá sỉ trước giá lẻ, ô giá vốn, chỉ gửi đổi', (
      t,
    ) async {
      final s = await pump(t, home: KhoUnitEditPage(unit: unit()));
      expect(find.text('Sửa thông tin cây'), findsOneWidget);
      expect(
        t.getTopLeft(find.byKey(const ValueKey('kho-edit-ws'))).dy,
        lessThan(t.getTopLeft(find.byKey(const ValueKey('kho-edit-rt'))).dy),
      );
      await t.tap(find.byKey(const ValueKey('kho-edit-kind')));
      await t.pumpAndSettle();
      await t.tap(find.text('Piano Upright cũ'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('kho-edit-invoice_yen-input')),
        '85000',
      );
      await t.enterText(
        find.byKey(const ValueKey('kho-edit-refurb_cost-input')),
        '1500000',
      );
      // Lý do sửa giá vốn chỉ hiện khi đổi giá vốn.
      expect(find.byKey(const ValueKey('kho-edit-cost_note')), findsNothing);
      await t.enterText(
        find.byKey(const ValueKey('kho-edit-cost-input')),
        '7500000',
      );
      await t.pump();
      await t.enterText(
        find.byKey(const ValueKey('kho-edit-cost_note-input')),
        'Thiếu phí bốc xếp',
      );
      await t.tap(find.byKey(const ValueKey('kho-edit-save')));
      await t.pumpAndSettle();
      expect(s.puts.single.$2, {
        'kind_id': 'k-up',
        // Đa ngành Đợt 4: chỉ khoá chung.
        'invoice_fx': 85000,
        'refurb_cost': 1500000,
        'cost': 7500000,
        'cost_note': 'Thiếu phí bốc xếp',
      });
    });

    testWidgets('422 refurb_cost: câu dưới đúng ô, ở lại màn', (t) async {
      final s = _Server(
        putFail: {
          'refurb_cost': ['Chi phí tân trang không hợp lệ.'],
        },
      );
      await pump(
        t,
        server: s,
        home: KhoUnitEditPage(unit: unit()),
      );
      await t.enterText(
        find.byKey(const ValueKey('kho-edit-refurb_cost-input')),
        '5',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-edit-save')));
      await t.pumpAndSettle();
      expect(s.puts.single.$2, {'refurb_cost': 5});
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('kho-edit-refurb_cost')),
          matching: find.text('Chi phí tân trang không hợp lệ.'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('kho-edit-save')), findsOneWidget);
    });

    testWidgets('thiếu kho.cost: không ô Yên / Invoice / tân trang', (t) async {
      await pump(t, cost: false, home: KhoUnitEditPage(unit: unit()));
      expect(find.byKey(const ValueKey('kho-edit-yen')), findsNothing);
      expect(find.byKey(const ValueKey('kho-edit-refurb_cost')), findsNothing);
      expect(find.byKey(const ValueKey('kho-edit-delete')), findsNothing);
    });
  });
}

Map<String, dynamic> _photo(String id) => {
  'id': id,
  'name': '$id.jpg',
  'url': '/api/v1/kho/media/x/$id.jpg',
  'mime_type': 'image/jpeg',
};

/// Ba cây: u1 YAMAHA U1H đang giữ cho DH-2026-0143 (giá vốn đủ, lô đã chốt,
/// 2 ảnh); u2 CASIO AP-470 đàn điện nhập lẻ còn bán, chưa có việc; u3 YAMAHA
/// CLP-635 đàn điện còn bán, việc Đàn điện đã duyệt.
Map<String, dynamic> _unit(String id) => switch (id) {
  'u1' => {
    'id': 'u1',
    'serial': '4410023',
    'kind_id': 'k-up',
    'brand': 'YAMAHA',
    'model': 'U1H',
    'source': 'import',
    'lot_id': 'nk-58',
    'lot_text': 'EP 58',
    'received_at': '2026-05-28',
    'warehouse_id': 'w1',
    'sale': 'reserved',
    'order_id': 'o143',
    'cost': 17493000,
    'cost_final': true,
    'ws': 26500000,
    'rt': 28900000,
    'floor': 25000000,
    'fx': 98000,
    'invoice_fx': 85000,
    'refurb_cost': 2100000,
    'days': 193,
    'aged_days': 180,
    'refurb_tpl': 'acoustic',
    'photos': [_photo('p1'), _photo('p2')],
    'cost_full': {
      'base': 17493000,
      'refurb': 2100000,
      'materials': 200000,
      'loose': 150000,
      'alloc': 1927000,
      'refurb_total': 4377000,
      'full': 21870000,
    },
    'lot': {'id': 'nk-58', 'code': 'EP 58', 'closed': true, 'rate': 178.5},
    'invoice': {'status': 'created', 'no': '0001245'},
    'supplier': {'id': 's1', 'name': 'Kyushu Gakki'},
    'work': [
      {
        'task_id': 't1',
        'title': 'Tân trang U1H',
        'state': 'done',
        'done': 4,
        'total': 4,
      },
    ],
    'ledger': [
      {'id': 'r1', 'doc_id': 'd1', 'doc_type': 'LO', 'doc_code': 'LO-0019'},
    ],
  },
  'u2' => {
    'id': 'u2',
    'serial': '7741025',
    'kind_id': 'k-ep',
    'brand': 'CASIO',
    'model': 'AP-470',
    'source': 'manual',
    'received_at': '2026-10-01',
    'warehouse_id': 'w1',
    'sale': 'available',
    'cost': 7200000,
    'ws': 11500000,
    'rt': 12900000,
    'refurb_tpl': 'electric',
    'work': [],
    'ledger': [
      {'id': 'r2', 'doc_id': 'd2', 'doc_type': 'NL', 'doc_code': 'NL-0004'},
    ],
  },
  _ => {
    'id': 'u3',
    'serial': 'CLP635-9',
    'kind_id': 'k-ep',
    'brand': 'YAMAHA',
    'model': 'CLP-635',
    'source': 'return',
    'received_at': '2026-08-10',
    'warehouse_id': 'w1',
    'sale': 'available',
    'rt': 21500000,
    'refurb_tpl': 'electric',
    'work': [
      {
        'task_id': 'ep3',
        'title': 'Tân trang CLP-635',
        'state': 'done',
        'ep': {'done': true},
      },
    ],
    'ledger': const <Object>[],
  },
};

class _Server implements HttpClientAdapter {
  _Server({
    this.adjust = true,
    this.blocked,
    this.refurbConfirmed = false,
    this.putFail,
    this.orderLines = false,
  });

  final bool adjust;

  /// `GET /orders/o143` có `lines[]` (dòng cây u1) — công tắc Nguyên kiện.
  final bool orderLines;
  bool intact = false;
  final patches = <(String, Object?)>[];
  final String? blocked;
  final bool refurbConfirmed;
  final Map<String, List<String>>? putFail;

  final gets = <String>[];
  final posts = <(String, Object?)>[];
  final puts = <(String, Object?)>[];
  final deletes = <String>[];

  Map<String, dynamic> get _removal => {
    'removed': {'unit_id': 'u1', 'price': 28900000},
    'value_before': 31212000,
    'value_after': 2312000,
    'paid': 10000000,
    'deposit': 10000000,
    'deposit_over_value': true,
    if (blocked != null) 'blocked': {'message': blocked},
  };

  Object? _get(String path) => switch (path) {
    '/kho/meta' => {
      'warehouses': [
        {'id': 'w1', 'name': 'Kho chính'},
        {'id': 'w2', 'name': 'Kho Q7'},
      ],
      'kinds': [
        {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
        {'id': 'k-ep', 'name': 'Piano điện cũ', 'tracking': 'unit'},
        {'id': 'k-acc', 'name': 'Phụ kiện', 'tracking': 'qty'},
      ],
      'can': {'write': true, 'adjust': adjust, 'cost': true},
      'doc_types': const <Object>[],
    },
    '/kho/reports/card' => {
      'rows': const <Object>[],
      'closing': {'qty': 1},
    },
    '/orders/o143' => {
      'id': 'o143',
      'code': 'DH-2026-0143',
      'customer_name': 'Phạm Minh Đức',
      if (orderLines) ...{
        'status': 'processing',
        'lines': [
          {
            'id': 'ln-u1',
            'kind': 'unit',
            'unit_id': 'u1',
            'name': 'YAMAHA',
            'intact': intact,
          },
        ],
      },
    },
    '/orders/o143/units/u1/removal' => _removal,
    '/tasks/loose/project' => {'id': 'loose'},
    _ when path.startsWith('/kho/units/') => _unit(path.split('/').last),
    _ => throw StateError('Chưa giả lập: GET $path'),
  };

  ResponseBody _json(Object body, [int code = 200]) => ResponseBody.fromString(
    jsonEncode(body),
    code,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    switch (options.method) {
      case 'POST':
        posts.add((path, options.data));
        if (path == '/tasks/ep/from-units') {
          return _json({
            'success': true,
            'data': const <Object>[],
            'meta': {
              'created': refurbConfirmed ? 0 : 1,
              'skipped': const <Object>[],
              'not_electric': const <Object>[],
              if (refurbConfirmed)
                'confirmed': [
                  {'unit_id': 'u2', 'task_id': 'x'},
                ],
            },
          }, 201);
        }
        if (path == '/tasks') {
          return _json({
            'success': true,
            'data': {'id': 't9', 'title': 'x'},
          }, 201);
        }
        if (path == '/kho/units-retail') {
          return _json({
            'success': true,
            'data': {'changed': 1},
          });
        }
        return _json({'success': true, 'data': const <String, Object>{}});
      case 'PUT':
        puts.add((path, options.data));
        if (putFail case final f?) {
          return _json({
            'success': false,
            'message': f.values.first.first,
            'errors': f,
          }, 422);
        }
        final body = options.data is Map
            ? (options.data as Map).cast<String, dynamic>()
            : const <String, dynamic>{};
        if (path.startsWith('/tasks/')) {
          return _json({
            'success': true,
            'data': {'id': 't9'},
          });
        }
        return _json({
          'success': true,
          'data': {..._unit(path.split('/').last), ...body},
        });
      case 'DELETE':
        deletes.add(path);
        return _json({
          'success': true,
          'data': const <String, Object>{},
          'meta': _removal,
        });
      case 'PATCH':
        patches.add((path, options.data));
        if (options.data case {'intact': final bool v}) intact = v;
        return _json({'success': true, 'data': const <String, Object>{}});
      default:
        gets.add(path);
        return _json({'success': true, 'data': _get(path)});
    }
  }

  @override
  void close({bool force = false}) {}
}
