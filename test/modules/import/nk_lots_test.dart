import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/sheet/sheet_file.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/domain/nk_lot_form.dart';
import 'package:omni_app/modules/import/domain/nk_lot_grid.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_lots_view.dart';

import 'nk_fakes.dart';

/// Nhập khẩu NK-2 (artifact 07/12/2026): Lô hàng, Lô hàng mới / Sửa lô, Hàng
/// của lô, dán / nhập Excel, xoá lô. Phép tính chép web `lot-grid.ts`,
/// `lots-page.tsx`, `LotFormDialog`.
void main() {
  const unitKinds = <NkKindRef>[
    (id: 'k-up', label: 'Piano Upright cũ'),
    (id: 'k-ep', label: 'Piano điện cũ'),
  ];
  const qtyKinds = <NkKindRef>[(id: 'k-new', label: 'Piano điện mới')];

  group('Tệp bảng tính', () {
    test('xlsx ghi rồi đọc lại đủ chữ, số; dòng đầu là tiêu đề', () {
      final bytes = buildXlsxTable('Hàng của lô', [
        ['Model', 'Serial', 'Giá Yên'],
        ['U3H', '2903318', 126000],
        ['Ghế <đàn> & "x"', null, 4500],
      ]);
      final s = readSheetFile('a.xlsx', bytes);
      expect(s.name, 'Hàng của lô');
      expect(s.rows, [
        ['Model', 'Serial', 'Giá Yên'],
        ['U3H', '2903318', 126000],
        ['Ghế <đàn> & "x"', null, 4500],
      ]);
    });

    test('csv: dấu ; và ngoặc kép; tsv tách tab', () {
      final csv = readSheetFile(
        'a.csv',
        utf8.encode('Model;Serial\n"U3H; đen";"12""3"\n'),
      );
      expect(csv.rows, [
        ['Model', 'Serial'],
        ['U3H; đen', '12"3'],
      ]);
      final tsv = readSheetFile('a.txt', utf8.encode('Model\tSL\nPX\t20\n'));
      expect(tsv.rows.last, ['PX', '20']);
    });

    test('.xls đời cũ → báo lưu lại .xlsx', () {
      expect(
        () => readSheetFile('a.xls', const [0xD0, 0xCF, 0x11, 0xE0, 0, 0]),
        throwsA(isA<SheetLegacyXlsException>()),
      );
    });
  });

  group('Lưới cây (lot-grid.ts)', () {
    test('có tiêu đề: tên khác của cột, loại theo số lượng thành Hàng mới', () {
      final imp = nkRowsFromSheet(
        [
          ['Danh sách hàng'],
          ['Loại', 'Hãng', 'Model', 'Seri', 'Giá Yên', 'SL', 'Bán lẻ'],
          ['Piano điện cũ', 'Yamaha', 'CLP430', 'D-1', '¥26,500', null, 'x'],
          ['Piano điện mới', 'Casio', 'PX-S1100', null, 52000, 20, null],
          [null, null, 'U1H', null, '120.000', null, null],
          [null, 'Yamaha', null, '999', null, null, null],
        ],
        unitKinds,
        qtyKinds,
        'k-up',
      )!;
      expect(imp.units.length, 2);
      expect(imp.units.first.kindId, 'k-ep');
      expect(imp.units.first.yen, 26500);
      expect(imp.units.first.retailOnly, isTrue);
      expect(imp.units.last.kindId, 'k-up');
      expect(imp.units.last.yen, 120000);
      expect(imp.noSerial, 1);
      expect(imp.news.single.qty, 20);
      expect(imp.news.single.kindId, 'k-new');
    });

    test('không có cột Model → null; tiêu đề nhận ra khi dán', () {
      expect(
        nkRowsFromSheet(
          [
            ['Serial', 'Màu'],
            ['1', 'Đen'],
          ],
          unitKinds,
          qtyKinds,
          'k-up',
        ),
        isNull,
      );
      expect(
        nkTableHasHeader(nkParseClipboard('Model\tSerial\r\nU3H\t1\r\n')),
        isTrue,
      );
      expect(nkTableHasHeader(nkParseClipboard('U3H\t1\n')), isFalse);
    });

    test('gộp: cùng serial cập nhật ô có giá trị, giữ iid + đặt trước', () {
      const old = NkItemRow(
        iid: 'i1',
        kindId: 'k-up',
        model: 'U1H',
        serial: '4410031',
        color: 'Đen',
        yen: 120000,
        hasPre: true,
      );
      final m = nkMergeImported(
        [old, const NkItemRow(kindId: 'k-up')],
        const [NkNewsRow(nid: 'n1', brand: 'Yamaha', model: 'Ghế', qty: 2)],
        (
          units: const [
            NkItemRow(
              kindId: 'k-up',
              model: 'U1H',
              serial: '4410 031',
              yen: 126000,
            ),
            NkItemRow(kindId: 'k-up', model: 'U3H', serial: '2'),
          ],
          news: const [NkNewsRow(brand: 'yamaha', model: 'ghế', qty: 10)],
          noSerial: 0,
        ),
      );
      expect(m.added, 1);
      expect(m.updated, 1);
      expect(m.items.length, 2, reason: 'dòng trống bị bỏ');
      expect(m.items.first.iid, 'i1');
      expect(m.items.first.hasPre, isTrue);
      expect(m.items.first.yen, 126000);
      expect(m.items.first.color, 'Đen', reason: 'ô trống không xoá giá trị');
      expect(m.newsUpdated, 1);
      expect(m.news.single.nid, 'n1');
      expect(m.news.single.qty, 10);
    });

    test('dán theo ô từ cột chọn, tràn xuống thêm dòng', () {
      final r = nkPasteCells(
        const [],
        nkParseClipboard('U3H\t2903318\tĐen\nU1H\t\tNâu'),
        0,
        NkGridCol.model.index,
        unitKinds,
        'k-up',
      );
      expect(r.added, 2);
      expect(r.items.first.serial, '2903318');
      expect(r.items.last.serial, isNull);
      expect(r.items.last.color, 'Nâu');
    });

    test('serial trùng (bỏ dấu, khoảng trắng) và serial máy chủ báo', () {
      const items = [
        NkItemRow(model: 'A', serial: 'Ab 1'),
        NkItemRow(model: 'B', serial: 'ab1'),
        NkItemRow(model: 'C', serial: 'x9'),
        NkItemRow(model: 'D'),
      ];
      expect(nkDuplicateSerialRows(items), {0, 1});
      expect(nkDuplicateSerialRows(items, {'x9'}), {0, 1, 2});
      expect(nkDuplicateOf(items, 1), 0);
    });

    test('điền theo danh mục chỉ ô trống; sắp theo số, ô trống cuối', () {
      final r = nkFillFromCatalog(
        const [
          NkItemRow(brand: 'yamaha', model: 'u3h ', pedal: null, ws: 1),
          NkItemRow(brand: 'X', model: 'Y'),
        ],
        const [
          (
            kindId: 'k-up',
            brand: 'YAMAHA',
            model: 'U3H',
            size: '131',
            pedal: '3',
            ws: 30000000,
            rt: 35000000,
          ),
        ],
        unitKinds,
      );
      expect(r.matched, 1);
      expect(r.filled, 1);
      expect(r.items.first.kindId, 'k-up');
      expect(r.items.first.size, '131');
      expect(r.items.first.ws, 1, reason: 'ô đã có giữ nguyên');
      expect(r.items.first.rt, 35000000);
      final sorted = nkSortItemsBy(
        const [
          NkItemRow(model: 'a', yen: 900),
          NkItemRow(model: 'b'),
          NkItemRow(model: 'c', yen: 10000),
        ],
        NkGridCol.yen,
        -1,
        (_) => '',
      );
      expect(sorted.map((i) => i.model), ['c', 'a', 'b']);
    });
  });

  group('Form lô (LotFormDialog)', () {
    test('kiểm như web: mã, Model từng dòng, serial trùng, hàng mới trùng', () {
      const base = NkLotDraft(code: 'EP 1', supplierId: 's1');
      expect(
        nkValidateLot(const NkLotDraft(), withItems: false),
        'Cần nhập mã lô.',
      );
      expect(
        nkValidateLot(
          base.copyWith(items: const [NkItemRow(serial: '1')]),
          withItems: true,
        ),
        'Mỗi cây cần có Model (dòng 1).',
      );
      expect(
        nkValidateLot(
          base.copyWith(
            items: const [
              NkItemRow(model: 'A', serial: 'S1'),
              NkItemRow(model: 'B', serial: 's 1'),
            ],
          ),
          withItems: true,
        ),
        'Chưa lưu được: 1 serial bị trùng (S1). Sửa các ô tô đỏ rồi lưu lại.',
      );
      expect(
        nkValidateLot(
          base.copyWith(
            news: const [
              NkNewsRow(brand: 'Y', model: 'Ghế'),
              NkNewsRow(brand: 'y', model: 'ghế'),
            ],
          ),
          withItems: true,
        ),
        'Hàng mới y ghế bị trùng dòng, gộp số lượng vào một dòng.',
      );
    });

    test('thân gửi: mở bán trước chỉ khi đổi, VAT chỉ khi bật/tắt, ¥ khi có '
        'quyền, cây thiếu loại lấy loại mặc định', () {
      final d = const NkLotDraft(
        code: ' EP 2 ',
        supplierId: 's1',
        container: ' ',
        items: [
          NkItemRow(model: 'U3H', serial: '1'),
          NkItemRow(),
        ],
        news: [NkNewsRow(model: 'Ghế', qty: 2)],
      );
      final body = nkLotBody(
        d,
        withItems: true,
        withInvoiceYen: false,
        unitKind: 'k-up',
        qtyKind: 'k-new',
      );
      expect(body['code'], 'EP 2');
      expect(body['container'], isNull);
      expect(body.containsKey('presale_mode'), isFalse);
      expect(body.containsKey('vat_into_cost'), isFalse);
      expect(body.containsKey('invoice_fx'), isFalse);
      expect(body.containsKey('rate'), isFalse);
      final items = body['items']! as List;
      expect(items.length, 1);
      expect((items.single as Map)['kind_id'], 'k-up');
      expect((items.single as Map).containsKey('pre'), isFalse);
      expect(((body['news']! as List).single as Map)['kind_id'], 'k-new');
      final off = nkLotBody(
        d.copyWith(vatOn: false, vatDirty: true, presaleMode: 'sales'),
        withItems: false,
        withInvoiceYen: true,
        unitKind: '',
        qtyKind: '',
      );
      expect(off['vat_into_cost'], isNull);
      expect(off.containsKey('vat_into_cost'), isTrue);
      expect(off['presale_mode'], 'sales');
      expect(off.containsKey('invoice_fx'), isTrue);
      expect(off.containsKey('invoice_yen'), isFalse);
      expect(off.containsKey('items'), isFalse);
    });

    test('chọn NCC cho lô mới điền rate0/inco0/iplace0; lô cũ thì không', () {
      const s = KhoSupplier(
        id: 's1',
        rate0: 210,
        inco0: 'FOB',
        iplace0: 'Osaka',
      );
      final fresh = const NkLotDraft().withSupplier(s, isNew: true);
      expect((fresh.rate, fresh.inco, fresh.incoPlace), (210, 'FOB', 'Osaka'));
      final old = const NkLotDraft(rate: 190).withSupplier(s, isNew: false);
      expect((old.rate, old.inco), (190, null));
    });

    test('422 items.N.serial đếm theo dòng đã gửi', () {
      const d = NkLotDraft(
        items: [
          NkItemRow(),
          NkItemRow(model: 'A', serial: 'X1'),
        ],
      );
      expect(nkServerDupKeys(d, {'items.0.serial': 'trùng'}), {'x1'});
    });
  });

  group('Danh sách lô (lots-page.tsx)', () {
    const lots = [
      KhoLot(id: 'a', code: 'NK 9', orderedAt: '2026-12-02'),
      KhoLot(
        id: 'b',
        code: 'NK 10',
        status: 'in_transit',
        stageWire: 'at_port',
        eta: '2026-12-01',
        totals: KhoLotTotals(units: 12, dueYen: 380000),
      ),
      KhoLot(
        id: 'c',
        code: 'NK 8',
        status: 'received',
        receivedAt: '2026-11-28',
        totals: KhoLotTotals(dueYen: -50000),
      ),
    ];

    test('tab, thứ tự mặc định, sắp theo Lô tự nhiên', () {
      expect(khoLotsShown(lots).map((l) => l.id), ['a', 'b', 'c']);
      expect(khoLotsShown(lots, tab: KhoLotsTab.inTransit).map((l) => l.id), [
        'b',
      ]);
      expect(khoLotsShown(lots, sort: KhoLotsSort.code).map((l) => l.code), [
        'NK 8',
        'NK 9',
        'NK 10',
      ]);
      final k = KhoLotsKpi.of(lots, '2026-12-07');
      expect((k.transitLots, k.transitUnits, k.orderedLots), (1, 12, 1));
      expect((k.dueYen, k.owingLots, k.prepaidYen), (380000, 1, 50000));
      expect(k.soonLate, 6);
    });

    test('Excel: thiếu kho.cost thì không có ¥ / tỉ lệ', () {
      expect(khoLotsExportRows(lots, cost: false).first.keys.length, 9);
      expect(khoLotsExportRows(lots, cost: true).first.keys.length, 11);
      expect(khoLotsExportRows(lots, cost: true)[1]['Trạng thái'], 'Đang về');
    });
  });

  group('Màn (widget)', () {
    /// Mở từ Chi tiết lô (để màn đẩy có chỗ quay về).
    Future<void> openForm(WidgetTester t) async {
      // Bản Chính: Sửa lô là nút đáy, không còn trong ⋯.
      await tapKey(t, 'nk-lot-edit');
    }

    testWidgets('Lô hàng NK: chạm lô mở Chi tiết lô Nhập khẩu', (t) async {
      await pumpNk(t, initialLocation: '/import/lots');
      expect(find.text('EP 66 · Tokyo Gakki'), findsOneWidget);
      expect(find.text('Còn phải trả nhà cung cấp'), findsOneWidget);
      await t.tap(find.text('EP 66 · Tokyo Gakki'));
      await t.pumpAndSettle();
      expect(find.text('Lô EP 66'), findsOneWidget);
    });

    testWidgets('Sửa lô: 422 theo ô hiện dưới ô + băng "Chưa lưu được"', (
      t,
    ) async {
      final api = await pumpNk(t, initialLocation: '/t/l66');
      await openForm(t);
      api.failNext = const ValidationException(
        'x',
        errors: {
          'code': ['Mã lô đã có.'],
        },
      );
      await tapKey(t, 'nk-lot-invoice');
      await t.enterText(
        find.byKey(const ValueKey('nk-lot-invoice-input')),
        'TG-2',
      );
      await t.tap(find.text('Xong'));
      await t.pumpAndSettle();
      await tapKey(t, 'nk-lot-save');
      expect(find.text('Mã lô đã có.'), findsWidgets);
      expect(find.byKey(const ValueKey('nk-lot-form-error')), findsOneWidget);
      // Lần sau thành công: gửi đủ đầu lô + cây + hàng mới.
      await tapKey(t, 'nk-lot-save');
      final (id, body) = api.lotUpdates.single;
      expect(id, 'l66');
      expect(body['invoice'], 'TG-2');
      expect((body['items']! as List).length, 3);
      expect((body['news']! as List).length, 1);
      expect(find.text('Lô EP 66'), findsOneWidget, reason: 'về Chi tiết lô');
    });

    testWidgets('Xoá lô: hỏi lại; 422 nêu đủ lý do máy chủ trả', (t) async {
      final api = await pumpNk(t, initialLocation: '/t/l66');
      await openForm(t);
      api.failNext = const ValidationException(
        'x',
        errors: {
          'id': [
            '7 khoản chi đã ghi (tổng 632.986.715 đ).',
            'Tiền cược vỏ container chưa ghi hoàn.',
          ],
        },
      );
      await tapKey(t, 'nk-lot-delete');
      expect(find.text('Xóa lô EP 66?'), findsOneWidget);
      FilledButton confirm() => t.widget<FilledButton>(
        find.byKey(const ValueKey('nk-lot-del-confirm')),
      );
      final code = find.byKey(const ValueKey('nk-lot-del-code'));
      await t.enterText(code, 'EP 6');
      await t.pump();
      expect(confirm().onPressed, isNull, reason: 'mã chưa khớp');
      await t.enterText(code, 'ep 66 ');
      await t.pump();
      await tapKey(t, 'nk-lot-del-confirm');
      expect(find.text('Chưa xóa được lô này'), findsOneWidget);
      expect(
        find.textContaining('7 khoản chi đã ghi (tổng 632.986.715 đ).'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Tiền cược vỏ container chưa ghi hoàn.'),
        findsOneWidget,
      );
      expect(api.lotDeletes, isEmpty);

      // Hết lý do chặn: xoá gửi kèm mã đã gõ.
      await tapKey(t, 'nk-lot-del-ok');
      await tapKey(t, 'nk-lot-delete');
      await t.enterText(code, 'ep 66 ');
      await t.pump();
      await tapKey(t, 'nk-lot-del-confirm');
      expect(api.lotDeletes, [('l66', 'ep 66')]);
    });

    testWidgets('thiếu kho.settings: không có Xóa lô', (t) async {
      await pumpNk(
        t,
        initialLocation: '/import/lots/l66/edit',
        perms: const NkPerms(
          read: true,
          write: true,
          createLot: true,
          cost: true,
          lotsRead: true,
        ),
      );
      expect(find.byKey(const ValueKey('nk-lot-delete')), findsNothing);
    });

    testWidgets('Hàng của lô: sửa serial trùng → chặn; 422 serial tô đỏ', (
      t,
    ) async {
      final api = await pumpNk(t, initialLocation: '/t/l66');
      await tapKey(t, 'nk-lot-open-kho');
      expect(find.text('YAMAHA U1H'), findsOneWidget);
      expect(find.text('× 10'), findsOneWidget);
      // Sửa serial dòng 2 thành serial dòng 1.
      await tapKey(t, 'nk-item-1');
      await tapKey(t, 'nk-item-serial');
      await t.enterText(
        find.byKey(const ValueKey('nk-item-input-Serial')),
        '4410031',
      );
      await t.tap(find.text('Xong').last);
      await t.pumpAndSettle();
      await tapKey(t, 'nk-item-done');
      expect(find.byKey(const ValueKey('nk-items-dups')), findsOneWidget);
      await tapKey(t, 'nk-items-save');
      expect(
        find.textContaining('1 serial bị trùng (4410031)'),
        findsOneWidget,
      );
      expect(api.lotUpdates, isEmpty);
      // Sửa lại serial khác → máy chủ báo đã có trong tồn kho.
      await tapKey(t, 'nk-item-1');
      await tapKey(t, 'nk-item-serial');
      await t.enterText(
        find.byKey(const ValueKey('nk-item-input-Serial')),
        '4410099',
      );
      await t.tap(find.text('Xong').last);
      await t.pumpAndSettle();
      await tapKey(t, 'nk-item-done');
      api.failNext = const ValidationException(
        'x',
        errors: {
          'items': ['Chưa lưu được: 1 serial đã có trong tồn kho (4410099).'],
          'items.1.serial': ['Serial 4410099 đã có trong tồn kho.'],
        },
      );
      await tapKey(t, 'nk-items-save');
      expect(find.text('Trùng serial'), findsOneWidget);
      expect(
        find.textContaining('4410099 · đã có trong tồn kho'),
        findsOneWidget,
      );
      // Lưu được: PUT chỉ items + news.
      await tapKey(t, 'nk-items-save');
      final body = api.lotUpdates.single.$2;
      expect(body.keys, unorderedEquals(['items', 'news']));
      expect(((body['items']! as List)[1] as Map)['serial'], '4410099');
    });

    testWidgets('Dán từ Excel có tiêu đề: xem trước → thêm vào lô', (t) async {
      String? clip;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': clip} : null,
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final api = await pumpNk(t, initialLocation: '/t/l66');
      await tapKey(t, 'nk-lot-open-kho');
      clip =
          'Model\tSerial\tGiá Yên\n'
          'U1H\t4410031\t130000\n'
          'UX3\t5302299\t135000\n';
      await tapKey(t, 'nk-items-excel');
      await tapKey(t, 'nk-src-paste');
      expect(find.text('Đọc từ Excel'), findsOneWidget);
      expect(find.text('2 dòng'), findsOneWidget);
      expect(find.text('Cập nhật'), findsWidgets);
      await tapKey(t, 'nk-paste-apply');
      expect(find.text('YAMAHA UX3'), findsNothing);
      expect(find.text('UX3'), findsOneWidget);
      // Chờ thông báo "Đã đọc…" tắt (nằm đè khay đáy).
      await t.pump(const Duration(seconds: 10));
      await t.pumpAndSettle();
      await tapKey(t, 'nk-items-save');
      final items = api.lotUpdates.single.$2['items']! as List;
      expect(items.length, 4);
      expect((items.first as Map)['iid'], 'i1');
      expect((items.first as Map)['fx'], 130000);
      expect((items.first as Map).containsKey('yen'), isFalse);
      expect((items.last as Map)['kind_id'], 'k-up');
    });

    testWidgets('Lô đã về kho: hàng chỉ xem', (t) async {
      await pumpNk(t, initialLocation: '/import/lots/l63/items');
      expect(find.byKey(const ValueKey('nk-items-readonly')), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-items-save')), findsNothing);
    });
  });

  group('Sửa lô hai bước (Bản Chính)', () {
    testWidgets(
      'Thông tin lô trước, không còn công tắc VAT; Tiếp → Hàng trong lô',
      (t) async {
        await pumpNk(t, initialLocation: '/import/lots/l66/edit');
        expect(find.byKey(const ValueKey('nk-lot-form-steps')), findsOneWidget);
        expect(find.byKey(const ValueKey('nk-lot-code')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('nk-lot-items-section')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('nk-lot-vat-switch')), findsNothing);
        expect(find.byKey(const ValueKey('nk-lot-vat')), findsNothing);
        await tapKey(t, 'nk-lot-form-next');
        expect(
          find.byKey(const ValueKey('nk-lot-items-section')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('nk-lot-code')), findsNothing);
        expect(find.byKey(const ValueKey('nk-lot-form-next')), findsNothing);
      },
    );

    testWidgets('lưu không gửi vat_into_cost (lô cũ giữ giá trị đã lưu)', (
      t,
    ) async {
      final api = await pumpNk(t, initialLocation: '/t/l66');
      await tapKey(t, 'nk-lot-edit');
      await tapKey(t, 'nk-lot-invoice');
      await t.enterText(
        find.byKey(const ValueKey('nk-lot-invoice-input')),
        'TG-2',
      );
      await t.tap(find.text('Xong'));
      await t.pumpAndSettle();
      await tapKey(t, 'nk-lot-save');
      final (_, body) = api.lotUpdates.single;
      expect(body.containsKey('vat_into_cost'), isFalse);
    });
  });
}
