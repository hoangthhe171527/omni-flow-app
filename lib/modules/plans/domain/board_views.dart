import '../../../core/utils/formatters.dart';
import '../../tasks/tasks_domain.dart';
import 'plan.dart';

/// Ba phân đoạn của bảng trên điện thoại (D1, duyệt 07/12/2026): bảy chế độ
/// xem web gom thành Bảng · Lịch · Tổng quan.
enum BoardView {
  board('Bảng'),
  calendar('Lịch'),
  overview('Tổng quan');

  const BoardView(this.label);
  final String label;
}

/// "Xếp thẻ theo" của phân đoạn Bảng (⋯ bảng): Kanban · Theo người · Bảng
/// biểu — nhãn như web (`board.viewKanban|viewUser|viewTable`).
enum BoardLayout {
  kanban('Kanban'),
  people('Theo người'),
  table('Bảng biểu');

  const BoardLayout(this.label);
  final String label;
}

/// Hai kiểu của phân đoạn Lịch: Lịch tháng · Dòng thời gian (Gantt).
enum BoardCalendarMode {
  month('Lịch tháng'),
  timeline('Dòng thời gian');

  const BoardCalendarMode(this.label);
  final String label;
}

/// Lý do không chuyển [task] vào nhóm [to] được vì Cổng chất lượng — câu theo
/// artifact viec-chuyen (API `QualityGate`: nhóm có `requires_checklist` và
/// việc còn việc con chưa xong). null = qua được (server vẫn kiểm lại, 422).
String? qualityGateReason(PlanSection to, Task task) {
  if (!to.requiresChecklist || task.subtasks.isEmpty) return null;
  final open = task.subtasks.where((s) => !s.done).length;
  return open == 0 ? null : 'Chưa qua được QC: còn $open công đoạn';
}

/// Quá hạn như web Tổng quan: chưa xong và hạn đã qua (theo ngày giờ VN).
bool isBoardOverdue(Task t, DateTime today) {
  final due = t.dueDate;
  return !t.isDone && due != null && VnTime.day(due).isBefore(today);
}

/// Số liệu phân đoạn Tổng quan (web `DashboardView`), tính tại máy trên tập
/// việc ĐÃ lọc.
class BoardOverview {
  const BoardOverview({
    required this.total,
    required this.done,
    required this.overdue,
    required this.byStatus,
    required this.bySection,
    required this.byMember,
  });

  factory BoardOverview.of(
    List<Task> tasks,
    List<PlanSection> sections, {
    DateTime? clock,
  }) {
    final today = VnTime.today(clock);
    var done = 0, overdue = 0;
    final byStatus = {for (final s in boardStatusOrder) s: 0};
    final secTotals = {
      for (final s in sections)
        if (!s.isDelivered) s.id: (total: 0, done: 0),
    };
    final members = <String, ({String name, int total, int done})>{};
    for (final t in tasks) {
      final isDone = t.isDone;
      if (isDone) done++;
      if (isBoardOverdue(t, today)) overdue++;
      byStatus[t.status] = (byStatus[t.status] ?? 0) + 1;
      final sid = t.sectionId;
      final b = sid == null ? null : secTotals[sid];
      if (sid != null && b != null) {
        secTotals[sid] = (total: b.total + 1, done: b.done + (isDone ? 1 : 0));
      }
      for (var i = 0; i < t.assigneeIds.length; i++) {
        final id = t.assigneeIds[i];
        final name = i < t.assigneeNames.length ? t.assigneeNames[i] : id;
        final m = members[id] ?? (name: name, total: 0, done: 0);
        members[id] = (
          name: m.name,
          total: m.total + 1,
          done: m.done + (isDone ? 1 : 0),
        );
      }
    }
    final memberRows = [
      for (final e in members.entries)
        (
          id: e.key,
          name: e.value.name,
          total: e.value.total,
          done: e.value.done,
        ),
    ]..sort((a, b) => (b.total - b.done).compareTo(a.total - a.done));
    return BoardOverview(
      total: tasks.length,
      done: done,
      overdue: overdue,
      byStatus: byStatus,
      bySection: [
        for (final s in sections)
          if (secTotals[s.id] case final b? when b.total > 0)
            (name: s.name, total: b.total, done: b.done),
      ],
      byMember: memberRows,
    );
  }

  final int total;
  final int done;
  final int overdue;
  final Map<String, int> byStatus;
  final List<({String name, int total, int done})> bySection;
  final List<({String id, String name, int total, int done})> byMember;

  int get open => total - done;

  /// Phần trăm làm tròn như web (`Math.round(done * 100 / total)`).
  int get percent => total == 0 ? 0 : (done * 100 / total).round();
}

/// Thứ tự trạng thái trong "Phân bổ trạng thái".
const boardStatusOrder = ['todo', 'doing', 'waiting', 'done'];

/// Một người trên dải "Theo người" (web `UserView`): id, tên, số việc.
typedef BoardPersonCount = ({String id, String name, int count});

