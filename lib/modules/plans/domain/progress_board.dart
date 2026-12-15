import 'plan.dart';

/// Bảng theo tiến độ (15/12/2026) — cùng luật `ProgressBoard.php` (API) và web
/// `progress-board.ts`: nhóm nhận việc theo số / % việc con đã xong, "xong
/// hết" thắng mọi khoảng, nhóm đứng trước thắng khi chồng nhau. App dùng để
/// xếp cây vào trang và viết dòng "1–7 việc xong"; sửa cấu hình ở web. Không
/// viết cứng tên nhóm nào.

/// Cách việc vào giai đoạn, như ô "Việc vào khi" của Cài đặt bảng (web).
enum StageRule { count, percent, all, approval, manual }

/// Trần khoảng theo đơn vị (khớp `UpdateProjectRequest`: số việc ≤ 999,
/// % ≤ 100).
int rangeCap(SectionProgressBy by) => by == SectionProgressBy.count ? 999 : 100;

(int, int)? _range(PlanSection s, SectionProgressBy by) {
  final lo = s.progressMin, hi = s.progressMax;
  if (lo == null || hi == null) return null;
  final cap = rangeCap(by);
  final min = lo.clamp(0, cap), max = hi.clamp(0, cap);
  return min <= max ? (min, max) : null;
}

/// Luật tự nhận việc; null = nhóm duyệt / chỉ chuyển tay / khoảng hỏng.
SectionProgressBy? autoRuleOf(PlanSection s) {
  if (s.approval) return null;
  if (s.progressBy == SectionProgressBy.all) return SectionProgressBy.all;
  final by = s.progressBy == SectionProgressBy.count
      ? SectionProgressBy.count
      : SectionProgressBy.percent;
  return _range(s, by) != null ? by : null;
}

/// Luật của giai đoạn (dòng phụ dưới tên).
StageRule stageRuleOf(PlanSection s) {
  if (s.approval) return StageRule.approval;
  return switch (s.progressBy) {
    SectionProgressBy.all => StageRule.all,
    SectionProgressBy.count => StageRule.count,
    SectionProgressBy.percent => StageRule.percent,
    null when s.progressMin != null || s.progressMax != null =>
      StageRule.percent,
    null => StageRule.manual,
  };
}

int percentOf(int done, int total) =>
    total <= 0 ? 0 : (done.clamp(0, total) * 100) ~/ total;

bool _hasAll(List<PlanSection> sections) =>
    sections.any((s) => autoRuleOf(s) == SectionProgressBy.all);

bool matchesStage(PlanSection s, int done, int total, {required bool withAll}) {
  final full = total > 0 && done >= total;
  final rule = autoRuleOf(s);
  if (rule == SectionProgressBy.all) return full;
  if (rule == null || (withAll && full)) return false;
  final (min, max) = _range(s, rule)!;
  final v = rule == SectionProgressBy.count ? done : percentOf(done, total);
  return v >= min && v <= max;
}

/// Vị trí nhóm nhận việc [done]/[total]; -1 = không nhóm nào nhận.
int stageIndexFor(List<PlanSection> sections, int done, int total) {
  final withAll = _hasAll(sections);
  return sections.indexWhere(
    (s) => matchesStage(s, done, total, withAll: withAll),
  );
}

/// Nhóm duyệt đầu tiên (đích của "Xác nhận").
PlanSection? approvalSectionOf(List<PlanSection> sections) {
  for (final s in sections) {
    if (s.approval) return s;
  }
  return null;
}

/// Dòng ngắn dưới tên giai đoạn: cách việc vào.
String stageRuleLine(PlanSection s, BoardMode? mode) {
  final rule = stageRuleOf(s);
  if (rule == StageRule.approval) {
    final d = s.visibleDays;
    return d != null && d > 0 ? '$d ngày gần nhất' : 'Đã duyệt';
  }
  if (mode != BoardMode.progress || rule == StageRule.manual) {
    return 'Chuyển tay';
  }
  if (rule == StageRule.all) return 'Xong hết việc con';
  final min = s.progressMin ?? 0, max = s.progressMax ?? 0;
  final unit = rule == StageRule.count ? ' việc xong' : '% việc con';
  return min == max ? '$min$unit' : '$min–$max$unit';
}
