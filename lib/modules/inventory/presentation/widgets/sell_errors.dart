import '../../../../core/error/app_exception.dart';
import '../../domain/inventory_models.dart';
import 'inventory_ui.dart';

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

/// Câu lỗi khi tạo / thêm vào đơn. 422 của khách đại lý (Kho Đợt 3a KH-11,
/// thiết kế D:605/636): cây dành bán lẻ (`unit_ids`, một câu mỗi cây) và
/// hàng mới vượt phần đại lý (`items.N.qty`) — ghép đủ mọi câu, không chỉ
/// câu đầu ("… (and 1 more error)" của Laravel). Lỗi khác: câu của server.
String sellErrorText(Object e) {
  if (e is ValidationException) {
    final keys = e.errors.keys.where(
      (k) => k == 'unit_ids' || RegExp(r'^items\.\d+\.qty$').hasMatch(k),
    );
    final msgs = [
      for (final k in keys) ...?e.errors[k],
    ].where((m) => m.trim().isNotEmpty).toSet();
    if (msgs.isNotEmpty) return msgs.join('\n');
  }
  return InvUi.error(e);
}

/// Lỗi 422 của `POST /orders/from-units` gắn về dòng của sheet (như web
/// `SellUnitsDialog`): `units` (cây — `unit_ids`, `unit_ids.N`, `prices.*`),
/// `item.N` (dòng hàng mới — `items.N.*`), `lot.N` (dòng đặt trước — qua
/// [lotIndex] của `lot_lines.N.*`), `vat` (`vat_amount` / `vat_mode`),
/// `deposit` (`deposit*`), `hold` (`hold_until`), `deliver` (`deliver_on`).
/// Khoá lạ thì không gắn — chỗ gọi báo bằng toast.
Map<String, String> sellFieldErrors(
  ValidationException e, {
  required int items,
  List<int> lotIndex = const [],
}) {
  final out = <String, String>{};
  void put(String key, List<String>? msgs) {
    final m = msgs?.where((x) => x.trim().isNotEmpty).firstOrNull;
    if (m != null) out.putIfAbsent(key, () => m);
  }

  for (final MapEntry(:key, :value) in e.errors.entries) {
    if (key == 'unit_ids' ||
        key.startsWith('unit_ids.') ||
        key.startsWith('prices')) {
      put('units', value);
    } else if (RegExp(r'^items\.(\d+)').firstMatch(key) case final m?) {
      final i = int.parse(m.group(1)!);
      if (i < items) put('item.$i', value);
    } else if (RegExp(r'^lot_lines\.(\d+)').firstMatch(key) case final m?) {
      final n = int.parse(m.group(1)!);
      if (n < lotIndex.length) put('lot.${lotIndex[n]}', value);
    } else if (key == 'vat_amount' || key == 'vat_mode') {
      put('vat', value);
    } else if (key.startsWith('deposit')) {
      put('deposit', value);
    } else if (key == 'hold_until') {
      put('hold', value);
    } else if (key == 'deliver_on') {
      put('deliver', value);
    }
  }
  return out;
}
