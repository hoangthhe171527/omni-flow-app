import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/net/idempotency.dart';
import '../../../core/utils/json.dart';
import '../domain/custom_field.dart';
import '../domain/task.dart';
import '../domain/task_label.dart';
import '../domain/task_project.dart';
import '../domain/task_copy_request.dart';
import '../domain/task_reminder.dart';
import '../domain/task_unit_option.dart';
import '../domain/ymd.dart';

part 'tasks_api_subtasks.dart';
part 'tasks_api_edits.dart';
part 'tasks_api_lists.dart';

/// Which slice of a person's work to show.
///
/// These are the four questions a worker actually has, in the order they have
/// them — not a generic filter builder. Cộng một câu thứ năm mà chỉ QUẢN ĐỐC
/// hỏi, xem [open].
///
/// Tên các case khớp với `enum TaskBucket` bên API
/// (`modules/Tasks/Domain/Enums/TaskBucket.php`). Lệch một chữ thì server
/// không hiểu và im lặng rơi về "tất cả" — im lặng, vì một bộ lọc không đọc
/// được thì bị bỏ qua chứ không báo lỗi.
enum TaskBucket {
  today('Hôm nay'),
  overdue('Quá hạn'),
  upcoming('Sắp tới'),

  /// Chưa xong, bất kể có đặt hạn hay không.
  ///
  /// Bốn nhóm kia đều xoay quanh HẠN, vì đó là cách một người thợ nhìn hàng
  /// đợi của chính mình. Quản đốc hỏi khác — "người này đang gánh bao nhiêu
  /// cây" — và câu đó không lọc theo hạn: phần lớn công đoạn ở xưởng không
  /// đặt hạn riêng, chúng chạy theo bảng tháng (§B0).
  open('Chưa xong'),
  all('Tất cả');

  const TaskBucket(this.label);

  final String label;

  /// Bốn nhóm hiện trên màn "Việc của tôi".
  ///
  /// KHÔNG phải [values]: [open] là câu hỏi của quản đốc về NGƯỜI KHÁC, và
  /// thêm nó vào hàng nút của người thợ là thêm một nút gần trùng "Tất cả"
  /// vào đúng màn hình cần ít lựa chọn nhất.
  static const forMyWork = [today, overdue, upcoming, all];
}

/// Phạm vi lưu trữ khi liệt kê việc của một kế hoạch.
///
/// Tên case là đúng chữ `MongoTaskRepository::paginate` nhận cho `archived`:
/// `active` (mặc định của server), `archived`, `all`.
enum TaskArchiveScope { active, archived, all }

/// Một kế hoạch, như sheet "Chuyển việc" cần: id, tên, các nhóm việc.
///
/// [ownerId] / [memberRoles] đọc từ hàng thô của `GET /projects` (cùng luật
/// với [TaskProject.fromJson]), để sheet sao chép bỏ kế hoạch mình chỉ xem
/// ([isPlanViewer]) — server trả 403 cho mọi lượt chép vào đó.
typedef MovablePlan = ({
  String id,
  String name,
  String? teamId,
  String? teamName,
  String? ownerId,
  Map<String, String> memberRoles,
  List<TaskSection> sections,
});

/// [userId] mang vai `viewer` ghi rõ ở [plan] (`assertCanEditTasks`): chủ
/// thắng vai; người ngoài danh sách không bị chặn.
bool isPlanViewer(MovablePlan plan, String? userId) => TaskProject(
  ownerId: plan.ownerId,
  memberRoles: plan.memberRoles,
).isViewer(userId);

const _base = '/tasks';

