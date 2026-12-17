import '../../../../core/error/app_exception.dart';
import '../../domain/inventory_models.dart';
import '../../domain/sell_lines.dart';

/// Câu cảnh báo giá sau khi tạo đơn (câu 39 + 41) — null khi không có dòng
/// nào dưới sàn / dưới vốn. Tiền đủ số.
String? priceWarningText(List<PriceWarning> ws, String Function(num?) vnd) {
  if (ws.isEmpty) return null;
  final parts = [
    for (final w in ws)
      w.belowFloor && w.floorPrice != null
          ? '${w.name} ${vnd(w.unitPrice)} (sàn ${vnd(w.floorPrice)})'
          : '${w.name} ${vnd(w.unitPrice)} (dưới giá vốn)',
  ];
  final floor = ws.any((w) => w.belowFloor);
  return '${floor ? 'Dưới giá sàn' : 'Dưới giá vốn'}: ${parts.join('; ')}.';
}

/// Lỗi 422 của lượt tạo đơn / thêm vào đơn / lưu báo giá gắn về dòng của tấm.
/// [groups]: tên mảng gửi đi (`lines`, `unit_ids`, `items`, `lot_lines`,
/// `line_items`…) → các dòng theo đúng thứ tự gửi; lỗi `lines.3.unit_id` về
/// khoá của dòng thứ tư. Lỗi chung của mảng (`lines`, `unit_ids`) → `units`.
/// Ô khác: `vat` (`vat_*`), `deposit` (`paid*`, `deposit*`, `method`,
/// `account_id`), `hold` (`hold_until`), `deliver` (`deliver_on`). Một dòng có
/// nhiều câu thì ghép đủ. Khoá lạ thì không gắn — chỗ gọi báo bằng toast.
Map<String, String> sellFieldErrors(
  ValidationException e,
  Map<String, List<SellLine>> groups,
) {
  final out = <String, Set<String>>{};
  for (final MapEntry(:key, :value) in e.errors.entries) {
    final parts = key.split('.');
    final lines = groups[parts.first];
    final at = parts.length > 1 ? int.tryParse(parts[1]) : null;
    final to = lines != null
        ? (at != null && at >= 0 && at < lines.length ? lines[at].key : 'units')
        : switch (parts.first) {
            'prices' => 'units',
            'vat_amount' || 'vat_mode' => 'vat',
            'paid' ||
            'paid_at' ||
            'method' ||
            'account_id' ||
            'deposit' => 'deposit',
            'hold_until' => 'hold',
            'deliver_on' => 'deliver',
            _ => null,
          };
    if (to == null) continue;
    final msgs = value.where((m) => m.trim().isNotEmpty);
    if (msgs.isNotEmpty) (out[to] ??= {}).addAll(msgs);
  }
  return {
    for (final MapEntry(:key, :value) in out.entries) key: value.join('\n'),
  };
}
