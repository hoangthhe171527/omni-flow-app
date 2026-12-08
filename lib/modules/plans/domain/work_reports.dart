import '../../../core/utils/json.dart';
import '../../tasks/domain/task.dart';
import '../../tasks/domain/task_points.dart' show formatPoints;
import '../../tasks/domain/task_status_labels.dart';

/// Màn "Tiến độ" (web `/work-reports` `WorkReportsPage`, artifact viec-bao-cao
/// + viec-kpi-diem): tab "Tổng hợp việc" gộp `GET /tasks` theo năm cách như
/// web; tab "KPI điểm" đọc `GET /tasks/points/report`. Hàm thuần, kiểm được.

// ------------------------------------------------------------ Tổng hợp việc

/// Nhóm theo (web `GROUP_OPTIONS`, nhãn `common.assignee`, `nav.projects`,
/// `nav.customers`, `fields.status`, `priority.label`).
enum ReportGroupBy {
  assignee('Người phụ trách'),
  project('Dự án'),
  customer('Khách hàng'),
  status('Trạng thái'),
  priority('Ưu tiên');

  const ReportGroupBy(this.label);

  final String label;
}

/// Ưu tiên như web `priorityInfo` (`tasks.json` `priority.*`).
const reportPriorityLabels = <String, String>{
  'high': 'Cao',
  'med': 'TB',
  'low': 'Thấp',
};

/// Lọc trạng thái của web (Mọi trạng thái + bốn trạng thái chuẩn).
const reportStatusFilters = ['todo', 'doing', 'waiting', 'done'];

/// Lọc dự án: mọi dự án / ngoài dự án / một dự án.
const reportAllProjects = 'all';
const reportNoProject = 'none';

/// Khoá nhóm "không có" (chưa giao, ngoài dự án, không gắn khách).
const reportNoneKey = '__none';

/// Một dòng của bảng tổng hợp.
class ReportRow {
  ReportRow(this.key, this.label);

  final String key;
  final String label;
  int total = 0;
  int done = 0;
  int overdue = 0;
  int ratingSum = 0;
  int ratingCount = 0;

  bool get isNone => key == reportNoneKey;

  /// % hoàn thành làm tròn (web `Math.round(done * 100 / total)`).
  int get pct => total == 0 ? 0 : (done * 100 / total).round();

  /// Điểm TB (sao đánh giá) một số lẻ, null khi chưa việc nào được chấm.
  double? get avgScore => ratingCount == 0 ? null : ratingSum / ratingCount;
}

/// Tổng của cả bảng.
class ReportTotals {
  const ReportTotals({
    this.total = 0,
    this.done = 0,
    this.overdue = 0,
    this.ratingSum = 0,
    this.ratingCount = 0,
  });

  final int total;
  final int done;
  final int overdue;
  final int ratingSum;
  final int ratingCount;

  int get pct => total == 0 ? 0 : (done * 100 / total).round();

  double? get avgScore => ratingCount == 0 ? null : ratingSum / ratingCount;
}

/// Lọc như web: dự án (`all` / `none` / id) và trạng thái (`all` / mã).
List<Task> filterReportTasks(
  List<Task> tasks, {
  String project = reportAllProjects,
  String status = 'all',
}) => [
  for (final t in tasks)
    if ((project == reportAllProjects ||
            (project == reportNoProject
                ? t.projectId == null
                : t.projectId == project)) &&
        (status == 'all' || t.status == status))
      t,
];

