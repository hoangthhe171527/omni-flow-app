import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../domain/kpi_models.dart';

/// Lời gọi KPI dùng chung (omni-flow-api `modules/Kpi/Interfaces/routes.php`,
/// cờ `kpi`). Đường dẫn tương đối `/api/v1`. `/kpi/me` cũ (KPI đội) vẫn ở
/// `HrApi` — đường mới là `/kpi/my`.
class KpiApi {
  KpiApi(this._client);

  final ApiClient _client;

  Future<List<KpiMetric>> metrics() async => [
    for (final m in (await _client.get('/kpi/metrics')).list)
      KpiMetric.fromJson(m),
  ];

  Future<KpiMy> my(String period) async => KpiMy.fromJson(
    (await _client.get('/kpi/my', query: {'period': period})).object,
    period,
  );

  Future<KpiOverview> overview(String period) async => KpiOverview.fromJson(
    (await _client.get('/kpi/overview', query: {'period': period})).object,
    period,
  );

  Future<KpiPlanDetail> plan(String id) async => KpiPlanDetail.fromJson(
    (await _client.get('/kpi/plans/${Uri.encodeComponent(id)}')).object,
  );

  Future<KpiEvidence> entries(String id) async => KpiEvidence.fromJson(
    (await _client.get('/kpi/plans/${Uri.encodeComponent(id)}/entries')).object,
  );

  /// Ghi thưởng / phạt. Mọi khoá của `PlanShape::ADJUSTMENT_KEYS` đều gửi
  /// (luật `present`): [amount] null = theo danh mục phạt của chỉ tiêu.
  Future<KpiAdjustResult> addAdjustment(
    String planId, {
    required String kind,
    int? amount,
    String? note,
    String? refType,
    String? refId,
  }) async => KpiAdjustResult.fromJson(
    (await _client.post(
      '/kpi/plans/${Uri.encodeComponent(planId)}/adjustments',
      body: {
        'kind': kind,
        'amount': amount,
        'note': note,
        'occurred_at': null,
        'ref_type': refType,
        'ref_id': refId,
      },
    )).object,
  );

  /// Huỷ một lần thưởng / phạt (đánh dấu, không xoá). API bắt `reason`.
  Future<void> voidAdjustment(
    String planId,
    String adjustmentId, {
    required String reason,
  }) => _client.delete(
    '/kpi/plans/${Uri.encodeComponent(planId)}/adjustments/'
    '${Uri.encodeComponent(adjustmentId)}',
    body: {'reason': reason},
  );
}

final kpiApiProvider = Provider<KpiApi>(
  (ref) => KpiApi(ref.watch(apiClientProvider)),
);
