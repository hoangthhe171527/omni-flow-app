import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_lots_view.dart';
import 'package:omni_app/modules/inventory/domain/kho_moi_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_out.dart';
import 'package:omni_app/modules/inventory/domain/kho_suppliers.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/kho_moi_ui.dart';

/// Đa ngành Đợt 4 — Kho dùng ngoại tệ chung (06-NGOAI-TE.md §6): NCC giữ
/// đúng mã tiền mua hàng, cây / hoá đơn bán ra đọc khoá `fx*`, tổng nhiều lô
/// theo từng mã.
void main() {
  group('Nhà cung cấp: không ép mã khác VND thành JPY', () {
    test('lưu NCC USD giữ USD (hồi quy lỗi ghi lặng JPY)', () {
      const s = KhoSupplier(id: 's1', name: 'Acme', currency: 'USD');
      final d = KhoSupplierDraft.of(s);
      expect(d.currency, 'USD');
      expect(d.body()['currency'], 'USD');
    });

    test('mọi mã giữ nguyên: CNY, KRW, JPY, VND, mã app chưa biết', () {
      for (final cur in ['CNY', 'KRW', 'JPY', 'VND', 'INR']) {
        final d = KhoSupplierDraft.of(
          KhoSupplier(id: 's', name: 'X', currency: cur),
        );
        expect(d.body()['currency'], cur, reason: cur);
      }
    });

    test('đọc mã chữ thường / thiếu', () {
      expect(
        KhoSupplier.fromJson({'id': 's', 'currency': 'usd'}).currency,
        'USD',
      );
      expect(KhoSupplier.fromJson({'id': 's'}).currency, 'JPY');
    });

    test('đổi loại: Nhập khẩu giữ ngoại tệ đang chọn, Trong nước = VND', () {
      const usd = KhoSupplierDraft(currency: 'USD');
      expect(usd.withType('import').currency, 'USD');
      expect(usd.withType('domestic').currency, 'VND');
      const vnd = KhoSupplierDraft(type: 'domestic', currency: 'VND');
      expect(vnd.withType('import').currency, 'JPY');
    });

    test('ô chọn tiền mua hàng = danh sách API + VND; chữ "mua bằng …"', () {
      final opts = khoSupplierCurrencyOptions('USD');
      expect(opts.first, ('JPY', 'JPY'));
      expect(opts.map((o) => o.$1), containsAll(['USD', 'CNY', 'EUR', 'VND']));
      expect(opts.length, 14);
      expect(khoSupplierCurrencyOptions('INR').last, ('INR', 'INR'));
      expect(khoSupplierBuyText('JPY'), 'mua bằng yên');
      expect(khoSupplierBuyText('VND'), 'mua bằng tiền Việt');
      expect(khoSupplierBuyText('USD'), 'mua bằng USD');
    });
  });

  group('tổng nhiều lô theo từng ngoại tệ', () {
    KhoLot lot(String id, String? cur, num due, {num goods = 0}) =>
        KhoLot.fromJson({
          'id': id,
          'code': id,
          'status': 'in_transit',
          'fx_currency': ?cur,
          'totals': {'due_fx': due, 'goods_fx': goods},
        });

    test('NCC: còn phải trả / trả trước / tiền hàng không cộng lẫn mã', () {
      final st = KhoSupStat.of([
        lot('a', 'JPY', 400000, goods: 560000),
        lot('b', 'USD', 1234, goods: 123456),
        lot('c', 'USD', -500, goods: 1000),
      ]);
      expect(st.dueFx, {'JPY': 400000, 'USD': 1234});
      expect(st.prepaidFx, {'USD': 500});
      expect(st.yenFx, {'JPY': 560000, 'USD': 124456});
      expect(KhoUi.fxTotals(st.dueFx), '400.000 ¥ · 12,34 USD');
      expect(KhoUi.fxTotals(st.yenFx), '560.000 ¥ · 1.244,56 USD');
    });

    test('toàn lô ¥ (thiếu fx_currency): số và chữ như trước', () {
      final st = KhoSupStat.of([
        lot('a', null, 400000, goods: 560000),
        lot('b', null, -50000, goods: 100000),
      ]);
      expect(st.due, 400000);
      expect(st.prepaid, 50000);
      expect(KhoUi.fxTotals(st.dueFx), KhoUi.yen(400000));
      expect(KhoUi.fxTotals(st.prepaidFx), KhoUi.yen(50000));
      expect(KhoUi.fxTotals(st.yenFx), KhoUi.yen(660000));
    });

    test('Lô hàng: thẻ tổng theo mã', () {
      final k = KhoLotsKpi.of([
        lot('a', 'JPY', 400000),
        lot('b', 'USD', 1234),
        lot('c', 'USD', -500),
      ], '2026-12-08');
      expect(k.dueFx, {'JPY': 400000, 'USD': 1234});
      expect(k.prepaidFx, {'USD': 500});
      expect(KhoUi.fxTotals(k.dueFx), '400.000 ¥ · 12,34 USD');
    });

    test('xuất Excel Lô hàng: toàn ¥ giữ cột cũ', () {
      final jp = khoLotsExportRows([
        lot('a', null, 0, goods: 560000),
      ], cost: true);
      expect(jp.single['Tổng giá nhập (yên)'], 560000);
      expect(jp.single.containsKey('Ngoại tệ'), isFalse);
      final mixed = khoLotsExportRows([
        lot('a', 'JPY', 0, goods: 560000),
        lot('b', 'USD', 0, goods: 123456),
      ], cost: true);
      expect(mixed[1]['Ngoại tệ'], 'USD');
      expect(mixed[1]['Tổng giá nhập (ngoại tệ)'], 1234.56);
    });
  });

  group('cây và hoá đơn bán ra đọc khoá chung', () {
    test('KhoUnit: chỉ đọc fx, kèm fx_currency; khoá ¥ bị bỏ qua', () {
      final u = KhoUnit.fromJson({
        'id': 'u1',
        'yen': 1,
        'fx': 123456,
        'invoice_yen': 1,
        'invoice_fx': 100000,
        'fx_currency': 'USD',
      });
      expect((u.yen, u.invoiceYen, u.fxCurrency), (123456, 100000, 'USD'));
      expect(KhoUi.fx(u.yen, u.fxCurrency), '1.234,56 USD');
      final jp = KhoUnit.fromJson({'id': 'u2', 'fx': 126000});
      expect((jp.yen, jp.fxCurrency), (126000, null));
      expect(KhoUi.fx(jp.yen, jp.fxCurrency), KhoUi.yen(126000));
      expect(KhoUnit.fromJson({'id': 'u3', 'yen': 126000}).yen, isNull);
    });

    test('KhoInvoiceRow: chỉ đọc invoice_fx / by_fx; kpi.fx theo mã', () {
      final r = KhoInvoiceRow.fromJson({
        'id': 'u1',
        'invoice_jpy': 1,
        'invoice_fx': 123456,
        'by_yen': false,
        'by_fx': true,
        'fx_currency': 'USD',
      });
      expect((r.invoiceJpy, r.byYen, r.fxCurrency), (123456, true, 'USD'));
      final jp = KhoInvoiceRow.fromJson({'id': 'u2', 'invoice_fx': 85000});
      expect((jp.invoiceJpy, jp.fxCurrency), (85000, 'JPY'));
      final legacy = KhoInvoiceRow.fromJson({
        'id': 'u3',
        'invoice_jpy': 85000,
        'by_yen': true,
      });
      expect((legacy.invoiceJpy, legacy.byYen), (null, false));
      final p = KhoInvoicePage.fromRaw({
        'data': const [],
        'meta': {
          'kpi': {
            'vnd': 1,
            'fx': {'JPY': 400000, 'USD': 1234},
          },
        },
      });
      expect(p.kpi['vnd'], 1);
      expect(p.kpiFx, {'JPY': 400000, 'USD': 1234});
    });
  });
}
