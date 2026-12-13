import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../data/kpi_api.dart';
import '../domain/kpi_config.dart';
import '../domain/kpi_models.dart';
import '../domain/kpi_rules.dart';
import '../domain/sales_commission.dart';
import '../domain/sales_kpi_detail.dart';
import 'kpi_providers.dart';

/// Cài đặt KPI của từng ứng dụng (tách hoa hồng/KPI/phụ cấp, duyệt
/// 10/12/2026): Bán hàng › Chỉ tiêu & hoa hồng, Công việc › KPI đội thợ.
/// Đọc theo quyền `kpi.read`; ghi theo `kpi.manage` (màn tự gác).

/// API có ô lợi nhuận cho chỉ tiêu bán hàng.
final kpiProfitProvider = Provider<bool>(
  (ref) => ref.watch(sessionProvider).apiSupports('crm.kpi_profit'),
);

final kpiTemplatesProvider = FutureProvider.autoDispose<List<KpiTemplate>>((
  ref,
) {
  if (!ref.watch(kpiAccessProvider).read) return const <KpiTemplate>[];
  return ref.watch(kpiApiProvider).templates();
});

final kpiUnitsProvider = FutureProvider.autoDispose<List<KpiUnit>>((ref) {
  if (!ref.watch(kpiAccessProvider).manage) return const <KpiUnit>[];
  return ref.watch(kpiApiProvider).units();
});

/// Dòng của Bán hàng › Chỉ tiêu & hoa hồng trong tháng [period].
final salesEntriesProvider = FutureProvider.autoDispose
    .family<List<SalesEntry>, String>((ref, period) async {
      final overview = await ref.watch(kpiOverviewProvider(period).future);
      final templates = await ref.watch(kpiTemplatesProvider.future);
      return salesEntries(overview?.rows ?? const [], templates);
    });

/// Dòng của Công việc › KPI đội thợ trong tháng [period].
final workshopRowsProvider = FutureProvider.autoDispose
    .family<List<KpiOverviewRow>, String>((ref, period) async {
      final overview = await ref.watch(kpiOverviewProvider(period).future);
      return workshopRows(overview?.rows ?? const []);
    });

/// Ai được giao (ngăn Giao chỉ tiêu bán hàng).
@immutable
sealed class SalesAssignTarget {
  const SalesAssignTarget();
}

final class SalesAssignNew extends SalesAssignTarget {
  const SalesAssignNew();
}

final class SalesAssignGroup extends SalesAssignTarget {
  const SalesAssignGroup(this.group);

  final SalesGroup group;
}

final class SalesAssignPerson extends SalesAssignTarget {
  const SalesAssignPerson(this.entry);

  final SalesPerson entry;
}

/// Một lượt lưu của trang Giao chỉ tiêu bán hàng (web `SalesAssignDrawer`).
@immutable
class SalesAssignInput {
  const SalesAssignInput({
    required this.period,
    required this.target,
    required this.group,
    required this.name,
    required this.subjects,
    required this.userOf,
    required this.split,
    required this.revenue,
    required this.profit,
    required this.autoNext,
    required this.withProfit,
    required this.commission,
    required this.scoreCap,
    required this.detail,
    required this.initialDetail,
  });

  final String period;
  final SalesAssignTarget target;

  /// `true` = giao cho nhóm; `false` = một người.
  final bool group;
  final String name;

  /// Mã thành viên được giao.
  final List<String> subjects;

  /// Mã thành viên → user id (chỉ tiêu CRM ghi theo user).
  final Map<String, String> userOf;
  final bool split;
  final TargetPair revenue;
  final TargetPair profit;
  final bool autoNext;
  final bool withProfit;

  /// Công thức hoa hồng (`null` = không có) + trần mức đạt.
  final Map<String, dynamic>? commission;
  final double? scoreCap;

  /// [scoreCap] gửi API (số nguyên thì `int`).
  num? get scoreCapJson {
    final c = scoreCap;
    return c == null || c != c.roundToDouble() ? c : c.round();
  }

  /// Bảng KPI chi tiết đang sửa và lúc mở trang.
  final DetailDraft detail;
  final DetailDraft initialDetail;

  bool get hasTargets =>
      revenue.n != null ||
      revenue.o != null ||
      profit.n != null ||
      profit.o != null;

  /// Bảng đụng tới bộ mục tiêu: đang bật, hoặc vừa tắt.
  bool get touchesGoals => detail.on || initialDetail.on;

  /// Chỉ tiêu Doanh thu / Lợi nhuận cho bảng: số vừa nhập, không thì của bộ
  /// mục tiêu đang có.
  Map<String, double?> aboveOf(List<Goal>? goals) {
    double? typed(TargetPair v) {
      final n = v.n;
      final o = split ? v.o : null;
      return n == null && o == null ? null : ((n ?? 0) + (o ?? 0)).toDouble();
    }

    return {
      'sales.revenue':
          typed(revenue) ?? familyTarget(goals ?? const [], 'sales.revenue'),
      'sales.profit': withProfit
          ? typed(profit) ?? familyTarget(goals ?? const [], 'sales.profit')
          : null,
    };
  }

