import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/import/domain/nk_costs.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';

/// NK-5: phép tính Chi phí nhập hàng + chia khoản chi nhiều lô — chép web
/// `costs-page.tsx` (`split`), `lot-money.ts` (`splitParts`),
/// `cost-split-dialog.tsx` và API `KhoLots::costSummary`.
void main() {
  KhoLot lot(
    String id, {
    String status = 'in_transit',
    bool closed = false,
    double goodsYen = 0,
    double due = 0,
    double paidVnd = 0,
    bool ready = false,
    int units = 0,
    int news = 0,
    String? ordered,
    String? supplierId,
    List<KhoLotCost> costs = const [],
  }) => KhoLot(
    id: id,
    code: id.toUpperCase(),
    status: status,
    closed: closed,
    supplierId: supplierId,
    orderedAt: ordered,
    costs: costs,
    totals: KhoLotTotals(
      goodsYen: goodsYen,
      dueYen: due,
      paidVnd: paidVnd,
      readyToClose: ready,
      units: units,
      newsQty: news,
    ),
  );

  test('tiền hàng = khoản có ¥, thuế phí = khoản chỉ ₫; hoàn tính âm', () {
    final l = lot(
      'a',
      costs: const [
        KhoLotCost(cid: '1', jpy: 1000, vnd: 200000),
        KhoLotCost(cid: '2', vnd: 50000),
        KhoLotCost(cid: '3', vnd: 10000, refund: true),
        KhoLotCost(cid: '4', jpy: 100, refund: true),
      ],
    );
    final m = nkLotMoney(l);
    expect(m.goods, 200000);
    expect(m.fees, 40000);
    expect(nkLotTotalVnd(l), 240000);
  });

  test('thẻ tổng như API costSummary: chỉ phần nợ dương, số lô chốt ngay', () {
    final s = NkCostSummary.of([
      lot('a', status: 'ordered', due: 500, paidVnd: 0),
      lot('b', due: -200, paidVnd: 1000),
      lot('c', status: 'received', paidVnd: 3000, ready: true),
      lot('d', due: 300, paidVnd: 50),
    ]);
    expect(s.lots, 4);
    expect((s.ordered, s.transit, s.received), (1, 2, 1));
    expect(s.dueYen, 800);
    expect(s.dueLots, 2);
    expect(s.paidVnd, 4050);
    expect(s.ready, 1);
  });

  test('lọc: NCC, trạng thái, Chưa chốt, chốt được ngay; tìm không dấu', () {
    final all = [
      lot('ep1', supplierId: 's1', status: 'received', ready: true),
      lot('ep2', supplierId: 's2', closed: true, status: 'received'),
      lot('ep3', supplierId: 's1'),
    ];
    expect(nkCostsFiltered(all, openOnly: true).map((l) => l.id), [
      'ep1',
      'ep3',
    ]);
    expect(nkCostsFiltered(all, supplierId: 's2').single.id, 'ep2');
    expect(nkCostsFiltered(all, status: 'in_transit').single.id, 'ep3');
    expect(nkCostsFiltered(all, readyOnly: true).single.id, 'ep1');
    final named = [
      const KhoLot(id: 'x', code: 'NK1', supplierName: 'Tanaka Gakki'),
      const KhoLot(id: 'y', code: 'NK2', invoice: 'KM-1'),
    ];
    expect(nkCostsSearch(named, 'tanaka').single.id, 'x');
    expect(nkCostsSearch(named, 'km-1').single.id, 'y');
  });

  test('chia theo tiền yên đúng artifact nk-split (tổng 12.600.000đ)', () {
    // kiem-dinh #3: chia theo `totals.goods_yen`, lô cuối nhận phần dư.
    expect(nkSplitParts(12600000, [1920000, 4800000, 2700000]), [
      2568153,
      6420382,
      3611465,
    ]);
    expect(nkSplitParts(100, [0, 3, 0, 1]), [0, 75, 0, 25]);
    expect(nkSplitParts(100, [0, 0]), [0, 0]);
  });

  test('lô đã có phí dịch vụ hải quan: bảng kê hoặc khoản ngoài nhóm', () {
    final bill = lot(
      'a',
      costs: const [KhoLotCost(cid: '1', vnd: 1, billId: 'bk')],
    );
    final named = lot(
      'b',
      costs: const [KhoLotCost(cid: '1', name: 'Phí Dịch vụ hải quan', vnd: 1)],
    );
    final own = lot(
      'c',
      costs: const [
        KhoLotCost(
          cid: '1',
          name: 'Dịch vụ hải quan (chia 2 lô)',
          vnd: 1,
          splitId: 'g1',
        ),
      ],
    );
    expect(nkLotHasService(bill, null), isTrue);
    expect(nkLotHasService(named, 'g9'), isTrue);
    // Phần của chính nhóm đang sửa không chặn; nhóm mới thì chặn.
    expect(nkLotHasService(own, 'g1'), isFalse);
    expect(nkLotHasService(own, null), isTrue);
  });

  group('NkSplitPlan', () {
    final rows = nkSplitCandidates([
      lot('a', goodsYen: 1920000, units: 12, ordered: '2026-11-01'),
      lot('b', goodsYen: 4800000, units: 24, ordered: '2026-11-20'),
      lot(
        'c',
        goodsYen: 2700000,
        units: 18,
        ordered: '2026-11-10',
        costs: const [KhoLotCost(cid: '1', vnd: 1, billId: 'bk')],
      ),
      lot('d', status: 'received', closed: true, goodsYen: 900000),
      lot('e'),
    ], null);

    test('ứng viên: có tiền hàng, mới đặt trước; mặc định bỏ lô đã chốt', () {
      expect(rows.map((l) => l.id), ['b', 'c', 'a', 'd']);
      final p = NkSplitPlan(
        rows: rows,
        picked: null,
        by: NkSplitBy.yen,
        manual: const {},
        amount: 12600000,
        name: 'Bảo hiểm hàng hóa',
      );
      expect(p.on.map((l) => l.id), ['b', 'c', 'a']);
      expect(p.used, 12600000);
      expect(p.diff, 0);
      expect(p.valid, isTrue);
      expect(p.body(date: '2026-12-05', paid: true)['lots'], [
        {'lot_id': 'b'},
        {'lot_id': 'c'},
        {'lot_id': 'a'},
      ]);
    });

    test('tên "dịch vụ hải quan": lô có bảng kê bị chặn', () {
      final p = NkSplitPlan(
        rows: rows,
        picked: {'a', 'b', 'c'},
        by: NkSplitBy.units,
        manual: const {},
        amount: 3600000,
        name: 'Dịch vụ hải quan',
      );
      expect(p.blocked(rows[1]), isTrue);
      expect(p.on.map((l) => l.id), ['b', 'a']);
      // Theo số món 24 : 12.
      expect(p.partOf(rows[0]), 2400000);
      expect(p.partOf(rows[2]), 1200000);
    });

    test('tự nhập: lệch thì không hợp lệ; gửi phần từng lô', () {
      final p = NkSplitPlan(
        rows: rows,
        picked: {'a', 'b'},
        by: NkSplitBy.manual,
        manual: const {'a': 100, 'b': 200},
        amount: 400,
        name: 'Phí LCC',
      );
      expect(p.diff, -100);
      expect(p.valid, isFalse);
      final ok = NkSplitPlan(
        rows: rows,
        picked: {'a', 'b'},
        by: NkSplitBy.manual,
        manual: const {'a': 100, 'b': 300},
        amount: 400,
        name: 'Phí LCC',
      );
      expect(ok.valid, isTrue);
      expect(ok.body(date: '2026-12-01', paid: false), {
        'name': 'Phí LCC',
        'amount': 400,
        'date': '2026-12-01',
        'status': 'planned',
        'account_id': null,
        'by': 'manual',
        'lots': [
          {'lot_id': 'b', 'amount': 300},
          {'lot_id': 'a', 'amount': 100},
        ],
      });
    });

    test('lô chọn không có nền → noBase', () {
      final p = NkSplitPlan(
        rows: [lot('z', goodsYen: 0), ...rows],
        picked: {'z'},
        by: NkSplitBy.yen,
        manual: const {},
        amount: 1000,
        name: 'x',
      );
      expect(p.noBase, isTrue);
      expect(p.valid, isFalse);
    });
  });

  test('xuất Excel: đủ 12 cột theo web', () {
    final rows = nkCostsExportRows([
      const KhoLot(
        id: 'a',
        code: 'NK1',
        supplierName: 'Tanaka',
        status: 'received',
        closed: true,
        closedRate: 209.8,
        costs: [
          KhoLotCost(cid: '1', jpy: 1000, vnd: 200000),
          KhoLotCost(cid: '2', vnd: 5000),
        ],
        totals: KhoLotTotals(
          units: 2,
          newsQty: 3,
          goodsYen: 1000,
          dueYen: 0,
          suggestedRate: 205,
        ),
      ),
    ]);
    expect(rows.single.keys, [
      'Lô',
      'Nhà cung cấp',
      'Trạng thái',
      'Số SP',
      'Tổng giá nhập (yên)',
      'Cần thanh toán (yên)',
      'Tiền hàng (đ)',
      'Thuế và phí (đ)',
      'Tổng chi lô (đ)',
      'Tỉ lệ gợi ý',
      'Tỉ lệ áp dụng',
      'Đã chốt',
    ]);
    expect(rows.single.values, [
      'NK1',
      'Tanaka',
      'Đã về kho',
      5,
      1000,
      0,
      200000,
      5000,
      205000,
      205.0,
      209.8,
      'Có',
    ]);
  });

  test('tháng khoá sổ', () {
    expect(nkMonthLocked('2026-10-31', '2026-10'), isTrue);
    expect(nkMonthLocked('2026-11-01', '2026-10'), isFalse);
    expect(nkMonthLocked('2026-10-31', null), isFalse);
  });
}
