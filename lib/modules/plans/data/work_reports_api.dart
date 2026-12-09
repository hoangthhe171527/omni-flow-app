import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../tasks/tasks_domain.dart';
import '../domain/work_reports.dart';
import '../domain/workshop_reports.dart';

/// Lời gọi API của nhóm Báo cáo + Cài đặt của ứng dụng Công việc (VIEC-8).
///
/// Nguồn route (quyền, middleware):
/// - `GET /tasks` (`tasks.read`) — cả tập việc cho "Tổng hợp việc".
/// - `GET /tasks/points/report?month=` (`tasks.read`; không quản lý mọi kế
///   hoạch thì chỉ dòng của mình), `PUT /tasks/points/targets`
///   (`tasks.projects.manage.all`) — `Tasks/Interfaces/routes.php`.
/// - `GET /kho/workshop/productivity` (`kho.read`; tiền chỉ với `kho.cost`).
/// - `GET /kho/workshop/allocation` (`kho.cost` + xem kỳ lương); `PUT
///   …/options`, `POST …/{YYYY-MM}/lock|unlock` (`hr.payroll.lock`, cả ba có
///   middleware `idempotency`) — `Kho/Interfaces/routes.php`.
/// - `GET /tenant/settings` (`system_options.read`), `PATCH /tenant/settings`
///   (`system_options.write`; nhánh `workshop` cần thêm
///   `tenant.tenants.update`) — `Tenant/Interfaces/routes.php`.
class WorkReportsApi {
  WorkReportsApi(this._client, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _client;
  final IdempotencyKeys _keys;

  /// Trần trang khi kéo cả tập việc (như `useTasksListAll` của web).
  static const maxPages = 20;

  Future<Map<String, dynamic>> _idem(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final res = await _keys.run(
      IdempotencyKeys.signature(method, path, body),
      (headers) => _client.send(method, path, body: body, headers: headers),
    );
    return res.object;
  }

  /// Mọi việc đang hoạt động (một dự án khi có [projectId]). Trả kèm cờ
  /// "chưa đủ" khi chạm [maxPages] (web `TruncatedBanner`).
  Future<({List<Task> tasks, bool truncated, int total})> allTasks({
    String? projectId,
  }) async {
    final all = <Task>[];
    var page = 1;
    var truncated = false;
    var total = 0;
    while (true) {
      final res = await _client.get(
        '/tasks',
        query: {
          'project_id': ?projectId,
          'page': page,
          'per_page': AppConfig.maxPerPage,
        },
      );
      all.addAll(res.list.map(Task.fromJson));
      final p = res.pagination;
      total = p?.total ?? all.length;
      if (p == null || !p.hasMore || p.nextPage <= page) break;
      if (page >= maxPages) {
        truncated = true;
        break;
      }
      page = p.nextPage;
    }
    return (tasks: all, truncated: truncated, total: total);
  }

  Future<PointsReport> pointsReport(String month) async =>
      PointsReport.fromJson(
        (await _client.get(
          '/tasks/points/report',
          query: {'month': month},
        )).object,
      );

  /// Chỉ tiêu điểm tháng của MỘT người (`null` = xoá chỉ tiêu). 422
  /// `items.0.target_points` khi vượt trần / âm.
  Future<void> setTarget({
    required String month,
    required String userId,
    required int? target,
  }) async {
    await _client.put(
      '/tasks/points/targets',
      body: {
        'period_month': month,
        'items': [
          {'user_id': userId, 'target_points': target},
        ],
      },
    );
  }

  Future<ProductivityReport> productivity() async =>
      ProductivityReport.fromJson(
        (await _client.get('/kho/workshop/productivity')).object,
      );

  Future<AllocView> allocation(String month) async => AllocView.fromJson(
    (await _client.get(
      '/kho/workshop/allocation',
      query: {'month': month},
    )).object,
  );

  /// Lưu cách chia — áp cho MỌI tháng chưa chốt (API lưu chung một cách
  /// chia, kiem-dinh A32). 422 `cats` khi có nhóm không còn.
  Future<AllocOptions> saveAllocOptions(AllocOptions opt) async =>
      AllocOptions.fromJson(
        await _idem('PUT', '/kho/workshop/allocation/options', opt.toJson()),
      );

  /// Chốt phân bổ [month] (`YYYY-MM`). Đã chốt → 409 lời API.
  Future<AllocView> lockAllocation(String month) async => AllocView.fromJson(
    await _idem('POST', '/kho/workshop/allocation/$month/lock'),
  );

  Future<AllocView> unlockAllocation(String month) async => AllocView.fromJson(
    await _idem('POST', '/kho/workshop/allocation/$month/unlock'),
  );

  /// `tenant.settings` của công ty.
  Future<Map<String, dynamic>> tenantSettings() async =>
      (await _client.get('/tenant/settings')).object.child('settings');

  /// Lưu bảng mốc bằng ĐỒNG (`settings.workshop.bonus_tiers_vnd`, như web
  /// `BonusTiersSection`). 422 `settings.workshop.bonus_tiers_vnd.<mốc>`.
  Future<Map<String, dynamic>> saveBonusTiers(Map<String, int> tiers) async =>
      (await _client.patch(
        '/tenant/settings',
        body: {
          'settings': {
            'workshop': {'bonus_tiers_vnd': tiers},
          },
        },
      )).object.child('settings');
}

extension on Map<String, dynamic> {
  Map<String, dynamic> child(String key) {
    final v = this[key];
    return v is Map ? v.cast<String, dynamic>() : const {};
  }
}

final workReportsApiProvider = Provider<WorkReportsApi>(
  (ref) => WorkReportsApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  ),
);