  /// Bộ mục tiêu theo bảng; `null` = không đụng mục tiêu. Lỗi → ném
  /// [KpiInputError] (câu cho người dùng).
  List<Goal>? tableGoals(Map<String, double?> above) {
    if (!touchesGoals) return null;
    if (!detail.on) {
      final g = basicGoals(above);
      if (g.isEmpty) throw const KpiInputError(needTargetText);
      return g;
    }
    final r = goalsOfDetail(detail, above);
    if (r.problem case final p?) throw KpiInputError(p);
    return r.goals;
  }
}

/// Lỗi nghiệp vụ trước khi gửi (chữ hiện thẳng cho người dùng).
class KpiInputError implements Exception {
  const KpiInputError(this.message);

  final String message;

  @override
  String toString() => message;
}

const needTargetText =
    'Nhập chỉ tiêu doanh thu hoặc lợi nhuận trước khi giao hoa hồng.';

/// Lượt GHI của cài đặt KPI. Mỗi lượt làm mới bảng kỳ và mẫu.
class KpiSettingsActions {
  const KpiSettingsActions(this._ref, this._api);

  final Ref _ref;
  final KpiApi _api;

  /// Giao chỉ tiêu + hoa hồng (web `SalesAssignDrawer.submit`):
  ///  1. chỉ tiêu tháng → `PUT /crm/kpi-targets` (giữ ô đang có);
  ///  2. nhóm: mẫu `Hoa hồng · <tên>` (tạo / sửa, giữ `reward` đang có) rồi
  ///     áp với `on_exists=goals` khi bảng KPI đổi, không thì `reward` (đè
  ///     `commission` + `score_cap`); một người: sửa trên chỉ tiêu người đó.
  /// Công thức ghi vào `commission`, KHÔNG ghi `reward` (máy chủ cộng cả hai).
  /// Trả số người chưa áp được (kỳ đã chốt, không quyền).
  Future<int> saveSalesAssign(SalesAssignInput i) async {
    try {
      if (i.hasTargets) await _saveTargets(i);
      return i.group ? await _saveGroup(i) : await _savePerson(i);
    } finally {
      _refresh();
    }
  }

  Future<void> _saveTargets(SalesAssignInput i) async {
    final year = int.parse(i.period.substring(0, 4));
    final month = (await _api.crmTargets(
      year,
    )).where((r) => r.period == i.period);
    final byUser = {for (final r in month) r.userId: r};
    final items = [
      for (final mid in i.subjects)
        if (i.userOf[mid] case final uid?)
          crmTargetItem(
            userId: uid,
            current: byUser[uid],
            split: i.split,
            revenue: i.revenue,
            profit: i.profit,
            withProfit: i.withProfit,
          ),
    ];
    if (items.isEmpty) return;
    await _api.upsertCrmTargets(i.period, items, withProfit: i.withProfit);
  }

  Future<int> _saveGroup(SalesAssignInput i) async {
    final existing = switch (i.target) {
      SalesAssignGroup(:final group) => group.template,
      _ => null,
    };
    final fromTable = i.tableGoals(
      i.aboveOf(existing == null ? null : goalsOfJson(existing.goals)),
    );
    // Mục tiêu của mẫu chỉ dùng cho người CHƯA có chỉ tiêu: số vừa nhập; sửa
    // nhóm thì giữ mục tiêu của mẫu.
    final List<Map<String, dynamic>> goals;
    if (fromTable != null) {
      goals = goalsToJson(fromTable);
    } else if (existing != null) {
      goals = existing.goals;
    } else {
      final typed = [
        if (i.revenue.n != null) ('sales.revenue', i.revenue.n!),
        if (i.profit.n != null) ('sales.profit', i.profit.n!),
      ];
      goals = [
        for (final (m, n) in typed)
          {
            'metric': m,
            'target': n > 0 ? n : 1,
            'weight': (100 / typed.length * 100).round() / 100,
          },
      ];
    }
    final input = {
      ...newTemplateInput(
        name: '$commissionPrefix${i.name.trim()}',
        subjectType: 'person',
        goals: goals,
        autoNext: i.autoNext,
      ),
      if (existing != null) 'reward': existing.raw['reward'],
      'commission': fitTargets(i.commission, goals),
      'score_cap': i.scoreCapJson,
    };
    final tpl = existing == null
        ? await _api.createTemplate(input)
        : await _api.updateTemplate(existing.id, input, existing.version);
    final res = await _api.applyTemplate(
      tpl.id,
      subjects: [for (final id in i.subjects) (type: 'person', id: id)],
      periods: [i.period],
      onExists: fromTable != null ? 'goals' : 'reward',
    );
    return res.skipped;
  }

