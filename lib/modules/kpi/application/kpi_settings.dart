import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../data/kpi_api.dart';
import '../domain/kpi_config.dart';
import '../domain/kpi_models.dart';
import '../domain/kpi_rules.dart';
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

/// Một lượt lưu của ngăn Giao chỉ tiêu bán hàng.
@immutable
class SalesAssignInput {
  const SalesAssignInput({
    required this.period,
    required this.target,
    required this.group,
    required this.name,
    required this.subjects,
    required this.userOf,
    required this.rule,
    required this.split,
    required this.revenue,
    required this.profit,
    required this.overrides,
    required this.autoNext,
    required this.withProfit,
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
  final CommissionRule rule;
  final bool split;
  final TargetPair revenue;
  final TargetPair profit;

  /// Tỉ lệ riêng (%) theo mã thành viên — chỉ khi hoa hồng là %.
  final Map<String, double> overrides;
  final bool autoNext;
  final bool withProfit;

  bool get hasTargets =>
      revenue.n != null ||
      revenue.o != null ||
      profit.n != null ||
      profit.o != null;
}

/// Lỗi nghiệp vụ trước khi gửi (chữ hiện thẳng cho người dùng).
class KpiInputError implements Exception {
  const KpiInputError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Lượt GHI của cài đặt KPI. Mỗi lượt làm mới bảng kỳ và mẫu.
class KpiSettingsActions {
  const KpiSettingsActions(this._ref, this._api);

  final Ref _ref;
  final KpiApi _api;

  /// Giao chỉ tiêu + hoa hồng (web `SalesAssignDrawer.submit`):
  ///  1. chỉ tiêu tháng → `PUT /crm/kpi-targets` (giữ ô đang có);
  ///  2. nhóm: mẫu `Hoa hồng · <tên>` (tạo / sửa) rồi áp với
  ///     `on_exists=reward`, người có tỉ lệ riêng sửa thưởng ngay sau;
  ///     một người: sửa thưởng trên chỉ tiêu của người đó.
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
    final perPerson = i.profit.n ?? i.revenue.n;
    final goalMetric = switch (i.rule) {
      CommissionRate(:final metric) || CommissionTiers(:final metric) => metric,
      CommissionNone() => i.profit.n != null ? 'sales.profit' : 'sales.revenue',
    };
    final input = newTemplateInput(
      name: '$commissionPrefix${i.name.trim()}',
      subjectType: 'person',
      goals: [
        {
          'metric': goalMetric,
          'target': perPerson != null && perPerson > 0 ? perPerson : 1,
          'weight': 100,
        },
      ],
      autoNext: i.autoNext,
    )..['reward'] = rewardOfCommission(i.rule).toJson();
    final KpiTemplate tpl;
    if (i.target case SalesAssignGroup(:final group)) {
      // Sửa nhóm: giữ mục tiêu của mẫu, chỉ đổi tên / thưởng / tự giao.
      tpl = await _api.updateTemplate(group.template.id, {
        ...input,
        'goals': group.template.raw['goals'] ?? input['goals'],
      }, group.template.version);
    } else {
      tpl = await _api.createTemplate(input);
    }
    final res = await _api.applyTemplate(
      tpl.id,
      subjects: [for (final id in i.subjects) (type: 'person', id: id)],
      periods: [i.period],
      onExists: 'reward',
    );
    if (i.rule case final CommissionRate r) {
      for (final o in i.overrides.entries) {
        final planId = res.planOf[o.key];
        if (planId == null) continue;
        final p = await _api.planConfig(planId);
        final own = rewardOfCommission(
          CommissionRate(metric: r.metric, ratePct: o.value, cap: r.cap),
        );
        await _api.updatePlan(planId, p.copyWith(reward: own), p.version);
      }
    }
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
    if (planId == null) {
      throw const KpiInputError(
        'Nhập chỉ tiêu doanh thu hoặc lợi nhuận trước khi giao hoa hồng.',
      );
    }
    final p = await _api.planConfig(planId);
    await _api.updatePlan(
      planId,
      p.copyWith(reward: rewardOfCommission(i.rule)),
      p.version,
    );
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
