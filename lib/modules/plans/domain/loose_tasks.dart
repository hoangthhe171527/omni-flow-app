import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../tasks/tasks_domain.dart';

/// Việc lẻ (VIEC-4, artifact viec-le · viec-le-tao; web
/// `tasks/ui/app/loose-tasks/*`, `tasks/domain/loose-tasks.ts`). Logic thuần.

/// Tab Chưa xong / Đã xong / Tất cả (web `LOOSE_TABS`).
enum LooseTab {
  open('Chưa xong'),
  overdue('Quá hạn'),
  done('Đã xong'),
  all('Tất cả');

  const LooseTab(this.label);

  final String label;
}

/// Trạng thái hiển thị (web `looseStatus`): Chưa nhận · Đang làm · Xong.
enum LooseStatus {
  todo('todo', 'Chưa nhận'),
  doing('doing', 'Đang làm'),
  done('done', 'Xong');

  const LooseStatus(this.wire, this.label);

  /// Giá trị gửi khi tạo việc (web gửi đúng ba mã này).
  final String wire;
  final String label;
}

/// Ưu tiên khi tạo việc (web `LooseTaskDialog`, nhãn `loose.dlg.priority*`).
const kLoosePriorities = <String, String>{
  'high': 'Cao',
  'med': 'Trung bình',
  'low': 'Thấp',
};

/// `done` → Xong; trống / `todo` / `overdue` → Chưa nhận; còn lại (doing,
/// waiting, mã riêng) → Đang làm.
LooseStatus looseStatusOf(String? status) {
  if (status == 'done') return LooseStatus.done;
  if (status == null || status.isEmpty || status == 'todo') {
    return LooseStatus.todo;
  }
  if (status == 'overdue') return LooseStatus.todo;
  return LooseStatus.doing;
}

/// Ngày `YYYY-MM-DD` (giờ VN) của hạn; không hạn → null.
String? looseDueDay(Task t) {
  final d = t.dueDate;
  return d == null ? null : ymd(VnTime.day(d));
}

/// Quá hạn: chưa xong và hạn trước hôm nay (cùng nghĩa ô "Quá hạn" của API).
bool isLooseOverdue(Task t, String today) {
  final d = looseDueDay(t);
  return looseStatusOf(t.status) != LooseStatus.done &&
      d != null &&
      d.compareTo(today) < 0;
}

/// Lọc theo tab + người làm + loại việc (null = mọi loại). Thứ tự như web:
/// chưa xong theo hạn gần nhất trước (không hạn xuống cuối, rồi việc mới
/// trước); đã xong theo ngày xong mới nhất trước.
List<Task> filterLooseTasks(
  List<Task> tasks,
  LooseTab tab, {
  String? assignee,
  String? kind,
  String? today,
}) {
  final rows = tasks.where((t) {
    if (t.archived) return false;
    final done = looseStatusOf(t.status) == LooseStatus.done;
    if (tab == LooseTab.open && done) return false;
    if (tab == LooseTab.overdue &&
        (today == null || !isLooseOverdue(t, today))) {
      return false;
    }
    if (tab == LooseTab.done && !done) return false;
    if (assignee != null && !t.assigneeIds.contains(assignee)) return false;
    if (kind != null && t.looseKind != kind) return false;
    return true;
  }).toList();
  int cmpDate(DateTime? a, DateTime? b) => (b?.millisecondsSinceEpoch ?? 0)
      .compareTo(a?.millisecondsSinceEpoch ?? 0);
  rows.sort((a, b) {
    final ad = looseStatusOf(a.status) == LooseStatus.done;
    final bd = looseStatusOf(b.status) == LooseStatus.done;
    if (ad != bd) return ad ? 1 : -1;
    if (ad) return cmpDate(a.completedAt, b.completedAt);
    final ax = looseDueDay(a);
    final bx = looseDueDay(b);
    if (ax != bx) {
      if (ax == null) return 1;
      if (bx == null) return -1;
      return ax.compareTo(bx);
    }
    return cmpDate(a.createdAt, b.createdAt);
  });
  return rows;
}

/// Số cạnh tab (web `counts`, đếm trên việc đã tải). [today] cho số Quá hạn
/// (không truyền → 0).
({int open, int overdue, int done, int all}) looseCounts(
  List<Task> tasks, {
  String? today,
}) {
  final live = tasks.where((t) => !t.archived).toList();
  final done = live
      .where((t) => looseStatusOf(t.status) == LooseStatus.done)
      .length;
  final overdue = today == null
      ? 0
      : live.where((t) => isLooseOverdue(t, today)).length;
  return (
    open: live.length - done,
    overdue: overdue,
    done: done,
    all: live.length,
  );
}

/// Bốn ô đầu màn (`GET /tasks/loose/summary`). Thiếu khoá → 0.
class LooseSummary {
  const LooseSummary({
    this.open = 0,
    this.overdue = 0,
    this.doneMonth = 0,
    this.costMonth,
  });

  factory LooseSummary.fromJson(Map<String, dynamic> j) => LooseSummary(
    open: j.intOr('open'),
    overdue: j.intOr('overdue'),
    doneMonth: j.intOr('done_month'),
    costMonth: j['cost_month'] == null ? null : j.intOr('cost_month'),
  );

  final int open;
  final int overdue;
  final int doneMonth;

  /// Tổng chi phí tháng; null = người xem không được thấy (chỉ quản lý, quản
  /// đốc, kế toán) → không vẽ ô này.
  final int? costMonth;
}

/// Thân `POST /tasks` của "Tạo việc" Việc lẻ (web `LooseTaskDialog.submit`):
/// tên, kế hoạch, loại, chi phí (khi có), người làm (khi có), hạn (khi có),
/// ưu tiên, trạng thái. Cây đàn và điểm KPI ghi riêng sau (`PUT /subject`,
/// `PUT /points`).
Map<String, Object?> looseCreateBody({
  required String title,
  required String projectId,
  required String kind,
  required int? cost,
  required String? assigneeId,
  required DateTime? due,
  required String priority,
  required LooseStatus status,
}) => {
  'title': title.trim(),
  if (projectId.isNotEmpty) 'project_id': projectId,
  'loose_kind': kind,
  'cost': ?cost,
  if (assigneeId != null && assigneeId.isNotEmpty) 'assignee_ids': [assigneeId],
  if (due != null) 'due_date': ymd(due),
  'priority': priority,
  'status': status.wire,
};
