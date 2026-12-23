import 'package:flutter/foundation.dart';

/// Thuộc tính của món hàng đi kèm dòng đơn, báo giá, việc xưởng (`specs[]`):
/// API trả sẵn nhãn, giá trị, đơn vị và nơi hiện theo khai báo của loại hàng
/// — màn không tự biết ngành nào có màu, cỡ hay pedal. Cùng cách viết với web
/// `item-specs.ts`. API cũ không trả `specs` → danh sách rỗng, màn như trước.
@immutable
final class ItemSpec {
  const ItemSpec({
    required this.key,
    required this.label,
    required this.value,
    this.unit,
    this.show = const {},
  });

  static ItemSpec? _tryParse(Object? raw) {
    if (raw is! Map) return null;
    final value = switch (raw['value']) {
      final String s => s.trim(),
      final num n when n.isFinite =>
        n == n.roundToDouble() ? '${n.round()}' : '$n',
      _ => '',
    };
    if (value.isEmpty) return null;
    final unit = raw['unit'];
    final show = raw['show'];
    return ItemSpec(
      key: '${raw['key'] ?? ''}',
      label: raw['label'] is String ? (raw['label'] as String).trim() : '',
      value: value,
      unit: unit is String && unit.trim().isNotEmpty ? unit.trim() : null,
      show: {
        if (show is List)
          for (final s in show)
            if (s is String) s,
      },
    );
  }

  /// `specs[]`; vắng, sai kiểu hoặc giá trị trống → bỏ mục đó.
  static List<ItemSpec> parseList(Object? raw) => raw is! List
      ? const []
      : List.unmodifiable([for (final e in raw) ?_tryParse(e)]);

  final String key;
  final String label;
  final String value;
  final String? unit;
  final Set<String> show;

  /// "121 cm".
  String get text => unit == null ? value : '$value $unit';
}

/// Dòng phụ của dòng đơn, báo giá, thẻ việc: "Đen · 121 cm"; không có → "".
String itemOrderSpec(List<ItemSpec> specs) => [
  for (final s in specs)
    if (s.show.contains('order')) s.text,
].join(' · ');

/// Tên trên chứng từ: "Yamaha U1, màu sắc Đen, chiều cao 121 cm".
String itemPrintName(String name, List<ItemSpec> specs) => [
  if (name.isNotEmpty) name,
  for (final s in specs)
    if (s.show.contains('print'))
      [if (s.label.isNotEmpty) _lowerFirst(s.label), s.text].join(' '),
].join(', ');

String _lowerFirst(String s) =>
    s.substring(0, 1).toLowerCase() + s.substring(1);
