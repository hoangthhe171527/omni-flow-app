import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../../kpi/kpi.dart';
import '../data/sales_api.dart';
import '../domain/sales_process.dart';
import '../domain/sales_summary.dart';
import '../domain/sales_todo.dart';

/// Người đang đăng nhập dùng được gì của Bán hàng trên app.
@immutable
class SalesAccess {
  const SalesAccess({
    required this.todo,
    required this.approve,
    required this.process,
    this.overview = false,
  });

  /// Đơn cần xử lý: cờ `crm_sales_action` + `analytics.sales_action.read`
  /// (như route API). Thợ không có quyền này nên thẻ không hiện ở tab Việc.
  final bool todo;

  /// Nút Duyệt: `orders.write`.
  final bool approve;

  /// Quy trình bán hàng: một trong ba quyền của `GET /sales/process`.
  final bool process;

  /// Tổng quan bán hàng: cờ `crm_overview` + một trong hai quyền xem tổng
  /// quan (như route `GET /sales/summary`).
  final bool overview;

  @override
  bool operator ==(Object other) =>
      other is SalesAccess &&
      other.todo == todo &&
      other.approve == approve &&
      other.process == process &&
      other.overview == overview;

  @override
  int get hashCode => Object.hash(todo, approve, process, overview);
}

final salesAccessProvider = Provider<SalesAccess>((ref) {
  final s = ref.watch(sessionProvider);
  final p = s.policy;
  return SalesAccess(
    todo:
        s.featureEnabled(salesTodoFeature) && p.can(SalesPermissions.todoRead),
    approve: p.can(SalesPermissions.ordersWrite),
    process: p.canAny(SalesPermissions.processRead),
    overview:
        s.featureEnabled(salesOverviewFeature) &&
        p.canAny(SalesPermissions.overviewRead),
  );
});

/// Tháng đang xem ở Tổng quan bán hàng (`yyyy-MM`), mặc định tháng này; giữ
/// suốt phiên như web giữ lựa chọn.
final salesOverviewMonthProvider = StateProvider<String>((ref) {
  ref.watch(sessionProvider.select((s) => s.tenant?.id));
  return ref.watch(kpiThisMonthProvider);
});

/// Người đang xem ở Tổng quan bán hàng: null = "Cả đội" (hoặc chính mình khi
/// không chọn được người).
final salesOverviewWhoProvider = StateProvider<String?>((ref) {
  ref.watch(sessionProvider.select((s) => s.tenant?.id));
  return null;
});

/// `GET /sales/summary` theo (tháng, người); người null = cả phạm vi.
final salesSummaryProvider = FutureProvider.autoDispose
    .family<SalesSummary, ({String month, String? userId})>((ref, k) {
      ref.watch(sessionProvider.select((s) => s.tenant?.id));
      return ref.watch(salesApiProvider).summary(k.month, userId: k.userId);
    });

/// Chỉ tiêu Bán hàng của từng người trong tháng, khoá theo người của chỉ
/// tiêu (`membership_id`): bảng kỳ `/kpi/overview` (người có `kpi.read`)
/// rồi bù chỉ tiêu của chính mình từ `/kpi/my` (web `kpiByMembership` +
/// `kpiOfMine`). Thiếu KPI (cờ, quyền, lỗi) → bảng rỗng: màn vẫn hiện doanh
/// số, chỉ không có % chỉ tiêu.
final salesOverviewKpiProvider = Provider.autoDispose
    .family<Map<String, SalesPersonKpi>, String>((ref, month) {
      final out = <String, SalesPersonKpi>{};
      final rows =
          ref.watch(kpiOverviewProvider(month)).valueOrNull?.rows ??
          const <KpiOverviewRow>[];
      for (final r in rows) {
        if (r.subject.type != 'person') continue;
        if (r.source != null && r.source != 'crm' && r.source != 'mixed') {
          continue;
        }
        out[r.subject.id] = SalesPersonKpi.of(
          goals: _goals(r.goals),
          score: r.score,
          payout: r.pool,
          rule: r.commissionRule,
          scoreCap: r.scoreCap,
        );
      }
      final items =
          ref.watch(kpiMyProvider(month)).valueOrNull?.items ??
          const <KpiItem>[];
      for (final it in items) {
        if (it.subject.type != 'person' || out.containsKey(it.subject.id)) {
          continue;
        }
        final k = SalesPersonKpi.of(
          goals: _goals(it.goals),
          score: it.score,
          payout: it.mine?.amount ?? it.pool,
          rule: it.commissionRule,
          scoreCap: it.scoreCap,
        );
        if (!k.isEmpty) out[it.subject.id] = k;
      }
      return out;
    });

List<({String metric, double target, double value, double weight, double pct})>
_goals(List<KpiGoal> goals) => [
  for (final g in goals)
    (
      metric: g.metric,
      target: g.target,
      value: g.value,
      weight: g.weight,
      pct: g.pct,
    ),
];

/// `GET /sales/todo` theo người: null = cả phạm vi người xem.
final salesTodoProvider = FutureProvider.autoDispose.family<SalesTodo, String?>(
  (ref, userId) {
    ref.watch(sessionProvider.select((s) => s.tenant?.id));
    return ref.watch(salesApiProvider).todo(userId: userId);
  },
);

/// Người đang xem ở màn Đơn cần xử lý: null = "Cả đội" (hoặc chính mình khi
/// không chọn được người). Giữ suốt phiên như web giữ lựa chọn.
final salesTodoWhoProvider = StateProvider<String?>((ref) {
  ref.watch(sessionProvider.select((s) => s.tenant?.id));
  return null;
});

/// `GET /sales/process` (các bước + mốc ghi công).
final salesProcessProvider = FutureProvider.autoDispose<SalesProcess>((ref) {
  ref.watch(sessionProvider.select((s) => s.tenant?.id));
  return ref.watch(salesApiProvider).process();
});

/// Lệnh ghi của Bán hàng — màn không gọi thẳng API (`core_layer_test`).
class SalesActions {
  SalesActions(this._ref);

  final Ref _ref;

  /// Duyệt đơn (chốt đơn) rồi nạp lại mọi nhóm của Đơn cần xử lý (cả thẻ ở
  /// tab Việc). Lỗi ([AppException]) để nơi gọi báo.
  Future<void> approve(String orderId) async {
    await _ref.read(salesApiProvider).approve(orderId);
    _ref.invalidate(salesTodoProvider);
  }
}

final salesActionsProvider = Provider<SalesActions>(SalesActions.new);
