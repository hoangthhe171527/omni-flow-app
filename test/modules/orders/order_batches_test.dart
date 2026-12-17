import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/orders/domain/order_batches.dart';
import 'package:omni_app/modules/orders/domain/order_lines.dart';

/// Bản nháp chia đợt giao (Bản Chính đợt 3) — cùng bộ ca với web
/// `order-batches.test.ts`: hai nơi phải ra cùng một kết quả.
final _today = DateTime(2026, 12, 17);

OrderLine _line(
  String id, {
  OrderLineKind kind = OrderLineKind.unit,
  double qty = 1,
  double? price,
  double returned = 0,
  int? batchNo,
  DateTime? deliveredOn,
}) => OrderLine(
  id: id,
  name: id,
  kind: kind,
  quantity: qty,
  unitPrice: price,
  returnedQty: returned,
  batchNo: batchNo,
  deliveredOn: deliveredOn,
);

OrderBatch _batch(int no, {DateTime? deliveredOn}) =>
    OrderBatch(no: no, dueOn: DateTime(2026, 12, 20), deliveredOn: deliveredOn);

OrderBatchPlan _start(
  List<OrderLine> lines, {
  List<OrderBatch> batches = const [],
  DateTime? deliverOn,
}) => OrderBatchPlan.start(
  lines: lines,
  batches: batches,
  today: _today,
  deliverOn: deliverOn,
);

/// Đợt → "dòng×số".
List<List<String>> _layout(OrderBatchPlan p) => [
  for (final b in p.batches)
    [
      for (final x in p.parts)
        if (x.batchKey == b.key) '${x.lineId}×${jsonQty(x.qty)}',
    ],
];

