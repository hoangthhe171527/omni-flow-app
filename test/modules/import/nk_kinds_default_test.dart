import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_moi_models.dart';

/// Gói ngành Đợt 2b (`02-DANH-MUC.md` §4): loại hàng có `tone` và
/// `import_default`. Loại chọn sẵn cho dòng cây của lô nhập theo cờ, không
/// theo tên "Piano Upright cũ" nữa; API cũ (thiếu trường) → như trước.
Map<String, dynamic> _kind(
  String id,
  String name, {
  bool qty = false,
  Object? tone,
  Object? importDefault,
  bool withFields = true,
}) => {
  'id': id,
  'name': name,
  'tracking': qty ? 'qty' : 'unit',
  if (withFields) 'tone': tone,
  if (withFields) 'import_default': importDefault ?? false,
};

KhoMeta _meta(List<Map<String, dynamic>> kinds) =>
    KhoMeta.fromJson({'kinds': kinds});

void main() {
  group('đọc tone + import_default', () {
    test('có trường → đọc; vắng (API cũ) → null', () {
      final k = KhoKind.fromJson(
        _kind('e', 'Electone', tone: 3, importDefault: true),
      );
      expect(k.tone, 3);
      expect(k.importDefault, isTrue);
      final old = KhoKind.fromJson(_kind('u', 'Piano', withFields: false));
      expect(old.tone, isNull);
      expect(old.importDefault, isNull);
      expect(KhoKind.fromJson(_kind('n', 'X')).importDefault, isFalse);
    });

    test('tone hỏng (ngoài 1..6, lẻ, sai kiểu) → null', () {
      for (final bad in <Object?>[0, 7, -1, 2.5, '3', true, null]) {
        expect(KhoKind.fromJson(_kind('k', 'K', tone: bad)).tone, isNull);
      }
      expect(KhoKind.fromJson(_kind('k', 'K', tone: 6.0)).tone, 6);
      expect(
        KhoKind.fromJson({
          'id': 'k',
          'name': 'K',
          'import_default': 'yes',
        }).importDefault,
        isNull,
      );
    });
  });

  group('màu loại hàng (khoKindTone, chép web kind-pill.tsx)', () {
    test('có tone thì dùng; không thì xếp theo tên [4,5,6,1,2,3]', () {
      final kinds = [
        const KhoKind(id: '1', name: 'Piano cơ', tone: 1),
        const KhoKind(id: '2', name: 'Piano điện', tone: 2),
        const KhoKind(id: '3', name: 'Electone', tone: 3),
        const KhoKind(id: 'a', name: 'Organ'),
        const KhoKind(id: 'b', name: 'Guitar'),
        const KhoKind(id: 'c', name: 'Phụ kiện', byQty: true),
        const KhoKind(id: 'd', name: 'Guitar'),
      ];
      int tone(String id) =>
          khoKindTone(kinds.firstWhere((k) => k.id == id), kinds);
      expect([tone('1'), tone('2'), tone('3')], [1, 2, 3]);
      // rest = Guitar, Organ, Phụ kiện (tên khác nhau, theo mã ký tự).
      expect(tone('b'), 4);
      expect(tone('d'), 4, reason: 'cùng tên → cùng màu');
      expect(tone('a'), 5);
      expect(tone('c'), 6);
    });

    test('quá 6 tên thì quay vòng; tên không có trong danh sách → 4', () {
      final kinds = [
        for (final n in ['A', 'B', 'C', 'D', 'E', 'F', 'G'])
          KhoKind(id: n, name: n),
      ];
      expect(
        [for (final k in kinds) khoKindTone(k, kinds)],
        [4, 5, 6, 1, 2, 3, 4],
      );
      expect(khoKindTone(const KhoKind(id: 'z', name: 'Z'), const []), 4);
    });
  });

  group('loại chọn sẵn cho dòng cây của lô (nkKindsOf)', () {
    test(
      'API cũ (không loại nào có trường) → "Piano Upright cũ" như trước',
      () {
        final k = nkKindsOf(
          _meta([
            _kind('g', 'Piano Grand cũ', withFields: false),
            _kind('u', 'Piano Upright cũ', withFields: false),
            _kind('p', 'Phụ kiện', qty: true, withFields: false),
          ]),
        );
        expect(k.unitDefault, 'u');
        expect(k.qtyDefault, 'p');
        expect(
          nkKindsOf(
            _meta([_kind('g', 'Piano Grand cũ', withFields: false)]),
          ).unitDefault,
          'g',
        );
      },
    );

    test('gói piano: cờ trên "Piano Upright cũ" → chọn đúng loại đó', () {
      final k = nkKindsOf(
        _meta([
          _kind('g', 'Piano Grand cũ'),
          _kind('u', 'Piano Upright cũ', importDefault: true),
          _kind('e', 'Electone', tone: 3),
        ]),
      );
      expect(k.unitDefault, 'u');
    });

    test('cờ trên loại khác tên → theo cờ, không theo tên', () {
      final k = nkKindsOf(
        _meta([
          _kind('u', 'Piano Upright cũ'),
          _kind('s', 'Hàng theo serial', importDefault: true),
          _kind('q', 'Hàng theo số lượng', qty: true),
        ]),
      );
      expect(k.unitDefault, 's');
      expect(k.qtyDefault, 'q');
    });

    test('API mới, không loại nào bật → loại theo cây đầu tiên', () {
      final k = nkKindsOf(
        _meta([
          _kind('p', 'Phụ kiện', qty: true),
          _kind('g', 'Piano Grand cũ'),
          _kind('u', 'Piano Upright cũ'),
        ]),
      );
      expect(k.unitDefault, 'g', reason: 'không còn tra theo tên');
    });

    test('cờ trên loại theo số lượng bị bỏ qua; không có loại → rỗng', () {
      final k = nkKindsOf(
        _meta([
          _kind('p', 'Phụ kiện', qty: true, importDefault: true),
          _kind('g', 'Piano Grand cũ'),
        ]),
      );
      expect(k.unitDefault, 'g');
      expect(nkKindsOf(const KhoMeta()).unitDefault, '');
    });
  });
}
