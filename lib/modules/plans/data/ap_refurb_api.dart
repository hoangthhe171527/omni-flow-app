import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../domain/ap_refurb.dart';

/// Đàn cơ theo tiến độ — lời gọi API (omni-flow-api `ApRefurbController`,
/// routes `modules/Tasks/Interfaces/routes.php`, PR #322).
class ApRefurbApi {
  ApRefurbApi(this._client, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _client;
  final IdempotencyKeys _keys;

  /// `GET /tasks/ap` — mọi cây chưa xác nhận + đã xác nhận 30 ngày gần nhất,
  /// kèm số đếm từng chặng.
  Future<ApBoard> board() async {
    final res = await _client.get('/tasks/ap');
    return ApBoard.fromJson(res.raw);
  }

  /// `GET /tasks/ap/older?page=` — cây xác nhận cũ hơn 30 ngày, theo trang.
  Future<({List<ApRow> rows, int total})> older({int page = 1}) async {
    final res = await _client.get(
      '/tasks/ap/older',
      query: {'page': page, 'per_page': 50},
    );
    final meta = res.raw['meta'];
    return (
      rows: res.list.map(ApRow.fromJson).toList(),
      total: meta is Map && meta['total'] is num
          ? (meta['total'] as num).toInt()
          : 0,
    );
  }

  /// `POST /tasks/ap` — việc mới vào Chưa làm, việc con theo mẫu của bảng;
  /// khách (không bắt buộc) là id trong danh sách khách Bán hàng.
  Future<String> create({
    required String title,
    String? customerId,
    List<String> assigneeIds = const [],
  }) async {
    final res = await _client.post(
      '/tasks/ap',
      body: {
        'title': title.trim(),
        'customer_id': customerId == null || customerId.isEmpty
            ? null
            : customerId,
        if (assigneeIds.isNotEmpty) 'assignee_ids': assigneeIds,
      },
    );
    final data = res.raw['data'];
    return data is Map ? '${data['id'] ?? ''}' : '';
  }

  /// `POST /tasks/ap/confirm` (middleware `idempotency`): bấm lại khi lượt
  /// trước chưa có trả lời dùng lại khoá.
  Future<ApConfirmResult> confirm(List<String> taskIds) async {
    const path = '/tasks/ap/confirm';
    final body = {'task_ids': taskIds};
    final res = await _keys.run(
      IdempotencyKeys.signature('POST', path, body),
      (headers) => _client.send('POST', path, body: body, headers: headers),
    );
    final meta = res.raw['meta'];
    final m = meta is Map
        ? meta.cast<String, dynamic>()
        : const <String, dynamic>{};
    final skipped = m['skipped'] is List ? (m['skipped'] as List) : const [];
    return (
      confirmed: m['confirmed'] is num ? (m['confirmed'] as num).toInt() : 0,
      skippedReasons: skipped
          .whereType<Map>()
          .map((e) => '${e['reason'] ?? ''}')
          .toList(),
      kpiCounted: m['kpi_counted'] is bool ? m['kpi_counted'] as bool : null,
      kpiReason: m['kpi_reason'] is String ? m['kpi_reason'] as String : null,
    );
  }

  /// `POST /tasks/{id}/ap/reopen` — cây về cột theo tiến độ, việc con mở khoá.
  Future<void> reopen(String taskId, {String reason = ''}) => _client.post(
    '/tasks/${pathSegment(taskId)}/ap/reopen',
    body: {if (reason.trim().isNotEmpty) 'reason': reason.trim()},
  );

  /// `PATCH /tasks/{id}/ap` {customer_id} — khách trong danh sách khách Bán
  /// hàng; null / rỗng = bỏ chọn. Cây thuộc đơn → 422 `customer_from_order`.
  Future<void> setCustomer(String taskId, String? customerId) => _client.patch(
    '/tasks/${pathSegment(taskId)}/ap',
    body: {
      'customer_id': customerId == null || customerId.isEmpty
          ? null
          : customerId,
    },
  );
}

final apRefurbApiProvider = Provider<ApRefurbApi>(
  (ref) => ApRefurbApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  ),
);
