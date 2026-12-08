import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:omni_app/modules/import/domain/nk_costs.dart';
import 'package:omni_app/modules/import/domain/nk_format.dart';
import 'package:omni_app/modules/import/domain/nk_lot_form.dart';
import 'package:omni_app/modules/import/domain/nk_lot_grid.dart';
import 'package:omni_app/modules/import/domain/nk_lot_ops.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/domain/nk_pay.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/kho_moi_ui.dart';

/// Đa ngành Đợt 4 — app dùng ngoại tệ chung (06-NGOAI-TE.md §6, bước contract
/// §9): chỉ đọc khoá `fx*` (khoá ¥ bị bỏ qua), hiện theo mã + exponent, chỉ
/// ghi khoá `fx`. Lô JPY ra y như trước.
void main() {
  // Thân cũ chép nguyên văn: NkFormat.yen, KhoUi.yen.
  final decimal = NumberFormat.decimalPattern('vi_VN');
  final group0 = NumberFormat('#,##0', 'vi_VN');
  String oldNkYen(num n) => '${decimal.format(n.round())} ¥';
  String oldKhoYen(num? n) => n == null ? '—' : '${group0.format(n.round())} ¥';

  KhoLot usdLot({Map<String, dynamic> extra = const {}}) => KhoLot.fromJson({
    'id': 'u1',
    'code': 'US 1',
    'status': 'received',
    'fx_currency': 'USD',
    'rate': 25000,
    'invoice_yen': 1,
    'invoice_fx': 123456,
    'items': [
      {
        'iid': 'a',
        'model': 'P1',
        'status': 'received',
        'yen': 999,
        'fx': 123456,
        'invoice_yen': 1,
        'invoice_fx': 100000,
      },
    ],
    'news': [
      {'nid': 'n1', 'model': 'Ghế', 'qty': 2, 'yen': 7, 'fx': 2550},
    ],
    'costs': [
      {'cid': 'c1', 'name': 'Tiền hàng', 'jpy': 3, 'fx': 123456},
    ],
    'totals': {
      'fx_currency': 'USD',
      'fx_exponent': 2,
      'goods_yen': 1,
      'goods_fx': 128556,
      'due_yen': 1,
      'due_fx': 1234,
      'paid_fx': 127322,
      'received_fx': 123456,
      'fx_without_vnd': 1,
      'yen_without_vnd': 0,
      'cost_basis_vnd': 40000000,
      'per_unit_vnd': 0,
    },
    ...extra,
  });

  group('định dạng: JPY y hệt bản cũ', () {
    test('NkFormat.fx = NkFormat.yen cũ cho JPY / thiếu mã', () {
      for (final n in <num>[0, 1, 999, 126000, 1250000, -400000, 1.5]) {
        expect(NkFormat.fx(n, 'JPY'), oldNkYen(n), reason: '$n');
        expect(NkFormat.fx(n, null), oldNkYen(n), reason: '$n');
        expect(NkFormat.yen(n), oldNkYen(n));
      }
      expect(NkFormat.fx(123456, 'USD'), '1.234,56 USD');
      expect(NkFormat.perFx(null), 'đ/¥');
      expect(NkFormat.perFx('USD'), 'đ/USD');
      expect(NkFormat.fxUnit('JPY'), ' ¥');
    });

    test('KhoUi.fx = KhoUi.yen cũ cho JPY; null → —', () {
      for (final n in <num?>[null, 0, 560000, 1250000, -50000, 2.5]) {
        expect(KhoUi.fx(n, 'JPY'), oldKhoYen(n), reason: '$n');
        expect(KhoUi.fx(n, null), oldKhoYen(n), reason: '$n');
      }
      expect(KhoUi.fx(null, 'USD'), '—');
      expect(KhoUi.fx(2550, 'USD'), '25,50 USD');
      expect(KhoUi.due(400000), oldKhoYen(400000));
      expect(KhoUi.due(-50000), 'Trả trước ${oldKhoYen(50000)}');
      expect(KhoUi.due(-1234, 'USD'), 'Trả trước 12,34 USD');
    });

    test('tổng theo mã: không cộng lẫn, rỗng = 0 ¥ như cũ', () {
      expect(NkFormat.fxTotals(const {}), '0 ¥');
      expect(NkFormat.fxTotals(const {'JPY': 400000}), oldNkYen(400000));
      expect(
        NkFormat.fxTotals(const {'USD': 1234, 'CNY': 5, 'JPY': 7}),
        '7 ¥ · 0,05 CNY · 12,34 USD',
      );
      expect(KhoUi.fxTotals(const {}), '0 ¥');
      expect(KhoUi.fxTotals(const {'JPY': 0.0}), '0 ¥');
      expect(
        KhoUi.fxTotals(const {'JPY': 400000.0, 'USD': 1234.0}),
        '400.000 ¥ · 12,34 USD',
      );
    });
  });

  group('đọc lô: chỉ khoá chung, khoá ¥ bị bỏ qua', () {
    test('KhoLot USD đọc fx*, fx_currency, fx_exponent', () {
      final l = usdLot();
      expect(l.fxCurrency, 'USD');
      expect(l.fxExponent, 2);
      expect(l.invoiceYen, 123456);
      expect(l.items.single.yen, 123456);
      expect(l.items.single.invoiceYen, 100000);
      expect(l.news.single.yen, 2550);
      expect(l.costs!.single.jpy, 123456);
      expect(l.totals.goodsYen, 128556);
      expect(l.totals.dueYen, 1234);
      expect(l.totals.paidYen, 127322);
      expect(l.totals.receivedYen, 123456);
      expect(l.totals.yenWithoutVnd, 1);
      expect(l.toVnd(123456, 25400), 31357824);
    });

    test('lô chỉ có khoá ¥ (API cũ): không đọc số nào', () {
      final l = KhoLot.fromJson({
        'id': 'j0',
        'code': 'EP 0',
        'invoice_yen': 900000,
        'items': [
          {'iid': 'a', 'yen': 126000, 'invoice_yen': 100000},
        ],
        'costs': [
          {'cid': 'c1', 'jpy': 560000},
        ],
        'totals': {'goods_yen': 560000, 'due_yen': 378000},
      });
      expect(l.invoiceYen, isNull);
      expect(l.items.single.yen, isNull);
      expect(l.items.single.invoiceYen, isNull);
      expect(l.costs!.single.jpy, 0);
      expect(l.totals.dueYen, isNull);
    });

    test('lô JPY (thiếu fx_currency) = JPY, số như trước', () {
      final l = KhoLot.fromJson({
        'id': 'j1',
        'code': 'EP 1',
        'invoice_fx': 900000,
        'items': [
          {'iid': 'a', 'fx': 126000, 'invoice_fx': 100000},
        ],
        'costs': [
          {'cid': 'c1', 'fx': 560000},
        ],
        'totals': {'goods_fx': 560000, 'due_fx': 378000, 'fx_without_vnd': 2},
      });
      expect(l.fxCurrency, 'JPY');
      expect(l.fxExponent, 0);
      expect(l.invoiceYen, 900000);
      expect(l.items.single.yen, 126000);
      expect(l.items.single.invoiceYen, 100000);
      expect(l.costs!.single.jpy, 560000);
      expect(l.totals.dueYen, 378000);
      expect(l.totals.yenWithoutVnd, 2);
      expect(l.toVnd(126000, 190), (126000 * 190.0).round());
      // Hiện như trước.
      expect(KhoUi.fx(l.totals.dueYen, l.fxCurrency), oldKhoYen(378000));
      expect(KhoUi.due(l.totals.dueYen, l.fxCurrency), oldKhoYen(378000));
    });

    test('NkLot USD: due/goods/invoice/pay_rows/khoản từ khoá chung', () {
      final l = NkLot.fromJson({
        'id': 'u1',
        'code': 'US 1',
        'fx_currency': 'USD',
        'invoice_yen': 1,
        'invoice_fx': 123456,
        'pay_rows': [
          {'name': 'Tiền hàng', 'yen': false, 'fx': true},
          {'name': 'Phí LCC', 'yen': false},
        ],
        'costs': [
          {
            'cid': 'c1',
            'name': 'Tiền hàng lần 1',
            'jpy': 1,
            'fx': 100000,
            'vnd': 25400000,
            'status': 'paid',
            'cat': 'goods',
            'date': '2026-12-01',
          },
        ],
        'totals': {
          'fx_currency': 'USD',
          'fx_exponent': 2,
          'due_yen': 1,
          'due_fx': 23456,
          'goods_yen': 1,
          'goods_fx': 123456,
        },
      });
      expect(l.fxCurrency, 'USD');
      expect(l.fxExponent, 2);
      expect(l.dueYen, 23456);
      expect(l.goodsYen, 123456);
      expect(l.invoiceYen, 123456);
      expect(l.payRows.map((r) => r.yen), [true, false]);
      final c = l.costs.single;
      expect(c.jpy, 100000);
      // 25.400.000 ₫ cho 1.000,00 USD → 25.400 ₫ / USD (không phải 254).
      expect(c.rate, 25400);
      expect(lastYenPayRate(l.costs), 25400);
      expect(NkFormat.fx(l.dueYen!, l.fxCurrency), '234,56 USD');
    });

    test('NkLot JPY hiện như trước', () {
      final l = NkLot.fromJson({
        'id': 'j1',
        'code': 'EP 1',
        'costs': [
          {
            'cid': 'c1',
            'name': 'Tiền hàng',
            'fx': 400000,
            'vnd': 76000000,
            'status': 'paid',
          },
        ],
        'totals': {'due_fx': 378000, 'goods_fx': 778000},
      });
      expect(l.fxCurrency, 'JPY');
      expect(l.fxExponent, 0);
      expect(NkFormat.fx(l.dueYen!, l.fxCurrency), oldNkYen(378000));
      expect(l.costs.single.rate, 76000000 / 400000);
      expect(lastYenPayRate(l.costs), 190);
    });
  });

  group('tính ₫ theo exponent', () {
    test('ước ₫ khoản Dự kiến: USD chia 100, JPY như cũ', () {
      expect(
        estVnd(
          jpy: 123456,
          vnd: 0,
          paid: false,
          refund: false,
          rate: 25400,
          exponent: 2,
        ),
        31357824,
      );
      expect(
        estVnd(jpy: 400000, vnd: 0, paid: false, refund: false, rate: 190.5),
        (400000 * 190.5).round(),
      );
    });

    test('chốt giá vốn lô USD: giá vốn sẽ ghi = round(fx × tỉ lệ ÷ 100)', () {
      final calc = nkCloseCalc(usdLot(), 25400);
      expect(calc.recYen, 123456);
      expect(calc.next, 31357824);
      expect(calc.provisional, 30864000); // 123456 × 25.000 ÷ 100
      expect(calc.diff, 31357824 - 30864000);
      expect(nkEstimateCost(usdLot(), 123456), 30864000);
    });

    test('chốt giá vốn lô JPY: đúng biểu thức cũ', () {
      final l = KhoLot.fromJson({
        'id': 'j1',
        'status': 'received',
        'rate': 200,
        'items': [
          {'iid': 'a', 'status': 'received', 'fx': 123456},
        ],
        'totals': {'cost_basis_vnd': 40000000, 'per_unit_vnd': 0},
      });
      final calc = nkCloseCalc(l, 186.5);
      expect(calc.next, (123456 * 186.5).round());
      expect(calc.provisional, (123456 * 200.0).round());
    });
  });

  group('ghi: chỉ khoá fx', () {
    test('dòng hàng, hàng mới, cây thừa gửi fx / invoice_fx', () {
      const row = NkItemRow(model: 'P1', yen: 123456, invoiceYen: 100000);
      final j = row.toJson('k-up');
      expect(j['fx'], 123456);
      expect(j['invoice_fx'], 100000);
      expect(j.containsKey('yen'), isFalse);
      expect(j.containsKey('invoice_yen'), isFalse);
      final n = const NkNewsRow(model: 'Ghế', qty: 2, yen: 2550).toJson('k');
      expect((n['fx'], n.containsKey('yen')), (2550, false));
      final x = const NkReceiveExtra(model: 'UX3', yen: 135000).toJson('k');
      expect((x['fx'], x.containsKey('yen')), (135000, false));
    });

    test('lô mới gửi fx_currency; sửa lô chỉ gửi khi đổi mã', () {
      const d = NkLotDraft(code: 'US 1', fxCurrency: 'USD', invoiceYen: 123456);
      final body = nkLotBody(
        d,
        withItems: false,
        withInvoiceYen: true,
        unitKind: '',
        qtyKind: '',
      );
      expect(body['fx_currency'], 'USD');
      expect(body.containsKey('invoice_yen'), isFalse);
      expect(body['invoice_fx'], 123456);
      final same = nkLotBody(
        d,
        origCurrency: 'USD',
        withItems: false,
        withInvoiceYen: false,
        unitKind: '',
        qtyKind: '',
      );
      expect(same.containsKey('fx_currency'), isFalse);
      expect(same.containsKey('invoice_fx'), isFalse);
      final changed = nkLotBody(
        d,
        origCurrency: 'JPY',
        withItems: false,
        withInvoiceYen: false,
        unitKind: '',
        qtyKind: '',
      );
      expect(changed['fx_currency'], 'USD');
    });

    test('NkLotDraft.of giữ ngoại tệ của lô', () {
      final d = NkLotDraft.of(usdLot());
      expect(d.fxCurrency, 'USD');
      expect(d.fxExponent, 2);
      expect(d.invoiceYen, 123456);
      expect(d.items.single.yen, 123456);
    });

    test('lô mới theo ngoại tệ NCC; rate0 chỉ khi cùng ngoại tệ', () {
      const usd = KhoSupplier(id: 's1', currency: 'USD', rate0: 25400);
      const vnd = KhoSupplier(id: 's2', currency: 'VND', rate0: 190);
      final a = const NkLotDraft().withSupplier(usd, isNew: true);
      expect((a.fxCurrency, a.rate), ('USD', 25400));
      // NCC tiền Việt: lô giữ JPY, luật cũ (rate0 vẫn điền).
      final b = const NkLotDraft().withSupplier(vnd, isNew: true);
      expect((b.fxCurrency, b.rate), ('JPY', 190));
      // Lô đang USD chọn NCC tiền Việt: giữ USD, không lấy rate0 của ¥.
      final c = a.withSupplier(vnd, isNew: true);
      expect((c.fxCurrency, c.rate), ('USD', 25400));
      // Sửa lô cũ: đổi NCC không đổi ngoại tệ.
      final old = const NkLotDraft(
        fxCurrency: 'JPY',
      ).withSupplier(usd, isNew: false);
      expect(old.fxCurrency, 'JPY');
    });
  });

  group('lưới hàng: nhãn, dán, nhập tệp theo ngoại tệ', () {
    test('nhãn cột: JPY giữ chữ cũ', () {
      expect(NkGridCol.yen.labelFor('JPY'), 'Giá Yên thực tế');
      expect(NkGridCol.invoiceYen.labelFor(null), 'Giá Invoice (JPY)');
      expect(NkGridCol.yen.labelFor('USD'), 'Giá thực tế (USD)');
      expect(NkGridCol.invoiceYen.labelFor('CNY'), 'Giá Invoice (CNY)');
      expect(NkGridCol.model.labelFor('USD'), 'Model');
    });

    test('ô giá dán theo đơn vị lớn → đơn vị nhỏ', () {
      expect(nkCellFx('12,34', 2), 1234);
      expect(nkCellFx(12.34, 2), 1234);
      expect(nkCellFx('1.234,56', 2), 123456);
      expect(nkCellFx('126.000', 0), nkCellMoney('126.000'));
      expect(nkCellFx(126000, 0), 126000);
      expect(nkCellFx(null, 2), isNull);
    });

    test('nhập tệp lô USD: tiêu đề theo mã, giá theo exponent', () {
      final imp = nkRowsFromSheet(
        [
          ['Model', 'Serial', 'Giá thực tế (USD)', 'Giá Invoice (USD)'],
          ['P1', 'S1', 1234.56, '1.000,00'],
        ],
        const [],
        const [],
        'k-up',
        fxExponent: 2,
      )!;
      expect(imp.units.single.yen, 123456);
      expect(imp.units.single.invoiceYen, 100000);
      final jp = nkRowsFromSheet(
        [
          ['Model', 'Serial', 'Giá Yên thực tế', 'Giá Invoice (JPY)'],
          ['P1', 'S1', 126000, '100.000'],
        ],
        const [],
        const [],
        'k-up',
      )!;
      expect(jp.units.single.yen, 126000);
      expect(jp.units.single.invoiceYen, 100000);
    });
  });

  group('tổng nhiều lô không cộng lẫn ngoại tệ', () {
    KhoLot lot(String id, String cur, num due, {num goods = 1000}) =>
        KhoLot.fromJson({
          'id': id,
          'code': id,
          'status': 'ordered',
          'fx_currency': cur,
          'totals': {'due_fx': due, 'goods_fx': goods},
        });

    test('Chi phí nhập hàng: còn phải trả theo mã', () {
      final s = NkCostSummary.of([
        lot('a', 'JPY', 400000),
        lot('b', 'USD', 1234),
        lot('c', 'USD', 100),
        lot('d', 'USD', -500),
      ]);
      expect(s.dueYen, 400000);
      expect(s.dueFx, {'JPY': 400000, 'USD': 1334});
      expect(s.dueLots, 3);
      expect(NkFormat.fxTotals(s.dueFx), '400.000 ¥ · 13,34 USD');
    });

    test('chia theo tiền hàng mà khác ngoại tệ: không hợp lệ', () {
      final mixed = NkSplitPlan(
        rows: [lot('a', 'JPY', 0), lot('b', 'USD', 0)],
        picked: null,
        by: NkSplitBy.yen,
        manual: const {},
        amount: 1000000,
        name: 'Phí LCC',
      );
      expect(mixed.mixedFx, isTrue);
      expect(mixed.valid, isFalse);
      final units = NkSplitPlan(
        rows: [lot('a', 'JPY', 0), lot('b', 'USD', 0)],
        picked: null,
        by: NkSplitBy.manual,
        manual: const {'a': 400000, 'b': 600000},
        amount: 1000000,
        name: 'Phí LCC',
      );
      expect(units.mixedFx, isFalse);
      expect(units.valid, isTrue);
    });

    test('xuất Excel: toàn ¥ giữ cột cũ; có USD thêm cột Ngoại tệ', () {
      final jp = nkCostsExportRows([lot('a', 'JPY', 400000, goods: 560000)]);
      expect(jp.single['Tổng giá nhập (yên)'], 560000);
      expect(jp.single.containsKey('Ngoại tệ'), isFalse);
      final mixed = nkCostsExportRows([
        lot('a', 'JPY', 400000, goods: 560000),
        lot('b', 'USD', 1234, goods: 123456),
      ]);
      expect(mixed[0]['Ngoại tệ'], 'JPY');
      expect(mixed[0]['Tổng giá nhập (ngoại tệ)'], 560000);
      expect(mixed[1]['Ngoại tệ'], 'USD');
      expect(mixed[1]['Tổng giá nhập (ngoại tệ)'], 1234.56);
      expect(mixed[1]['Cần thanh toán (ngoại tệ)'], 12.34);
    });
  });
}
