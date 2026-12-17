import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';
import 'kho_b_models.dart';

export 'kho_b_models.dart';

/// Kiểu của tấm "Bán / Đặt trước" dùng chung. Kho cũ (`/inventory/*`) đã gỡ
/// ngày 03/12/2026: cây Kho mới (`KhoUnit`) đổi sang [InventoryUnit] qua
/// `kho_adapters.dart`, mã Hàng mới sang `InvProduct`.

enum UnitPlace {
  incoming('incoming'),
  inStock('in_stock'),
  delivered('delivered');

  const UnitPlace(this.wire);

  final String wire;

  static UnitPlace parse(String? raw) => switch (raw) {
    'in_stock' => UnitPlace.inStock,
    'delivered' => UnitPlace.delivered,
    _ => UnitPlace.incoming,
  };
}

enum UnitSale {
  available('available'),
  reserved('reserved'),
  sold('sold');

  const UnitSale(this.wire);

  final String wire;

  static UnitSale parse(String? raw) => switch (raw) {
    'reserved' => UnitSale.reserved,
    'sold' => UnitSale.sold,
    _ => UnitSale.available,
  };
}

/// Tình trạng cây. `null` trên dây = "Chưa kiểm".
enum UnitCondition {
  sealed('sealed', 'Nguyên thùng'),
  refurbishing('refurbishing', 'Đang làm'),
  ready('ready', 'Sẵn sàng'),
  defective('defective', 'Lỗi'),
  missing('missing', 'Không thấy');

  const UnitCondition(this.wire, this.label);

  final String wire;
  final String label;

  static const noneLabel = 'Chưa kiểm';

  static UnitCondition? parse(String? raw) {
    for (final c in values) {
      if (c.wire == raw) return c;
    }
    return null;
  }

  static String labelOf(UnitCondition? c) => c?.label ?? noneLabel;
}

/// Cây trong tấm bán — chỉ những gì tấm bán đọc (id gửi nguyên lên
/// `POST /orders/from-units`, server biết cây Kho mới).
@immutable
class InventoryUnit {
  const InventoryUnit({
    required this.id,
    required this.lotId,
    this.lotCode,
    this.lineNo = 0,
    this.category,
    this.maker = '',
    this.model = '',
    this.serial,
    this.color,
    this.size,
    this.listPrice,
    this.wholesalePrice,
    this.place = UnitPlace.incoming,
    this.condition,
    this.sale = UnitSale.available,
    this.customerId,
    this.customerName,
    this.reservedPrice,
    this.deposit,
    this.orderId,
    this.receivedAt,
    this.retailOnly = false,
    this.cost,
    this.floor,
  });

  final String id;
  final String lotId;
  final String? lotCode;
  final int lineNo;
  final String? category;
  final String maker;
  final String model;
  final String? serial;
  final String? color;
  final String? size;

  /// Giá lẻ.
  final double? listPrice;

  /// Giá sỉ.
  final double? wholesalePrice;
  final UnitPlace place;
  final UnitCondition? condition;
  final UnitSale sale;
  final String? customerId;
  final String? customerName;
  final double? reservedPrice;
  final double? deposit;
  final String? orderId;
  final String? receivedAt;

  /// Cây "Dành bán lẻ" (`retail_only`, Kho Đợt 3a KH-11): khách đại lý không
  /// mua được — tấm Bán khoá ngay khi chọn khách đại lý (như web).
  final bool retailOnly;

  /// Giá vốn (`cost`): chỉ có khi người xem có `kho.cost`.
  final double? cost;

  /// Giá sàn (`floor`): bán dưới sàn thì tấm Bán hỏi lại.
  final double? floor;

  /// Giá của cây theo bậc (như web `unitTierPrice`): sỉ, lẻ; bậc 3 không có
  /// giá riêng cho cây → null.
  double? tierPrice(PriceTierKey k) => switch (k) {
    PriceTierKey.wholesale => wholesalePrice,
    PriceTierKey.retail => listPrice,
    PriceTierKey.tier3 => null,
  };

  String get name => '$maker $model'.trim();

  /// Giá đề xuất khi bán: giá đã chốt lúc giữ, không thì giá lẻ.
  double get suggestedPrice => reservedPrice ?? listPrice ?? 0;
}

@immutable
class MoneyAccount {
  const MoneyAccount({required this.id, required this.name, this.cash = false});

  factory MoneyAccount.fromJson(Map<String, dynamic> j) => MoneyAccount(
    id: j.strOr('id', ''),
    name: j.strOr('name', ''),
    cash: j['kind'] == 'cash',
  );

  final String id;
  final String name;

  /// Quỹ tiền mặt (`kind: cash`).
  final bool cash;
}

/// Khách rút gọn cho luồng bán (id + tên + SĐT).
@immutable
class InventoryCustomer {
  const InventoryCustomer({
    required this.id,
    required this.name,
    this.phone = '',
    this.priceTier,
  });

  final String id;
  final String name;
  final String phone;

  /// Loại giá của khách (`price_tier`, Đợt 5 câu 39): `dealer` (Đại lý → giá
  /// sỉ) · `retail` · `ctv`; null = chưa đặt (giá lẻ).
  final String? priceTier;

  bool get isDealer => priceTier == 'dealer';
}

/// Đơn còn mở của một khách (cho "Thêm vào đơn đang mở").
@immutable
class OpenOrder {
  const OpenOrder({required this.id, required this.code, this.value = 0});

  final String id;
  final String code;
  final double value;
}
