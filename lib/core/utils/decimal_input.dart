/// Đọc số thập phân người dùng gõ (tỉ giá, tỉ lệ ₫/¥, thuế suất) → số; trống
/// hoặc sai → null. Một luật cho mọi ô (người dùng chốt 07/12/2026: "168.52"
/// là thập phân), cùng web `customs-page.tsx` `dec()`:
/// - có dấu phẩy → phẩy là thập phân, chấm là phân nhóm ("1.212,5" = 1212,5);
/// - dạng phân nhóm nghìn "1.234" / "1.234.567" → chấm là phân nhóm;
/// - còn lại → chấm là thập phân ("168.52", "212.5").
/// Khoảng trắng bị bỏ qua.
double? parseDecimalInput(String raw) {
  final t = raw.trim().replaceAll(' ', '');
  if (t.isEmpty) return null;
  final String s;
  if (t.contains(',')) {
    s = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (_thousands.hasMatch(t)) {
    s = t.replaceAll('.', '');
  } else {
    s = t;
  }
  return double.tryParse(s);
}

final _thousands = RegExp(r'^\d{1,3}(\.\d{3})+$');
