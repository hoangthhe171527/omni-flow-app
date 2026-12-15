import 'dart:math' as math;

import 'plan.dart';

/// Bảng theo tiến độ (15/12/2026) — cùng luật `ProgressBoard.php` (API) và web
/// `progress-board.ts`: nhóm nhận việc theo số / % việc con đã xong, "xong
/// hết" thắng mọi khoảng, nhóm đứng trước thắng khi chồng nhau. App dùng để
/// xếp cây vào trang, viết dòng "1–7 việc xong", dải xem trước và kiểm cấu
/// hình trước khi lưu. Không viết cứng tên nhóm nào.

/// Cách việc vào giai đoạn, như ô "Việc vào khi" của Cài đặt bảng.
enum StageRule {
  count('Xong số việc con'),
  percent('Xong % việc con'),
  all('Xong hết việc con'),
  approval('Quản lý xác nhận'),
  manual('Chỉ chuyển tay');

  const StageRule(this.label);

  final String label;
}

/// Trần khoảng theo đơn vị (khớp `UpdateProjectRequest`: số việc ≤ 999,
/// % ≤ 100).
int rangeCap(SectionProgressBy by) => by == SectionProgressBy.count ? 999 : 100;

/// Cây mẫu cho dải xem trước và kiểm phủ (Đàn cơ: 10 việc con).
const previewTotal = 10;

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

/// Luật hiển thị trong Cài đặt bảng.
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

/// Một chỗ sai của cấu hình giai đoạn.
sealed class StageIssue {
  const StageIssue();

  /// Lỗi chặn Lưu (API trả 422 hoặc bảng không dùng được).
  bool get blocking;

  String get text;
}

class UnnamedStage extends StageIssue {
  const UnnamedStage();
  @override
  bool get blocking => true;
  @override
  String get text => 'Có giai đoạn chưa đặt tên.';
}

class MinOverMax extends StageIssue {
  const MinOverMax(this.name);
  final String name;
  @override
  bool get blocking => true;
  @override
  String get text => '$name: số đầu lớn hơn số cuối.';
}

class OverCap extends StageIssue {
  const OverCap(this.name, this.cap);
  final String name;
  final int cap;
  @override
  bool get blocking => true;
  @override
  String get text => '$name: tối đa $cap.';
}

class TooFewStages extends StageIssue {
  const TooFewStages();
  @override
  bool get blocking => true;
  @override
  String get text => 'Bảng cần ít nhất 2 giai đoạn.';
}

class StageGap extends StageIssue {
  const StageGap(this.spans);
  final String spans;
  @override
  bool get blocking => false;
  @override
  String get text => 'Xong $spans việc chưa có giai đoạn nhận.';
}

class StageOverlap extends StageIssue {
  const StageOverlap(this.spans);
  final String spans;
  @override
  bool get blocking => false;
  @override
  String get text =>
      'Xong $spans việc khớp nhiều giai đoạn — giai đoạn trên nhận.';
}

class ManyApproval extends StageIssue {
  const ManyApproval();
  @override
  bool get blocking => false;
  @override
  String get text =>
      'Có hơn một giai đoạn duyệt — Xác nhận đưa vào giai đoạn đầu.';
}

/// "0, 3–5" từ mảng cờ theo số việc xong.
String _spans(List<bool> flags) {
  final out = <String>[];
  var start = -1;
  for (var i = 0; i <= flags.length; i++) {
    final on = i < flags.length && flags[i];
    if (on && start < 0) start = i;
    if (!on && start >= 0) {
      out.add(start == i - 1 ? '$start' : '$start–${i - 1}');
      start = -1;
    }
  }
  return out.join(', ');
}

List<StageIssue> stageIssues(
  List<PlanSection> sections,
  BoardMode mode, {
  int total = previewTotal,
}) {
  final out = <StageIssue>[];
  if (sections.any((s) => s.name.trim().isEmpty)) out.add(const UnnamedStage());
  for (final s in sections) {
    final rule = stageRuleOf(s);
    if (rule != StageRule.count && rule != StageRule.percent) continue;
    final by = rule == StageRule.count
        ? SectionProgressBy.count
        : SectionProgressBy.percent;
    final min = s.progressMin ?? 0, max = s.progressMax ?? 0;
    if (min > max) {
      out.add(MinOverMax(s.name));
    } else if (max > rangeCap(by)) {
      out.add(OverCap(s.name, rangeCap(by)));
    }
  }
  if (sections.length < 2) out.add(const TooFewStages());
  if (sections.where((s) => s.approval).length > 1) {
    out.add(const ManyApproval());
  }
  if (mode == BoardMode.progress) {
    final withAll = _hasAll(sections);
    final hits = [
      for (var d = 0; d <= total; d++)
        sections
            .where((s) => matchesStage(s, d, total, withAll: withAll))
            .length,
    ];
    final gap = _spans([for (final n in hits) n == 0]);
    if (gap.isNotEmpty) out.add(StageGap(gap));
    final overlap = _spans([for (final n in hits) n > 1]);
    if (overlap.isNotEmpty) out.add(StageOverlap(overlap));
  }
  return out;
}

/// Đổi luật của một nhóm: giữ id, tên, hai cờ, khoá server; đặt khoảng mặc
/// định hợp lý cho luật mới.
PlanSection withStageRule(
  PlanSection s,
  StageRule rule, {
  int total = previewTotal,
}) {
  PlanSection make({
    SectionProgressBy? by,
    int? min,
    int? max,
    bool approval = false,
    int? days,
  }) => PlanSection(
    id: s.id,
    name: s.name,
    order: s.order,
    requiresChecklist: s.requiresChecklist,
    countsForKpi: s.countsForKpi,
    progressBy: by,
    progressMin: min,
    progressMax: max,
    approval: approval,
    visibleDays: days,
    extra: s.extra,
  );
  return switch (rule) {
    StageRule.count => make(
      by: SectionProgressBy.count,
      min: math.min(s.progressMin ?? 0, total),
      max: math.min(s.progressMax ?? total, total),
    ),
    StageRule.percent => make(
      by: SectionProgressBy.percent,
      min: math.min(s.progressMin ?? 0, 100),
      max: math.min(s.progressMax ?? 100, 100),
    ),
    StageRule.all => make(by: SectionProgressBy.all),
    StageRule.approval => make(approval: true, days: s.visibleDays ?? 30),
    StageRule.manual => make(),
  };
}

/// Bản sao đổi khoảng / số ngày của một nhóm (giữ mọi thứ khác).
PlanSection withRange(PlanSection s, {int? min, int? max, int? days}) =>
    PlanSection(
      id: s.id,
      name: s.name,
      order: s.order,
      requiresChecklist: s.requiresChecklist,
      countsForKpi: s.countsForKpi,
      progressBy: s.progressBy,
      progressMin: min ?? s.progressMin,
      progressMax: max ?? s.progressMax,
      approval: s.approval,
      visibleDays: days ?? s.visibleDays,
      extra: s.extra,
    );
