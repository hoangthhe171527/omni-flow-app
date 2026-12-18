import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/domain/sell_money.dart';

/// Hàm tiền thuần của tấm Bán (Tạo đơn 9) — cùng số với web
/// `kho/domain/sell-money.test.ts`.
void main() {
  test('Đã gồm VAT: tách đơn giá chưa VAT', () {
    expect(SellMoney.netOfGross(35500000), 32870370);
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

  test('sortPasted: cây đang lỗi bỏ qua với lý do riêng (Bản Chính 5B)', () {
    const f = KhoUnit(
      id: 'f',
      serial: 'F1',
      kindId: 'k',
      brand: 'YAMAHA',
      faultNote: 'kẹt phím',
    );
    final r = SellMoney.sortPasted(['f1'], [f], const {});
    expect(r.add, isEmpty);
    expect(r.skip.single.why, PasteSkipWhy.faulty);
    expect(PasteSkipWhy.faulty.label, 'đang có lỗi');
    expect(f.sellable, isFalse);
  });

  test('sortPasted: cây chờ giá nhập không bán được (Bản Chính 5B-3)', () {
    final u = KhoUnit.fromJson(const {
      'id': 'w',
      'serial': 'W1',
      'kind_id': 'k',
      'sale': 'available',
      'price_doc_id': 'pm-56',
    });
    expect(u.priceDocId, 'pm-56');
    expect(u.sellable, isFalse);
    final r = SellMoney.sortPasted(['w1'], [u], const {});
    expect(r.add, isEmpty);
    expect(r.skip.single.why, PasteSkipWhy.awaitingPrice);
    expect(PasteSkipWhy.awaitingPrice.label, 'chưa có giá nhập');
  });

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
