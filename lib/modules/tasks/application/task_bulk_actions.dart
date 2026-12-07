import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../data/tasks_api.dart';
import '../domain/task.dart';
import '../domain/task_status_labels.dart';
import 'tasks_providers.dart';

/// Kết quả một lượt làm hàng loạt: số việc xong và lời lỗi đầu tiên (nếu có).
typedef BulkResult = ({int done, int failed, String? firstError});

/// Thao tác hàng loạt của Việc của tôi (artifact viec-cua-toi, web
/// `my-work-page.tsx` `runBulk`): Hoàn thành / Mở lại / Hạn hôm nay / Xoá.
///
/// Mỗi việc một lượt gọi, chạy song song và KHÔNG dừng khi một lượt hỏng
/// (`Promise.allSettled` của web); xong thì tải lại danh sách MỘT lần. Quyền
/// như API: cả bốn lệnh đi qua `assertCanManageTasks` + việc không khoá
/// (`UpdateTaskStatus.php:84-93`, `UpdateTask.php:51-62`, `DeleteTask.php:28-33`)
/// — màn chỉ bật nút khi mọi việc đã chọn đều quản lý được.
class TaskBulkActions {
  const TaskBulkActions(this._ref);

  final Ref _ref;

  TasksApi get _api => _ref.read(tasksApiProvider);

  Future<BulkResult> _run(
    Iterable<String> ids,
    Future<Object?> Function(String id) call,
  ) async {
    final results = await Future.wait([
      for (final id in ids)
        call(id)
            .then<String?>((_) => null)
            .catchError(
              (Object e) => e is AppException ? e.message : 'Đã có lỗi xảy ra.',
            ),
    ]);
    final errors = results.whereType<String>().toList();
    await _ref.read(myTasksProvider.notifier).refresh();
    _ref.read(taskRealtimeSignalProvider.notifier).bump();
    return (
      done: results.length - errors.length,
      failed: errors.length,
      firstError: errors.firstOrNull,
    );
  }

  /// Hoàn thành ([done]) hoặc Mở lại (`todo`, như web) —
  /// `PATCH /tasks/{id}/status`.
  Future<BulkResult> setDone(Iterable<String> ids, {required bool done}) =>
      _run(ids, (id) => _api.setStatus(id, done ? 'done' : kReopenStatus));

  /// Hạn hôm nay (giờ xưởng) — `PUT /tasks/{id} {due_date}`.
  Future<BulkResult> dueToday(Iterable<String> ids) {
    final today = VnTime.today();
    return _run(ids, (id) => _api.setDueDate(id, today));
  }

  /// Xoá (vào thùng rác) — `DELETE /tasks/{id}`.
  Future<BulkResult> delete(Iterable<String> ids) =>
      _run(ids, (id) => _api.deleteTask(id));
}

final taskBulkActionsProvider = Provider<TaskBulkActions>(TaskBulkActions.new);

/// Việc [task] có được làm hàng loạt không (quản lý nơi chứa + không khoá):
/// `manage.all`; việc ngoài dự án → người tạo; trong dự án → chủ / quản lý
/// ([TaskProject.canManage], `null` = chưa đọc được kế hoạch → không).
bool canBulkManage(
  Task task, {
  required String? me,
  required bool manageAll,
  required bool? projectManage,
}) {
  if (task.isLocked) return false;
  if (manageAll) return true;
  if (task.projectId == null || task.projectId!.isEmpty) {
    return me != null && task.createdBy == me;
  }
  return projectManage ?? false;
}
