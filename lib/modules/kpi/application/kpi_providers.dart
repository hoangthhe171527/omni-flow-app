import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/formatters.dart';
import '../../../security/session/session_controller.dart';
import '../data/kpi_api.dart';
import '../domain/kpi_format.dart';
import '../domain/kpi_models.dart';
import '../domain/kpi_permissions.dart';

/// Đồng hồ nghiệp vụ (null = giờ thật; bài kiểm và demo ghim lại).
final kpiClockProvider = Provider<DateTime?>((ref) => null);

/// Kỳ hiện tại theo giờ VN, `2026-11`.
final kpiThisMonthProvider = Provider<String>(
  (ref) => KpiFormat.ym(VnTime.now(ref.watch(kpiClockProvider))),
);

final kpiAccessProvider = Provider<KpiAccess>(
  (ref) => KpiAccess.of(ref.watch(sessionProvider)),
);

/// Danh mục chỉ số theo khoá. Lỗi / thiếu quyền → rỗng (nhãn dự phòng trong
/// [KpiFormat.metric]); không làm hỏng màn vì một danh mục phụ.
final kpiMetricsProvider = FutureProvider.autoDispose<Map<String, KpiMetric>>((
  ref,
) async {
  if (!ref.watch(kpiAccessProvider).self) return const {};
  try {
    final list = await ref.watch(kpiApiProvider).metrics();
    return {for (final m in list) m.key: m};
  } catch (_) {
    return const {};
  }
});

/// Số đọc được gần nhất của "KPI của tôi" trong phiên — dòng "Số gần nhất"
/// của trạng thái lỗi.
@immutable
class KpiLastSeen {
  const KpiLastSeen({
    required this.score,
    required this.amount,
    required this.at,
  });

  final double score;
  final int amount;
  final DateTime at;
}

final kpiLastSeenProvider = StateProvider<KpiLastSeen?>((ref) {
  ref.watch(sessionProvider.select((s) => s.tenant?.id));
  return null;
});

/// `GET /kpi/my`. Null khi phiên không có KPI dùng chung (cờ, API, quyền).
final kpiMyProvider = FutureProvider.autoDispose.family<KpiMy?, String>((
  ref,
  period,
) async {
  if (!ref.watch(kpiAccessProvider).self) return null;
  final my = await ref.watch(kpiApiProvider).my(period);
  final lead = my.primary;
  if (lead != null) {
    ref.read(kpiLastSeenProvider.notifier).state = KpiLastSeen(
      score: lead.score,
      amount: lead.mine?.amount ?? lead.pool,
      at: DateTime.now(),
    );
  }
  return my;
});

/// `GET /kpi/overview` trong phạm vi quyền. Null khi không có `kpi.read`.
final kpiOverviewProvider = FutureProvider.autoDispose
    .family<KpiOverview?, String>((ref, period) {
      if (!ref.watch(kpiAccessProvider).read) return Future.value(null);
      return ref.watch(kpiApiProvider).overview(period);
    });

final kpiPlanProvider = FutureProvider.autoDispose
    .family<KpiPlanDetail, String>(
      (ref, id) => ref.watch(kpiApiProvider).plan(id),
    );

final kpiEvidenceProvider = FutureProvider.autoDispose
    .family<KpiEvidence, String>(
      (ref, id) => ref.watch(kpiApiProvider).entries(id),
    );

/// Xếp hạng ẩn danh trong đội (quyết định K0 §8: chỉ thấy "Bạn"): % hoàn
/// thành của chỉ tiêu cá nhân của từng người trong đội, cao xuống thấp.
///
/// `/kpi/my` không trả số của người khác, nên hạng chỉ có khi phiên đọc được
/// bảng kỳ (`kpi.read`) và người của đội (`/kpi/plans/{id}` → `members`).
/// Thiếu một trong hai, hoặc đội chưa đủ hai người có chỉ tiêu → null (màn ẩn
/// phần hạng, không báo lỗi).
final kpiRankProvider = FutureProvider.autoDispose
    .family<List<KpiRankRow>?, ({String period, String teamPlanId})>((
      ref,
      key,
    ) async {
      if (!ref.watch(kpiAccessProvider).read) return null;
      final me = ref.watch(sessionProvider.select((s) => s.membershipId));
      if (me == null) return null;
      try {
        final overview = await ref.watch(
          kpiOverviewProvider(key.period).future,
        );
        final team = await ref.watch(kpiPlanProvider(key.teamPlanId).future);
        if (overview == null) return null;
        final members = team.memberIds.toSet();
        final rows = [
          for (final r in overview.rows)
            if (!r.subject.isTeam && members.contains(r.subject.id))
              KpiRankRow(score: r.score, me: r.subject.id == me),
        ]..sort((a, b) => b.score.compareTo(a.score));
        if (rows.length < 2 || !rows.any((r) => r.me)) return null;
        return rows;
      } catch (_) {
        return null;
      }
    });