/// Gộp việc theo [by] — chép `WorkReportsSummary.rows` của web: một việc
/// nhiều người được tính cho MỖI người; quá hạn = chưa xong mà hạn đã qua
/// ([Task.isOverdue], theo ngày VN như mọi màn việc của app); xếp theo tổng
/// việc giảm dần (ổn định theo thứ tự gặp).
List<ReportRow> summarizeTasks(
  List<Task> tasks,
  ReportGroupBy by, {
  String? Function(String userId)? personName,
}) {
  final map = <String, ReportRow>{};
  void bump(String key, String label, Task t) {
    final r = map.putIfAbsent(key, () => ReportRow(key, label));
    r.total++;
    if (t.status == 'done') r.done++;
    if (t.isOverdue) r.overdue++;
    if (t.rating > 0) {
      r.ratingSum += t.rating;
      r.ratingCount++;
    }
  }

  for (final t in tasks) {
    switch (by) {
      case ReportGroupBy.assignee:
        if (t.assigneeIds.isEmpty) {
          bump(reportNoneKey, 'Chưa giao', t);
        } else {
          for (var i = 0; i < t.assigneeIds.length; i++) {
            final id = t.assigneeIds[i];
            final fromTask = i < t.assigneeNames.length
                ? t.assigneeNames[i]
                : null;
            final name = personName?.call(id) ?? fromTask;
            bump(id, name == null || name.isEmpty ? 'Thành viên' : name, t);
          }
        }
      case ReportGroupBy.project:
        final id = t.projectId;
        bump(
          id ?? reportNoneKey,
          id == null ? 'Ngoài dự án' : (t.projectName ?? '—'),
          t,
        );
      case ReportGroupBy.customer:
        final id = t.customerId;
        bump(
          id ?? reportNoneKey,
          id == null ? 'Không gắn khách hàng' : (t.customerName ?? '—'),
          t,
        );
      case ReportGroupBy.status:
        bump(t.status, taskStatusLabels[t.status] ?? t.status, t);
      case ReportGroupBy.priority:
        bump(t.priority, reportPriorityLabels[t.priority] ?? t.priority, t);
    }
  }
  final rows = map.values.toList();
  // `List.sort` của Dart không ổn định: xếp kèm thứ tự gặp.
  final order = {for (var i = 0; i < rows.length; i++) rows[i].key: i};
  rows.sort((a, b) {
    final c = b.total.compareTo(a.total);
    return c != 0 ? c : order[a.key]!.compareTo(order[b.key]!);
  });
  return rows;
}

ReportTotals reportTotals(List<ReportRow> rows) {
  var total = 0, done = 0, overdue = 0, sum = 0, count = 0;
  for (final r in rows) {
    total += r.total;
    done += r.done;
    overdue += r.overdue;
    sum += r.ratingSum;
    count += r.ratingCount;
  }
  return ReportTotals(
    total: total,
    done: done,
    overdue: overdue,
    ratingSum: sum,
    ratingCount: count,
  );
}

/// Điểm TB kiểu Việt một số lẻ (`4,6`); null → `—`.
String formatScore(double? score) =>
    score == null ? '—' : score.toStringAsFixed(1).replaceAll('.', ',');

// ------------------------------------------------------------- KPI điểm

/// Trần chỉ tiêu tháng một người (`PUT /tasks/points/targets` `max:1000000`).
const kMaxTargetPoints = 1000000;

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// Một việc đã cộng điểm cho một người.
class PointsTask {
  const PointsTask({
    required this.taskId,
    required this.title,
    this.projectName = '',
    this.points = 0,
    this.assigneeCount = 1,
    this.share = 0,
  });

  factory PointsTask.fromJson(Map<String, dynamic> j) => PointsTask(
    taskId: j.strOr('task_id', ''),
    title: j.strOr('title', ''),
    projectName: j.strOr('project_name', ''),
    points: _num(j['points']),
    assigneeCount: j.intOr('assignee_count', 1),
    share: _num(j['share']),
  );

  final String taskId;
  final String title;
  final String projectName;
  final double points;
  final int assigneeCount;
  final double share;

  /// "(chia 2: 6 điểm)" như web `reports.points.split`; null khi một người.
  String? get splitLabel => assigneeCount > 1
      ? '(chia $assigneeCount: ${formatPoints(points)} điểm)'
      : null;
}

/// Một dòng người của bảng điểm tháng. Mọi số là của server.
class PointsPerson {
  const PointsPerson({
    required this.userId,
    this.name,
    this.points = 0,
    this.targetPoints,
    this.tasksCount = 0,
    this.tasks = const [],
  });

  factory PointsPerson.fromJson(Map<String, dynamic> j) => PointsPerson(
    userId: j.strOr('user_id', ''),
    name: j.str('name'),
    points: _num(j['points']),
    targetPoints: j['target_points'] is num
        ? (j['target_points'] as num).toInt()
        : null,
    tasksCount: j.intOr('tasks_count'),
    tasks: [for (final t in j.mapList('tasks')) PointsTask.fromJson(t)],
  );

  final String userId;
  final String? name;
  final double points;

  /// null = chưa giao chỉ tiêu; 0 = giao rõ 0 (coi như đã đạt).
  final int? targetPoints;
  final int tasksCount;
  final List<PointsTask> tasks;
}

class PointsReport {
  const PointsReport({
    required this.month,
    this.scopeAll = true,
    this.people = const [],
    this.totalPoints = 0,
    this.totalTarget,
  });

