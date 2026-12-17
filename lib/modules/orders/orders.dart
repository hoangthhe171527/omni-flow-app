/// Bề mặt công khai của module Đơn hàng.
///
/// Module khác chỉ import file này. KHÔNG xuất lớp module (xem `customers.dart`).
library;

export 'domain/order_approval.dart' show ApprovableOrder;
// Duyệt đơn ngay ở "Đơn cần xử lý" của Bán hàng: cùng tấm với danh sách đơn.
export 'presentation/widgets/approve_orders_sheet.dart'
    show openApproveOrdersSheet;
// Chạm thông báo "Yêu cầu gộp đơn" mở thẳng tấm xử lý.
export 'presentation/widgets/merge_request_sheet.dart'
    show openMergeRequestSheet;
export 'routes.dart';
