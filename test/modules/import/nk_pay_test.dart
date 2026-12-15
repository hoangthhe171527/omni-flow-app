import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/import/domain/nk_history.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/domain/nk_pay.dart';

import 'nk_fakes.dart';

/// Phép tính Thanh toán lô / Lịch sử lô — cùng kết quả với web `pay-grid.ts`,
/// `cost-cat.ts`, `lot-money.ts` (`lastYenPayRate`), `lot-nk-panels.tsx`.
void main() {
  final l64 = fakeLots.firstWhere((l) => l.id == 'l64');

  group('nkGuessCat (web guessCat)', () {
    test(
      'thứ tự luật: thuế NK trước VAT; VAT chỉ khi tên bắt đầu bằng VAT',
      () {
        expect(nkGuessCat('Thuế nhập khẩu và VAT'), 'duty');
        expect(nkGuessCat('VAT nhập khẩu'), 'vat');
        expect(nkGuessCat('Thuế GTGT hàng nhập'), 'vat');
        expect(nkGuessCat('VAT nhập khẩu', 100), 'goods');
        expect(nkGuessCat('Cước biển quốc tế'), 'sea');
        expect(nkGuessCat('Phí dịch vụ hải quan'), 'service');
        expect(nkGuessCat('Chi phí Hải quan'), 'customs_fee');
        expect(nkGuessCat('Phí trừ cược vỏ container'), 'port');
        expect(nkGuessCat('Tiền hàng theo invoice'), 'goods');
        expect(nkGuessCat('Phí LCC'), 'other');
        expect(nkGuessCat('Khoản lạ', 5), 'goods');
      },
    );
  });

  group('buildPayRows (web buildRows)', () {
    final rows = buildPayRows(l64, fakeTemplate);

    test(
      'dòng FOB chèn trước "Thuế nhập khẩu"; khớp tên không phân biệt hoa',
      () {
        expect(rows.map((r) => r.name).take(7), [
          'Tiền hàng theo invoice',
          'Tiền hàng thanh toán ngoài · lần 1',
          'Tiền hàng thanh toán ngoài · lần 2',
          'Phí thanh toán tiền hàng theo invoice',
          'Cước biển quốc tế',
          'Bảo hiểm hàng hóa',
          'Thuế nhập khẩu',
        ]);
        expect(rows[4].inco, 'FOB');
        expect(rows[1].cost?.cid, 'k1');
        expect(rows[3].cost?.cid, 'k4');
      },
    );

    test('khoản bảng kê chưa khớp tên chiếm dòng mẫu cùng nhóm', () {
      final svc = rows.firstWhere((r) => r.cost?.cid == 'k3');
      expect(svc.name, 'Phí dịch vụ hải quan BK-1');
      expect(rows.where((r) => r.name == 'Phí dịch vụ hải quan'), isEmpty);
      expect(rows.where((r) => r.filled).length, 4, reason: 'đủ mọi khoản');
    });

    test('pay_rows của lô thay mẫu; khoản "thanh toán ngoài" lạ chèn sau '
        'tiền hàng', () {
      final lot = copyLot(
        l64,
        payRows: const [
          (name: 'Tiền hàng thanh toán ngoài · lần 2', yen: true),
          (name: 'Tiền hàng thanh toán ngoài · lần 1', yen: true),
          (name: 'Phí LCC', yen: false),
        ],
        costs: [
          ...l64.costs,
          const NkCost(
            cid: 'k5',
            name: 'Tiền hàng thanh toán ngoài · lần 3',
            jpy: 100,
          ),
        ],
      );
      final r = buildPayRows(lot, fakeTemplate);
      expect(r.map((x) => x.cost?.cid ?? x.name).take(3), ['k2', 'k1', 'k5']);
      expect(nextOutsideName(r), 'Tiền hàng thanh toán ngoài · lần 4');
    });

    test('không có mẫu (API cũ): chỉ khoản đã có, theo thứ tự lô', () {
      final r = buildPayRows(l64, null);
      expect(r.map((x) => x.cost!.cid), ['k1', 'k2', 'k3', 'k4']);
    });
  });

  group('NkPayTotals (web payTotals)', () {
    test('đã trả / dự kiến theo ₫, NCC hoàn trừ', () {
      final lot = copyLot(
        l64,
        costs: [
          ...l64.costs,
          const NkCost(
            cid: 'r1',
            name: 'Nhà cung cấp hoàn tiền',
            vnd: 1000000,
            refund: true,
            status: NkCostStatus.paid,
            date: '2026-11-29',
          ),
          const NkCost(cid: 'p1', name: 'Cước biển quốc tế', vnd: 18500000),
        ],
      );
      final t = NkPayTotals.of(buildPayRows(lot, fakeTemplate));
      expect(t.count, 6);
      expect(t.paidVnd, 233856000 + 5000000 + 850000 - 1000000);
      expect(t.openVnd, 18500000);
      expect(t.openCount, 2, reason: 'k2 ¥ dự kiến + cước biển');
      expect(t.vnd, t.paidVnd + t.openVnd);
      expect(t.paidYen, 1440000);
    });
  });

  group('D4 — ước ₫ theo tỉ giá lần trả gần nhất', () {
    test('lastYenPayRate: lần trả ¥ mới nhất, bỏ NCC hoàn', () {
      const costs = [
        NkCost(
          cid: 'a',
          name: 'x',
          jpy: 1000,
          vnd: 180000,
          status: NkCostStatus.paid,
          date: '2026-11-01',
        ),
        NkCost(
          cid: 'b',
          name: 'y',
          jpy: 1000,
          vnd: 200000,
          status: NkCostStatus.paid,
          date: '2026-11-20',
        ),
        NkCost(
          cid: 'c',
          name: 'z',
          jpy: 1000,
          vnd: 999000,
          status: NkCostStatus.paid,
          date: '2026-11-25',
          refund: true,
        ),
        NkCost(cid: 'd', name: 'w', jpy: 1000, date: '2026-11-30'),
      ];
      expect(lastYenPayRate(costs), 200);
      expect(lastYenPayRate(const []), isNull);
    });

    test('estVnd chỉ cho khoản ¥ Dự kiến chưa có số ₫', () {
      expect(
        estVnd(jpy: 1250000, vnd: 0, paid: false, refund: false, rate: 162.4),
        203000000,
      );
      expect(
        estVnd(jpy: 1250000, vnd: 0, paid: true, refund: false, rate: 162.4),
        isNull,
      );
      expect(
        estVnd(jpy: 1250000, vnd: 5, paid: false, refund: false, rate: 162.4),
        isNull,
      );
      expect(
        estVnd(jpy: 1250000, vnd: 0, paid: false, refund: true, rate: 162.4),
        isNull,
      );
      expect(
        estVnd(jpy: 1250000, vnd: 0, paid: false, refund: false, rate: null),
        isNull,
      );
    });
  });

  group('khoá sổ, trễ hẹn, lịch sử', () {
    test('lockedBy: khoản đã trả trong tháng ≤ locked_through', () {
      final k1 = l64.costs.first;
      expect(k1.lockedBy('2026-10'), isTrue);
      expect(k1.lockedBy('2026-09'), isFalse);
      expect(k1.lockedBy(null), isFalse);
      expect(l64.costs[1].lockedBy('2026-12'), isFalse, reason: 'chưa trả');
    });

    test('lateDays như web', () {
      final l = fakeLots.first;
      expect(l.lateDays('2026-11-30'), 2);
      expect(l.lateDays('2026-11-28'), 0);
      expect(l64.lateDays('2026-11-30'), 0);
    });

    test('nkLotHistory: mốc lô + nhật ký, mới nhất trước, tối đa 12', () {
      final rows = nkLotHistory(l64, const [
        NkAuditEntry(id: 'a', action: 'created', at: '2026-10-20T01:28:00Z'),
        NkAuditEntry(
          id: 'b',
          action: 'updated',
          at: '2026-12-01T02:05:00Z',
          fields: ['eta', 'xyz'],
        ),
      ]);
      expect(rows.map((r) => r.text), [
        'Sửa lô EP 64: dự kiến về, xyz',
        'Chuyển chặng: Đang trên tàu',
        'Chuyển chặng: Đã xuất cảng Nhật',
        'Tạo lô EP 64',
        'Đặt hàng',
      ]);
      final many = [
        for (var i = 0; i < 20; i++)
          NkAuditEntry(
            id: '$i',
            action: 'updated',
            at: '2026-11-${(i + 1).toString().padLeft(2, '0')}T00:00:00Z',
          ),
      ];
      expect(nkLotHistory(l64, many).length, nkHistoryRows);
    });

    test('NkLot.fromJson đọc ghi chú, log, reclose, invoice, pay_rows', () {
      final l = NkLot.fromJson({
        'id': 'x',
        'code': 'NK1',
        'stage': 'at_port',
        'invoice_fx': 3360000,
        'inco': 'FOB',
        'ordered_at': '2026-10-20T00:00:00Z',
        'reclose': {'reason': 'bill', 'at': '2026-12-01', 'closed_rate': 212.5},
        'pay_rows': [
          {'name': 'Phí LCC', 'fx': false},
        ],
        'ship': {
          'note': 'Ghi chú',
          'forwarder_name': 'Sao Mai',
          'log': [
            {'stage': 'departed', 'at': '2026-11-24'},
          ],
        },
        'totals': {'units': 3, 'news_qty': 2, 'pre': 1},
        'costs': [
          {
            'cid': 'c',
            'name': 'Phí',
            'vnd': 100,
            'vi': 10,
            'remind_days': 3,
            'alloc': 'per_unit',
            'status': 'planned',
          },
        ],
      });
      expect(l.note, 'Ghi chú');
      expect(l.forwarderName, 'Sao Mai');
      expect(l.shipLog.single.stage, NkStage.departed);
      expect(l.orderedAt, '2026-10-20');
      expect(l.reclose?.reasonLabel, 'Bảng kê phí đại lý vừa đổi');
      expect(l.reclose?.closedRate, 212.5);
      expect(l.invoiceYen, 3360000);
      expect(l.payRows.single.name, 'Phí LCC');
      expect(l.newsQty, 2);
      expect(l.preCount, 1);
      // Bản Chính: Nhập kho chỉ từ chặng Đang thông quan.
      expect(l.toReceive, isFalse);
      expect(
        NkLot.fromJson({'id': 'y', 'stage': 'clearing'}).toReceive,
        isTrue,
      );
      final c = l.costs.single;
      expect((c.vi, c.remindDays, c.alloc), (10, 3, 'per_unit'));
    });

    test('NkForwarder đọc phí dịch vụ hải quan theo lô', () {
      final f = NkForwarder.fromJson({
        'id': 'f',
        'name': 'Sao Mai Logistics',
        'short': 'Sao Mai',
        'stats': {
          'fee_by_lot': {
            'l1': {'vnd': 12333333, 'status': 'planned'},
            'l2': {'vnd': 0, 'status': null},
          },
        },
      });
      expect(f.feeByLot['l1']?.billed, isTrue);
      expect(f.feeByLot['l1']?.paid, isFalse);
      expect(f.feeByLot['l2']?.billed, isFalse);
    });
  });
}
