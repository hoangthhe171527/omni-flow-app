/// Tên và đường dẫn route của Kho hàng — file hằng số, không import gì, để
/// module khác (và shell) lấy tên route mà không kéo theo cả module.
abstract final class InventoryRoutes {
  static const stock = 'inventory.stock';
  static const stockPath = '/inventory/stock';

  static const lots = 'inventory.lots';
  static const lotsPath = '/inventory/lots';

  static const lot = 'inventory.lot';
  static const lotPath = '/inventory/lots/:lotId';

  static const receive = 'inventory.receive';
  static const receivePath = '/inventory/lots/:lotId/receive';

  static const suppliers = 'inventory.suppliers';
  static const suppliersPath = '/inventory/suppliers';

  static const supplier = 'inventory.supplier';
  static const supplierPath = '/inventory/suppliers/:supplierId';

  // Kho chuẩn hóa Đợt B.
  static const catalog = 'inventory.catalog';
  static const catalogPath = '/inventory/catalog';

  static const reservations = 'inventory.reservations';
  static const reservationsPath = '/inventory/reservations';

  // Kho chuẩn hóa Đợt C.
  static const counts = 'inventory.counts';
  static const countsPath = '/inventory/counts';

  static const delivered = 'inventory.delivered';
  static const deliveredPath = '/inventory/delivered';

  // Kho mới (`/kho/*`, cờ `kho_moi` — rà soát Kho/NK/Bán hàng 01/12/2026).
  // Khung ứng dụng thay Tồn kho / Đang giữ / Kiểm kê cũ bằng các màn này khi
  // công ty bật Kho mới (`app_shell_layout.dart` `khoMoiItemSwap`).
  static const khoStock = 'kho.stock';
  static const khoStockPath = '/kho/stock';

  static const khoUnit = 'kho.unit';
  static const khoUnitPath = '/kho/units/:unitId';

  static const khoCounts = 'kho.counts';
  static const khoCountsPath = '/kho/counts';

  static const khoCount = 'kho.count';
  static const khoCountPath = '/kho/counts/:countId';
}