/// Người có việc trên bảng, nhiều việc trước; cuối là "Chưa giao" (id rỗng)
/// nếu có việc chưa giao ai.
List<BoardPersonCount> boardPeople(List<Task> tasks) {
  final counts = <String, ({String name, int count})>{};
  var unassigned = 0;
  for (final t in tasks) {
    if (t.assigneeIds.isEmpty) {
      unassigned++;
      continue;
    }
    for (var i = 0; i < t.assigneeIds.length; i++) {
      final id = t.assigneeIds[i];
      final name = i < t.assigneeNames.length ? t.assigneeNames[i] : id;
      final c = counts[id];
      counts[id] = (name: c?.name ?? name, count: (c?.count ?? 0) + 1);
    }
  }
  final rows = [
    for (final e in counts.entries)
      (id: e.key, name: e.value.name, count: e.value.count),
  ]..sort((a, b) => b.count.compareTo(a.count));
  return [
    ...rows,
    if (unassigned > 0) (id: '', name: 'Chưa giao', count: unassigned),
  ];
}

/// Việc của một người trên dải (id rỗng = chưa giao ai).
List<Task> boardTasksOf(List<Task> tasks, String personId) => [
  for (final t in tasks)
    if (personId.isEmpty
        ? t.assigneeIds.isEmpty
        : t.assigneeIds.contains(personId))
      t,
];

/// Ngày của việc trên Lịch tháng (web `calendar-view`: hạn, không có thì
/// ngày bắt đầu), theo giờ VN.
DateTime? boardCalendarDay(Task t) {
  final v = t.dueDate ?? t.startDate;
  return v == null ? null : VnTime.day(v);
}

/// Thứ tự sắp xếp của Bảng biểu (artifact viec-bang-bieu).
enum BoardSort {
  board('Thứ tự bảng'),
  due('Hạn'),
  priority('Ưu tiên'),
  progress('Tiến độ');

  const BoardSort(this.label);
  final String label;
}

/// Sắp [tasks] theo [sort]: Hạn gần trước (không hạn cuối), Ưu tiên cao trước,
/// Tiến độ thấp trước. Ổn định: cùng giá trị giữ thứ tự bảng.
List<Task> boardSorted(List<Task> tasks, BoardSort sort) {
  if (sort == BoardSort.board) return tasks;
  int key(Task t) => switch (sort) {
    BoardSort.due =>
      t.dueDate == null
          ? 1 << 40
          : VnTime.day(t.dueDate!).millisecondsSinceEpoch ~/ 86400000,
    BoardSort.priority => switch (t.priority) {
      'high' => 0,
      'med' => 1,
      _ => 2,
    },
    BoardSort.progress => (t.progress * 1000).round(),
    BoardSort.board => 0,
  };
  final indexed = [for (var i = 0; i < tasks.length; i++) (i, tasks[i])];
  indexed.sort((a, b) {
    final c = key(a.$2).compareTo(key(b.$2));
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// Tên ngắn của việc trên thanh Dòng thời gian: tên cây (không serial) nếu
/// việc gắn cây, không thì tiêu đề.
String boardShortTitle(Task t) {
  final u = t.unit;
  if (u != null && u.name.isNotEmpty) return u.name;
  return t.title;
}

/// Tên đầy đủ: "KAWAI KU-2 · 1873320" cho việc có cây.
String boardTitle(Task t) {
  final u = t.unit;
  if (u == null || u.name.isEmpty) return t.title;
  return [u.name, ?u.serial].join(' · ');
}

/// Cửa sổ của Dòng thời gian: [start] (thứ Hai) và số ngày.
enum BoardZoom {
  week('Tuần', 7),
  month('Tháng', 28),
  quarter('Quý', 91);

  const BoardZoom(this.label, this.days);
  final String label;
  final int days;
}

/// Thứ Hai của tuần chứa [day] (ngày giờ VN).
DateTime boardMonday(DateTime day) =>
    DateTime.utc(day.year, day.month, day.day - (day.weekday - 1));

/// Cửa sổ mặc định: tuần trước + hôm nay (Tháng), tuần này (Tuần), hai tuần
/// trước (Quý) — như artifact viec-gantt (30/11 → 21/12 khi hôm nay 08/12).
DateTime boardWindowStart(BoardZoom zoom, DateTime today) {
  final monday = boardMonday(today);
  return switch (zoom) {
    BoardZoom.week => monday,
    BoardZoom.month => monday.subtract(const Duration(days: 7)),
    BoardZoom.quarter => monday.subtract(const Duration(days: 14)),
  };
}

/// Thanh của một việc trong cửa sổ: lề trái và độ rộng theo phần của cửa sổ
/// (0..1). null = việc chưa đặt lịch hoặc nằm ngoài cửa sổ.
///
/// Như web `project-timeline`: bắt đầu = ngày bắt đầu (không có thì hạn), kết
/// thúc = hạn (không có thì ngày bắt đầu); thanh phủ trọn ngày cuối.
({double left, double width})? boardBar(
  Task t,
  DateTime windowStart,
  int windowDays,
) {
  final s = t.startDate ?? t.dueDate;
  final e = t.dueDate ?? t.startDate;
  if (s == null || e == null) return null;
  final start = VnTime.day(s);
  var end = VnTime.day(e);
  if (end.isBefore(start)) end = start;
  final from = start.difference(windowStart).inDays;
  final to = end.difference(windowStart).inDays + 1;
  if (to <= 0 || from >= windowDays) return null;
  final a = from.clamp(0, windowDays) / windowDays;
  final b = to.clamp(0, windowDays) / windowDays;
  return (left: a, width: b - a);
}

/// Việc chưa đặt lịch (không bắt đầu, không hạn).
bool boardUnscheduled(Task t) => t.startDate == null && t.dueDate == null;
