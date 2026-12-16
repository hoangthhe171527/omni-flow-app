import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/kpi/domain/sales_commission.dart';

/// Ô "Tính thử" phải ra đúng số API trả lương. Tệp mẫu chép từ omni-flow-api
/// `tests/fixtures/kpi-commission-vectors.json` (API là chuẩn, web cũng chạy
/// qua tệp này).
void main() {
  final cases =
      (jsonDecode(
                File(
                  'test/contract/fixtures/kpi_commission_vectors.json',
                ).readAsStringSync(),
              )
              as List)
          .cast<Map<String, dynamic>>();

  Map<String, double> numbers(Object? v) => {
    for (final e in (v as Map<String, dynamic>).entries)
      e.key: (e.value as num).toDouble(),
  };

  test('hoa hồng: bộ mẫu số chung với API', () {
    expect(cases.length, greaterThan(100));
    for (final c in cases) {
      final commission = c['commission'] as Map<String, dynamic>;
      final r = previewCommission(
        commission,
        values: numbers(c['values']),
        targets: numbers(c['targets']),
        score: (c['score'] as num).toDouble(),
      );
      final expected = c['expect'] as Map<String, dynamic>;
      final lines = commissionLines(commission).length;
      expect(
        [for (final p in r.parts.take(lines)) p.amount],
        expected['lines'],
        reason: '${c['name']}',
      );
      expect(r.total, expected['total'], reason: '${c['name']}');
    }
  });
}