void main() {
  group('mở tấm chia đợt', () {
    test('hàng có sẵn đi đợt đầu, hàng chờ lô đi đợt sau, phí đi đợt đầu', () {
      final p = _start([
        _line('cho', kind: OrderLineKind.lot),
        _line('san'),
        _line('ship', kind: OrderLineKind.free),
        _line('chua-chon', kind: OrderLineKind.pick),
      ], deliverOn: DateTime(2026, 12, 25));
      expect(_layout(p), [
        ['san×1', 'ship×1'],
        ['cho×1', 'chua-chon×1'],
      ]);
      expect(p.batches.map((b) => b.dueOn), [
        DateTime(2026, 12, 25),
        DateTime(2027),
      ]);
    });

    test(
      'hẹn cũ đã qua → hôm nay + 2; một dòng nhiều món → một món đi trước',
      () {
        final p = _start([
          _line('ghe', kind: OrderLineKind.sku, qty: 5),
        ], deliverOn: DateTime(2026, 12));
        expect(p.batches.first.dueOn, DateTime(2026, 12, 19));
        expect(_layout(p), [
          ['ghe×1'],
          ['ghe×4'],
        ]);
      },
    );

    test('đơn đã chia: dựng đúng như đang lưu, đợt đã giao khoá', () {
      final done = DateTime(2026, 12, 10);
      final p = _start(
        [_line('a', batchNo: 1, deliveredOn: done), _line('b', batchNo: 2)],
        batches: [
          _batch(1, deliveredOn: done),
          _batch(2),
        ],
      );
      expect(_layout(p), [
        ['a×1'],
        ['b×1'],
      ]);
      expect(p.parts.map((x) => x.locked), [true, false]);
      expect(_layout(p.move(p.parts.first.key, 'b2')), _layout(p));
    });

    test('chia được khi có từ hai món; một cây kèm phí thì không', () {
      bool can(List<OrderLine> l) => OrderBatchPlan.possible(l, const []);
      expect(can([_line('a'), _line('b')]), isTrue);
      expect(can([_line('a', kind: OrderLineKind.sku, qty: 2)]), isTrue);
      expect(can([_line('a'), _line('f', kind: OrderLineKind.free)]), isFalse);
      expect(can(const []), isFalse);
      expect(
        OrderBatchPlan.possible([_line('a')], [_batch(1), _batch(2)]),
        isTrue,
      );
    });
  });

  group('sửa trong tấm', () {
    OrderBatchPlan base() =>
        _start([_line('dan'), _line('ghe', kind: OrderLineKind.sku, qty: 5)]);

    test('tách sang đợt kế; về cùng đợt thì gộp; cây không tách', () {
      final p = base();
      final ghe = p.parts.firstWhere((x) => x.lineId == 'ghe');
      expect(p.canSplit(p.parts.firstWhere((x) => x.lineId == 'dan')), isFalse);
      final s = p.split(ghe.key, 2);
      expect(_layout(s), [
        ['dan×1', 'ghe×2'],
        ['ghe×3'],
      ]);
      final part = s.parts.firstWhere((x) => x.lineId == 'ghe' && x.qty == 2);
      expect(_layout(s.move(part.key, ghe.batchKey)), [
        ['dan×1'],
        ['ghe×5'],
      ]);
      // Số quá khoảng được kéo về 1…qty−1, không để dòng còn 0.
      expect(_layout(p.split(ghe.key, 99)), [
        ['dan×1', 'ghe×4'],
        ['ghe×1'],
      ]);
    });

    test('bỏ đợt: hàng về đợt liền trước; còn hai đợt thì không bỏ', () {
      final p = base();
      expect(p.removable, isNull);
      final three = p.add(_today);
      expect(three.batches[2].dueOn, DateTime(2027, 1, 2));
      expect(_layout(three.remove(three.batches[1].key)), [
        ['dan×1', 'ghe×5'],
        <String>[],
      ]);
    });

    test('không thêm nhiều đợt hơn số món, trần 20 đợt', () {
      OrderBatchPlan fill(double qty) {
        var p = _start([_line('ghe', kind: OrderLineKind.sku, qty: qty)]);
        for (var i = 0; i < 30; i++) {
          p = p.add(_today);
        }
        return p;
      }

      expect(fill(3).batches, hasLength(3));
      expect(fill(50).batches, hasLength(OrderBatchPlan.maxBatches));
    });

    test('đánh số: đợt đã giao giữ số, đợt mở lấy số trống nhỏ nhất', () {
      final done = DateTime(2026, 12, 10);
      final p = _start(
        [
          _line('a', batchNo: 2, deliveredOn: done),
          _line('b', batchNo: 1),
          _line('c', batchNo: 1),
        ],
        batches: [
          _batch(1),
          _batch(2, deliveredOn: done),
        ],
      );
      expect(p.add(_today).numbers.values, [1, 2, 3]);
    });

    test('lỗi chặn lưu; body gửi số lượng chỉ cho hàng đếm được', () {
      final p = base();
      expect(p.error, isNull);
      expect(p.add(_today).error, 'Đợt 3 chưa có món nào.');
      expect(p.countOf(p.batches[1].key), 5);
      expect(p.body, [
        {
          'due_on': '2026-12-19',
          'lines': [
            {'line_id': 'dan'},
          ],
        },
        {
          'due_on': '2026-12-26',
          'lines': [
            {'line_id': 'ghe', 'qty': 5},
          ],
        },
      ]);
    });
  });

  group('tiền từng đợt xem trước', () {
    test('giảm giá và VAT chia theo tiền hàng, cộng lại đúng tổng đơn', () {
      final p = _start([
        _line('a', price: 30000000),
        _line('b', kind: OrderLineKind.sku, qty: 2, price: 5000000),
      ]);
      expect(p.totals(value: 36000000, vat: 2880000)!.values, [
        29160000,
        9720000,
      ]);
    });

    test('không có giá dòng → không có cột tiền', () {
      expect(_start([_line('a'), _line('b')]).totals(value: 1, vat: 0), isNull);
    });
  });

  test('bỏ giao: đợt giao gần nhất, cùng ngày lấy số lớn hơn', () {
    final d10 = DateTime(2026, 12, 10);
    final d11 = DateTime(2026, 12, 11);
    expect(lastDeliveredBatch([_batch(1), _batch(2)]), isNull);
    expect(
      lastDeliveredBatch([
        _batch(1, deliveredOn: d11),
        _batch(2, deliveredOn: d10),
        _batch(3),
      ])?.no,
      1,
    );
    expect(
      lastDeliveredBatch([
        _batch(1, deliveredOn: d10),
        _batch(2, deliveredOn: d10),
      ])?.no,
      2,
    );
  });
}
