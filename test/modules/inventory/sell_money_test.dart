import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/domain/sell_money.dart';

/// Hàm tiền thuần của tấm Bán (Tạo đơn 9) — cùng số với web
/// `kho/domain/sell-money.test.ts`.
void main() {
  test('Đã gồm VAT: tách đơn giá chưa VAT, tổng giữ nguyên', () {
    expect(SellMoney.netOfGross(35500000), 32870370);
    final s = SellMoney.splitVatIncluded([
      (price: 35500000, qty: 1),
      (price: 500000, qty: 2),
    ]);
    expect(s.nets, [32870370, 462963]);
    expect(s.gross, 36500000);
    expect(s.goods, 32870370 + 2 * 462963);
    expect(s.goods + s.vat, s.gross);
  });

  test('priceFlag: dưới vốn nặng hơn dưới sàn; không có giá thì không báo', () {
    expect(SellMoney.priceFlag(30, 40, 35), PriceFlag.belowCost);
    expect(SellMoney.priceFlag(38, 40, 35), PriceFlag.belowFloor);
    expect(SellMoney.priceFlag(38, 40, null), PriceFlag.belowFloor);
    expect(SellMoney.priceFlag(41, 40, 35), isNull);
    expect(SellMoney.priceFlag(null, 40, 35), isNull);
    expect(SellMoney.priceFlag(0, 40, 35), isNull);
  });

  test('creditCheck: hạn mức trống / 0 = không giới hạn; nợ âm tính 0', () {
    expect(SellMoney.creditCheck(20, 40, 25), (over: true, after: 45));
    expect(SellMoney.creditCheck(20, 40, 20), (over: false, after: 40));
    expect(SellMoney.creditCheck(20, null, 999), (over: false, after: 1019));
    expect(SellMoney.creditCheck(20, 0, 999).over, isFalse);
    expect(SellMoney.creditCheck(-5, 10, 8), (over: false, after: 8));
  });

  test(
    'parseSerials: tách phẩy / xuống dòng, bỏ trùng không phân biệt hoa',
    () {
      expect(SellMoney.parseSerials(' ks2f-1, KS2F-1;u3\n\nU3  b7 '), [
        'ks2f-1',
        'u3',
        'b7',
      ]);
    },
  );

  test('sortPasted: thêm cây còn bán; bỏ qua thiếu / đã giữ / đã có', () {
    const a = KhoUnit(id: 'a', serial: 'KS 1', kindId: 'k', brand: 'KAWAI');
    const b = KhoUnit(
      id: 'b',
      serial: 'U3',
      kindId: 'k',
      brand: 'YAMAHA',
      sale: KhoSale.reserved,
    );
    const c = KhoUnit(id: 'c', serial: 'C9', kindId: 'k', brand: 'YAMAHA');
    final r = SellMoney.sortPasted(['ks1', 'u3', 'zz', 'c9'], [a, b, c], {'c'});
    expect([for (final u in r.add) u.id], ['a']);
    expect(
      [for (final s in r.skip) (s.serial, s.why)],
      [
        ('u3', PasteSkipWhy.held),
        ('zz', PasteSkipWhy.missing),
        ('c9', PasteSkipWhy.inCart),
      ],
    );
  });
}
