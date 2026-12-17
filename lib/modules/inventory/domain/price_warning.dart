import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Cảnh báo giá sau khi thêm hàng vào đơn (`price_warnings[]`): dưới giá sàn
/// của mẫu, hoặc dưới giá vốn (chỉ người có quyền giá vốn). Không chặn.
@immutable
class PriceWarning {
  const PriceWarning({
    required this.name,
    required this.unitPrice,
    this.floorPrice,
    this.belowFloor = false,
  });

  factory PriceWarning.fromJson(Map<String, dynamic> j) => PriceWarning(
    name: j.strOr('name', ''),
    unitPrice: j.dbl('unit_price') ?? 0,
    floorPrice: j.dbl('floor_price'),
    belowFloor: j.flag('below_floor'),
  );

  final String name;
  final double unitPrice;
  final double? floorPrice;
  final bool belowFloor;
}

/// Một câu cho mọi cảnh báo; null khi không có. Tiền đủ số.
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
