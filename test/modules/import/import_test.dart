import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_rail.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/import_module.dart';
import 'package:omni_app/modules/import/routes.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/inventory_module.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

import 'nk_fakes.dart';

/// Nhập khẩu NK-1 (artifact 07/12/2026): Theo dõi lô hàng, Chi tiết lô, Cược
/// vỏ container, menu 10 mục / 4 nhóm. Thanh toán lô + Sửa khoản + Lịch sử ở
/// `nk_pay_page_test.dart`.
void main() {
  String statOf(WidgetTester t, String key) => t
      .widget<Text>(
        find
            .descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(Text),
            )
            .first,
      )
      .data!;

  group('Theo dõi lô hàng', () {
    testWidgets('Đang về theo ETA; trễ ghi "trễ N ngày"; lô cũ ẩn', (t) async {
      await pumpNk(t);
      expect(find.text('Theo dõi lô hàng'), findsOneWidget);
      expect(find.text('ĐANG VỀ · 3 LÔ'), findsOneWidget);
      expect(find.text('28/11 · trễ 2 ngày'), findsOneWidget);
      // Nhãn trễ vẫn ghi tên chặng (artifact), không thay bằng "Trễ hẹn".
      expect(find.byKey(const ValueKey('nk-row-stage-l63b')), findsOneWidget);
      expect(find.text('Về cảng'), findsWidgets);
      expect(find.text('Chưa có ngày về'), findsOneWidget);
      // Không tàu / container → "Đại lý: …"; có tàu → tàu · container.
      expect(
        find.text('Kyushu Musical · 12 cây · Đại lý: Sao Mai'),
        findsOneWidget,
      );
      expect(
        find.text('Tokyo Gakki · 54 cây · WAN HAI 316 · TGHU 812 004 1'),
        findsOneWidget,
      );
      final y63b = t.getTopLeft(find.text('EP 63B')).dy;
      final y64 = t.getTopLeft(find.text('EP 64')).dy;
      final y66 = t.getTopLeft(find.text('EP 66')).dy;
      expect(y63b < y64 && y64 < y66, isTrue);
      expect(find.text('EP 50'), findsNothing);
      await tapKey(t, 'nk-track-more');
      expect(find.text('EP 50'), findsOneWidget);
    });

    testWidgets('lô đã về: Cần chốt lại / Đã chốt; tiền cùng hàng vạch chặng', (
      t,
    ) async {
      await pumpNk(t);
      expect(find.text('về 20/11'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nk-row-close-l63')),
          matching: find.text('Cần chốt lại'),
        ),
        findsOneWidget,
      );
      expect(find.text('Còn trả 1.250.000 ¥'), findsOneWidget);
      await tapKey(t, 'nk-track-more');
      expect(find.text('Đã chốt'), findsOneWidget);
    });

    testWidgets('chip chặng lọc và đếm đúng', (t) async {
      await pumpNk(t);
      expect(find.bySemanticsLabel('Tất cả, 3'), findsOneWidget);
      expect(find.bySemanticsLabel('Trên tàu, 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Thông quan, 0'), findsOneWidget);
      await tapKey(t, 'nk-stage-on_board');
      expect(find.text('EP 64'), findsOneWidget);
      expect(find.text('EP 63B'), findsNothing);
      expect(find.text('EP 63'), findsNothing);
    });

    testWidgets('thẻ tổng; chạm số để lọc, Bỏ lọc trả lại', (t) async {
      await pumpNk(t);
      expect(find.text('66 cây'), findsOneWidget);
      expect(statOf(t, 'nk-total-late'), '1 lô');
      expect(statOf(t, 'nk-total-close'), '1 lô');
      expect(statOf(t, 'nk-total-owing'), '1 lô');
      await tapKey(t, 'nk-total-late');
      expect(find.text('TRỄ HẸN · 1 LÔ'), findsOneWidget);
      expect(find.text('EP 63B'), findsOneWidget);
      expect(find.text('EP 64'), findsNothing);
      await tapKey(t, 'nk-total-owing');
      expect(find.text('EP 64'), findsOneWidget);
      expect(find.text('EP 63B'), findsNothing);
      await tapKey(t, 'nk-quick-clear');
      expect(find.text('ĐANG VỀ · 3 LÔ'), findsOneWidget);
    });

    testWidgets('không quyền: báo, không gọi API', (t) async {
      await pumpNk(t, perms: const NkPerms(read: false, write: false));
      expect(find.text('Chưa có quyền xem lô nhập khẩu'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-track-total')), findsNothing);
    });
  });

  group('Chi tiết lô', () {
    Future<FakeNkApi> openLot(
      WidgetTester t, {
      NkPerms perms = fullNkPerms,
      bool failProc = false,
      String code = 'EP 64',
      List<MoneyAccount> accounts = FakeKhoApi.twoAccounts,
    }) async {
      final api = await pumpNk(
        t,
        perms: perms,
        failProc: failProc,
        accounts: accounts,
      );
      await t.tap(find.text(code));
      await t.pumpAndSettle();
      expect(find.text('Lô $code'), findsOneWidget);
      return api;
    }

    testWidgets('số chính, nhãn web, Thanh toán lô "dự kiến", phí DV HQ', (
      t,
    ) async {
      await openLot(t);
      expect(find.text('Còn trả NCC'), findsOneWidget);
      expect(find.text('1.250.000 ¥'), findsOneWidget);
      expect(find.text('Tỉ lệ tạm tính'), findsOneWidget);
      expect(find.text('Việc đã xong'), findsOneWidget);
      expect(find.text('4 khoản · 1 dự kiến'), findsOneWidget);
      expect(find.text('5.000.000đ · Đã trả'), findsOneWidget);
      expect(find.text('24/11 · 06/12 · —'), findsOneWidget);
      expect(find.text('54 · đặt trước 3'), findsOneWidget);
      // Trên tàu: chưa nhận hàng được → không có nút đáy.
      expect(find.byKey(const ValueKey('nk-lot-receive')), findsNothing);
    });

    testWidgets('quy trình gọn: bước hiện tại + việc sót; "Cả N bước" mở đủ', (
      t,
    ) async {
      final api = await openLot(t);
      expect(find.text('BƯỚC 2 · XUẤT CẢNG NHẬT'), findsOneWidget);
      expect(find.text('Sót · bước 1'), findsOneWidget);
      expect(find.text('Tạo lô trên phần mềm'), findsNothing);
      // Việc sót tick được ngay.
      await t.tap(find.text('Sale Contract'));
      await t.pumpAndSettle();
      expect(api.procs, [('l64', 's1|Sale Contract', true)]);
      await tapKey(t, 'nk-lot-proc-all');
      expect(find.text('Tạo lô trên phần mềm'), findsOneWidget);
      expect(find.text('THU GỌN'), findsNothing);
      expect(find.text('Thu gọn'), findsOneWidget);
    });

    testWidgets('đổi chặng: không có Đã về kho', (t) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-lot-stage');
      expect(find.byKey(const ValueKey('nk-lot-stage-received')), findsNothing);
      await t.tap(find.byKey(const ValueKey('nk-lot-stage-at_port')));
      await t.pumpAndSettle();
      expect(api.ships.single.$2, {'stage': 'at_port'});
    });

    testWidgets('Container · seal ghép: chọn Số seal → gửi seal', (t) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-lot-container');
      await t.tap(find.byKey(const ValueKey('nk-lot-pick-seal')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('nk-lot-input-seal')),
        'SL-778',
      );
      await t.pump();
      await t.tap(find.text('Lưu'));
      await t.pumpAndSettle();
      expect(api.ships.single.$2, {'seal': 'SL-778'});
      expect(find.text('TGHU 812 004 1 · SL-778'), findsOneWidget);
    });

    testWidgets('Ghi chú: gửi `note` của hành trình', (t) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-lot-note');
      await t.enterText(
        find.byKey(const ValueKey('nk-lot-input-note')),
        'Kéo cont sáng thứ Hai',
      );
      await t.pump();
      await t.tap(find.text('Lưu'));
      await t.pumpAndSettle();
      expect(api.ships.single.$2, {'note': 'Kéo cont sáng thứ Hai'});
      expect(find.text('Kéo cont sáng thứ Hai'), findsOneWidget);
    });

    testWidgets('Đại lý · cảng: đại lý ngừng dùng không hiện để chọn', (
      t,
    ) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-lot-forwarder');
      await t.tap(find.byKey(const ValueKey('nk-lot-pick-forwarder_id')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('nk-lot-fwd-f2')), findsNothing);
      await t.tap(find.byKey(const ValueKey('nk-lot-fwd-none')));
      await t.pumpAndSettle();
      expect(api.ships.single.$2, {'forwarder_id': null});
    });

    testWidgets('ghi lỗi: ở lại màn, báo lỗi', (t) async {
      await openLot(t, failProc: true);
      await t.tap(find.text('Sale Contract'));
      await t.pumpAndSettle();
      expect(find.text('Lô EP 64'), findsOneWidget);
      expect(find.text('Không lưu được. Thử lại sau.'), findsOneWidget);
    });

    testWidgets('chỉ xem: "Chưa có" xám, không tick, không thêm cược', (
      t,
    ) async {
      final api = await openLot(
        t,
        perms: const NkPerms(read: true, write: false),
      );
      expect(find.text('Thêm'), findsNothing);
      expect(find.text('Chưa có'), findsWidgets);
      expect(find.byKey(const ValueKey('nk-deposit-add')), findsNothing);
      await t.tap(find.text('Sale Contract'));
      await t.pumpAndSettle();
      expect(api.procs, isEmpty);
    });

    testWidgets('lô Về cảng: "Nhập kho" báo chưa tới chặng Đang thông quan', (
      t,
    ) async {
      await openLot(t, code: 'EP 63B');
      expect(
        find.text('Cược vỏ container'),
        findsNothing,
        reason: 'không tiền',
      );
      await tapKey(t, 'nk-lot-receive');
      expect(find.text('Chưa nhập kho được · EP 63B'), findsOneWidget);
      expect(find.textContaining('Đang thông quan'), findsWidgets);
      expect(find.byKey(const ValueKey('nk-recv-save')), findsNothing);
      expect(lastRouter.state.matchedLocation, '/t/l63b');
    });

    testWidgets('lô Đang thông quan: nút đáy "Nhập kho" → màn Nhập kho', (
      t,
    ) async {
      final api = await pumpNk(t);
      api.byId['l63b'] = copyLot(api.byId['l63b']!, stage: NkStage.clearing);
      await t.tap(find.text('EP 63B'));
      await t.pumpAndSettle();
      await tapKey(t, 'nk-lot-receive');
      expect(find.byKey(const ValueKey('nk-recv-save')), findsOneWidget);
      expect(lastRouter.state.matchedLocation, '/t/l63b/receive');
    });

    testWidgets('lô Về cảng thiếu kho.write: không có nút nhận hàng', (
      t,
    ) async {
      await openLot(
        t,
        code: 'EP 63B',
        perms: const NkPerms(read: true, write: true),
      );
      expect(find.byKey(const ValueKey('nk-lot-receive')), findsNothing);
    });

    testWidgets('băng "Lô cần chốt lại giá vốn" + lý do', (t) async {
      final api = await pumpNk(t);
      expect(api.byId['l63']!.reclose, isNotNull);
      await t.tap(find.text('EP 63'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('nk-lot-reclose')), findsOneWidget);
      expect(
        find.textContaining('Hoàn cược vỏ container bị trừ'),
        findsOneWidget,
      );
    });
  });

  group('Cược vỏ container', () {
    Future<FakeNkApi> openLot(
      WidgetTester t, {
      NkPerms perms = fullNkPerms,
      List<MoneyAccount> accounts = FakeKhoApi.twoAccounts,
    }) async {
      final api = await pumpNk(t, perms: perms, accounts: accounts);
      await t.tap(find.text('EP 64'));
      await t.pumpAndSettle();
      return api;
    }

    testWidgets('nhãn Chờ hoàn', (t) async {
      await openLot(t);
      expect(find.text('Chờ hoàn'), findsOneWidget);
      expect(find.text('Chưa hoàn'), findsNothing);
    });

    testWidgets('Ghi tiền cược: bắt chọn tài khoản khi công ty có tài khoản', (
      t,
    ) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-deposit-add');
      expect(find.text('Ghi tiền cược'), findsWidgets);
      expect(filled(t, 'nk-deposit-save').onPressed, isNull);
      await t.tap(find.byKey(const ValueKey('nk-deposit-amount')));
      await t.pumpAndSettle();
      await typeMoney(t, '8000000');
      expect(find.text('Ghi tiền cược · 8.000.000đ'), findsOneWidget);
      expect(
        filled(t, 'nk-deposit-save').onPressed,
        isNull,
        reason: 'hai tài khoản, chưa chọn',
      );
      await t.tap(find.byKey(const ValueKey('nk-deposit-account')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nk-deposit-account-a1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nk-deposit-save')));
      await t.pumpAndSettle();
      expect(api.deposits.single, (
        'l64',
        8000000,
        '2026-11-30',
        'Sao Mai',
        'a1',
      ));
      expect(find.byKey(const ValueKey('nk-deposit-d2')), findsOneWidget);
    });

    testWidgets('Ghi tiền cược: một tài khoản thì chọn sẵn', (t) async {
      final api = await openLot(
        t,
        accounts: const [MoneyAccount(id: 'a9', name: 'VCB công ty')],
      );
      await tapKey(t, 'nk-deposit-add');
      expect(find.text('VCB công ty'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nk-deposit-amount')));
      await t.pumpAndSettle();
      await typeMoney(t, '1000000');
      await t.tap(find.byKey(const ValueKey('nk-deposit-save')));
      await t.pumpAndSettle();
      expect(api.deposits.single.$5, 'a9');
    });

    testWidgets('Ghi tiền cược: 422 hiện dưới đúng ô, khay ở lại', (t) async {
      final api = await openLot(t);
      api.failNext = const ValidationException(
        'Dữ liệu không hợp lệ.',
        errors: {
          'account_id': ['Tài khoản này đã ngừng dùng.'],
        },
      );
      await tapKey(t, 'nk-deposit-add');
      await t.tap(find.byKey(const ValueKey('nk-deposit-amount')));
      await t.pumpAndSettle();
      await typeMoney(t, '1000000');
      await t.tap(find.byKey(const ValueKey('nk-deposit-account')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nk-deposit-account-a2')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nk-deposit-save')));
      await t.pumpAndSettle();
      expect(find.text('Tài khoản này đã ngừng dùng.'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-deposit-save')), findsOneWidget);
      expect(api.deposits, isEmpty);
    });

    testWidgets(
      'Ghi hoàn: Bị trừ → phần trừ thành Phí trừ cược; bắt tài khoản',
      (t) async {
        final api = await openLot(t);
        await tapKey(t, 'nk-deposit-d1');
        expect(find.text('Ghi hoàn · 5.000.000đ'), findsOneWidget);
        await tapSegment(t, 'nk-return-mode', 'Bị trừ');
        await typeMoney(t, '4500000', clear: 7);
        expect(
          find.text('Bị trừ 500.000đ thành Phí trừ cược vỏ container'),
          findsOneWidget,
        );
        expect(
          filled(t, 'nk-return-save').onPressed,
          isNull,
          reason: 'số nhận > 0 mà chưa chọn tài khoản nhận lại',
        );
        await t.tap(find.byKey(const ValueKey('nk-return-account')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('nk-return-account-a1')));
        await t.pumpAndSettle();
        await tapKey(t, 'nk-return-reason');
        await t.enterText(find.byType(TextField).last, 'Vệ sinh vỏ');
        await t.tap(find.text('Xong'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('nk-return-save')));
        await t.pumpAndSettle();
        expect(api.returns.single, (
          'd1',
          4500000,
          '2026-11-30',
          'a1',
          'Vệ sinh vỏ',
        ));
        expect(find.text('Đã hoàn'), findsOneWidget);
      },
    );

    testWidgets('Ghi hoàn 0đ: không cần tài khoản; quá số cược báo dưới số', (
      t,
    ) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-deposit-d1');
      await t.tap(find.byKey(const ValueKey('nk-return-amount')));
      await t.pumpAndSettle();
      await typeMoney(t, '9000000', clear: 7);
      expect(find.text('Số nhận lại không quá số cược.'), findsOneWidget);
      expect(find.text('Ghi hoàn · 5.000.000đ'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nk-return-amount')));
      await t.pumpAndSettle();
      await typeMoney(t, '0', clear: 7);
      expect(find.byKey(const ValueKey('nk-return-account')), findsNothing);
      await t.tap(find.byKey(const ValueKey('nk-return-save')));
      await t.pumpAndSettle();
      expect(api.returns.single.$2, 0);
      expect(api.returns.single.$4, isNull);
    });

    testWidgets('Xoá cược: hỏi lại nêu số tiền', (t) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-deposit-d1');
      await tapKey(t, 'nk-deposit-delete');
      expect(find.text('Xoá khoản cược 5.000.000đ?'), findsOneWidget);
      expect(find.text('Sao Mai · EP 64 · chờ hoàn'), findsOneWidget);
      await t.tap(find.text('Xoá').last);
      await t.pumpAndSettle();
      expect(api.deleted, ['d1']);
      expect(find.text('Lô chưa có cược.'), findsOneWidget);
    });

    testWidgets('ghi được việc nhưng thiếu kho.cost: không thêm, không hoàn', (
      t,
    ) async {
      await openLot(t, perms: const NkPerms(read: true, write: true));
      expect(find.byKey(const ValueKey('nk-deposit-add')), findsNothing);
      await tapKey(t, 'nk-deposit-d1');
      expect(find.text('Ghi hoàn'), findsNothing);
    });
  });

  group('Lô hàng mới (NK-2: form đủ ô)', () {
    testWidgets(
      'mã + NCC (ẩn NCC ngừng, điền sẵn tỉ lệ/điều kiện) → tạo, mở lô',
      (t) async {
        final api = await pumpNk(t);
        await t.tap(find.byKey(const ValueKey('nk-track-new')));
        await t.pumpAndSettle();
        final save = find.byKey(const ValueKey('nk-lot-save'));
        expect(t.widget<FilledButton>(save).onPressed, isNull);
        await t.tap(find.byKey(const ValueKey('nk-lot-code')));
        await t.pumpAndSettle();
        await t.enterText(
          find.byKey(const ValueKey('nk-lot-code-input')),
          ' EP 68 ',
        );
        await t.pump();
        await t.tap(find.text('Xong'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('nk-lot-supplier')));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('nk-lot-supplier-s2')), findsNothing);
        await t.tap(find.byKey(const ValueKey('nk-lot-supplier-s1')));
        await t.pumpAndSettle();
        expect(find.text('210,00 đ/¥'), findsOneWidget);
        expect(find.text('FOB · giao lên tàu ở cảng Nhật'), findsOneWidget);
        expect(find.text('Osaka'), findsOneWidget);
        await t.tap(save);
        await t.pumpAndSettle();
        final body = api.created.single;
        expect(body['code'], 'EP 68');
        expect(body['supplier_id'], 's1');
        expect(body['rate'], 210);
        expect(body['inco'], 'FOB');
        expect(body['inco_place'], 'Osaka');
        expect(body['ordered_at'], '2026-11-30');
        expect(body['items'], isEmpty);
        expect(body.containsKey('presale_mode'), isFalse);
        expect(body.containsKey('vat_into_cost'), isFalse);
        expect(find.text('Lô EP 68'), findsOneWidget);
      },
    );

    testWidgets('"Tạo đơn mua từ NCC" (NK-4): ?supplier= điền sẵn NCC', (
      t,
    ) async {
      await pumpNk(t, initialLocation: '/import/lots/new?supplier=s1');
      expect(find.text('Tokyo Gakki'), findsOneWidget);
      expect(find.text('210,00 đ/¥'), findsOneWidget);
      expect(find.text('Osaka'), findsOneWidget);
    });

    testWidgets('NCC ngừng giao dịch: không điền sẵn', (t) async {
      await pumpNk(t, initialLocation: '/import/lots/new?supplier=s2');
      expect(find.text('Ngừng'), findsNothing);
      expect(find.text('210,00 đ/¥'), findsNothing);
    });

    testWidgets('thiếu kho.write: không có nút +', (t) async {
      await pumpNk(t, perms: const NkPerms(read: true, write: true));
      expect(find.byKey(const ValueKey('nk-track-new')), findsNothing);
    });
  });

  test('Nhà cung cấp (NK-4): hồ sơ + Chi tiết lô dưới /import/suppliers', () {
    final r = const ImportModule().routes().singleWhere(
      (r) => r.name == ImportRoutes.suppliers,
    );
    expect(r.path, '/import/suppliers');
    final detail = r.children.single;
    expect(detail.name, ImportRoutes.supplier);
    expect(detail.path, ':supplierId');
    expect(detail.children.single.name, 'import.suppliers.lot');
    expect(detail.children.single.path, ':lotId');
  });

  group('Menu Nhập khẩu (nk-menu)', () {
    const module = ImportModule();
    const inv = InventoryModule();
    final manifest = AppManifest(
      shell: true,
      apps: const [
        ManifestApp(
          key: 'import',
          name: 'Nhập khẩu',
          order: 4,
          enabled: true,
          items: [
            ManifestItem('nk_track'),
            ManifestItem('nk_process'),
            ManifestItem('nk_lots'),
            ManifestItem('nk_suppliers'),
            ManifestItem('nk_costs'),
            ManifestItem('nk_partners'),
            ManifestItem('nk_reports'),
            ManifestItem('nk_forwarders'),
            ManifestItem('nk_customs'),
            ManifestItem('nk_shipping'),
            ManifestItem('nk_fx', group: 'reports'),
            ManifestItem('nk_supplier_report', group: 'reports'),
          ],
        ),
      ],
    );

    AppShellLayout layout(Set<String> perms) {
      final policy = AccessPolicy(perms);
      final entries = [...module.navEntries(), ...inv.navEntries()];
      final routes = [...module.routes(), ...inv.routes()];
      return buildAppShellLayout(
        manifest: manifest,
        declared: entries,
        visible: [
          for (final e in entries)
            if (e.access.isSatisfiedBy(policy)) e,
        ],
        routes: {for (final r in routes) r.name: r},
        allowed: (r) => r.access.isSatisfiedBy(policy),
        supports: (_) => true,
      );
    }

    test('Bản Chính: bốn mục phẳng khi có kho.cost; mục cũ không vào menu', () {
      final app = layout({'nk.read', 'kho.read', 'kho.cost'}).apps.single;
      expect(app.all.map((i) => i.key), [
        'nk_lots',
        'nk_costs',
        'nk_partners',
        'nk_reports',
      ]);
      expect(app.all.any((i) => i.isWeb), isFalse);
      expect(app.reports, isEmpty);
      final byKey = {for (final i in app.all) i.key: i};
      expect(byKey['nk_lots']?.entry.routeName, 'import.lots');
      expect(byKey['nk_costs']?.entry.routeName, 'import.costs');
      expect(byKey['nk_partners']?.entry.routeName, 'import.partners');
      expect(byKey['nk_reports']?.entry.routeName, 'import.reports');
      expect(app.all.map((i) => i.entry.label), [
        'Lô hàng',
        'Chi phí lô',
        'Đối tác',
        'Báo cáo',
      ]);
      final rail = railEntriesOf(app);
      expect(rail.map((e) => e.key), [
        'nk_lots',
        'nk_costs',
        'nk_partners',
        'nk_reports',
      ]);
    });

    test('Đối tác / Báo cáo: hồ sơ đại lý và lô của Tỉ giá khai trước :id', () {
      final routes = {for (final r in module.routes()) r.name: r};
      final partners = routes[ImportRoutes.partners]!;
      expect(partners.path, '/import/partners');
      expect(partners.children.map((r) => r.path), [
        'fwd/:fwdId',
        ':supplierId',
      ]);
      expect(
        partners.children.first.children.single.name,
        'import.partners.fwd.lot',
      );
      expect(
        partners.children.last.children.single.name,
        'import.partners.lot',
      );
      final reports = routes[ImportRoutes.reports]!;
      expect(reports.path, '/import/reports');
      expect(reports.children.map((r) => r.path), ['lots', ':supplierId']);
      expect(
        reports.children.first.children.single.name,
        'import.reports.fx.lot',
      );
      expect(reports.children.last.children.single.name, 'import.reports.lot');
      // Route cũ vẫn mở được (link cũ, thông báo).
      for (final n in [
        ImportRoutes.track,
        ImportRoutes.suppliers,
        ImportRoutes.forwarders,
        ImportRoutes.customs,
        ImportRoutes.shipping,
        ImportRoutes.fx,
        ImportRoutes.supplierReport,
      ]) {
        expect(routes[n], isNotNull, reason: n);
      }
    });

    test('báo cáo: con mở dưới nhánh (giữ tab)', () {
      final routes = {for (final r in module.routes()) r.name: r};
      expect(routes[ImportRoutes.shipping]?.path, '/import/shipping');
      expect(
        routes[ImportRoutes.shipping]?.children.single.name,
        'import.shipping.lot',
      );
      expect(routes[ImportRoutes.fx]?.path, '/import/fx');
      expect(routes[ImportRoutes.fx]?.children.single.name, 'import.fx.lot');
      final sup = routes[ImportRoutes.supplierReport]!;
      expect(sup.path, '/import/supplier-report');
      expect(sup.children.single.name, ImportRoutes.supplierReportSupplier);
      expect(sup.children.single.path, ':supplierId');
      expect(
        sup.children.single.children.single.name,
        'import.supplierReport.lot',
      );
    });

    test('thiếu kho.cost: ẩn Chi phí lô + Báo cáo; không mục nào mở web', () {
      final app = layout({'nk.read', 'kho.read'}).apps.single;
      expect(app.items.map((i) => i.key), ['nk_lots', 'nk_partners']);
      expect(app.reports, isEmpty);
      expect(app.all.any((i) => i.isWeb), isFalse);
    });

    test(
      'thiếu nk.read: còn Lô hàng + Đối tác; không quyền gì: không ứng dụng',
      () {
        final kho = layout({'kho.read'}).apps.single;
        expect(kho.items.map((i) => i.key), ['nk_lots', 'nk_partners']);
        expect(layout(const {}).apps, isEmpty);
      },
    );
  });
}
