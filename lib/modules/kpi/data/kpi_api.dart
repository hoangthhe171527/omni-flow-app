import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/config/app_config.dart';
import '../domain/board_kpi.dart';
import '../domain/kpi_config.dart';
import '../domain/kpi_models.dart';
import '../domain/kpi_rules.dart';

/// Lời gọi KPI dùng chung (omni-flow-api `modules/Kpi/Interfaces/routes.php`,
/// cờ `kpi`). Đường dẫn tương đối `/api/v1`.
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
    num? points,
    String? note,
    String? refType,
    String? refId,
    String? refLabel,
  }) async => KpiAdjustResult.fromJson(
    (await _client.post(
      '/kpi/plans/${Uri.encodeComponent(planId)}/adjustments',
      body: {
        'kind': kind,
        'amount': amount,
        'points': ?points,
        'note': note,
        'occurred_at': null,
        'ref_type': refType,
        'ref_id': refId,
        if (refLabel != null && refLabel.isNotEmpty) 'ref_label': refLabel,
      },
    )).object,
  );

  /// Chốt thưởng tháng (chỉ người có `kpi.close`).
  Future<KpiPlanDetail> close(String planId, {bool early = false}) async =>
      KpiPlanDetail.fromJson(
        (await _client.post(
          '/kpi/plans/${Uri.encodeComponent(planId)}/close',
          body: early ? {'early': true} : null,
        )).object,
      );

  /// Mở chốt thưởng tháng (chỉ người có `kpi.close`).
  Future<KpiPlanDetail> voidClose(
    String planId, {
    required String reason,
  }) async => KpiPlanDetail.fromJson(
    (await _client.post(
      '/kpi/plans/${Uri.encodeComponent(planId)}/void-close',
      body: {'reason': reason},
    )).object,
  );

  /// Cây / việc đã xác nhận để chọn khi ghi nhận cây lỗi (S1: gọi `/projects/{id}/approved`).
  Future<List<Map<String, dynamic>>> approvedByProject(
    String projectId, {
    String? q,
    int page = 1,
    int perPage = 50,
  }) async => (await _client.get(
    '/projects/${Uri.encodeComponent(projectId)}/approved',
    query: {
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      'page': page,
      'per_page': perPage.clamp(1, 100),
    },
  )).list;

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
  // ── Cài đặt của từng ứng dụng (tách hoa hồng/KPI, API #310) ──────────────

  Future<List<KpiTemplate>> templates() async => [
    for (final t in (await _client.get('/kpi/templates')).list)
      KpiTemplate.fromJson(t),
  ];

  Future<KpiTemplate> createTemplate(Map<String, dynamic> body) async =>
      KpiTemplate.fromJson(
        (await _client.post('/kpi/templates', body: body)).object,
      );

  /// Sửa mẫu: khoá lạc quan bằng `version` (thân) + `If-Match`.
  Future<KpiTemplate> updateTemplate(
    String id,
    Map<String, dynamic> body,
    int version,
  ) async => KpiTemplate.fromJson(
    (await _client.send(
      'PUT',
      '/kpi/templates/${Uri.encodeComponent(id)}',
      body: {...body, 'version': version},
      headers: {'If-Match': '$version'},
    )).object,
  );

  /// Áp mẫu cho đối tượng × kỳ. [onExists] `reward` (API #310): chỉ tiêu đã có
  /// chỉ bị đè phần thưởng; `skip` (mặc định API) bỏ qua.
  Future<KpiApplyResult> applyTemplate(
    String id, {
    required List<({String type, String id})> subjects,
    required List<String> periods,
    String onExists = 'skip',
  }) async => KpiApplyResult.fromJson(
    (await _client.post(
      '/kpi/templates/${Uri.encodeComponent(id)}/apply',
      body: {
        'subjects': [
          for (final x in subjects) {'type': x.type, 'id': x.id},
        ],
        'periods': periods,
        if (onExists != 'skip') 'on_exists': onExists,
      },
    )).object,
  );

  /// Thanh KPI tháng của một bảng việc (`GET /projects/{id}/kpi?month=`,
  /// capability `kpi.board`).
  Future<BoardKpi> board(String projectId, String month) async =>
      BoardKpi.fromJson(
        (await _client.get(
          '/projects/${Uri.encodeComponent(projectId)}/kpi',
          query: {'month': month},
        )).object,
      );

  /// Giao chỉ tiêu mới (`POST /kpi/plans`): [config] + `subject` + `period`.
  /// 409 `EXISTS` khi đối tượng đã có chỉ tiêu kỳ đó.
  Future<void> createPlan(Map<String, dynamic> body) =>
      _client.post('/kpi/plans', body: body);

  /// Cấu hình đang lưu của chỉ tiêu (để sửa, giữ nguyên khoá chưa biết).
  Future<KpiPlanConfig> planConfig(String id) async => KpiPlanConfig.fromJson(
    (await _client.get('/kpi/plans/${Uri.encodeComponent(id)}')).object,
  );

  /// Sửa cấu hình chỉ tiêu (`PUT /kpi/plans/{id}`): mỗi lần sửa là một phiên
  /// bản (ai sửa, lúc nào). 409 khi [version] đã cũ hoặc kỳ đã chốt.
  Future<void> updatePlan(
    String id,
    Map<String, dynamic> config,
    int version,
  ) => _client.send(
    'PUT',
    '/kpi/plans/${Uri.encodeComponent(id)}',
    body: {...config, 'version': version},
    headers: {'If-Match': '$version'},
  );

  /// Sửa ngày công một người của chỉ tiêu đội (`PUT /kpi/plans/{id}/workdays/
  /// {membershipId}`, cần lý do). Không đổi phiên bản cấu hình. Kỳ đã chốt:
  /// API ghi sang tháng kế (`routed_from` = tháng gốc).
  Future<({KpiPlanConfig plan, String? routedFrom})> setWorkdays(
    String planId,
    String membershipId, {
    required double days,
    required String reason,
  }) async {
    final j = (await _client.put(
      '/kpi/plans/${Uri.encodeComponent(planId)}/workdays/'
      '${Uri.encodeComponent(membershipId)}',
      body: {
        'workdays': days == days.roundToDouble() ? days.round() : days,
        'reason': reason,
      },
    )).object;
    final from = j['routed_from'];
    return (
      plan: KpiPlanConfig.fromJson(j),
      routedFrom: from is String && from.isNotEmpty ? from : null,
    );
  }

  /// Ba bảng hệ thống (`/projects`, mọi trang, lọc `kind`) để chọn cột đếm
  /// cây. Dự án tự tạo bị bỏ qua — mục Dự án đã bỏ (15/12/2026).
  Future<List<KpiProject>> projects() async {
    final all = <KpiProject>[];
    for (var page = 1; page <= 20; page++) {
      final r = await _client.get(
        '/projects',
        query: {'page': page, 'per_page': AppConfig.maxPerPage},
      );
      all.addAll([
        for (final j in r.list)
          if (KpiProject.systemKinds.contains(j['kind']))
            KpiProject.fromJson(j),
      ]);
      final p = r.pagination;
      if (p == null || !p.hasMore || p.nextPage <= page) break;
    }
    return all;
  }

  /// Chỉ tiêu tháng của Bán hàng cả năm (`GET /crm/kpi-targets?year=`).
  Future<List<CrmTarget>> crmTargets(int year) async => [
    for (final r in (await _client.get(
      '/crm/kpi-targets',
      query: {'year': year},
    )).list)
      CrmTarget(r),
  ];

  /// Ghi chỉ tiêu một tháng cho những người có trong [items] (API lưu thẳng
  /// vào KPI dùng chung). Không có `crm.kpi_profit` thì gỡ hai khoá lợi nhuận.
  Future<void> upsertCrmTargets(
    String periodMonth,
    List<Map<String, dynamic>> items, {
    required bool withProfit,
  }) => _client.put(
    '/crm/kpi-targets',
    body: {
      'period_month': periodMonth,
      'items': [
        for (final i in items)
          if (withProfit)
            i
          else
            {...i}
              ..remove('target_profit_new')
              ..remove('target_profit_old'),
      ],
    },
  );

  /// Bộ phận đang hoạt động kèm thành viên (user id) — chọn nhóm bán hàng.
  Future<List<KpiUnit>> units() async {
    final all = <KpiUnit>[];
    for (var page = 1; page <= 20; page++) {
      final r = await _client.get(
        '/org-units',
        query: {'page': page, 'per_page': AppConfig.maxPerPage},
      );
      for (final j in r.list) {
        if ((j['status'] ?? 'active') != 'archived') {
          all.add(KpiUnit.fromJson(j));
        }
      }
      final p = r.pagination;
      if (p == null || !p.hasMore || p.nextPage <= page) break;
    }
    return all;
  }
}

final kpiApiProvider = Provider<KpiApi>(
  (ref) => KpiApi(ref.watch(apiClientProvider)),
);
