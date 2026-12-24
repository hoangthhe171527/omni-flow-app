import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../domain/ep_refurb.dart';

/// Tân trang đàn điện — lời gọi API (omni-flow-api `omni-flow-docs/api/TNP_TAN_TRANG_DAN_DIEN.md` §3,
/// routes `modules/Tasks/Interfaces/routes.php:50-70`).
class EpRefurbApi {
  EpRefurbApi(this._client, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _client;
  final IdempotencyKeys _keys;

  /// `GET /tasks/ep?scope=open|done` — dòng việc + số đếm cho thanh lọc; mã
  /// kế hoạch hệ thống (`meta.project_id`) cho thanh KPI bảng.
  Future<EpList> list({bool done = false}) =>
      _listScope(done ? 'done' : 'open');

  /// `GET /tasks/ep?scope=archived` — cây đã lưu trữ (tạm ẩn khỏi danh sách cần làm).
  Future<EpList> listArchived() => _listScope('archived');

  Future<EpList> _listScope(String scope) async {
    final res = await _client.get('/tasks/ep', query: {'scope': scope});
    final meta = res.raw['meta'];
    final counts = meta is Map ? meta['counts'] : null;
    return EpList(
      projectId: meta is Map ? '${meta['project_id'] ?? ''}' : '',
      rows: res.list.map(EpRow.fromJson).toList(),
      counts: EpCounts.fromJson(
        counts is Map ? counts.cast<String, dynamic>() : const {},
      ),
    );
  }

  /// Thợ đánh dấu / ghi chú; admin đổi yêu cầu (`PATCH /tasks/{id}/ep`).
  /// `mark` gửi đúng tên API: `todo` | `ready` | `error` | `missing`.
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
  /// Route có middleware `idempotency` (`routes.php:57`): gửi
  /// `Idempotency-Key` — bấm lại khi lượt trước chưa có trả lời dùng lại khoá.
  Future<EpConfirmResult> confirm(List<String> taskIds) async {
    const path = '/tasks/ep/confirm';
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
      flagConfirmed: m['flag_confirmed'] is num
          ? (m['flag_confirmed'] as num).toInt()
          : 0,
      skippedReasons: skipped
          .whereType<Map>()
          .map((e) => '${e['reason'] ?? ''}')
          .toList(),
    );
  }

  /// `GET /tasks/ep/candidates?q=&limit=` — cây đàn điện trong kho cho "Tạo
  /// việc" (chỉ quản lý; không cần quyền Kho / Đơn).
  Future<List<EpCandidate>> candidates(String q) async {
    final res = await _client.get(
      '/tasks/ep/candidates',
      query: {if (q.trim().isNotEmpty) 'q': q.trim(), 'limit': 200},
    );
    return res.list.map(EpCandidate.fromJson).toList();
  }

  /// `POST /tasks/ep/from-units` — mỗi cây một việc, kèm yêu cầu từng cây
  /// (`requests[unit_id]`) và yêu cầu mặc định.
  Future<EpCreateResult> fromUnits(
    Map<String, EpRequest> units,
    EpRequest defaultRequest,
  ) async {
    final res = await _client.post(
      '/tasks/ep/from-units',
      body: {
        'unit_ids': units.keys.toList(),
        'requests': {for (final e in units.entries) e.key: e.value.name},
        'default_request': defaultRequest.name,
      },
    );
    final meta = res.raw['meta'];
    final m = meta is Map
        ? meta.cast<String, dynamic>()
        : const <String, dynamic>{};
    int n(String k) => m[k] is List ? (m[k] as List).length : 0;
    return EpCreateResult(
      created: m['created'] is num ? (m['created'] as num).toInt() : 0,
      taskIds: [for (final t in res.list) '${t['id'] ?? ''}'],
      skipped: n('skipped'),
      notElectric: n('not_electric'),
      noRefurb: n('no_refurb'),
      notInStock: n('not_in_stock'),
      confirmed: n('confirmed'),
    );
  }

  /// `POST /tasks/ep` — tạo việc Tân trang đàn điện thủ công (không cần chọn
  /// sẵn cây trong Kho, khớp Web `ep-create-dialog.tsx`).
  Future<String> createManual({
    required String title,
    String? serial,
    String? color,
    required EpRequest request,
    String? customerId,
    String? dueDate,
    String? note,
  }) async {
    final res = await _client.post(
      '/tasks/ep',
      body: {
        'title': title.trim(),
        'serial': (serial ?? '').trim().isEmpty ? null : serial!.trim(),
        'color': (color ?? '').trim().isEmpty ? null : color!.trim(),
        'request': request.name,
        'customer_id': (customerId ?? '').trim().isEmpty
            ? null
            : customerId!.trim(),
        'due_date': (dueDate ?? '').trim().isEmpty ? null : dueDate!.trim(),
        'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
      },
    );
    return '${res.object['id'] ?? ''}';
  }

  /// Hẹn giao = hạn của việc (`PUT /tasks/{id}` {due_date}); null = bỏ hạn.
  Future<void> setDue(String taskId, String? dueDate) =>
      _client.put('/tasks/${pathSegment(taskId)}', body: {'due_date': dueDate});

  /// Thứ tự ưu tiên (`PUT /tasks/{id}` {order}).
  Future<void> move(String taskId, double position) =>
      _client.put('/tasks/${pathSegment(taskId)}', body: {'order': position});

  /// Lưu trữ / Bỏ lưu trữ việc (`PUT /tasks/{id}` {archived}).
  Future<void> setArchived(String taskId, bool archived) => _client.put(
    '/tasks/${pathSegment(taskId)}',
    body: {'archived': archived},
  );

  /// Bỏ khỏi danh sách = xoá việc (vào thùng rác).
  Future<void> remove(String taskId) =>
      _client.delete('/tasks/${pathSegment(taskId)}');

  /// Hoàn tác "Bỏ khỏi danh sách".
  Future<void> restore(String taskId) =>
      _client.post('/tasks/${pathSegment(taskId)}/restore');

  /// Lịch sử của cây: các dòng `ep_*` trong `activity` của `GET /tasks/{id}`,
  /// mới nhất trước.
  Future<List<EpHistoryEntry>> history(String taskId) async {
    final res = await _client.get('/tasks/${pathSegment(taskId)}');
    final data = res.raw['data'];
    final act = data is Map ? data['activity'] : null;
    final out = <EpHistoryEntry>[
      if (act is List)
        for (final a in act.whereType<Map>())
          ?EpHistoryEntry.fromJson(a.cast<String, dynamic>()),
    ];
    return out.reversed.toList();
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
  (ref) => EpRefurbApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  ),
);
