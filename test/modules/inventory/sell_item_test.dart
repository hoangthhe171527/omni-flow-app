import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/domain/order_draft.dart';
import 'package:omni_app/modules/inventory/domain/presale.dart';
import 'package:omni_app/modules/inventory/domain/sell_item.dart';

/// Giá theo khách, thân gửi máy chủ của món bán (Bản Chính đợt 4A).
void main() {
  const dealer = Buyer(
    level: DraftPrice.wholesale,
    dealer: true,
    discountPct: 3,
  );

  test('giá gợi ý: sỉ trừ chiết khấu đại lý, tròn nghìn; lẻ giữ nguyên', () {
    expect(sellPrice(32_550_000, 36_000_000, Buyer.anyone), 36000000);
    expect(sellPrice(32_550_000, 36_000_000, dealer), 31574000);
    // Bán giá sỉ cho khách lẻ: không chiết khấu.
    expect(
      sellPrice(
        32_550_000,
        36_000_000,
        const Buyer(level: DraftPrice.wholesale, discountPct: 3),
      ),
      32550000,
    );
    expect(sellPrice(null, 36_000_000, dealer), 36000000);
  });

  test('hàng mới dành bán lẻ: đại lý chỉ mua phần còn lại', () {
    SellItem goods(int qty, int retail) => SellItem.goods(
      KhoItem.fromJson({
        'id': 'i1',
        'brand': 'YAMAHA',
        'model': 'Ghế',
        'available': qty,
        'retail_qty': retail,
        'ws': 1000000,
        'rt': 1500000,
      }),
    );
    expect(goods(8, 2).roomFor(Buyer.anyone), 8);
    expect(goods(8, 2).roomFor(dealer), 6);
    expect(goods(2, 2).retailLocked(dealer), isTrue);
    expect(goods(2, 2).sellableTo(Buyer.anyone), isTrue);
    expect(goods(0, 0).taken, isTrue);
    final pick = goods(8, 2).pick(dealer, qty: 3);
    expect(pick.line.toJson(), containsPair('qty', 3));
    expect(pick.hint.suggestedPrice, 970000);
  });

  const lot = DraftLot(id: 'L1', code: 'EP 64');
  final lines = [
    DraftLine.unit('u1'),
    DraftLine.item('p1', qty: 2).copyWith(unitPrice: () => 1200000),
    DraftLine.lotUnit('L1', 'i7').copyWith(unitPrice: () => 28000000),
    DraftLine.lotItem('L2', 'n2', qty: 3).copyWith(unitPrice: () => 900000),
  ];

  test('thêm vào đơn đang mở: chia theo loại hàng', () {
    expect(appendOrderBody(customerId: 'c1', orderId: 'o9', lines: lines), {
      'customer_id': 'c1',
      'order_id': 'o9',
      'unit_ids': ['u1'],
      'prices': <String?, int>{},
      'items': [
        {'product_id': 'p1', 'qty': 2, 'price': 1200000},
      ],
      'lot_lines': [
        {'lot_id': 'L1', 'iid': 'i7', 'unit_price': 28000000},
        {'lot_id': 'L2', 'nid': 'n2', 'qty': 3, 'unit_price': 900000},
      ],
    });
    expect(
      appendOrderBody(
        customerId: 'c1',
        orderId: 'o9',
        lines: [lines.first],
      ).keys,
      ['customer_id', 'order_id', 'unit_ids', 'prices'],
    );
  });

  OrderDraft draft(DraftFields f, Map<String, DraftLineInfo> infos) =>
      OrderDraft(rev: 3, fields: f, infos: infos);

  test('báo giá từ giỏ: giữ đúng món, bỏ món không còn bán', () {
    final free = DraftLine.free(name: 'Phí', qty: 1, unitPrice: 500000);
    final all = [...lines, free];
    final body = quoteFromDraft(
      draft(DraftFields(customerId: 'c1', lines: all), {
        for (final (i, l) in all.indexed)
          l.key: DraftLineInfo(
            label: 'Món $i',
            price: l.unitPrice ?? 35000000,
            lot: l.lotId == null ? null : lot,
            state: i == 1 ? DraftLineState.short : DraftLineState.ok,
          ),
      }),
    );
    final items = (body['line_items']! as List).cast<Map<String, Object?>>();
    expect(
      [for (final l in items) l['item_ref']],
      [
        {'kind': 'unit', 'id': 'u1'},
        {'kind': 'lot', 'id': 'L1:i7'},
        {'kind': 'lot_item', 'id': 'L2:n2'},
        {'kind': 'free', 'id': null},
      ],
    );
    expect(body['title'], 'Món 0 +3');
    expect(body['price_mode'], 'retail');
    expect(body['vat_mode'], 'none');
  });

  test('báo giá từ giỏ giá đã gồm VAT: tách VAT, tổng khách trả không đổi', () {
    final l = DraftLine.item('p1', qty: 2);
    final body = quoteFromDraft(
      draft(DraftFields(customerId: 'c1', vat: DraftVat.incl, lines: [l]), {
        l.key: const DraftLineInfo(label: 'Ghế', price: 1080001),
      }),
    );
    final line = (body['line_items']! as List).single as Map;
    expect(line['unit_price'], 1000001);
    expect(body['vat_mode'], 'custom');
    expect(
      (line['unit_price'] as int) * 2 + (body['vat_amount']! as int),
      2160002,
    );
  });

  test('yêu cầu xưởng chỉ hỏi cho cây vào quy trình checklist', () {
    final unit = DraftLine.unit('u1');
    expect(
      asksWorkRequest(unit, const DraftLineInfo(category: 'Đàn điện')),
      isTrue,
    );
    expect(
      asksWorkRequest(unit, const DraftLineInfo(category: 'Upright')),
      isFalse,
    );
    expect(
      asksWorkRequest(
        DraftLine.item('i1'),
        const DraftLineInfo(category: 'Đàn điện'),
      ),
      isFalse,
    );
  });

  group('Lô mở bán trước', () {
    final l = PresaleLot.parse({
      'presale': [
        {
          'lot_id': 'L1',
          'lot_code': 'EP 64',
          'iid': 'a',
          'model': 'U1H',
          'rt': 38500000,
        },
        {
          'lot_id': 'L1',
          'lot_code': 'EP 64',
          'iid': 'b',
          'model': 'U1H',
          'rt': 38500000,
        },
      ],
      'presale_items': [
        {
          'lot_id': 'L1',
          'nid': 'n1',
          'brand': 'Ghế',
          'model': 'BX-2',
          'open_qty': 4,
          'rt': 1250000,
        },
        {'lot_id': 'L1', 'nid': 'n2', 'model': 'Hết', 'open_qty': 0},
      ],
    }).single;

    test('gom cây theo model, bỏ hàng đã hết', () {
      expect(l.entries.map((e) => (e.label, e.open)), [
        ('U1H', 2),
        ('Ghế BX-2', 4),
      ]);
      expect((l.units, l.items), (2, 4));
    });

    test('bỏ qua cây đã có trong giỏ', () {
      final picks = l.picks(
        l.entries.first,
        2,
        Buyer.anyone,
        taken: {'l:L1:a'},
      );
      expect(picks.map((p) => p.line.iid), ['b']);
      expect(picks.single.hint.lot!.code, 'EP 64');
      expect(picks.single.hint.suggestedPrice, 38500000);
      final stool = l.picks(l.entries.last, 3, Buyer.anyone).single;
      expect((stool.line.nid, stool.line.qty), ('n1', 3));
      expect(l.openFor(l.entries.last, {'n:L1:n1'}), 0);
    });
  });
}