class TasksApi extends _TasksApiBase
    with _TaskSubtaskCalls, _TaskEditCalls, _TaskListCalls {
  TasksApi(super.client);

  /// Nhóm `system_options` chứa bộ nhãn việc của công ty.
  static const labelGroup = 'TASK_LABEL';

  /// Tasks assigned to the caller, narrowed by [bucket].
  ///
  /// `assignee=me` is resolved server-side; sending a user id from the client
  /// would let a caller ask for somebody else's list.
  Future<Paged<Task>> mine({
    required TaskBucket bucket,
    int page = 1,
    int perPage = AppConfig.defaultPerPage,
  }) async {
    final response = await _client.get(
      _base,
      query: {
        'assignee': 'me',
        'bucket': bucket.name,
        'page': page,
        'per_page': perPage,
      },
    );

    return Paged(
      items: response.list.map(Task.fromJson).toList(),
      pagination: response.pagination ?? const ApiPagination.empty(),
    );
  }

  /// Việc của MỘT người, cho quản đốc xem tải.
  ///
  /// Khác [mine] ở chỗ id đi từ client lên — và đó là lý do màn gọi hàm này
  /// nằm sau `tasks.projects.manage.all`. [mine] cố ý không nhận id: nếu nhận
  /// thì ai cũng đọc được hàng đợi của người khác chỉ bằng cách đổi tham số,
  /// và §7 nói rõ xưởng không công khai số liệu từng cá nhân.
  Future<Paged<Task>> byAssignee(
    String userId, {
    TaskBucket bucket = TaskBucket.open,
    int page = 1,
    int perPage = AppConfig.defaultPerPage,
  }) async {
    final response = await _client.get(
      _base,
      query: {
        'assignee_id': userId,
        'bucket': bucket.name,
        'page': page,
        'per_page': perPage,
      },
    );

    return Paged(
      items: response.list.map(Task.fromJson).toList(),
      pagination: response.pagination ?? const ApiPagination.empty(),
    );
  }

  /// Số việc quá hạn của một người, đếm ở SERVER.
  ///
  /// Không đếm trên danh sách đã tải: danh sách có phân trang, nên một con số
  /// đếm từ trang một là con số của trang một — và nó trông y hệt một con số
  /// của tất cả.
  Future<int> overdueCount(String userId) async {
    final response = await _client.get(
      '$_base/stats',
      query: {'assignee_id': userId},
    );

    return (response.object['overdue'] as num?)?.toInt() ?? 0;
  }

  /// Tìm một cây đàn theo tên hoặc số máy.
  ///
  /// Server so khớp trên `title`, `customer_name`, `name` và `code`, nên
  /// "471302" tìm ra "SCHWESTER No.53 — SN 471302". Không lọc theo người:
  /// người đi tìm một cây đàn thường KHÔNG phải người đang giữ nó — đó chính
  /// là lý do họ phải tìm.
  Future<Paged<Task>> search(
    String query, {
    int page = 1,
    int perPage = AppConfig.defaultPerPage,
  }) async {
    final response = await _client.get(
      _base,
      query: {
        'search': query,
        // "Tất cả": một cây đã bàn giao tháng trước vẫn phải tìm lại được —
        // đó gần như là lý do duy nhất người ta gõ một số máy vào ô tìm kiếm.
        'bucket': TaskBucket.all.name,
        'page': page,
        'per_page': perPage,
      },
    );

    return Paged(
      items: response.list.map(Task.fromJson).toList(),
      pagination: response.pagination ?? const ApiPagination.empty(),
    );
  }

  Future<Task> get(String id) async {
    final response = await _client.get('$_base/${pathSegment(id)}');

    return Task.fromJson(response.object);
  }

  /// Xoá mềm một công việc cha. Việc đã xoá biến mất ở cả web và app sau khi
  /// hai client nhận tín hiệu realtime hoặc lần tải lại kế tiếp.
  Future<void> deleteTask(String taskId) async {
    await _client.delete('$_base/${pathSegment(taskId)}');
  }

  /// Xoá một tệp đã đính. Server trả việc sau khi xoá.
  Future<Task> deleteAttachment(String taskId, String attachmentId) async {
    final response = await _client.delete(
      '$_base/${pathSegment(taskId)}/attachments/${pathSegment(attachmentId)}',
    );

    return Task.fromJson(response.object);
  }

  /// Xoá một bình luận (tác giả hoặc quản lý kế hoạch; người khác → 403).
  Future<Task> deleteComment(String taskId, String commentId) async {
    final response = await _client.delete(
      '$_base/${pathSegment(taskId)}/comments/${pathSegment(commentId)}',
    );

    return Task.fromJson(response.object);
  }
}

/// Phần chung của các nhóm lệnh [TasksApi] (mỗi nhóm là một mixin ở file part
/// `tasks_api_*.dart`, mixin để fake trong test vẫn `implements` được):
/// client và lệnh ghi một trường / bật-tắt.
abstract class _TasksApiBase {
  _TasksApiBase(this._client);

  final ApiClient _client;

  /// Ghi MỘT trường của công việc.
  ///
  /// API chỉ có PUT /tasks/{id} và nó ghi đúng những trường được gửi, nên gửi
  /// một trường là sửa một trường — không cần đọc rồi ghi lại cả bản ghi, và
  /// hai người sửa hai trường khác nhau không đè lên nhau.
  Future<Task> _patch(String taskId, Map<String, dynamic> body) async {
    final response = await _client.put(
      '$_base/${pathSegment(taskId)}',
      body: body,
    );

    return Task.fromJson(response.object);
  }

  Future<Task> _toggle(String path, bool on) async {
    final response = on ? await _client.post(path) : await _client.delete(path);

    return Task.fromJson(response.object);
  }
}

/// Lỗi "việc đã khoá": 423 `code: task_locked` (`TaskController::
/// lockedResponse`). Câu cho người đọc nằm sẵn trong `message` của lỗi.
bool isTaskLockedError(Object error) =>
    error is RequestRejectedException &&
    (error.reason == 'task_locked' || error.code == '423');

final tasksApiProvider = Provider<TasksApi>((ref) {
  return TasksApi(ref.watch(apiClientProvider));
});
