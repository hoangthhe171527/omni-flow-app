/// Mặt tiền công khai của module tasks.
///
/// Bảng dự án (module plans) hiển thị công việc và mở màn tạo việc — nó lấy
/// hai thứ đó ở đây, không với vào `presentation/` của tasks. Kiểu dữ liệu và
/// provider mà plans mượn cũng đi qua đây (`show` liệt kê đúng tên), để đổi
/// cấu trúc `domain/`, `application/` của tasks không làm vỡ plans. Tên route
/// thì lấy ở `routes.dart` (file lá, không import gì).
library;

// Kiểu dữ liệu và provider của tasks mà bảng dự án dùng.
export 'application/tasks_providers.dart'
    show
        Workload,
        allArchivedTasksProvider,
        archivedTasksProvider,
        kMaxArchivedTasks,
        taskAccessProvider,
        taskLabelsProvider,
        taskUnitSearchProvider,
        unitWorkRevisionProvider;
export 'domain/custom_field.dart' show CustomFieldDef, CustomFieldType;
export 'domain/progress_level.dart' show ProgressLevel, progressLevelOf;
// Mô hình việc trọn vẹn (kèm task_unit/issue/recurrence mà task.dart export).
export 'domain/task.dart';
export 'domain/task_points.dart' show formatPoints, kMaxTaskPoints;
export 'domain/task_status_labels.dart' show kReopenStatus, taskStatusLabels;
export 'domain/task_unit_option.dart' show TaskUnitOption;
export 'domain/ymd.dart' show ymd;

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
