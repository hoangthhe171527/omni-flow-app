import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/finance/domain/finance_models.dart';

void main() {
  group('FinancePeriods & unclosed_lots[] (Wave 5 L3)', () {
    test('parses unclosed_lots with code, received_at, reclose', () {
      final p = FinancePeriods.fromJson(const {
        'locked': [
          {'month': '2026-08', 'locked_at': '2026-09-01T00:00:00Z'},
        ],
        'last': '2026-08',
        'next': '2026-09',
        'unclosed_lots': [
          {
            'id': 'l1',
            'code': 'LOT-65',
            'received_at': '2026-09-10',
            'reclose': false,
          },
          {
            'id': 'l2',
            'code': 'LOT-64',
            'received_at': '2026-09-02',
            'reclose': true,
          },
        ],
      });
      expect(p.locked, ['2026-08']);
      expect(p.last, '2026-08');
      expect(p.next, '2026-09');
      expect(p.unclosedLots, hasLength(2));
      expect(p.unclosedLots[0].code, 'LOT-65');
      expect(p.unclosedLots[0].reclose, isFalse);
      expect(p.unclosedLots[1].code, 'LOT-64');
      expect(p.unclosedLots[1].reclose, isTrue);
    });

    test('handles empty or omitted unclosed_lots gracefully', () {
      final p = FinancePeriods.fromJson(const {
        'locked': <Object>[],
        'last': null,
        'next': null,
      });
      expect(p.unclosedLots, isEmpty);
      expect(p.locked, isEmpty);
    });
  });
}
