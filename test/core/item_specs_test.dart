import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/domain/item_specs.dart';
import 'package:omni_app/modules/orders/domain/order_lines.dart';
import 'package:omni_app/modules/plans/domain/ep_refurb.dart';
import 'package:omni_app/modules/quotes/domain/quote.dart';
import 'package:omni_app/modules/tasks/domain/task_unit.dart';

const _specs = [
  {
    'key': 'color',
    'label': 'Màu sắc',
    'value': 'Đen',
    'show': ['order', 'print'],
  },
  {
    'key': 'rong',
    'label': 'Rộng',
    'value': 210,
    'unit': 'cm',
    'show': ['order'],
  },
  {
    'key': 'chat_lieu',
    'label': 'Chất liệu',
    'value': 'Da',
    'show': ['print'],
  },
];

void main() {
  test('dòng đơn và phiếu in chỉ lấy đúng nơi được tích', () {
    final s = ItemSpec.parseList(_specs);
    expect(itemOrderSpec(s), 'Đen · 210 cm');
    expect(itemPrintName('Sofa S1', s), 'Sofa S1, màu sắc Đen, chất liệu Da');
  });

  test('API cũ hoặc dữ liệu lạ: tên như trước, không có dòng phụ', () {
    for (final raw in [
      null,
      'x',
      const <Object>[],
      const [
        1,
        {'key': 'a', 'value': ' '},
        {'key': 'b', 'value': 'B'},
      ],
    ]) {
      final s = ItemSpec.parseList(raw);
      expect(itemOrderSpec(s), '');
      expect(itemPrintName('U1', s), 'U1');
    }
  });

  test('dòng đơn, báo giá, cây của việc, bảng đàn điện cùng đọc specs', () {
    final line = OrderLine.fromJson(const {'name': 'S1', 'specs': _specs});
    expect(line.specText, 'Đen · 210 cm');
    expect(line.printName, 'S1, màu sắc Đen, chất liệu Da');
    expect(OrderLine.fromJson(const {'name': 'S1'}).specText, isNull);

    const quote = QuoteLine({'name': 'S1', 'specs': _specs});
    expect(itemOrderSpec(quote.specs), 'Đen · 210 cm');

    expect(
      TaskUnit.parse(const {'id': 'u', 'specs': _specs})!.specText,
      'Đen · 210 cm',
    );

    String ep(Map<String, dynamic> j) => EpRow.fromJson(j).specs;
    expect(
      ep(const {
        'unit': {'id': 'u', 'color': 'Nâu', 'specs': _specs},
      }),
      'Đen · 210 cm',
    );
    // Công ty tắt hết "Dòng đơn": không lùi về màu.
    expect(
      ep(const {
        'unit': {'id': 'u', 'color': 'Nâu', 'specs': <Object>[]},
      }),
      '',
    );
    expect(
      ep(const {
        'unit': {'id': 'u', 'color': 'Nâu'},
      }),
      'Nâu',
    );
    expect(
      ep(const {
        'ep': {'manual_color': 'Trắng'},
      }),
      'Trắng',
    );
  });
}
