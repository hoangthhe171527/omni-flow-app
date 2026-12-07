/// Mặt tiền công khai của module tasks.
///
/// Bảng dự án (module plans) hiển thị công việc và mở màn tạo việc — nó lấy
/// hai thứ đó ở đây, không với vào `presentation/` của tasks. Domain và
/// application của tasks vẫn import trực tiếp được (đó là kiểu dữ liệu và
/// provider, không phải màn hình); riêng widget và trang thì chỉ đi qua đây.
library;

// Lớp dữ liệu mà module khác được mượn (bảng dự án đọc việc, Tổng quan đếm
// việc) — chỉ những tên này, không cả file `data/`.
export 'data/tasks_api.dart' show TasksApi, TaskBucket, tasksApiProvider;
export 'presentation/create_task_page.dart';
export 'presentation/my_tasks_page.dart' show MyTasksPage;
export 'presentation/widgets/assign_task_sheet.dart' show showAssignTaskSheet;
export 'presentation/widgets/due_chip.dart';
export 'presentation/widgets/edit_sheets.dart' show showTextEditSheet;
export 'presentation/widgets/labels_sheet.dart';
export 'presentation/widgets/task_detail/task_attachments.dart'
    show AttachmentThumb;
export 'presentation/widgets/task_card.dart';
