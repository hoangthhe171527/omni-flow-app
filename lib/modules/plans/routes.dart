/// Tên route của module dự án. Xem `tasks/routes.dart` về lý do file này
/// không import gì.
library;

abstract final class PlanRoutes {
  static const teams = 'plans.teams';
  static const board = 'plans.board';
  static const timeline = 'plans.timeline';

  /// Khai báo trường tuỳ chỉnh của một kế hoạch. Chi tiết việc mở trang này
  /// từ thẻ Trường tuỳ chỉnh mà không import module plans.
  static const fields = 'plans.fields';

  /// Việc đã lưu trữ (mở từ menu Vận hành, hoặc lọc theo một kế hoạch).
  static const archived = 'plans.archived';

  /// Bảng Đàn cơ (kế hoạch hệ thống `ap_refurb`, web `/work/acoustic`).
  static const acoustic = 'plans.acoustic';

  /// Tân trang đàn điện: danh sách cây + chi tiết một cây.
  static const electric = 'plans.electric';
  static const electricDetail = 'plans.electricDetail';
}
