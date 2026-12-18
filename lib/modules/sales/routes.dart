/// Tên và đường dẫn route của Bán hàng — file hằng số, không import gì
/// (xem `tasks/routes.dart`: một file hằng số không nằm trong chu trình nào).
library;

abstract final class SalesRoutes {
  /// Đơn cần xử lý (web `/crm/sales-actions`, Bán hàng Đợt 3): mở từ thẻ ở
  /// đầu tab Việc.
  static const todo = 'sales.todo';
  static const todoPath = '/sales/todo';

  /// Quy trình bán hàng (web `/crm/sales-process`): mục `sales_process` của
  /// ứng dụng Bán hàng.
  static const process = 'sales.process';
  static const processPath = '/sales/process';

  /// Tổng quan bán hàng (web `/crm/overview`): mục `sales_overview` của ứng
  /// dụng Bán hàng.
  static const overview = 'sales.overview';
  static const overviewPath = '/sales/overview';

  /// Lịch nhắc (Bản Chính 6C, web `/crm/reminders`): mục `reminders` của Bàn
  /// làm việc — thu tiền, giao hàng, giữ hàng, bảo hành, nhắc tay theo ngày.
  static const calendar = 'sales.calendar';
  static const calendarPath = '/sales/calendar';

  /// Hoạt động (Bản Chính 6C, web `/crm/activity-log`): mục `activity_log`
  /// của Bán hàng — nhật ký + sự kiện đơn, thu tiền, báo giá, bảo hành.
  static const activities = 'sales.activities';
  static const activitiesPath = '/sales/activities';
}
