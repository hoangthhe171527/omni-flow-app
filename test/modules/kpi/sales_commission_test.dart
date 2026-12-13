import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/kpi/domain/sales_commission.dart';
import 'package:omni_app/modules/kpi/domain/sales_kpi_detail.dart';

/// Công thức hoa hồng + Bảng KPI chi tiết: bản port 1:1 của web
/// `commission.ts` / `sales-kpi-detail.ts` (cùng luật 422 của API).
void main() {
  List<CommissionTier> tiers(List<(double, double?, double)> t) => [
    for (final (f, to, r) in t) (from: f, to: to, rate: r),
  ];

  group('công thức hoa hồng (port commission.ts)', () {
    test('chưa có công thức → mặc định: lợi nhuận lũy tiến 6 mức đang bật', () {
      final d = CommissionDraft.of(null, null);
      expect(d.lines['sales.profit']!.on, isTrue);
      expect(d.lines['sales.revenue']!.on, isFalse);
      expect(d.lines['sales.profit']!.tiers, hasLength(6));
      expect(d.scoreOn, isFalse);
      expect([for (final m in d.marks) m.at], [100, 120]);
      final r = d.result();
      expect(r.problem, isNull);
      final line = (r.commission!['lines'] as List).single as Map;
      expect(line['metric'], 'sales.profit');
      expect((line['tiers'] as List).first, {
        'from': 0,
        'to': 30000000,
        'rate': 3,
      });
    });

    test('đọc lại công thức đang lưu → ghi ra đúng như cũ', () {
      final c = {
        'lines': [
          {
            'metric': 'sales.profit',
            'mode': 'prog',
            'tiers': [
              {'from': 0, 'to': 50000000, 'rate': 3},
              {'from': 50000000, 'to': null, 'rate': 5.5},
            ],
          },
        ],
        'score_bonus': {
          'mode': 'sum',
          'marks': [
            {'at': 90, 'amount': 1000000},
            {'at': 100, 'amount': 2000000},
          ],
        },
        'target_bonus': [
          {'metric': 'sales.revenue', 'amount': 500000},
        ],
        'lead_bonus': {
          'by': 'sales.revenue',
          'amount': 1000000,
          'need_target': false,
        },
      };
      final r = CommissionDraft.of(c, 150).result();
      expect(r.problem, isNull);
      expect(sameCommission(r.commission, r.scoreCap, c, 150), isTrue);
    });

    test('tắt hết → commission null; trần 100–1000', () {
      final d = CommissionDraft.of(null, null)
        ..lines['sales.profit']!.on = false;
      expect(d.result().commission, isNull);
      d.scoreCap = 99;
      expect(d.result().problem, 'Mức đạt tối đa phải từ 100 đến 1000%.');
      d.scoreCap = 1000;
      expect(d.result().problem, isNull);
    });

    test('bậc sai: chồng nhau, trống "Đến" giữa chừng, tỉ lệ > 100', () {
      final d = CommissionDraft.of(null, null);
      final l = d.lines['sales.profit']!;
      l.tiers = [
        TierDraft(from: 0, to: 50, rate: 3),
        TierDraft(from: 40, rate: 5),
      ];
      expect(d.result().problem, badTiersText('sales.profit'));
      l.tiers = [TierDraft(from: 0, rate: 3), TierDraft(from: 50, rate: 5)];
      expect(d.result().problem, contains('Kiểm lại bậc Lợi nhuận'));
      l.tiers = [TierDraft(from: 0, rate: 101)];
      expect(d.result().problem, isNotNull);
      l.tiers = [];
      expect(d.result().problem, isNotNull);
    });

    test('mốc điểm phải tăng dần', () {
      final d = CommissionDraft.of(null, null)
        ..scoreOn = true
        ..marks = [MarkDraft(at: 100, amount: 1), MarkDraft(at: 100)];
      expect(d.result().problem, 'Mốc điểm KPI phải tăng dần, không trùng.');
    });

    test('lũy tiến từng phần, một tỉ lệ theo mức, bỏ bậc 0%', () {
      final t = tiers([
        (0, 50000000, 3),
        (50000000, 100000000, 5),
        (100000000, null, 7),
      ]);
      final prog = tierCommission('prog', t, 120000000);
      expect(prog.amount, 5400000);
      expect(
        [for (final s in prog.steps) s.amount],
        [1500000, 2500000, 1400000],
      );
      expect(tierCommission('flat', t, 120000000).amount, 8400000);
      expect(tierCommission('prog', t, 0).amount, 0);
      expect(
        tierCommission('prog', tiers([(0, 10, 0), (10, null, 10)]), 20).amount,
        1,
      );
      expect(tierLevel(t, 60000000)?.tier, 2);
      expect(tierLevel(t, 500000000)?.tier, 3);
    });

    test('tính thử: % + mốc cao nhất + đạt chỉ tiêu; không tính dẫn đầu', () {
      final c = {
        'lines': [
          {
            'metric': 'sales.profit',
            'mode': 'prog',
            'tiers': [
              {'from': 0, 'to': 50000000, 'rate': 3},
              {'from': 50000000, 'to': null, 'rate': 5},
            ],
          },
        ],
        'score_bonus': {
          'mode': 'max',
          'marks': [
            {'at': 90, 'amount': 1000000},
            {'at': 100, 'amount': 2000000},
          ],
        },
        'target_bonus': [
          {'metric': 'sales.revenue', 'amount': 300000},
        ],
        'lead_bonus': {'by': 'sales.profit', 'amount': 9, 'need_target': true},
      };
      final p = previewCommission(
        c,
        values: {'sales.revenue': 200000000, 'sales.profit': 60000000},
        score: 100,
        targets: {'sales.revenue': 150000000},
      );
      expect(p.parts.map((x) => x.amount), [2000000, 2000000, 300000]);
      expect(p.parts.first.detail, 'Mức 2 · 5%');
      expect(p.parts[1].detail, 'Mốc 100 điểm');
      expect(p.total, 4300000);
    });

    test('thưởng đạt chỉ tiêu chỉ giữ chỉ số có mục tiêu (kể cả ô mới/cũ)', () {
      final c = {
        'lines': <Object>[],
        'target_bonus': [
          {'metric': 'sales.revenue', 'amount': 1},
          {'metric': 'sales.profit', 'amount': 2},
        ],
      };
      final fit = fitTargets(c, [
        {'metric': 'sales.revenue_new', 'target': 1, 'weight': 100},
      ]);
      expect(fit!['target_bonus'], [
        {'metric': 'sales.revenue', 'amount': 1},
      ]);
      expect(fitTargets(null, const []), isNull);
    });

    test('chữ tóm tắt như artifact', () {
      final c = {
        'lines': [
          {
            'metric': 'sales.profit',
            'mode': 'prog',
            'tiers': [
              {'from': 0, 'to': 50, 'rate': 3},
              {'from': 50, 'to': 100, 'rate': 5},
              {'from': 100, 'to': null, 'rate': 7},
            ],
          },
        ],
        'score_bonus': {'mode': 'max', 'marks': <Object>[]},
        'target_bonus': <Object>[],
        'lead_bonus': {'by': 'sales.profit', 'amount': 1, 'need_target': true},
      };
      expect(
        commissionSummary(c),
        '% Lợi nhuận lũy tiến 3 mức · thưởng đạt KPI · thưởng dẫn đầu',
      );
      expect(commissionSummary(null), isNull);
      expect(tiersSummary(tiers([(0, 1, 3), (1, null, 7)])), '2 mức, 3% – 7%');
    });
  });

  group('bảng KPI chi tiết (port sales-kpi-detail.ts)', () {
    const above = {'sales.revenue': 150000000.0, 'sales.profit': 35000000.0};

    test('mẫu đề xuất cộng đủ 100 → 10 mục tiêu', () {
      final d = suggestedDetail(withProfit: true);
      expect(weightSum(d), 100);
      final r = goalsOfDetail(d, above);
      expect(r.problem, isNull);
      expect(r.goals, hasLength(10));
      expect(r.goals.first, (
        metric: 'sales.revenue',
        target: 150000000.0,
        weight: 35.0,
      ));
      expect(weightSum(suggestedDetail(withProfit: false)), 100);
    });

    test(
      'lỗi: tổng khác 100, chỉ tiêu 0 với chỉ số tăng, thiếu chỉ tiêu trên',
      () {
        final d = suggestedDetail(withProfit: true);
        d.rows['sales.collect_rate']!.weight = 15;
        expect(goalsOfDetail(d, above).problem, contains('(đang 110%)'));
        d.rows['sales.collect_rate']!
          ..weight = 5
          ..target = 0;
        expect(
          goalsOfDetail(d, above).problem,
          contains('“Tỉ lệ thu tiền đơn đã giao”'),
        );
        d.rows['sales.collect_rate']!.target = 90;
        expect(
          goalsOfDetail(d, const {'sales.revenue': null}).problem,
          contains('lấy chỉ tiêu ở mục Chỉ tiêu tháng'),
        );
        expect(
          goalsOfDetail(DetailDraft(on: true), above).problem,
          'Bật ít nhất một chỉ tiêu.',
        );
      },
    );

    test('một mục tiêu → trọng số 100', () {
      final d = DetailDraft(
        on: true,
        rows: {'sales.orders': DetailRow(target: 20, weight: 30)},
      );
      expect(goalsOfDetail(d, above).goals.single.weight, 100);
    });

    test('đọc bảng từ mục tiêu: gộp ô mới/cũ, bật khi có dòng chi tiết', () {
      final d = detailOfGoals([
        (metric: 'sales.revenue_new', target: 100, weight: 20),
        (metric: 'sales.revenue_old', target: 50, weight: 20),
        (metric: 'sales.orders', target: 10, weight: 60),
      ]);
      expect(d.on, isTrue);
      expect(d.rows['sales.revenue']!.target, 150);
      expect(d.rows['sales.revenue']!.weight, 40);
      expect(
        detailOfGoals([(metric: 'sales.profit', target: 1, weight: 100)]).on,
        isFalse,
      );
      expect(detailCountOf(goalsOfJson(const [])), 0);
    });

    test('gộp như API: giữ ô mới/cũ của người, chia đều trọng số', () {
      final out = mergeGoals(
        [
          (metric: 'sales.revenue', target: 150, weight: 35),
          (metric: 'sales.orders', target: 10, weight: 65),
        ],
        [
          (metric: 'sales.revenue_new', target: 90, weight: 50),
          (metric: 'sales.revenue_old', target: 60, weight: 50),
          (metric: 'sales.profit', target: 9, weight: 0),
        ],
      );
      expect(out, [
        (metric: 'sales.revenue_new', target: 90.0, weight: 17.5),
        (metric: 'sales.revenue_old', target: 60.0, weight: 17.5),
        (metric: 'sales.orders', target: 10.0, weight: 65.0),
      ]);
      expect(basicGoals(const {'sales.revenue': 100, 'sales.profit': null}), [
        (metric: 'sales.revenue', target: 100.0, weight: 100.0),
      ]);
    });
  });
}
