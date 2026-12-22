import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/security/session/sales_policy.dart';

/// Giữ hàng đơn chưa cọc theo cài đặt công ty (08-GOP-Y §1.2): ba chế độ
/// đọc từ `/auth/context` → `sales_policy`.
void main() {
  final today = DateTime(2026, 12, 9, 15, 30);

  group('SalesPolicy.fromJson', () {
    test('API cũ / thiếu khoá: mặc định 7 ngày, không chặn', () {
      for (final raw in [null, 'x', <String, dynamic>{}]) {
        final p = SalesPolicy.fromJson(raw);
        expect(p.unpaidHoldDays, 7);
        expect(p.unpaidHoldCapped, isFalse);
        expect(p.unlimited, isFalse);
      }
    });

    test('chưa đặt (máy chủ trả 7, capped=false)', () {
      final p = SalesPolicy.fromJson({
        'unpaid_hold_days': 7,
        'unpaid_hold_capped': false,
      });
      expect(p, const SalesPolicy());
      expect(p.defaultHoldUntil(today), DateTime(2026, 12, 16));
      // Không chặn: lịch mở tới một năm.
      expect(p.holdLastDate(today), DateTime(2027, 12, 9));
      expect(p.capHint, isNull);
    });

    test('đặt 14 ngày: điền hôm nay + 14, chặn ở đó', () {
      final p = SalesPolicy.fromJson({
        'unpaid_hold_days': 14,
        'unpaid_hold_capped': true,
      });
      expect(p.unpaidHoldCapped, isTrue);
      expect(p.defaultHoldUntil(today), DateTime(2026, 12, 23));
      expect(p.holdLastDate(today), DateTime(2026, 12, 23));
      expect(p.clampHold(DateTime(2027, 1, 30), today), DateTime(2026, 12, 23));
      expect(p.clampHold(DateTime(2026, 12, 1), today), DateTime(2026, 12, 9));
      expect(p.capHint, 'Chưa cọc: giữ tối đa 14 ngày.');
    });

    test('Không giới hạn: null có mặt → không hạn, không gợi ý', () {
      final p = SalesPolicy.fromJson({
        'unpaid_hold_days': null,
        'unpaid_hold_capped': false,
      });
      expect(p.unlimited, isTrue);
      expect(p.defaultHoldUntil(today), isNull);
      expect(p.capHint, isNull);
    });

    test('giá trị sai dạng → mặc định', () {
      expect(
        SalesPolicy.fromJson({'unpaid_hold_days': 0}),
        const SalesPolicy(),
      );
      expect(
        SalesPolicy.fromJson({'unpaid_hold_days': '14'}),
        const SalesPolicy(),
      );
    });

    test(
      'đọc 4 cấu hình bán hàng mới (khách dùng chung, BH theo dòng, VAT, mã KH)',
      () {
        const def = SalesPolicy();
        expect(def.isSharedCustomerPool, isFalse);
        expect(def.isPerOrderLineWarranty, isFalse);
        expect(def.defaultVatMode, 'none');
        expect(def.isCodeByType, isFalse);

        final p = SalesPolicy.fromJson({
          'customer_ownership_mode': 'shared',
          'warranty_mode': 'per_order_line',
          'default_vat_mode': 'incl',
          'customer_code_mode': 'by_type',
        });
        expect(p.isSharedCustomerPool, isTrue);
        expect(p.isPerOrderLineWarranty, isTrue);
        expect(p.defaultVatMode, 'incl');
        expect(p.isCodeByType, isTrue);
        expect(p, isNot(def));

        final bad = SalesPolicy.fromJson({
          'customer_ownership_mode': 'weird',
          'warranty_mode': 123,
          'default_vat_mode': 'bad',
          'customer_code_mode': null,
        });
        expect(bad, def);
      },
    );
  });
}
