/// Tên và đường dẫn route của Đơn hàng — file hằng số, không import gì.
///
/// Đơn hàng tách khỏi module Kho ngày 29/11/2026 (kế hoạch Kho mới, Đợt 0).
/// Tên `inventory.*` và đường dẫn `/inventory/orders` GIỮ NGUYÊN: tab người
/// dùng đã ghim, bố cục ứng dụng (`app_shell_layout.dart`), icon thanh tab
/// (`tab_icons.dart`) và link cũ đều trỏ vào các tên này.
abstract final class OrdersRoutes {
  // Đơn hàng theo cây (TNP_DON_HANG_THEO_CAY §6).
  static const list = 'inventory.orders';
  static const listPath = '/inventory/orders';

  static const detail = 'inventory.order';
  static const detailPath = '/inventory/orders/:orderId';

  // Đơn đặt trước (Đợt 5, câu 36 + 40): Bán hàng › Thêm.
  static const preorders = 'orders.preorders';
  static const preordersPath = '/orders/preorders';
}
