import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/device/barcode_camera.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/domain/nk_lot_ops.dart';
import 'package:omni_app/modules/import/import_module.dart';
import 'package:omni_app/modules/import/routes.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';

import '../../support/fake_barcode_camera.dart';
import 'nk_fakes.dart';

/// NK-3 (artifact nk-receive · nk-lot-more · nk-rcvdate · nk-reopen ·
/// nk-lot-undo · nk-pre-edit · nk-presale · nk-lot-files · nk-print ·
/// nk-close · nk-close-override, duyệt 07/12/2026) + sửa điều hướng tab Lô
/// hàng.
void main() {
  group('Phép tính (domain)', () {
    test('thân Nhập kho: chỉ cây tích; serial chỉ khi đổi; cây thừa', () {
      final lot = fakeKhoLots['l63b']!;
      final picked = nkReceiveDefaults(lot);
      picked['b2'] = picked['b2']!.copyWith(on: false);
      picked['b1'] = picked['b1']!.copyWith(serial: '4410039');
      final body = nkReceiveBody(
        lot: lot,
        picked: picked,
        date: '2026-11-30',
        extras: const [
          NkReceiveExtra(model: 'UX3', yen: 135000, note: ' Tanaka '),
        ],
        fallbackKind: 'k-up',
      );
      expect(body['date'], '2026-11-30');
      expect(body['items'], [
        {'iid': 'b1', 'model': null, 'serial': '4410039'},
      ]);
      expect((body['extras']! as List).single, {
        'kind_id': 'k-up',
        'brand': null,
        'model': 'UX3',
        'serial': null,
        'fx': 135000,
        'note': 'Tanaka',
      });
      expect(
        nkReceiveLabel(count: 2, missing: 1, supplementary: false),
        'Nhập kho 2 cây · báo thiếu 1',
      );
      expect(
        nkReceiveLabel(count: 1, missing: 1, supplementary: true),
        'Nhập kho 1 cây',
      );
    });

    test('tìm bỏ dấu + "chỉ cây chưa xác nhận"', () {
      final lot = fakeKhoLots['l63b']!;
      final open = nkReceiveOpen(lot);
      final picked = nkReceiveDefaults(lot)
        ..['b2'] = const NkReceivePick(on: false, model: 'KS-2F', serial: '');
      expect(nkReceiveShown(open, picked, q: 'ks').map((i) => i.iid), ['b2']);
      expect(nkReceiveShown(open, picked, onlyOpen: true).map((i) => i.iid), [
        'b2',
      ]);
    });

    test('gửi được: không sau hôm nay; lần đầu có hàng mới thì được', () {
      final lot = fakeKhoLots['l63b']!;
      bool ready(String date, int chosen) => nkReceiveReady(
        lot: lot,
        date: date,
        today: '2026-11-30',
        chosen: chosen,
        extras: 0,
      );
      expect(ready('2026-11-30', 1), isTrue);
      expect(ready('2026-12-01', 1), isFalse);
      expect(ready('2026-11-30', 0), isFalse);
      expect(nkReceiveBeforeEtd(lot, '2026-11-10'), isTrue);
      expect(nkInLockedMonth('2026-10-31', '2026-10'), isTrue);
      expect(nkInLockedMonth('2026-11-01', '2026-10'), isFalse);
      expect(
        nkLockedText('2026-10'),
        'Sổ đã khóa đến hết tháng 10/2026. Nhờ admin mở khóa ở Tài chính › '
        'Khóa sổ nếu cần sửa.',
      );
    });

    test('chốt giá vốn: tạm, gợi ý = chi phí, tỉ lệ khác, chặn', () {
      final lot = fakeKhoLots['l63']!;
      final at = nkCloseCalc(lot, 212.5);
      expect(at.recYen, 320000);
      expect(at.provisional, 67200000); // 320.000 ¥ × 210
      expect(at.next, 68000000); // đúng tỉ lệ gợi ý → bằng chi phí
      expect(at.diff, 800000);
      expect(nkCloseCalc(lot, 215).next, 68800000);
      expect(nkCloseDefaultRate(lot), 212.5);
      expect(nkCloseBlocked(lot), isFalse);
      const owe = KhoLot(
        id: 'x',
        status: 'received',
        totals: KhoLotTotals(dueYen: 5000),
      );
      const noVnd = KhoLot(
        id: 'y',
        status: 'received',
        totals: KhoLotTotals(yenWithoutVnd: 1),
      );
      expect(nkCloseBlocked(owe), isTrue);
      expect(nkCloseBlocked(noVnd), isTrue);
      expect(nkParseRate('212,50'), 212.5);
      expect(nkParseRate('212.5'), 212.5);
      expect(nkParseRate('1.212,5'), 1212.5);
      // Chốt 07/12: "168.52" là thập phân; "1.234" là phân nhóm nghìn.
      expect(nkParseRate('168.52'), 168.52);
      expect(nkParseRate('168.5'), 168.5);
      expect(nkParseRate('1.234'), 1234);
      expect(nkParseRate('1.234.567'), 1234567);
      expect(nkParseRate('abc'), isNull);
    });

    test('mở bán trước: bỏ một người khỏi "mọi sale"; tích lại đủ = rỗng', () {
      const all = ['a', 'b', 'c'];
      final off = nkTogglePresaleSale(const [], all, 'b', false);
      expect(off, ['a', 'c']);
      expect(nkTogglePresaleSale(off, all, 'b', true), isEmpty);
      expect(nkPresaleChecked(const [], 'z'), isTrue);
      expect(nkPresaleChecked(off, 'b'), isFalse);
    });

    test('bản in: kết quả từng cây, dòng tổng, cột theo loại', () {
      final lot = fakeKhoLots['l63']!;
      final count = nkPrintTable(lot, NkPrintMode.count, (_) => 'Upright');
      expect(count.first.last, 'Kết quả');
      expect(count[2].last, 'Đã nhận · Khác list: K-300 F118424');
      expect(count[3].last, 'Báo thiếu');
      expect(nkPrintSum(lot), 'Nhận 2 / 3 cây · báo thiếu 1');
      final list = nkPrintTable(lot, NkPrintMode.list, (_) => '');
      expect(list.first, hasLength(6));
      expect(nkPrintTitle(lot, NkPrintMode.list), 'Danh sách gốc · lô EP 63');
    });
  });

  group('Điều hướng', () {
    test('cây Chi tiết lô dưới Lô hàng cùng đường dẫn con với Theo dõi', () {
      final routes = const ImportModule().routes();
      final lots = routes.firstWhere((r) => r.name == ImportRoutes.lots);
      final track = routes.firstWhere((r) => r.name == ImportRoutes.track);
      List<String> paths(dynamic r) => [
        for (final c in r.children) c.path as String,
      ];
      final lotsLot = lots.children.single;
      final trackLot = track.children.single;
      expect(lotsLot.path, ImportRoutes.lotPath);
      expect(lotsLot.name, 'import.lots.lot');
      expect(paths(lotsLot), paths(trackLot));
      expect(paths(trackLot), containsAll(['pay', 'history', 'receive']));
      expect(lotsLot.children.first.name, 'import.lots.lot.pay');
      // `new` / `:lotId/edit|items` khai trước Lô hàng (không bị `:lotId` bắt).
      final names = routes.map((r) => r.name).toList();
      expect(
        names.indexOf(ImportRoutes.lotNew),
        lessThan(names.indexOf(ImportRoutes.lots)),
      );
    });

    testWidgets('Lô hàng: chạm lô mở Chi tiết lô NGAY dưới Lô hàng', (t) async {
      await pumpNk(t, initialLocation: '/import/lots');
      await t.tap(find.text('EP 66 · Tokyo Gakki'));
      await t.pumpAndSettle();
      expect(find.text('Lô EP 66'), findsOneWidget);
      expect(lastRouter.state.matchedLocation, '/import/lots/l66');
      await tapKey(t, 'nk-lot-history');
      expect(lastRouter.state.matchedLocation, '/import/lots/l66/history');
    });
  });

  group('Nhập kho', () {
    testWidgets('quét serial bằng camera → lọc đúng cây đó', (t) async {
      final cam = FakeBarcodeCamera();
      await pumpNk(
        t,
        initialLocation: '/t/l63b/receive',
        overrides: [barcodeCameraProvider.overrideWithValue(cam)],
      );
      expect(find.byKey(const ValueKey('nk-recv-item-b2')), findsOneWidget);
      await tapKey(t, 'nk-recv-scan');
      expect(find.byKey(const ValueKey('omni-scan-camera')), findsOneWidget);
      cam.session!.read('4410031');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('omni-scan')), findsNothing);
      expect(find.byKey(const ValueKey('nk-recv-item-b1')), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-recv-item-b2')), findsNothing);
      expect(find.text('4410031'), findsWidgets);
    });

    testWidgets('bỏ tích = báo thiếu; gửi đúng cây tích', (t) async {
      final api = await pumpNk(t, initialLocation: '/t/l63b/receive');
      expect(find.text('Nhập kho'), findsWidgets);
      expect(find.text('ĐÃ XÁC NHẬN 2 / 2 CÂY'), findsOneWidget);
      await tapKey(t, 'nk-recv-tick-b2');
      expect(find.text('ĐÃ XÁC NHẬN 1 / 2 CÂY · BÁO THIẾU 1'), findsOneWidget);
      expect(find.text('Nhập kho 1 cây · báo thiếu 1'), findsOneWidget);
      await tapKey(t, 'nk-recv-save');
      expect(api.receives.single.$1, 'l63b');
      expect(api.receives.single.$2['items'], [
        {'iid': 'b1', 'model': null},
      ]);
      expect(api.receives.single.$2['date'], '2026-11-30');
      expect(lastRouter.state.matchedLocation, '/t/l63b');
    });

    testWidgets('422 ngày → lỗi dưới ô ngày, ở lại màn', (t) async {
      final api = await pumpNk(t, initialLocation: '/t/l63b/receive');
      api.failNext = const ValidationException(
        'x',
        errors: {
          'date': ['Sổ đã khóa đến hết tháng 11/2026.'],
        },
      );
      await tapKey(t, 'nk-recv-save');
      expect(find.text('Sổ đã khóa đến hết tháng 11/2026.'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-recv-save')), findsOneWidget);
    });

    testWidgets('tháng đã khoá sổ: khoá nút, nêu câu khoá sổ', (t) async {
      final api = await pumpNk(
        t,
        initialLocation: '/t/l63b/receive',
        lockedThrough: '2026-11',
      );
      expect(find.text(nkLockedText('2026-11')), findsOneWidget);
      expect(filled(t, 'nk-recv-save').onPressed, isNull);
      expect(api.receives, isEmpty);
    });

    testWidgets('cây thừa thiếu model → lỗi dưới ô, không đóng thẻ', (t) async {
      await pumpNk(t, initialLocation: '/t/l63b/receive');
      await tapKey(t, 'nk-recv-extra-add');
      await tapKey(t, 'nk-extra-done');
      expect(find.text('Nhập model cây thừa'), findsOneWidget);
      expect(find.text('Nhập giá yên thoả thuận cho cây thừa'), findsOneWidget);
    });
  });

  group('⋯ của lô', () {
    List<String> moreKeys(WidgetTester t) => [
      for (final e in t.widgetList(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('nk-lot-more-'),
        ),
      ))
        (e.key! as ValueKey<String>).value.substring('nk-lot-more-'.length),
    ];

    testWidgets(
      'lô đã về chưa chốt: Tờ khai đầu, Bỏ nhập kho cuối, Sửa ra đáy',
      (t) async {
        await pumpNk(t, initialLocation: '/t/l63');
        expect(find.byKey(const ValueKey('nk-lot-edit')), findsOneWidget);
        await tapKey(t, 'nk-lot-more');
        expect(moreKeys(t), [
          'customs',
          'print',
          'stock',
          'rcvdate',
          'unreceive',
        ]);
      },
    );

    testWidgets('lô đã chốt: thêm Mở chốt giá vốn', (t) async {
      await pumpNk(t, initialLocation: '/t/l50');
      await tapKey(t, 'nk-lot-more');
      expect(moreKeys(t), contains('reopen'));
    });

    testWidgets('thiếu kho.close: không Sửa ngày nhận / Bỏ nhập kho', (
      t,
    ) async {
      await pumpNk(
        t,
        initialLocation: '/t/l63',
        perms: const NkPerms(
          read: true,
          write: true,
          createLot: true,
          cost: true,
          lotsRead: true,
        ),
      );
      await tapKey(t, 'nk-lot-more');
      expect(moreKeys(t), ['customs', 'print', 'stock']);
    });

    testWidgets('Xem cây trong Tồn kho → Tồn kho lọc theo lô (KHO-1)', (
      t,
    ) async {
      await pumpNk(t, initialLocation: '/t/l63');
      await tapKey(t, 'nk-lot-more');
      await tapKey(t, 'nk-lot-more-stock');
      expect(find.text('Tồn kho lô l63'), findsOneWidget);
    });

    testWidgets('Huỷ nhập kho: gõ lại mã lô mới bật nút rồi gửi', (t) async {
      final api = await pumpNk(t, initialLocation: '/t/l63');
      await tapKey(t, 'nk-lot-more');
      await tapKey(t, 'nk-lot-more-unreceive');
      expect(find.text('Huỷ nhập kho · EP 63?'), findsOneWidget);
      FilledButton confirm() => t.widget<FilledButton>(
        find.byKey(const ValueKey('nk-unreceive-confirm')),
      );
      expect(confirm().onPressed, isNull);
      await t.enterText(
        find.byKey(const ValueKey('nk-unreceive-code')),
        'EP 6',
      );
      await t.pump();
      expect(confirm().onPressed, isNull);
      await t.enterText(
        find.byKey(const ValueKey('nk-unreceive-code')),
        'ep 63',
      );
      await t.pump();
      expect(confirm().onPressed, isNotNull);
      await tapKey(t, 'nk-unreceive-confirm');
      expect(api.unreceives, [('l63', 'ep 63')]);
    });

    testWidgets('Sửa ngày nhận: tháng đã khoá sổ → khoá nút', (t) async {
      await pumpNk(t, initialLocation: '/t/l63', lockedThrough: '2026-11');
      await tapKey(t, 'nk-lot-more');
      await tapKey(t, 'nk-lot-more-rcvdate');
      expect(find.text('Sửa ngày nhận hàng'), findsOneWidget);
      expect(find.text(nkLockedText('2026-11')), findsOneWidget);
      expect(filled(t, 'nk-rcvdate-save').onPressed, isNull);
    });

    testWidgets('Mở chốt giá vốn: lý do gửi kèm', (t) async {
      final api = await pumpNk(t, initialLocation: '/t/l50');
      await tapKey(t, 'nk-lot-more');
      await tapKey(t, 'nk-lot-more-reopen');
      await t.enterText(
        find.byKey(const ValueKey('nk-reopen-note')),
        'Sửa tờ khai',
      );
      await tapKey(t, 'nk-reopen-save');
      expect(api.reopens, [('l50', 'Sửa tờ khai')]);
    });
  });

  test('chốt giá vốn: lô chỉ có tổng vẫn ra chênh đúng dấu', () {
    const lot = KhoLot(
      id: 'x',
      code: 'X',
      appliedRate: 186,
      totals: KhoLotTotals(
        goodsYen: 1600000,
        receivedYen: 1600000,
        costBasisVnd: 338240000,
        suggestedRate: 211.4,
      ),
    );
    expect(nkCloseCalc(lot, 211.4).diff, 40640000);
  });

  group('Khay đáy chi tiết lô', () {
    // Nhãn nút từng bị nuốt còn "Sửa", "Chi", "Nhập b…" ở khổ 390 trong khi
    // `find.text` vẫn xanh: đo chữ đã vẽ, không chỉ tìm chuỗi.
    void expectFullLabels(WidgetTester t, List<String> labels) {
      for (final label in labels) {
        final p = t.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byKey(const ValueKey('nk-lot-dock')),
            matching: find.text(label),
          ),
        );
        expect(
          p.size.width + 0.5,
          greaterThanOrEqualTo(p.getMaxIntrinsicWidth(double.infinity)),
          reason: '"$label" phải đủ chữ trên một dòng',
        );
      }
    }

    for (final (w, scale, id, main) in [
      (390.0, 1.0, 'l63', 'Nhập bổ sung 1 cây'),
      (360.0, 1.0, 'l63', 'Nhập bổ sung 1 cây'),
      (390.0, 1.3, 'l63', 'Nhập bổ sung 1 cây'),
      (390.0, 1.0, 'l63b', 'Nhập kho'),
      (360.0, 1.0, 'l63b', 'Nhập kho'),
    ]) {
      testWidgets('đủ chữ: $id, khổ $w, cỡ chữ ×$scale', (t) async {
        // Phông thử mặc định rộng gần gấp đôi phông thật: đo bằng phông thật.
        await t.runAsync(() async {
          final loader = FontLoader('Be Vietnam Pro');
          for (final f in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
            final bytes = File(
              'assets/fonts/BeVietnamPro-$f.ttf',
            ).readAsBytesSync();
            loader.addFont(Future.value(ByteData.view(bytes.buffer)));
          }
          await loader.load();
        });
        await pumpNk(
          t,
          initialLocation: '/t/$id',
          // Thấy tiền: đủ ba nút + ⋯.
          setup: (api) => api.byId[id] = copyLot(api.byId[id]!, dueYen: 0),
        );
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(w, 844);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpAndSettle();
        expectFullLabels(t, ['Sửa lô', 'Chi phí', main]);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('vạch chặng: số chặng, trễ và chặng kế', (t) async {
      await pumpNk(t, initialLocation: '/t/l63b');
      final bar = find.byKey(const ValueKey('nk-lot-stage-bar'));
      expect(bar, findsOneWidget);
      expect(
        find.descendant(
          of: bar,
          matching: find.textContaining('Chặng 4/6', findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bar, matching: find.text('Tiếp: Thông quan')),
        findsOneWidget,
      );
    });
  });

  group('Chốt giá vốn', () {
    testWidgets('băng Cần chốt lại → khay; chốt theo gợi ý', (t) async {
      final api = await pumpNk(t, initialLocation: '/t/l63');
      // Lô còn cây báo thiếu: nút đáy là Nhập bổ sung; chốt từ băng.
      expect(find.text('Nhập bổ sung 1 cây'), findsOneWidget);
      await t.tap(find.text('Chốt lại giá vốn'));
      await t.pumpAndSettle();
      expect(find.text('Chốt giá vốn · 212,50 đ/¥'), findsOneWidget);
      expect(find.text('68.000.000đ'), findsOneWidget);
      await tapKey(t, 'nk-close-save');
      expect(api.closes, [('l63', 212.5, null)]);
    });

    testWidgets('còn nợ: chặn, bật Ghi đè + lý do mới chốt được', (t) async {
      final api = await pumpNk(
        t,
        initialLocation: '/t/l63',
        setup: (api) {
          final l = api.khoLots['l63']!;
          api.khoLots['l63'] = KhoLot(
            id: l.id,
            code: l.code,
            supplierName: l.supplierName,
            status: l.status,
            appliedRate: l.appliedRate,
            items: l.items,
            totals: const KhoLotTotals(
              units: 3,
              received: 2,
              dueYen: 50000,
              receivedYen: 320000,
              costBasisVnd: 68000000,
              suggestedRate: 212.5,
            ),
          );
        },
      );
      await tapKey(t, 'nk-lot-close');
      expect(find.byKey(const ValueKey('nk-close-blocked')), findsOneWidget);
      expect(
        find.textContaining('Còn nợ Osaka Piano 50.000 ¥', findRichText: true),
        findsOneWidget,
      );
      expect(filled(t, 'nk-close-save').onPressed, isNull);
      await tapKey(t, 'nk-close-override');
      await t.enterText(
        find.byKey(const ValueKey('nk-close-reason')),
        'NCC đồng ý',
      );
      await t.pumpAndSettle();
      await tapKey(t, 'nk-close-save');
      expect(api.closes, [('l63', 212.5, 'NCC đồng ý')]);
    });
  });

  group('Tệp, mở bán trước, đặt trước', () {
    testWidgets('Tệp đính kèm: nhãn web, loại còn thiếu, xoá hỏi lại', (
      t,
    ) async {
      final api = await pumpNk(t, initialLocation: '/t/l63/files');
      expect(find.text('Tệp đính kèm của lô'), findsOneWidget);
      expect(find.text('Contract'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('nk-files-missing-bill_of_lading')),
        findsOneWidget,
      );
      await t.tap(find.text('Contract OP.pdf'));
      await t.pumpAndSettle();
      await t.tap(find.text('Xoá tệp'));
      await t.pumpAndSettle();
      expect(find.text('Xoá tệp “Contract OP.pdf”?'), findsOneWidget);
      await t.tap(find.text('Xoá tệp').last);
      await t.pumpAndSettle();
      expect(api.fileSaves.single.$2, isEmpty);
    });

    testWidgets('Mở bán trước: đổi mức, bỏ một sale (lưu ngay)', (t) async {
      final api = await pumpNk(t, initialLocation: '/t/l66');
      expect(find.text('Không mở'), findsOneWidget);
      await tapKey(t, 'nk-lot-presale');
      await t.tap(find.text('Admin và sale'));
      await t.pumpAndSettle();
      expect(api.lotUpdates.last.$1, 'l66');
      expect(api.lotUpdates.last.$2, {'presale_mode': 'sales'});
      await tapKey(t, 'nk-presale-sale-m2');
      expect(api.lotUpdates.last.$2, {
        'presale_sales': ['m1', 'm3'],
      });
    });

    testWidgets('Sửa đặt trước: giá bán > 0 → PATCH đúng dòng của đơn', (
      t,
    ) async {
      final api = await pumpNk(t, initialLocation: '/import/lots/l66/items');
      await tapKey(t, 'nk-item-0');
      await tapKey(t, 'nk-item-pre');
      expect(find.text('Sửa đặt trước'), findsOneWidget);
      expect(find.text('DH-2026-0148 · Nguyễn Văn An'), findsOneWidget);
      await tapKey(t, 'nk-pre-price');
      await typeMoney(t, '30000000', clear: 8);
      await tapKey(t, 'nk-pre-save');
      expect(api.reprices, [('o148', 'ln1', 30000000, null)]);
    });

    testWidgets('Bỏ đặt trước hỏi lại; dòng hết nhãn Đặt trước', (t) async {
      final api = await pumpNk(t, initialLocation: '/import/lots/l66/items');
      expect(find.text('Đặt trước'), findsOneWidget);
      await tapKey(t, 'nk-item-0');
      await tapKey(t, 'nk-item-pre');
      await tapKey(t, 'nk-pre-release');
      expect(find.text('Bỏ đặt trước cây này?'), findsOneWidget);
      await t.tap(find.text('Bỏ đặt trước').last);
      await t.pumpAndSettle();
      expect(api.preReleases, ['line:ln1']);
      expect(find.text('Đặt trước'), findsNothing);
    });
  });

  test('quyền: chốt cần kho.close + kho.cost', () {
    const p = NkPerms(read: true, write: true, close: true);
    expect(p.closeCost, isFalse);
    const q = NkPerms(read: true, write: true, close: true, cost: true);
    expect(q.closeCost, isTrue);
  });

  group('Tiền hàng (Bản Chính)', () {
    testWidgets(
      'tách Đã trả theo invoice / ngoài invoice: "đã trả / cần trả"',
      (t) async {
        await pumpNk(
          t,
          initialLocation: '/t/l64',
          setup: (api) {
            final l = api.khoLots['l64']!;
            api.khoLots['l64'] = KhoLot(
              id: l.id,
              code: l.code,
              supplierName: l.supplierName,
              status: l.status,
              appliedRate: l.appliedRate,
              items: l.items,
              totals: const KhoLotTotals(
                units: 3,
                received: 2,
                goodsYen: 400000,
                paidInvoiceYen: 250000,
                invoiceTargetYen: 300000,
                paidOutsideYen: 40000,
                outsideTargetYen: 100000,
                dueYen: 110000,
                costBasisVnd: 68000000,
              ),
            );
          },
        );
        final goods = find.byKey(const ValueKey('nk-lot-goods'));
        await t.scrollUntilVisible(goods, 200);
        Finder inRow(String key, String text) => find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.text(text),
        );
        expect(
          inRow('nk-lot-paid-invoice', '250.000 ¥ / 300.000 ¥'),
          findsOneWidget,
        );
        expect(
          inRow('nk-lot-paid-outside', '40.000 ¥ / 100.000 ¥'),
          findsOneWidget,
        );
        expect(
          find.descendant(of: goods, matching: find.text('Còn phải trả')),
          findsOneWidget,
        );
      },
    );

    testWidgets('API cũ (không tách): một dòng Đã trả', (t) async {
      await pumpNk(
        t,
        initialLocation: '/t/l64',
        setup: (api) {
          final l = api.khoLots['l64']!;
          api.khoLots['l64'] = KhoLot(
            id: l.id,
            code: l.code,
            supplierName: l.supplierName,
            status: l.status,
            appliedRate: l.appliedRate,
            items: l.items,
            totals: const KhoLotTotals(
              units: 3,
              received: 2,
              goodsYen: 400000,
              paidYen: 290000,
            ),
          );
        },
      );
      final goods = find.byKey(const ValueKey('nk-lot-goods'));
      await t.scrollUntilVisible(goods, 200);
      expect(find.byKey(const ValueKey('nk-lot-paid-invoice')), findsNothing);
      expect(
        find.descendant(of: goods, matching: find.text('290.000 ¥')),
        findsOneWidget,
      );
    });
  });
}
