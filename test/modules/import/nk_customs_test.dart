import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/app/shell/tab_icons.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/domain/nk_customs.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/import_module.dart';
import 'package:omni_app/modules/import/routes.dart';

import 'nk_fakes.dart';

/// NK-7 — Hải quan + Tờ khai hải quan (artifact nk-customs · nk-customs-form,
/// web `customs-page.tsx`, API `NkCustomsRequest` + `KhoImport::saveCustoms`).
void main() {
  group('phép tính tờ khai', () {
    test('sai số cho phép max(1.000đ; 0,5%)', () {
      expect(nkCustomsOk(100000, 101000), isTrue);
      expect(nkCustomsOk(100000, 101001), isFalse);
      expect(nkCustomsOk(100000000, 100500000), isTrue);
      expect(nkCustomsOk(100000000, 100500001), isFalse);
    });

    test('trị giá FOB cộng cước biển + bảo hiểm; VAT = (trị giá + thuế) '
        '× thuế suất', () {
      const lot = NkLot(
        id: 'x',
        code: 'EP 1',
        stage: NkStage.atPort,
        inco: 'FOB',
        invoiceYen: 2000000,
        costs: [
          NkCost(cid: 'a', name: 'Cước biển', vnd: 18500000, cat: 'sea'),
          NkCost(cid: 'b', name: 'Bảo hiểm hàng hóa', vnd: 2860000),
          NkCost(cid: 'c', name: 'Thuế nhập khẩu', vnd: 9000000, cat: 'duty'),
        ],
      );
      final lines = nkCustomsCheck(
        lot,
        fx: 163,
        value: 347360000,
        duty: 10000000,
        vat: 36000000,
        vatRate: 10,
      );
      expect(lines, hasLength(2));
      expect(
        lines[0].text,
        'Trị giá = 2.000.000 ¥ × 163,00 + 21.360.000 ₫ cước, bảo hiểm '
        '(FOB) = 347.360.000 ₫',
      );
      expect(lines[0].ok, isTrue);
      // (347.360.000 + 10.000.000) × 10% = 35.736.000 — lệch 264.000.
      expect(
        lines[1].text,
        'VAT = (347.360.000 + 10.000.000) × 10% = '
        '35.736.000 ₫',
      );
      expect(lines[1].ok, isFalse);
      expect(lines[1].diff, 264000);
    });

    test('CIF không cộng cước; thiếu số thì không có dòng', () {
      const lot = NkLot(
        id: 'x',
        code: 'EP 1',
        stage: NkStage.atPort,
        inco: 'CIF',
        goodsYen: 1000000,
        costs: [NkCost(cid: 'a', name: 'Cước biển', vnd: 9000000, cat: 'sea')],
      );
      final lines = nkCustomsCheck(
        lot,
        fx: 200,
        value: 200000000,
        duty: null,
        vat: null,
        vatRate: 10,
      );
      expect(
        lines.single.text,
        'Trị giá = 1.000.000 ¥ × 200,00 = '
        '200.000.000 ₫',
      );
      expect(
        nkCustomsCheck(
          lot,
          fx: null,
          value: 1,
          duty: null,
          vat: 1,
          vatRate: null,
        ),
        isEmpty,
      );
    });

    test('invoice ¥: Giá trên invoice → cây + hàng mới → tiền hàng', () {
      final fromItems = NkLot.fromJson({
        'id': 'x',
        'code': 'EP 1',
        'items': [
          {'invoice_yen': 100000, 'yen': 120000},
          {'yen': 50000},
        ],
        'news': [
          {'qty': 10, 'yen': 4500},
        ],
        'totals': {'goods_yen': 999},
      });
      expect(nkCustomsInvoiceYen(fromItems), 195000);
      final withInvoice = NkLot.fromJson({
        'id': 'x',
        'code': 'EP 1',
        'invoice_yen': 300000,
        'items': [
          {'yen': 50000},
        ],
      });
      expect(nkCustomsInvoiceYen(withInvoice), 300000);
      expect(
        nkCustomsInvoiceYen(
          NkLot.fromJson({
            'id': 'x',
            'code': 'EP 1',
            'totals': {'goods_yen': 777},
          }),
        ),
        777,
      );
    });

    test('đọc tờ khai: chưa đặt tình trạng mà có số = Đã khai', () {
      final lot = NkLot.fromJson({
        'id': 'x',
        'code': 'EP 1',
        'customs': {'no': '1058', 'duty': 1200, 'cost_added': true},
      });
      expect(lot.customs!.status, 'declared');
      expect(lot.customs!.costAdded, isTrue);
      expect(nkCustomsStatusOf(lot), 'declared');
      expect(
        nkCustomsStatusOf(NkLot.fromJson({'id': 'y', 'code': 'EP 2'})),
        'none',
      );
    });

    test('thân gửi: chữ trống = null, số C/O chỉ khi có mẫu', () {
      const d = NkCustomsDraft(
        no: ' 1058 ',
        payNo: '  ',
        coNo: 'CO-1',
        status: 'declared',
        duty: 0,
      );
      final b = d.body(addToCosts: true);
      expect(b['no'], '1058');
      expect(b['pay_no'], isNull);
      expect(b['co_no'], isNull);
      expect(b['duty'], 0);
      expect(b['add_to_costs'], isTrue);
      expect(b.keys, containsAll(['fx', 'duty_rate', 'vat_rate', 'due']));
      expect(
        const NkCustomsDraft(
          coForm: 'VJ',
          coNo: 'CO-1',
        ).body(addToCosts: false)['co_no'],
        'CO-1',
      );
    });

    test('màn Hải quan: bỏ lô Đặt hàng, ETA mới trước, tổng + lọc + tìm', () {
      final lots = [
        NkLot.fromJson({
          'id': 'a',
          'code': 'EP 1',
          'stage': 'on_board',
          'eta': '2026-12-01',
          'supplier_id': 's1',
          'customs': {
            'no': '111',
            'status': 'cleared',
            'duty': 100,
            'vat': 10,
            'fee': 1,
            'co_form': 'VJ',
            'cost_added': true,
          },
        }),
        NkLot.fromJson({
          'id': 'b',
          'code': 'EP 2',
          'stage': 'at_port',
          'eta': '2026-12-09',
          'supplier_id': 's2',
        }),
        NkLot.fromJson({'id': 'c', 'code': 'EP 3', 'stage': 'ordered'}),
      ];
      final rows = nkCustomsRows(lots);
      expect(rows.map((l) => l.id), ['b', 'a']);
      final sum = NkCustomsSummary.of(rows);
      expect((sum.lots, sum.duty, sum.vat, sum.fee), (2, 100, 10, 1));
      expect(sum.notDeclared.map((l) => l.id), ['b']);
      expect(
        nkCustomsFiltered(
          rows,
          nkNoCustomsFilter,
          notDeclaredOnly: true,
        ).map((l) => l.id),
        ['b'],
      );
      NkCustomsFilter f({String? status, String? costs, String? co}) =>
          (status: status, costs: costs, co: co, supplierId: null);
      expect(nkCustomsFiltered(rows, f(costs: 'added')).single.id, 'a');
      expect(nkCustomsFiltered(rows, f(co: 'none')).single.id, 'b');
      expect(nkCustomsFiltered(rows, f(status: 'none')).single.id, 'b');
      expect(nkCustomsSearch(rows, '111').single.id, 'a');
    });
  });

  group('màn Hải quan (nk-customs)', () {
    void seed(FakeNkApi api) {
      api.byId['l64'] = copyLot(
        api.byId['l64']!,
        customs: NkCustoms.fromJson(const {
          'no': '105893117402',
          'date': '2026-12-02',
          'status': 'declared',
          'fx': 186,
          'vat_rate': 10,
          'value': 781000000,
          'duty': 0,
          'vat': 80000000,
          'fee': 2350000,
          'co_form': 'VJ',
          'cost_added': true,
        }),
      );
      api.byId['l63'] = copyLot(
        api.byId['l63']!,
        customs: NkCustoms.fromJson(const {
          'no': '105882431220',
          'status': 'cleared',
          'duty': 1000000,
          'vat': 5000000,
        }),
      );
    }

    testWidgets('thẻ tổng, nhóm theo tình trạng, lọc lô chưa khai', (t) async {
      await pumpNk(t, initialLocation: ImportRoutes.customsPath, setup: seed);
      // Lô Đặt hàng (EP 66) không có trên màn.
      expect(find.byKey(const ValueKey('nk-cus-lot-l66')), findsNothing);
      expect(find.text('Thuế nhập khẩu'), findsOneWidget);
      expect(find.text('1.000.000đ'), findsOneWidget);
      expect(find.text('85.000.000đ'), findsOneWidget);
      expect(find.text('2.350.000đ'), findsOneWidget);
      // Chưa khai: EP 63B, EP 50 (lô về kho, chưa có tờ khai).
      expect(find.text('CHƯA KHAI · 2'), findsOneWidget);
      expect(find.text('ĐÃ KHAI · 1'), findsOneWidget);
      expect(find.text('82.350.000đ'), findsOneWidget);
      // Đã thông quan gọn thành một dòng; chạm mở.
      expect(find.byKey(const ValueKey('nk-cus-lot-l63')), findsNothing);
      await tapKey(t, 'nk-cus-cleared-open');
      expect(find.byKey(const ValueKey('nk-cus-lot-l63')), findsOneWidget);
      // "Lô chưa có tờ khai" lọc chỉ lô chưa khai.
      await tapKey(t, 'nk-cus-undeclared');
      expect(find.byKey(const ValueKey('nk-cus-lot-l64')), findsNothing);
      expect(find.byKey(const ValueKey('nk-cus-lot-l63b')), findsOneWidget);
    });

    testWidgets('tìm theo số tờ khai; chạm lô mở Tờ khai ngay dưới màn', (
      t,
    ) async {
      await pumpNk(t, initialLocation: ImportRoutes.customsPath, setup: seed);
      await t.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('nk-cus-search')),
          matching: find.byType(EditableText),
        ),
        '10589311',
      );
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('nk-cus-lot-l63b')), findsNothing);
      await tapKey(t, 'nk-cus-lot-l64');
      expect(lastRouter.state.matchedLocation, '/import/customs/l64');
      expect(find.text('Tờ khai hải quan'), findsOneWidget);
    });

    testWidgets('thiếu kho.cost: không thẻ tổng, không số tiền', (t) async {
      await pumpNk(
        t,
        initialLocation: ImportRoutes.customsPath,
        perms: const NkPerms(read: true, write: true, lotsRead: true),
        setup: seed,
      );
      expect(find.byKey(const ValueKey('nk-cus-total')), findsNothing);
      expect(find.text('82.350.000đ'), findsNothing);
      expect(find.byKey(const ValueKey('nk-cus-lot-l64')), findsOneWidget);
    });
  });

  group('Tờ khai hải quan (nk-customs-form)', () {
    testWidgets('lô chưa khai: nhập số, thuế, đưa vào chi phí rồi lưu', (
      t,
    ) async {
      final api = await pumpNk(t, initialLocation: '/import/customs/l63b');
      // Lô chưa chốt, chưa vào chi phí: công tắc bật sẵn như web.
      final sw = t.widget<Switch>(
        find.byKey(const ValueKey('nk-cus-add-switch')),
      );
      expect(sw.value, isTrue);
      await tapKey(t, 'nk-cus-no');
      await t.enterText(
        find.byKey(const ValueKey('nk-cus-no-input')),
        '105893117402',
      );
      await t.tap(find.text('Xong'));
      await t.pumpAndSettle();
      await tapKey(t, 'nk-cus-status');
      await t.tap(find.text('Đã khai').last);
      await t.pumpAndSettle();
      await tapKey(t, 'nk-cus-duty');
      await typeMoney(t, '1420');
      await tapKey(t, 'nk-cus-save');
      final (id, body) = api.customsSaves.single;
      expect(id, 'l63b');
      expect(body['no'], '105893117402');
      expect(body['status'], 'declared');
      expect(body['duty'], 1420);
      expect(body['add_to_costs'], isTrue);
      expect(body.containsKey('co_no'), isTrue);
      // Lưu xong rời màn về Hải quan.
      expect(lastRouter.state.matchedLocation, ImportRoutes.customsPath);
    });

    testWidgets('kiểm tra số: khớp / lệch theo sai số', (t) async {
      await pumpNk(
        t,
        initialLocation: '/import/customs/l64',
        setup: (api) => api.byId['l64'] = copyLot(
          api.byId['l64']!,
          customs: NkCustoms.fromJson(const {
            'no': '1058',
            'fx': 186,
            'vat_rate': 10,
            'value': 781000000,
            'duty': 0,
            'vat': 80000000,
          }),
        ),
      );
      // 4.200.000 ¥ × 186 = 781.200.000 (lệch 200.000 < 0,5%) → khớp;
      // VAT (781.000.000 + 0) × 10% = 78.100.000 → lệch 1.900.000.
      expect(find.byKey(const ValueKey('nk-cus-check')), findsOneWidget);
      expect(find.text('khớp'), findsOneWidget);
      expect(find.text('lệch 1.900.000 ₫'), findsOneWidget);
    });

    testWidgets('422: lỗi dưới đúng ô + băng Chưa lưu được', (t) async {
      final api = await pumpNk(t, initialLocation: '/import/customs/l63b');
      api.failNext = const ValidationException(
        'Dữ liệu không hợp lệ',
        errors: {
          'no': ['Số tờ khai không được dài quá 40 ký tự.'],
        },
      );
      await tapKey(t, 'nk-cus-no');
      await t.enterText(find.byKey(const ValueKey('nk-cus-no-input')), '1');
      await t.tap(find.text('Xong'));
      await t.pumpAndSettle();
      await tapKey(t, 'nk-cus-save');
      expect(find.byKey(const ValueKey('nk-cus-error')), findsOneWidget);
      expect(
        find.text('Số tờ khai không được dài quá 40 ký tự.'),
        findsWidgets,
      );
      expect(lastRouter.state.matchedLocation, '/import/customs/l63b');
    });

    testWidgets('lô đã chốt, tờ khai đã vào chi phí: khoá ô tiền, Mở chốt lô', (
      t,
    ) async {
      final api = await pumpNk(
        t,
        initialLocation: '/import/customs/l50',
        setup: (api) => api.byId['l50'] = copyLot(
          api.byId['l50']!,
          customs: NkCustoms.fromJson(const {
            'no': '1057',
            'status': 'cleared',
            'duty': 12000000,
            'vat': 70000000,
            'cost_added': true,
          }),
        ),
      );
      final duty = t.widget<OmniGroupRow>(
        find.byKey(const ValueKey('nk-cus-duty')),
      );
      expect(duty.onTap, isNull);
      expect(find.byKey(const ValueKey('nk-cus-add-switch')), findsNothing);
      expect(find.text('Mở chốt lô'), findsOneWidget);
      await t.tap(find.text('Mở chốt lô'));
      await t.pumpAndSettle();
      // Khay Mở chốt NK-3, lý do điền sẵn như web.
      expect(find.text('Sửa tờ khai hải quan'), findsOneWidget);
      await tapKey(t, 'nk-reopen-save');
      expect(api.reopens.single, ('l50', 'Sửa tờ khai hải quan'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('nk-cus-closed')), findsNothing);
      expect(
        t.widget<OmniGroupRow>(find.byKey(const ValueKey('nk-cus-duty'))).onTap,
        isNotNull,
      );
    });

    testWidgets('thiếu nk.write: chỉ xem, không nút lưu', (t) async {
      await pumpNk(
        t,
        initialLocation: '/import/customs/l63b',
        perms: const NkPerms(
          read: true,
          write: false,
          cost: true,
          lotsRead: true,
        ),
      );
      expect(find.byKey(const ValueKey('nk-cus-readonly')), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-cus-save')), findsNothing);
      expect(find.byKey(const ValueKey('nk-cus-add')), findsNothing);
    });

    testWidgets('Chi tiết lô: chạm Tờ khai hải quan mở tờ khai của lô', (
      t,
    ) async {
      await pumpNk(t, initialLocation: '/t/l64');
      await tapKey(t, 'nk-lot-customs');
      expect(lastRouter.state.matchedLocation, '/t/l64/customs');
      expect(find.text('Tờ khai hải quan'), findsOneWidget);
    });
  });

  test('menu: Hải quan có khoá, nhãn tab, icon, route dưới /import', () {
    final spec = appItemSpecs['nk_customs']!;
    expect(spec.routeName, ImportRoutes.customs);
    expect(tabLabels['import.customs'], 'Hải quan');
    expect(tabIcons['import.customs'], OmniFillIcons.certificate);
    expect(tabIconsLine['import.customs'], OmniLineIcons.certificate);
    final r = const ImportModule().routes().singleWhere(
      (r) => r.name == ImportRoutes.customs,
    );
    expect(r.path, '/import/customs');
    expect(r.children.single.name, ImportRoutes.customsForm);
    expect(
      ImportModule.lotTree().children.map((c) => c.name),
      contains(ImportRoutes.lotCustoms),
    );
  });
}
