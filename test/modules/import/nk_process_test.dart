import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/app/shell/tab_icons.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/data/nk_api.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/domain/nk_process.dart';
import 'package:omni_app/modules/import/import_module.dart';
import 'package:omni_app/modules/import/routes.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

import 'nk_fakes.dart';

/// NK-8 — Quy trình nhập khẩu (artifact nk-process · nk-process-steps ·
/// nk-process-edit · nk-step-edit · nk-proc-reset; web `process-page.tsx`, API
/// `NkSettingsRequest` + `KhoSetup::saveImportSettings`).
void main() {
  const steps = [
    NkStep(
      id: 's1',
      stage: NkStage.ordered,
      name: 'Đặt hàng',
      who: 'Admin',
      days: 3,
      desc: 'Chốt danh sách hàng.',
      docs: ['Tạo lô trên phần mềm', 'Sale Contract'],
    ),
    NkStep(
      id: 's3',
      stage: NkStage.departed,
      name: 'Xuất cảng Nhật',
      days: 3,
      docs: ['Ngày xuất cảng (ETD)'],
    ),
  ];
  const settings = NkSettings(steps: steps, vatIntoCost: true);

  // `nk.settings` (sửa quy trình) = cùng quyền xoá đại lý.
  const editPerms = NkPerms(
    read: true,
    write: true,
    money: true,
    lotsRead: true,
    cost: true,
    fwdDelete: true,
  );

  group('phép tính tiến độ', () {
    final running = nkProcRunning(fakeLots);

    test('lô đang chạy = chưa về kho; số tổng', () {
      expect(running.map((l) => l.id), ['l63b', 'l64', 'l66']);
      final s = NkProcSummary.of(steps, running);
      expect(
        (s.steps, s.days, s.running, s.missingLots, s.done, s.total),
        (2, 6, 3, 2, 4, 6),
      );
      expect(nkProcessHeadline(s.steps, s.days), '2 bước · khoảng 6 ngày');
    });

    test('mặc định: lô còn sót lên đầu, rồi ETA; lọc + sắp xếp', () {
      List<String> ids(NkProcFilter f) =>
          nkProcShown(running, steps, f).map((l) => l.id).toList();
      expect(ids(nkNoProcFilter), ['l63b', 'l64', 'l66']);
      NkProcFilter f({String? step, bool missing = false, NkProcSort? sort}) =>
          (stepId: step, supplierId: null, missingOnly: missing, sort: sort);
      expect(ids(f(sort: NkProcSort.done)), ['l66', 'l63b', 'l64']);
      expect(ids(f(sort: NkProcSort.lot)), ['l63b', 'l64', 'l66']);
      expect(ids(f(step: 's3')), ['l63b', 'l64']);
      expect(ids(f(missing: true)), ['l63b', 'l64']);
      expect(nkProcLotsAt(running, 's3').map((l) => l.id), ['l63b', 'l64']);
    });

    test('câu việc sót: "<bước>: <việc>" + "và N việc khác"', () {
      expect(
        nkProcMissLine(fakeLots.first, steps),
        'Sót: Đặt hàng: Sale Contract',
      );
      const two = NkLot(
        id: 'x',
        code: 'EP 1',
        stage: NkStage.atPort,
        proc: NkProc(missing: ['s1|Sale Contract', 'sX|Lạ']),
      );
      expect(
        nkProcMissLine(two, steps),
        'Sót: Đặt hàng: Sale Contract và 1 việc khác',
      );
      expect(nkProcMissLabel('sX|Lạ', steps), 'sX: Lạ');
      expect(nkProcStepNo(fakeLots.first, steps), 2);
    });
  });

  group('bản nháp quy trình', () {
    final d = NkProcessDraft.of(steps, vat: true);

    test('thân PUT /nk/settings đúng hai khoá web gửi', () {
      final body = d.body();
      expect(body.keys, ['vat_into_cost', 'process']);
      final p = body['process']! as List;
      expect(p.first, {
        'id': 's1',
        'stage': 'ordered',
        'name': 'Đặt hàng',
        'who': 'Admin',
        'days': 3,
        'desc': 'Chốt danh sách hàng.',
        'docs': ['Tạo lô trên phần mềm', 'Sale Contract'],
      });
      expect(d.resetBody(), {'vat_into_cost': true, 'process': null});
      // Bỏ khoảng trắng, bỏ việc trống như web.
      final s = d.steps[1].copyWith(name: '  Xuất  ', docs: [' A ', '', ' ']);
      expect(s.toJson()['name'], 'Xuất');
      expect(s.toJson()['docs'], ['A']);
      expect(d.steps.first.summary, 'Đặt hàng · Admin · 3 ngày · 2 việc');
    });

    test('lên / xuống / xoá / thêm; trần 30 bước', () {
      expect(d.moved(0, 1).steps.map((s) => s.id), ['s3', 's1']);
      expect(d.moved(0, -1).steps.map((s) => s.id), ['s1', 's3']);
      expect(d.removed(0).steps.map((s) => s.id), ['s3']);
      final added = d.added(DateTime(2026, 12, 7));
      expect(added.steps, hasLength(3));
      expect(added.steps.last.name, 'Bước mới');
      expect(added.steps.last.days, 1);
      expect(added.steps.last.stage, NkStage.ordered);
      expect(added.steps.last.id, startsWith('s'));
      var full = d;
      for (var i = 0; i < 40; i++) {
        full = full.added(DateTime(2026, 12, 7));
      }
      expect(full.steps, hasLength(NkProcessLimits.steps));
      expect(full.canAdd, isFalse);
      expect(full.steps.map((s) => s.id).toSet(), hasLength(30));
    });

    test('kiểm như API: tên trống, quá 20 việc, quá 365 ngày', () {
      expect(d.validate(), isEmpty);
      final bad = d
          .replaced(0, d.steps[0].copyWith(name: '  '))
          .replaced(
            1,
            d.steps[1].copyWith(
              days: 400,
              docs: [for (var i = 0; i < 21; i++) 'Việc $i'],
            ),
          );
      expect(bad.validate(), {
        'process.0.name': 'Mỗi bước cần có tên.',
        'process.1.days': 'Tối đa 365 ngày.',
        'process.1.docs': 'Tối đa 20 giấy tờ mỗi bước.',
      });
      expect(
        nkStepErrors({
          'process.1.docs.3': 'x',
          'process.1.name': 'y',
          'process.0.name': 'z',
        }, 1),
        {'docs': 'x', 'name': 'y'},
      );
    });
  });

  group('màn Quy trình (nk-process)', () {
    testWidgets('khối tổng, tiến độ từng lô (sót lên đầu), chạm lô giữ nhánh', (
      t,
    ) async {
      await pumpNk(
        t,
        initialLocation: ImportRoutes.processPath,
        setup: (api) => api.settingsData = settings,
      );
      expect(find.text('Quy trình nhập khẩu'), findsOneWidget);
      expect(find.text('3 lô'), findsOneWidget);
      expect(find.text('2 bước · khoảng 6 ngày'), findsOneWidget);
      expect(find.text('4/6'), findsOneWidget);
      expect(find.text('Sót 1'), findsNWidgets(2));
      expect(
        find.textContaining('Sót: Đặt hàng: Sale Contract'),
        findsNWidgets(2),
      );
      expect(find.textContaining('trễ 2 ngày'), findsOneWidget);
      final y63b = t.getTopLeft(find.byKey(const ValueKey('nk-proc-lot-l63b')));
      final y66 = t.getTopLeft(find.byKey(const ValueKey('nk-proc-lot-l66')));
      expect(y63b.dy, lessThan(y66.dy));
      // Không có `nk.settings`: không có nút Sửa.
      expect(find.byKey(const ValueKey('nk-proc-edit')), findsNothing);

      // "Lô còn sót việc" lọc tại chỗ.
      await tapKey(t, 'nk-proc-missing');
      expect(find.byKey(const ValueKey('nk-proc-lot-l66')), findsNothing);
      await tapKey(t, 'nk-proc-missing');
      expect(find.byKey(const ValueKey('nk-proc-lot-l66')), findsOneWidget);

      await tapKey(t, 'nk-proc-lot-l64');
      expect(lastRouter.state.matchedLocation, '/import/process/l64');
    });

    testWidgets('Lọc: sắp theo Việc đã xong', (t) async {
      await pumpNk(
        t,
        initialLocation: ImportRoutes.processPath,
        setup: (api) => api.settingsData = settings,
      );
      await tapKey(t, 'nk-proc-filter');
      await t.tap(find.widgetWithText(OmniFilterPill, 'Việc đã xong'));
      await t.pumpAndSettle();
      await t.tap(find.text('Xem 3 lô'));
      await t.pumpAndSettle();
      expect(find.text('Lọc · 1'), findsOneWidget);
      final y66 = t.getTopLeft(find.byKey(const ValueKey('nk-proc-lot-l66')));
      final y63b = t.getTopLeft(find.byKey(const ValueKey('nk-proc-lot-l63b')));
      expect(y66.dy, lessThan(y63b.dy));
    });

    testWidgets('Các bước: người, ngày, việc, lô ở bước; sheet mở lô', (
      t,
    ) async {
      await pumpNk(
        t,
        initialLocation: ImportRoutes.processPath,
        setup: (api) => api.settingsData = settings,
      );
      await tapSegment(t, 'nk-proc-seg', 'Các bước');
      expect(find.text('Admin · khoảng 3 ngày · 2 việc'), findsOneWidget);
      expect(find.text('khoảng 3 ngày · 1 việc'), findsOneWidget);
      expect(find.text('2 lô'), findsOneWidget);
      await tapKey(t, 'nk-proc-step-s3');
      expect(find.text('LÔ Ở BƯỚC NÀY · 2'), findsOneWidget);
      expect(find.text('Ngày xuất cảng (ETD)'), findsOneWidget);
      await tapKey(t, 'nk-proc-step-lot-l64');
      expect(lastRouter.state.matchedLocation, '/import/process/l64');
    });

    testWidgets('không quyền đọc: khoá', (t) async {
      await pumpNk(
        t,
        initialLocation: ImportRoutes.processPath,
        perms: const NkPerms(read: false, write: false),
      );
      expect(find.text('Chưa có quyền xem Nhập khẩu'), findsOneWidget);
    });
  });

  group('Sửa quy trình (nk-process-edit · nk-step-edit · nk-proc-reset)', () {
    Future<FakeNkApi> open(WidgetTester t, {Object? failNext}) async {
      final api = await pumpNk(
        t,
        initialLocation: ImportRoutes.processPath,
        perms: editPerms,
        setup: (api) {
          api.settingsData = settings;
          api.failNext = failNext;
        },
      );
      // Header sạch (09/12/2026): "Sửa" ở đầu nhóm Các bước.
      await tapSegment(t, 'nk-proc-seg', 'Các bước');
      await tapKey(t, 'nk-proc-edit');
      expect(lastRouter.state.matchedLocation, ImportRoutes.processEditPath);
      return api;
    }

    testWidgets('sửa bước, thêm việc, đổi chỗ, VAT → PUT đủ quy trình', (
      t,
    ) async {
      final api = await open(t);
      expect(filled(t, 'nk-pe-save').onPressed, isNull);
      await tapKey(t, 'nk-pe-vat');
      expect(filled(t, 'nk-pe-save').onPressed, isNotNull);

      await tapKey(t, 'nk-pe-step-0');
      expect(find.text('Bước 1'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('nk-se-name-input')),
        'Đặt hàng, ký hợp đồng',
      );
      await t.pump();
      await tapKey(t, 'nk-se-doc-add');
      await t.enterText(
        find.byKey(const ValueKey('nk-se-doc-input')),
        'Packing List',
      );
      await t.pump();
      await t.tap(find.text('Thêm'));
      await t.pumpAndSettle();
      expect(find.text('VIỆC CẦN LÀM · 3'), findsOneWidget);
      await tapKey(t, 'nk-se-down');
      expect(find.text('Bước 2'), findsOneWidget);
      // Đóng sheet (kéo xuống / chạm nền) — chữ đã ghi về bản nháp.
      await t.tapAt(const Offset(195, 20));
      await t.pumpAndSettle();
      expect(find.text('Đặt hàng, ký hợp đồng'), findsOneWidget);

      await tapKey(t, 'nk-pe-save');
      final body = api.settingsSaves.single;
      expect(body['vat_into_cost'], isFalse);
      final p = (body['process']! as List).cast<Map<String, Object?>>();
      expect(p.map((s) => s['id']), ['s3', 's1']);
      expect(p[1]['name'], 'Đặt hàng, ký hợp đồng');
      expect(p[1]['docs'], [
        'Tạo lô trên phần mềm',
        'Sale Contract',
        'Packing List',
      ]);
      expect(lastRouter.state.matchedLocation, ImportRoutes.processPath);
    });

    testWidgets('tên trống: Lưu mờ + lỗi dưới bước; 422 hiện dưới bước', (
      t,
    ) async {
      final api = await open(
        t,
        failNext: const ValidationException(
          'Dữ liệu không hợp lệ.',
          errors: {
            'process.1.days': ['Số ngày dự kiến không được lớn hơn 365.'],
          },
        ),
      );
      await tapKey(t, 'nk-pe-step-0');
      await t.enterText(find.byKey(const ValueKey('nk-se-name-input')), ' ');
      await t.pump();
      expect(find.text('Mỗi bước cần có tên.'), findsWidgets);
      await t.enterText(find.byKey(const ValueKey('nk-se-name-input')), 'Đặt');
      await t.pump();
      await t.tapAt(const Offset(195, 20));
      await t.pumpAndSettle();
      expect(filled(t, 'nk-pe-save').onPressed, isNotNull);

      await tapKey(t, 'nk-pe-save');
      expect(api.settingsSaves, hasLength(1));
      expect(lastRouter.state.matchedLocation, ImportRoutes.processEditPath);
      expect(
        find.text('Số ngày dự kiến không được lớn hơn 365.'),
        findsOneWidget,
      );
    });

    testWidgets('xoá bước (còn một bước thì khoá)', (t) async {
      await open(t);
      await tapKey(t, 'nk-pe-step-1');
      await tapKey(t, 'nk-se-delete');
      expect(find.byKey(const ValueKey('nk-pe-step-1')), findsNothing);
      expect(find.text('1 BƯỚC · KHOẢNG 3 NGÀY'), findsOneWidget);
      await tapKey(t, 'nk-pe-step-0');
      final del = t.widget<OutlinedButton>(
        find.byKey(const ValueKey('nk-se-delete')),
      );
      expect(del.onPressed, isNull);
    });

    testWidgets('Về quy trình mẫu: hỏi lại rồi gửi process: null', (t) async {
      final api = await open(t);
      await tapKey(t, 'nk-pe-reset');
      expect(find.text('Về quy trình mẫu?'), findsOneWidget);
      expect(
        find.textContaining('2 bước đang sửa thay bằng quy trình mẫu.'),
        findsOneWidget,
      );
      await t.tap(find.text('Huỷ'));
      await t.pumpAndSettle();
      expect(api.settingsSaves, isEmpty);

      await tapKey(t, 'nk-pe-reset');
      await t.tap(find.text('Về mẫu'));
      await t.pumpAndSettle();
      expect(api.settingsSaves.single, {
        'vat_into_cost': true,
        'process': null,
      });
      expect(lastRouter.state.matchedLocation, ImportRoutes.processPath);
    });

    testWidgets('không có nk.settings: màn sửa khoá', (t) async {
      await pumpNk(t, initialLocation: ImportRoutes.processEditPath);
      expect(find.text('Chưa có quyền sửa quy trình'), findsOneWidget);
    });
  });

  test('menu: Quy trình có khoá, nhãn tab, icon, route dưới /import', () {
    final spec = appItemSpecs['nk_process']!;
    expect(spec.routeName, ImportRoutes.process);
    expect(spec.label, 'Quy trình nhập khẩu');
    expect(tabLabels['import.process'], 'Quy trình');
    expect(tabIcons['import.process'], OmniFillIcons.listChecks);
    expect(tabIconsLine['import.process'], OmniLineIcons.listChecks);
    final routes = const ImportModule().routes();
    final names = routes.map((r) => r.name).toList();
    // Sửa quy trình khai TRƯỚC Quy trình (`edit` không thành `:lotId`).
    expect(
      names.indexOf(ImportRoutes.processEdit),
      lessThan(names.indexOf(ImportRoutes.process)),
    );
    final r = routes.singleWhere((r) => r.name == ImportRoutes.process);
    expect(r.path, '/import/process');
    expect(r.children.single.name, 'import.process.lot');
    final edit = routes.singleWhere((r) => r.name == ImportRoutes.processEdit);
    expect(
      edit.access.isSatisfiedBy(AccessPolicy({'nk.read', 'kho.read'})),
      isFalse,
    );
    expect(
      edit.access.isSatisfiedBy(
        AccessPolicy({'nk.read', 'kho.read', 'nk.settings'}),
      ),
      isTrue,
    );
  });
}
