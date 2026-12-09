/// Mặt tiền KHÔNG giao diện của module tasks: kiểu dữ liệu, quyền và provider.
///
/// Lớp `domain/`, `data/`, `application/` của module khác (bảng dự án ở
/// `plans`) mượn tasks qua đây thay vì `tasks.dart` — barrel kia kéo theo cả
/// widget, còn lớp không giao diện thì không được phụ thuộc widget. Đổi cấu
/// trúc `domain/`, `application/` của tasks chỉ cần sửa file này.
library;

export 'application/tasks_providers.dart';
export 'domain/custom_field.dart';
export 'domain/task.dart';
export 'domain/task_permissions.dart';
export 'domain/task_points.dart';
export 'domain/task_status_labels.dart';
export 'domain/ymd.dart';
