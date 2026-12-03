import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Bậc giá, mã Hàng mới, dòng bán, đặt trước theo lô, cảnh báo giá của tấm
/// "Bán / Đặt trước" (Kho mới). Thêm trường ở đây phải thêm đủ ở `fromJson` +
/// body của `InventoryApi.sell`.

/// Bậc giá của mã hàng — thứ tự cố định như API.
enum PriceTierKey {
  wholesale('wholesale'),
  retail('retail'),
  tier3('tier3');

  const PriceTierKey(this.wire);
  final String wire;

  static PriceTierKey? parse(String? raw) {
    for (final k in values) {
      if (k.wire == raw) return k;
    }
    return null;
  }
}

enum ProductTracking {
  serial('serial'),
  qty('qty');

  const ProductTracking(this.wire);
  final String wire;

  static ProductTracking parse(String? raw) =>
      raw == 'qty' ? ProductTracking.qty : ProductTracking.serial;
}

/// Mã Hàng mới trong tấm bán (`kho_moi_adapters.dart` `khoItemAsProduct`);
/// `fromJson` đọc lại nháp của tấm bán.
@immutable
class InvProduct {
  const InvProduct({
    required this.id,
    required this.code,
    required this.name,
    this.categoryId,
    this.categoryName,
    this.unit,
    this.tracking = ProductTracking.serial,
    this.prices = const {},
    this.fixedCost,
    this.onHand = 0,
    this.available = 0,
  });

  factory InvProduct.fromJson(Map<String, dynamic> j) {
    final p = j.child('prices');
    return InvProduct(
      id: j.strOr('id', ''),
      code: j.strOr('code', ''),
      name: j.strOr('name', ''),
      categoryId: j.str('category_id'),
      categoryName: j.str('category_name'),
      unit: j.str('unit'),
      tracking: ProductTracking.parse(j.str('tracking')),
      prices: {for (final k in PriceTierKey.values) k: ?p.dbl(k.wire)},
      fixedCost: j.dbl('fixed_cost'),
      onHand: j.intOr('on_hand'),
      available: j.intOr('available'),
    );
  }

  final String id;
  final String code;
  final String name;
  final String? categoryId;
  final String? categoryName;

  /// Đơn vị tính (Chiếc, Bộ…).
  final String? unit;
  final ProductTracking tracking;

  /// Giá theo bậc; bậc chưa có giá thì không có khoá.
  final Map<PriceTierKey, double> prices;

  /// Giá vốn ghim.
  final double? fixedCost;
  final int onHand;
  final int available;

  String get unitLabel => (unit ?? '').trim().isEmpty ? 'cái' : unit!.trim();

  double? priceOf(PriceTierKey k) => prices[k];
}

/// Một dòng Hàng mới gửi kèm `POST /orders/from-units` (`items[]`).
@immutable
class SellItem {
  const SellItem({required this.productId, required this.qty, this.price});

  final String productId;
  final int qty;

  /// null = API lấy giá lẻ của mã hàng.
  final num? price;

  Map<String, Object?> toPayload() => {
    'product_id': productId,
    'qty': qty,
    'price': ?price,
  };
}

/// Một dòng "Còn mở bán trước" chọn được trong tấm Bán / Đặt trước (treo C,
/// như web #190): cây của một lô chưa về gom theo model ([iids] — mỗi cây
/// một `lot_lines[]` `{lot_id, iid}`), hoặc hàng mới chờ lô ([nid] — một
/// dòng `{lot_id, nid, qty}`). [open] = số còn đặt được.
@immutable
class PresaleLine {
  const PresaleLine({
    required this.lotId,
    required this.label,
    this.lotCode = '',
    this.eta,
    this.iids = const [],
    this.nid,
    this.openQty = 0,
    this.ws,
    this.rt,
  });

  final String lotId;
  final String lotCode;

  /// Y-m-d dự kiến về.
  final String? eta;

  /// Model (cây) hoặc tên hàng mới.
  final String label;
  final List<String> iids;
  final String? nid;
  final int openQty;

  /// Giá sỉ / lẻ của lô (đơn giá theo loại khách).
  final double? ws;
  final double? rt;

  bool get isItem => nid != null;

  int get open => isItem ? openQty : iids.length;

  /// Giá theo loại khách: Đại lý → sỉ (thiếu sỉ thì lẻ), còn lại → lẻ.
  double? priceFor({required bool dealer}) => dealer ? (ws ?? rt) : rt;

  /// `lot_lines[]` cho [qty] cây / chiếc với đơn giá [price] (null = API lấy
  /// theo loại khách).
  List<Map<String, Object?>> toPayload(int qty, {num? price}) => isItem
      ? [
          {'lot_id': lotId, 'nid': nid, 'qty': qty, 'unit_price': ?price},
        ]
      : [
          for (final iid in iids.take(qty))
            {'lot_id': lotId, 'iid': iid, 'unit_price': ?price},
        ];
}

/// Cảnh báo giá sau khi tạo đơn từ cây (`price_warnings[]`, câu 39 + 41):
/// dưới giá sàn của mẫu, hoặc dưới giá vốn (chỉ người có quyền giá vốn).
/// Không chặn.
@immutable
class PriceWarning {
  const PriceWarning({
    required this.name,
    required this.unitPrice,
    this.floorPrice,
    this.belowFloor = false,
    this.belowCost = false,
  });

  factory PriceWarning.fromJson(Map<String, dynamic> j) => PriceWarning(
    name: j.strOr('name', ''),
    unitPrice: j.dbl('unit_price') ?? 0,
    floorPrice: j.dbl('floor_price'),
    belowFloor: j.flag('below_floor'),
    belowCost: j.flag('below_cost'),
  );

  final String name;
  final double unitPrice;
  final double? floorPrice;
  final bool belowFloor;
  final bool belowCost;
}
