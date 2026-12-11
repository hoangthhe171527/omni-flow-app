import 'inventory_models.dart';
import 'kho_models.dart';

export 'kho_models.dart';

/// Cây Kho mới → mẫu cây của tấm "Bán / Đặt trước" dùng chung. Tấm bán chỉ
/// đọc id, tên, serial, giá lẻ / sỉ, trạng thái bán và chỗ (trong kho) — id
/// gửi nguyên lên `POST /orders/from-units`, server biết cây Kho mới.
InventoryUnit khoUnitAsInventory(KhoUnit u, {String? kindName}) =>
    InventoryUnit(
      id: u.id,
      lotId: u.lotId ?? '',
      lotCode: u.lotText,
      category: kindName,
      maker: u.brand,
      model: u.model,
      serial: u.serial.isEmpty ? null : u.serial,
      color: u.color,
      size: u.size,
      listPrice: u.rt,
      wholesalePrice: u.ws,
      place: UnitPlace.inStock,
      sale: switch (u.sale) {
        KhoSale.reserved => UnitSale.reserved,
        _ => UnitSale.available,
      },
      customerId: u.customerId,
      orderId: u.orderId,
      receivedAt: u.receivedAt,
      retailOnly: u.retailOnly,
      cost: u.cost,
      floor: u.floor,
    );

/// Mã Hàng mới → dòng Hàng mới của tấm bán (`items[].product_id` = id
/// mã Hàng mới của Kho, như web `SellUnitsDialog`).
InvProduct khoItemAsProduct(KhoItem i) => InvProduct(
  id: i.id,
  code: i.code,
  name: [i.brand, i.model, i.color].where((s) => s.isNotEmpty).join(' '),
  tracking: ProductTracking.qty,
  prices: {
    if (i.rt != null) PriceTierKey.retail: i.rt!,
    if (i.ws != null) PriceTierKey.wholesale: i.ws!,
  },
  onHand: i.available,
  available: i.available,
  // Giá vốn bình quân (chỉ người có `kho.cost`): lãi dự kiến của tấm Bán.
  fixedCost: i.avgCost,
);
