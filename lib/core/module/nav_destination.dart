import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../security/guard/access_requirement.dart';

/// Loại việc một mục điều hướng thuộc về.
///
/// Thứ tự khai báo ở đây LÀ thứ tự ưu tiên trên thanh tab. Đổi thứ tự các hằng
/// trong enum này là đổi cả app — cố ý như vậy: nó là một chỗ, một dòng, và
/// người đổi thấy ngay mình đang đổi cái gì.
///
/// Thứ tự hiện tại thiên về xưởng: người giữ đủ quyền thấy "Việc của tôi"
/// trước "Hộp thư".
enum NavArea {
  work('Công việc'),
  communication('Trao đổi'),
  sales('Bán hàng'),
  admin('Quản trị'),
  // Tách khỏi "Quản trị" cho giống menu web (bug sheet 07/11): Sổ chi phí,
  // Tổng hợp chi phí nằm chung nhóm "Tài chính".
  finance('Tài chính'),
  // Nhân sự (nhan-su-kpi/03 §5.1): chấm công, công, đơn từ, lương, thưởng đội.
  // Đứng sau "Tài chính" để chỉ số branch của các mục cũ không đổi.
  hr('Nhân sự'),
  account('Tài khoản');

  const NavArea(this.label);

  /// Tiêu đề nhóm trong danh bạ "Tất cả".
  final String label;
}

/// Chỗ để sống, hay chỗ để ghé.
///
/// Đây là phán đoán tác giả module ĐƯỢC PHÉP đưa ra, vì nó không phụ thuộc
/// người dùng: "Kết nối kênh" là thứ cài một lần rồi cả năm không mở, với bất
/// kỳ ai. Còn "chính xác 4 mục nào lên tab" thì phụ thuộc người dùng, nên
/// không ai khai báo — nó được tính ra từ quyền.
///
/// [primary] là ứng viên tab mặc định và lối vào khi chưa có tab nào. Mọi mục
/// ngoài khu "Tài khoản" đều thành branch và người dùng tự ghim được
/// (`isTabEligible`); branch dựng lười nên mục chưa mở không tốn navigator.
enum NavWeight { primary, secondary }

/// Giọng của số đếm trên tab.
///
/// [unread] — có cái MỚI chưa xem (tin nhắn): vàng, chữ mực. [alert] — có
/// việc CẦN XỬ LÝ (việc trễ hạn): đỏ, chữ trắng. Bộ giao diện Orbit giữ màu
/// vàng riêng cho "mới", nên hai loại số không được chung một màu.
enum NavBadgeTone { unread, alert }

/// Hình thức hiển thị của chỉ báo trên mục điều hướng.
///
/// [count] dành cho số liệu cần đọc chính xác (việc trễ, lỗi kênh). [dot]
/// chỉ trả lời câu hỏi có/không, phù hợp với Hộp thư: số tin trong từng hội
/// thoại vẫn được giữ trong dữ liệu nhưng không làm thanh điều hướng ồn.
enum NavBadgeDisplay { count, dot }

/// Một mục điều hướng do module khai báo.
///
/// Thay cho cặp `ModuleDestination` + `ModuleMenuEntry` cũ. Cặp đó bắt module
/// tự quyết định LÚC VIẾT CODE rằng mình là tab hay mục menu — một quyết định
/// phụ thuộc vào ai đang dùng, thứ module không thể biết. Hệ quả có thật: để
/// đưa Tasks lên tab, phải mở `opportunities_module.dart` ra sửa. Đến module
/// thứ 12 thì cách đó sập.
class ModuleNavEntry {
  const ModuleNavEntry({
    required this.moduleId,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.routeName,
    required this.area,
    this.weight = NavWeight.secondary,
    this.order = 100,
    this.subtitle,
    this.access = const AccessRequirement.open(),
    this.badge,
    this.badgeTone = NavBadgeTone.unread,
    this.badgeDisplay = NavBadgeDisplay.count,
    this.feature,
    this.capabilities = const [],
    this.replacedBy,
  });

  /// Mục MỚI thay mục này khi công ty, API và quyền đều đã sẵn sàng — lúc đó
  /// mục này ẩn (vd "Thưởng đội" cũ nhường "KPI" dùng chung). Null = không
  /// bao giờ bị thay. Route của mục vẫn còn: link cũ vẫn mở được.
  final NavReplacement? replacedBy;

  /// Khả năng của bản API đang chạy mục này cần (`Session.apiSupports`).
  /// NGƯỢC với [feature]: thiếu tên là ẨN — API cũ chưa có màn thì không mời
  /// người dùng vào một màn chỉ toàn lỗi.
  final List<String> capabilities;

  /// Khoá cờ tính năng của workspace (`inbox`, `tasks`…, như web
  /// `feature-flags.ts`). Cờ tắt thì mục ẩn như khi thiếu quyền. Null = luôn
  /// bật (Cài đặt, Nhân viên, Thông báo: tắt thì mất lối vào tài khoản).
  final String? feature;

  final String moduleId;
  final String label;

  /// Dòng phụ trong danh bạ. Không hiện trên tab.
  final String? subtitle;

  final IconData icon;
  final IconData selectedIcon;

  /// Tên của [ModuleRoute] mục này mở. Cũng là khoá branch trong router.
  final String routeName;

  final NavArea area;

  /// Mặc định [NavWeight.secondary]: một module mới xuất hiện trong danh bạ mà
  /// không tự động tranh tab của người khác. Muốn tranh thì phải nói ra.
  final NavWeight weight;

  /// Chỉ so trong cùng một [area]. Không phải số toàn cục — không module nào
  /// phải đàm phán với module khác về một con số chung.
  final int order;

  final AccessRequirement access;

  /// Số đếm hiện trên tab. Là provider chứ không phải giá trị, để shell theo
  /// dõi được mà không cần biết nó đếm cái gì.
  final ProviderListenable<int>? badge;

  /// Số đếm là "chưa đọc" hay "cần xử lý" — quyết định màu của huy hiệu.
  final NavBadgeTone badgeTone;

  /// Hiện con số hay chỉ một chấm có/không.
  final NavBadgeDisplay badgeDisplay;
}

/// Điều kiện để một mục được mục mới thay (xem [ModuleNavEntry.replacedBy]):
/// cờ [feature] bật, API có đủ [capabilities] VÀ phiên thoả [access]. Thiếu
/// một điều là mục cũ vẫn hiện — người dùng không bao giờ mất cả hai lối vào.
/// [capabilities] không được rỗng (rỗng + cờ thiếu = mục cũ luôn ẩn).
class NavReplacement {
  const NavReplacement({
    required this.capabilities,
    this.feature,
    this.access = const AccessRequirement.open(),
  });

  final String? feature;
  final List<String> capabilities;
  final AccessRequirement access;
}
