import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../domain/ep_refurb.dart';

/// Tân trang đàn điện — lời gọi API (omni-flow-api `omni-flow-docs/api/TNP_TAN_TRANG_DAN_DIEN.md` §3).
class EpRefurbApi {
  EpRefurbApi(this._client);

  final ApiClient _client;

  /// `GET /tasks/ep?scope=open|done` — dòng việc + số đếm cho thanh lọc và dải KPI.
  Future<EpList> list({bool done = false}) async {
    final res = await _client.get(
      '/tasks/ep',
      query: {'scope': done ? 'done' : 'open'},
    );
    final meta = res.raw['meta'];
    final counts = meta is Map ? meta['counts'] : null;
    return EpList(
      rows: res.list.map(EpRow.fromJson).toList(),
      counts: EpCounts.fromJson(
        counts is Map ? counts.cast<String, dynamic>() : const {},
      ),
    );
  }

  /// Thợ đánh dấu / ghi chú; admin đổi yêu cầu.
  Future<void> update(
    String taskId, {
    EpMark? mark,
    String? note,
    EpRequest? request,
  }) => _client.patch(
    '/tasks/${pathSegment(taskId)}/ep',
    body: {
      if (mark != null) 'mark': mark.name,
      'note': ?note,
      if (request != null) 'request': request.name,
    },
  );

  /// Admin duyệt cây đã xong, hoặc xác nhận cờ Lỗi / Không thấy (Đợt 3b
  /// DD-03, `meta.flag_confirmed`); trả số cây mỗi loại và lý do bị bỏ qua.
  Future<EpConfirmResult> confirm(List<String> taskIds) async {
    final res = await _client.post(
      '/tasks/ep/confirm',
      body: {'task_ids': taskIds},
    );
    final meta = res.raw['meta'];
    final m = meta is Map
        ? meta.cast<String, dynamic>()
        : const <String, dynamic>{};
    final skipped = m['skipped'] is List ? (m['skipped'] as List) : const [];
    return (
      confirmed: m['confirmed'] is num ? (m['confirmed'] as num).toInt() : 0,
      flagConfirmed: m['flag_confirmed'] is num
          ? (m['flag_confirmed'] as num).toInt()
          : 0,
      skippedReasons: skipped
          .whereType<Map>()
          .map((e) => '${e['reason'] ?? ''}')
          .toList(),
    );
  }

  /// `GET /tasks/ep/kpi` — dải KPI đội (tiền chỉ trả cho quản lý).
  Future<EpKpi> kpi() async {
    final res = await _client.get('/tasks/ep/kpi');
    final data = res.raw['data'];
    return EpKpi.fromJson(
      data is Map ? data.cast<String, dynamic>() : const {},
    );
  }

  /// Khách báo lỗi do tân trang → `customer_defect` trong KPI đội tháng này.
  Future<void> defect(String taskId, String note) => _client.post(
    '/tasks/${pathSegment(taskId)}/ep/defect',
    body: {'note': note},
  );

  /// Mở lại cây đã duyệt. Lý do không bắt buộc từ Đợt 3b (DD-20): trống thì
  /// không gửi; có thì API ghi chú thành "Sửa lại: …".
  Future<void> reopen(String taskId, String reason) => _client.post(
    '/tasks/${pathSegment(taskId)}/ep/reopen',
    body: {if (reason.trim().isNotEmpty) 'reason': reason.trim()},
  );

  /// Ảnh hoàn thành = tệp ảnh đính vào việc.
  Future<void> addPhoto(String taskId, String filePath) => _client.upload(
    '/tasks/${pathSegment(taskId)}/attachments',
    field: 'file',
    filePath: filePath,
  );
}

final epRefurbApiProvider = Provider<EpRefurbApi>(
  (ref) => EpRefurbApi(ref.watch(apiClientProvider)),
);
