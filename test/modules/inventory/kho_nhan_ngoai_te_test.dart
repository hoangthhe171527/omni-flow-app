import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/utils/fx_money.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_lots_view.dart';
import 'package:omni_app/modules/inventory/domain/kho_out.dart';
import 'package:omni_app/modules/inventory/domain/kho_stock.dart';
import 'package:omni_app/modules/inventory/domain/kho_suppliers.dart';

/// Dọn cuối Gói ngành (06-NGOAI-TE): nhãn "¥" còn sót theo mã ngoại tệ của
/// lô / nhà cung cấp. JPY (và API cũ, thiếu mã) giữ y chữ cũ.
void main() {
  test('FxMoney.commonSymbol', () {
    expect(FxMoney.commonSymbol(const []), '¥');
    expect(FxMoney.commonSymbol(const [null, 'JPY']), '¥');
    expect(FxMoney.commonSymbol(const ['USD', 'usd']), 'USD');
    expect(FxMoney.commonSymbol(const ['USD', 'JPY']), isNull);
  });

  test('sheet Điền tỉ giá xuất hóa đơn', () {
    expect(khoInvoiceRateLabel(const []), 'Tỉ giá (đ cho 1 ¥)');
    expect(khoInvoiceRateLabel(const ['JPY']), 'Tỉ giá (đ cho 1 ¥)');
    expect(khoInvoiceRateLabel(const ['USD']), 'Tỉ giá (đ cho 1 USD)');
    expect(
      khoInvoiceRateLabel(const ['USD', 'CNY']),
      'Tỉ giá (đ cho 1 đơn vị ngoại tệ)',
    );
  });

  test('nhật ký NCC: rate0 theo tiền mua hàng', () {
    const e = KhoAuditEntry(
      id: 'a',
      action: 'updated',
      at: '',
      fields: ['rate0', 'phone'],
    );
    expect(
      khoSupplierAuditText(e),
      'Sửa Tỉ lệ tạm tính cho lô mới (đ/¥), Điện thoại',
    );
    expect(
      khoSupplierAuditText(e, currency: 'JPY'),
      'Sửa Tỉ lệ tạm tính cho lô mới (đ/¥), Điện thoại',
    );
    expect(
      khoSupplierAuditText(e, currency: 'USD'),
      'Sửa Tỉ lệ tạm tính cho lô mới (đ/USD), Điện thoại',
    );
  });

  test('sắp xếp Lô: Còn phải trả theo mã', () {
    const jpy = KhoLot(id: 'a');
    const usd = KhoLot(id: 'b', fxCurrency: 'USD');
    expect(KhoLotsSort.due.labelFor(const []), 'Còn phải trả (¥)');
    expect(KhoLotsSort.due.labelFor(const [jpy]), 'Còn phải trả (¥)');
    expect(KhoLotsSort.due.labelFor(const [usd]), 'Còn phải trả (USD)');
    expect(
      KhoLotsSort.due.labelFor(const [jpy, usd]),
      'Còn phải trả (ngoại tệ)',
    );
    expect(KhoLotsSort.arrive.labelFor(const [usd]), 'Ngày về kho');
  });

  test('Tồn kho: sắp xếp và cột giá ngoại tệ', () {
    List<String> labels(List<String?> cur) => [
      for (final s in khoStockSorts(const [], currencies: cur))
        if (s.wire == 'yen' || s.wire == 'invYen') s.label,
    ];
    expect(labels(const []), ['Giá Yên', 'Giá Invoice (JPY)']);
    expect(labels(const ['JPY']), ['Giá Yên', 'Giá Invoice (JPY)']);
    expect(labels(const ['USD']), ['Giá USD', 'Giá Invoice (USD)']);
    expect(labels(const ['USD', 'JPY']), [
      'Giá ngoại tệ',
      'Giá Invoice (ngoại tệ)',
    ]);
    // Cùng wire → chọn lại vẫn khớp.
    expect(
      khoStockSorts(const [], currencies: const ['USD']),
      KhoStockSort.values,
    );
    expect(KhoStockCol.yen.labelFor(const []), 'Giá Yên · Invoice');
    expect(KhoStockCol.yen.labelFor(const ['USD']), 'Giá USD · Invoice');
    expect(KhoStockCol.serial.labelFor(const ['USD']), 'Serial');
  });
}