  Future<int> _savePerson(SalesAssignInput i) async {
    var planId = switch (i.target) {
      SalesAssignPerson(:final entry) => entry.row.planId,
      _ => null,
    };
    final person = i.subjects.first;
    if (planId == null) {
      final fresh = await _api.overview(i.period);
      planId = fresh.rows
          .where(
            (r) =>
                r.subject.type == 'person' &&
                r.subject.id == person &&
                r.source == salesSource,
          )
          .firstOrNull
          ?.planId;
    }
    if (planId == null) throw const KpiInputError(needTargetText);
    final p = await _api.planConfig(planId);
    final rawGoals = [
      for (final g in (p.config['goals'] as List? ?? const []))
        if (g is Map) g.cast<String, dynamic>(),
    ];
    final planGoals = goalsOfJson(rawGoals);
    final fromTable = i.tableGoals(i.aboveOf(planGoals));
    final goals = fromTable == null
        ? rawGoals
        : goalsToJson(mergeGoals(fromTable, planGoals));
    await _api.updatePlan(planId, {
      ...p.config,
      'goals': goals,
      'commission': fitTargets(i.commission, goals),
      'score_cap': i.scoreCapJson,
    }, p.version);
    return 0;
  }

  /// Lưu bộ luật của một chỉ tiêu đội thợ (`PUT /kpi/plans/{id}`, If-Match):
  /// gửi nguyên cấu hình đang sửa — một phiên bản mới.
  Future<void> saveWorkshopRules(
    String planId, {
    required int version,
    required KpiRules rules,
  }) async {
    try {
      await _api.updatePlan(planId, rules.config, version);
    } finally {
      _refresh();
    }
  }

  /// Lưu bộ luật của một mẫu (áp cho các tháng sau; web `templateInputOf`).
  Future<void> saveWorkshopTemplate(KpiTemplate t, KpiRules rules) async {
    try {
      await _api.updateTemplate(t.id, {
        ...rules.config,
        'name': t.name,
        'subject_type': t.subjectType,
        'auto_next': t.autoNext,
      }, t.version);
    } finally {
      _refresh();
    }
  }

  /// Sửa ngày công một người (lưu ngay, cần lý do). Trả chỉ tiêu sau khi ghi.
  Future<({KpiPlanConfig plan, String? routedFrom})> setWorkdays(
    String planId,
    String membershipId, {
    required double days,
    required String reason,
  }) async {
    try {
      return await _api.setWorkdays(
        planId,
        membershipId,
        days: days,
        reason: reason,
      );
    } finally {
      _refresh();
    }
  }

  /// Giao KPI đội thợ mới: áp một mẫu cho đội / người trong tháng (đã có thì
  /// bỏ qua). Trả số đối tượng bỏ qua.
  Future<int> applyWorkshop(
    String templateId, {
    required List<({String type, String id})> subjects,
    required String period,
  }) async {
    try {
      final r = await _api.applyTemplate(
        templateId,
        subjects: subjects,
        periods: [period],
      );
      return r.skipped;
    } finally {
      _refresh();
    }
  }

  void _refresh() {
    _ref
      ..invalidate(kpiOverviewProvider)
      ..invalidate(kpiTemplatesProvider)
      ..invalidate(kpiPlanProvider)
      ..invalidate(kpiMyProvider);
  }
}

final kpiSettingsActionsProvider = Provider<KpiSettingsActions>(
  (ref) => KpiSettingsActions(ref, ref.watch(kpiApiProvider)),
);

final kpiPlanConfigProvider = FutureProvider.autoDispose
    .family<KpiPlanConfig, String>(
      (ref, id) => ref.watch(kpiApiProvider).planConfig(id),
    );

/// Mẫu KPI của đội thợ: mọi mục tiêu thuộc nguồn `tasks` (không phải mẫu hoa
/// hồng) — mở sửa luật từ Công việc › KPI đội thợ.
final workshopTemplatesProvider = FutureProvider.autoDispose<List<KpiTemplate>>(
  (ref) async {
    final templates = await ref.watch(kpiTemplatesProvider.future);
    final metrics = await ref.watch(kpiMetricsProvider.future);
    return [
      for (final t in templates)
        if (!isCommissionTemplate(t) &&
            t.goals.isNotEmpty &&
            t.goals.every(
              (g) =>
                  metrics[g['metric']]?.source?.toLowerCase() == workshopSource,
            ))
          t,
    ]..sort((a, b) => a.name.compareTo(b.name));
  },
);

/// Kế hoạch để chọn cột đếm cây.
final kpiProjectsProvider = FutureProvider.autoDispose<List<KpiProject>>(
  (ref) => ref.watch(kpiApiProvider).projects(),
);
