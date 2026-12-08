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

  /// Tạo việc đàn điện (artifact viec-dien-tao) — màn con của Đàn điện.
  static const electricCreate = 'plans.electricCreate';

  /// Đoạn đường dẫn con dưới `/work/electric` (mở tương đối để thanh tab giữ
  /// mục "Đàn điện" cả ở bản sao `/a/work/electric`).
  static const electricCreatePath = 'tao-viec';
  static const electricDetailPath = ':id';

  /// Việc lẻ (VIEC-4, web `/work/loose`): danh sách + "Việc lẻ mới" (màn con
  /// của tab, mở theo đường tương đối như Đàn điện).
  static const loose = 'plans.loose';
  static const looseCreate = 'plans.looseCreate';
  static const looseCreatePath = 'tao-viec';

  /// Phiếu dịch vụ (VIEC-4, web `/work/services`): danh sách, Phiếu mới,
  /// Phiếu (sửa, thu tiền, xoá). `tao-phieu` đứng trước `:id`.
  static const services = 'plans.services';
  static const serviceCreate = 'plans.serviceCreate';
  static const serviceDetail = 'plans.serviceDetail';
  static const serviceCreatePath = 'tao-phieu';
  static const serviceDetailPath = ':id';

  /// Giao hàng và lắp đặt (VIEC-4, web `/work/deliveries`): bảng giao,
  /// Chuyến xe của một đơn, Nhà xe thuê ngoài. `nha-xe` đứng trước
  /// `:orderId`.
  static const deliveries = 'plans.deliveries';
  static const deliveryTrip = 'plans.deliveryTrip';
  static const deliveryCarriers = 'plans.deliveryCarriers';
  static const deliveryCarriersPath = 'nha-xe';
  static const deliveryTripPath = ':orderId';

  /// Vật tư xưởng (VIEC-5, web `/work/materials`): danh sách (cả Gần đây),
  /// Ghi vật tư — Nhập (`nhap`) / Xuất (`xuat`), `?id=` chọn sẵn vật tư.
  static const materials = 'plans.materials';
  static const materialIn = 'plans.materialIn';
  static const materialOut = 'plans.materialOut';
  static const materialInPath = 'nhap';
  static const materialOutPath = 'xuat';

  /// Tài liệu + Tệp (VIEC-7, web `/crm/documents` + `/drive`): một mục menu
  /// `/work/documents`, hai phân đoạn (`?tab=tep` mở thẳng Tệp). Màn con:
  /// Xem trực tiếp (`xem?id=&tab=<mã tab>`), Lịch sử (`lich-su`, `?id=` của
  /// một tệp), Quản lý tab (`tab`), Thùng rác tệp (`rac`).
  static const documents = 'plans.documents';
  static const docView = 'plans.docView';
  static const docHistory = 'plans.docHistory';
  static const docTabs = 'plans.docTabs';
  static const driveTrash = 'plans.driveTrash';
  static const docViewPath = 'xem';
  static const docHistoryPath = 'lich-su';
  static const docTabsPath = 'tab';
  static const driveTrashPath = 'rac';

  /// Nhóm Báo cáo (VIEC-8): Tiến độ (web `/work-reports`: Tổng hợp việc ·
  /// KPI điểm), Năng suất xưởng (`/work/productivity`), Phân bổ chi phí tân
  /// trang (`/work/allocation`).
  static const workReports = 'plans.workReports';
  static const productivity = 'plans.productivity';
  static const allocation = 'plans.allocation';

  /// Cài đặt công việc (VIEC-8, web `/work/settings`): Nhóm làm việc + Mốc
  /// thưởng. Màn con: một nhóm (`nhom?id=`), sửa bảng mốc (`moc-thuong`).
  static const workSettings = 'plans.workSettings';
  static const workTeam = 'plans.workTeam';
  static const bonusTiers = 'plans.bonusTiers';
  static const workTeamPath = 'nhom';
  static const bonusTiersPath = 'moc-thuong';
}
