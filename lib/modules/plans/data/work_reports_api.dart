import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../domain/workshop_reports.dart';

/// Lời gọi API của nhóm Báo cáo + Cài đặt của ứng dụng Công việc (VIEC-8).
///
/// Nguồn route (quyền, middleware):
/// - `GET /kho/workshop/productivity` (`kho.read`; tiền chỉ với `kho.cost`).
/// - `GET /kho/workshop/allocation` (`kho.cost` + xem kỳ lương); `PUT
///   …/options`, `POST …/{YYYY-MM}/lock|unlock` (`hr.payroll.lock`, cả ba có
///   middleware `idempotency`) — `Kho/Interfaces/routes.php`.
class WorkReportsApi {
  WorkReportsApi(this._client, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _client;
  final IdempotencyKeys _keys;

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
}

final workReportsApiProvider = Provider<WorkReportsApi>(
  (ref) => WorkReportsApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  ),
);
