import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/sales/domain/sales_process.dart';
import 'package:omni_app/modules/sales/domain/sales_todo.dart';

Map<String, dynamic> order(
  String id, {
  String? rep,
  String? repName,
  int total = 10000000,
  int paid = 0,
}) => {
  'id': id,
  'code': 'DH-$id',
  'status': 'new',
  'rep': rep,
  'rep_name': repName,
  'customer_name': 'Khách $id',
  'total': total,
  'paid': paid,
  'outstanding': total - paid,
  'below_cost': id == 'b',
};

void main() {
  group('SalesTodo (GET /sales/todo)', () {
    test('đọc số đếm, tổng nợ, bốn nhóm; người xếp theo tên, không trùng', () {
      final t = SalesTodo.fromJson({
        'scope_user_ids': null,
        'truncated': true,
        'counts': {
          'wait': 2,
          'hold': 0,
          'ship': 1,
          'owe': 1,
          'owe_amount': 5500000,
        },
        'groups': {
          'wait': [
            order('a', rep: 'u2', repName: 'Minh'),
            order('b', rep: 'u1', repName: 'Lan'),
          ],
          'hold': <Object>[],
          'ship': [order('c', rep: 'u2', repName: 'Minh')],
          'owe': [order('d', total: 28900000, paid: 23400000)],
        },
      });
      expect(t.count(SalesTodoKind.wait), 2);
      expect(t.oweAmount, 5500000);
      expect(t.truncated, isTrue);
      expect(t.orders(SalesTodoKind.owe).single.outstanding, 5500000);
      expect(t.orders(SalesTodoKind.wait)[1].belowCost, isTrue);
      expect(t.canPickPeople, isTrue, reason: 'scope null = cả công ty');
      expect(t.people.map((p) => p.name), ['Lan', 'Minh']);
    });

    test('phạm vi một người thì không chọn người', () {
      final t = SalesTodo.fromJson({
        'scope_user_ids': ['u1'],
        'counts': const {},
        'groups': const {},
      });
      expect(t.canPickPeople, isFalse);
      expect(t.count(SalesTodoKind.ship), 0);
    });

    test('quá hạn giữ tính theo ngày', () {
      final o = SalesTodoOrder.fromJson({
        ...order('h'),
        'hold_until': '2026-12-08',
      });
      expect(o.holdOverdueDays(DateTime(2026, 12, 12, 15)), 4);
      expect(o.holdOverdueDays(DateTime(2026, 12, 8)), 0);
    });
  });

  group('SalesProcess + SalaryRules', () {
    test('steps null → mẫu 6 bước; count_when đọc được', () {
      final p = SalesProcess.fromJson({'steps': null, 'count_when': 'deliver'});
      expect(p.effectiveSteps, hasLength(6));
      expect(p.countWhen, SalesCountWhen.deliver);
      final own = SalesProcess.fromJson({
        'steps': [
          {'name': 'Gọi khách', 'owner': 'Sale'},
        ],
      });
      expect(own.effectiveSteps.single.name, 'Gọi khách');
      expect(own.countWhen, isNull);
    });

    test(
      'bậc hoa hồng, chỉ tiêu, trọng số, mốc, dẫn đầu — như web salaryRules',
      () {
        final r = SalaryRules.of(
          goals: [
            (metric: 'sales.revenue', target: 500000000, value: 0, weight: 70),
            (metric: 'sales.profit', target: 80000000, value: 0, weight: 30),
            (metric: 'sales.revenue_gross', target: 1, value: 0, weight: 0),
          ],
          scoreCap: 120,
          rule: {
            'lines': [
              {
                'metric': 'sales.revenue',
                'mode': 'flat',
                'tiers': [
                  {'from': 0, 'to': null, 'rate': 1},
                ],
              },
              {
                'metric': 'sales.profit',
                'mode': 'prog',
                'tiers': [
                  {'from': 0, 'to': 50000000, 'rate': 3},
                  {'from': 50000000, 'to': null, 'rate': 5},
                  {'from': 90000000, 'to': null, 'rate': 0},
                ],
              },
            ],
            'score_bonus': {
              'mode': 'max',
              'marks': [
                {'at': 80, 'amount': 1000000},
                {'at': 0, 'amount': 5},
              ],
            },
            'target_bonus': [
              {'metric': 'sales.profit', 'amount': 500000},
              {'metric': 'sales.revenue', 'amount': 0},
            ],
            'lead_bonus': {
              'by': 'sales.revenue',
              'amount': 2000000,
              'need_target': true,
            },
          },
        );
        expect(r.lines.map((l) => l.family), [
          SalesFamily.profit,
          SalesFamily.revenue,
        ]);
        expect(r.lines.first.progressive, isTrue);
        expect(r.lines.first.tiers, hasLength(2), reason: 'bậc 0% bị bỏ');
        expect(r.revenueTarget, 500000000);
        expect(r.profitTarget, 80000000);
        expect(r.score?.revenue, 70);
        expect(r.score?.profit, 30);
        expect(r.scoreCap, 120);
        expect(r.marks.single.at, 80);
        expect(r.marksSum, isFalse);
        expect(r.targetBonus.single.family, SalesFamily.profit);
        expect(r.lead?.needTarget, isTrue);
      },
    );

    test(
      'chỉ số ngoài doanh thu / lợi nhuận → điểm theo bảng; không công thức',
      () {
        final r = SalaryRules.of(
          goals: [(metric: 'crm.quotes', target: 10, value: 0, weight: 50)],
        );
        expect(r.score?.table, isTrue);
        expect(r.lines, isEmpty);
        expect(r.lead, isNull);
        expect(r.revenueTarget, isNull);
      },
    );
  });
}