  factory PointsReport.fromJson(Map<String, dynamic> j) {
    final totals = j.child('totals');
    return PointsReport(
      month: j.strOr('month', ''),
      scopeAll: j.str('scope') != 'self',
      people: [for (final p in j.mapList('people')) PointsPerson.fromJson(p)],
      totalPoints: _num(totals['points']),
      totalTarget: totals['target_points'] is num
          ? (totals['target_points'] as num).toDouble()
          : null,
    );
  }

  final String month;

  /// `scope: all` — người xem có `tasks.projects.manage.all`, thấy cả đội.
  final bool scopeAll;
  final List<PointsPerson> people;
  final double totalPoints;

  /// Tổng chỉ tiêu của NGƯỜI CÓ chỉ tiêu (kiem-dinh C7: 40 + 40 = 80); null
  /// khi chưa ai có chỉ tiêu.
  final double? totalTarget;
}

/// % chỉ tiêu (web `points-row.tsx`): chưa giao → null; giao 0 → 100.
int? pointsPct(double points, num? target) {
  if (target == null) return null;
  if (target == 0) return 100;
  return (points / target * 100).round();
}

/// Chữ trạng thái của một dòng (web `reports.points.*`).
String pointsStatus(double points, int? target) {
  if (target == null) return 'Chưa giao chỉ tiêu';
  if (points >= target) return 'Đã đạt chỉ tiêu';
  final left = ((target - points) * 10).round() / 10;
  return 'Còn ${formatPoints(left)} điểm';
}

/// Tháng theo giờ VN `YYYY-MM` của [day].
String ymOf(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}';

/// Dời `YYYY-MM` đi [delta] tháng.
String shiftYm(String ym, int delta) {
  final y = int.tryParse(ym.length >= 4 ? ym.substring(0, 4) : '') ?? 2000;
  final m = int.tryParse(ym.length >= 7 ? ym.substring(5, 7) : '') ?? 1;
  final total = y * 12 + (m - 1) + delta;
  return ymOf(DateTime(total ~/ 12, total % 12 + 1));
}

/// `2026-11` → `11/2026`.
String ymLabel(String ym) => ym.length < 7
    ? ym
    : '${int.tryParse(ym.substring(5, 7)) ?? ym.substring(5, 7)}/'
          '${ym.substring(0, 4)}';

// ------------------------------------------------------------ Mốc thưởng

/// Một dòng của bảng mốc đang sửa (chuỗi rỗng = ô trống, không phải 0).
class BonusTierDraft {
  const BonusTierDraft({this.count, this.bonus});

  final int? count;

  /// Đồng đủ số.
  final int? bonus;

  BonusTierDraft copyWith({int? count, int? bonus}) =>
      BonusTierDraft(count: count ?? this.count, bonus: bonus ?? this.bonus);
}

/// Bảng mốc từ `tenant.settings` (web `bonus-tiers-section.tsx`): có
/// `workshop.bonus_tiers_vnd` (đồng, kể cả rỗng) thì đọc nó; không thì bảng
/// cũ `bonus_tiers` (triệu) × 1.000.000. Bỏ mốc ≤ 0, xếp tăng theo số việc.
List<BonusTierDraft> bonusTiersFromSettings(Map<String, dynamic> settings) {
  final workshop = settings.child('workshop');
  final vnd = workshop['bonus_tiers_vnd'];
  final raw = vnd is Map ? vnd : workshop['bonus_tiers'];
  final scale = vnd is Map ? 1 : 1000000;
  if (raw is! Map) return const [];
  final rows = <BonusTierDraft>[
    for (final e in raw.entries)
      if ((int.tryParse('${e.key}') ?? 0) > 0)
        BonusTierDraft(
          count: int.parse('${e.key}'),
          bonus: e.value is num ? ((e.value as num) * scale).round() : null,
        ),
  ]..sort((a, b) => a.count!.compareTo(b.count!));
  return rows;
}

/// Thân `bonus_tiers_vnd` (web `handleSave`): bỏ dòng không dùng được (số
/// việc ≤ 0 hoặc trống, tiền trống / âm) thay vì đoán ý; mốc trùng giữ tiền
/// cao hơn như API `BonusTiers::parse`.
Map<String, int> bonusTiersBody(List<BonusTierDraft> rows) {
  final out = <String, int>{};
  for (final r in rows) {
    final count = r.count, bonus = r.bonus;
    if (count == null || count <= 0) continue;
    if (bonus == null || bonus < 0) continue;
    final k = '$count';
    final prev = out[k];
    out[k] = prev == null || bonus > prev ? bonus : prev;
  }
  final keys = out.keys.toList()
    ..sort((a, b) => int.parse(a).compareTo(int.parse(b)));
  return {for (final k in keys) k: out[k]!};
}
