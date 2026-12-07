import '../../../core/search/omni_fold.dart';
import '../../../core/utils/formatters.dart';
import '../../tasks/domain/task.dart';

/// Mốc "Đến hạn" của Bộ lọc bảng (web `task-filters.ts` `DATE_PRESETS`), theo
/// thứ tự của artifact viec-loc.
enum BoardDuePreset {
  all('Mọi thời điểm'),
  overdue('Quá hạn'),
  today('Hôm nay'),
  tomorrow('Ngày mai'),
  week('7 ngày tới'),
  month('Tháng này'),
  unscheduled('Chưa đặt lịch');

  const BoardDuePreset(this.label);
  final String label;
}

/// Phạm vi lưu trữ — lọc ở SERVER (`GET /tasks?archived=`), các mặt còn lại
/// lọc tại máy như web (`applyTaskFilters`).
enum BoardArchive {
  active('Đang mở'),
  archived('Đã lưu trữ'),
  all('Tất cả');

  const BoardArchive(this.label);
  final String label;
}

/// Trạng thái công việc mặc định của API (`status`), nhãn như web
/// (`tasks.json` `status.*`).
const boardStatusLabels = <String, String>{
  'todo': 'Cần làm',
  'doing': 'Đang làm',
  'waiting': 'Chờ phản hồi',
  'done': 'Hoàn thành',
};

/// Mức ưu tiên (`low|med|high`), nhãn đầy đủ như web (`priority.medFull`).
const boardPriorityLabels = <String, String>{
  'high': 'Cao',
  'med': 'Trung bình',
  'low': 'Thấp',
};

String boardStatusLabel(String status) =>
    boardStatusLabels[status] ?? boardStatusLabels['todo']!;

String boardPriorityLabel(String priority) =>
    boardPriorityLabels[priority] ?? boardPriorityLabels['med']!;

/// Bộ lọc của bảng kế hoạch (artifact viec-loc; web `TaskFilter` + lọc Khách
/// `matchesUnitCustomer`). Giá trị bất biến: đổi một mặt là một bộ lọc mới.
///
/// Khác web ở chỗ người / ưu tiên / trạng thái chọn được NHIỀU giá trị (artifact
/// "Tuấn, Hằng Ni", "Cần làm, Đang làm"): một việc khớp khi trúng bất kỳ giá
/// trị nào đã chọn trong mặt đó. Rỗng = không lọc mặt đó.
class BoardFilter {
  const BoardFilter({
    this.query = '',
    this.due = BoardDuePreset.all,
    this.assignees = const {},
    this.priorities = const {},
    this.statuses = const {},
    this.labels = const {},
    this.customerId,
    this.archive = BoardArchive.active,
  });

  /// Từ khoá: khớp tên hoặc mô tả (web), không dấu không hoa thường.
  final String query;
  final BoardDuePreset due;

  /// Id người phụ trách; [unassignedKey] = việc chưa giao ai.
  final Set<String> assignees;
  final Set<String> priorities;
  final Set<String> statuses;

  /// Mã nhãn màu (`labels[]` của việc).
  final Set<String> labels;

  /// Khách đang giữ cây (`unit.customer_id`, chỉ bảng có cây).
  final String? customerId;
  final BoardArchive archive;

  static const unassignedKey = '';

  static const empty = BoardFilter();

  /// Số mặt đang lọc (huy hiệu trên nút Bộ lọc) — như `activeFilterCount`.
  int get activeCount => [
    query.trim().isNotEmpty,
    due != BoardDuePreset.all,
    assignees.isNotEmpty,
    priorities.isNotEmpty,
    statuses.isNotEmpty,
    labels.isNotEmpty,
    customerId != null,
    archive != BoardArchive.active,
  ].where((on) => on).length;

  bool get isEmpty => activeCount == 0;

  BoardFilter copyWith({
    String? query,
    BoardDuePreset? due,
    Set<String>? assignees,
    Set<String>? priorities,
    Set<String>? statuses,
    Set<String>? labels,
    String? customerId,
    bool clearCustomer = false,
    BoardArchive? archive,
  }) => BoardFilter(
    query: query ?? this.query,
    due: due ?? this.due,
    assignees: assignees ?? this.assignees,
    priorities: priorities ?? this.priorities,
    statuses: statuses ?? this.statuses,
    labels: labels ?? this.labels,
    customerId: clearCustomer ? null : customerId ?? this.customerId,
    archive: archive ?? this.archive,
  );

  /// Việc khớp mọi mặt (trừ lưu trữ — server đã lọc). Giữ thứ tự bảng.
  List<Task> apply(List<Task> tasks, {DateTime? clock}) {
    final q = query.trim();
    final today = VnTime.today(clock);
    return [
      for (final t in tasks)
        if ((q.isEmpty || omniMatchesAny([t.title, t.description], q)) &&
            _matchesAssignee(t) &&
            (priorities.isEmpty || priorities.contains(t.priority)) &&
            (statuses.isEmpty || statuses.contains(t.status)) &&
            (labels.isEmpty || t.labels.any(labels.contains)) &&
            (customerId == null || t.unit?.customerId == customerId) &&
            matchesDuePreset(t, due, today))
          t,
    ];
  }

  bool _matchesAssignee(Task t) =>
      assignees.isEmpty ||
      (t.assigneeIds.isEmpty
          ? assignees.contains(unassignedKey)
          : t.assigneeIds.any(assignees.contains));
}

/// Mốc hạn của một việc — `matchesPreset` của web, tính theo NGÀY giờ VN.
bool matchesDuePreset(Task t, BoardDuePreset preset, DateTime today) {
  if (preset == BoardDuePreset.all) return true;
  final rawDue = t.dueDate;
  if (preset == BoardDuePreset.unscheduled) {
    return rawDue == null && t.startDate == null;
  }
  if (rawDue == null) return false;
  final due = VnTime.day(rawDue);
  final days = due.difference(today).inDays;
  return switch (preset) {
    BoardDuePreset.overdue => !t.isDone && days < 0,
    BoardDuePreset.today => days == 0,
    BoardDuePreset.tomorrow => days == 1,
    BoardDuePreset.week => days >= 0 && days <= 7,
    BoardDuePreset.month => due.year == today.year && due.month == today.month,
    BoardDuePreset.all || BoardDuePreset.unscheduled => true,
  };
}

/// Khách có cây trên bảng (lựa chọn của mặt "Khách"), theo tên.
List<({String id, String name})> boardCustomers(List<Task> tasks) {
  final byId = <String, String>{};
  for (final t in tasks) {
    final u = t.unit;
    final id = u?.customerId;
    if (u == null || id == null || id.isEmpty) continue;
    byId.putIfAbsent(id, () => u.customerName ?? 'Khách');
  }
  final out = [for (final e in byId.entries) (id: e.key, name: e.value)];
  out.sort((a, b) => a.name.compareTo(b.name));
  return out;
}
