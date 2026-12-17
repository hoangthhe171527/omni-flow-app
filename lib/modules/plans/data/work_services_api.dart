import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../../../core/utils/json.dart';
import '../domain/loose_tasks.dart';
import '../domain/work_deliveries.dart';
import '../domain/work_services.dart';

/// Lời gọi API của Việc lẻ, Phiếu dịch vụ, Giao hàng và lắp đặt (VIEC-4).
///
/// Nguồn: `omni-flow-api/modules/Kho/Interfaces/routes.php:75-91`
/// (`KhoServiceController`), `modules/Tasks/Interfaces/routes.php:46-49`
/// (`SystemProjectController`). Mọi route ghi của phiếu dịch vụ và chuyến
/// giao có middleware `idempotency` → gửi `Idempotency-Key` (một khoá cho một
/// lượt gửi; bấm lại khi lượt trước chưa có trả lời dùng lại khoá).
class WorkServicesApi {
  WorkServicesApi(this._client, [IdempotencyKeys? keys])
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

  // ---------------- Việc lẻ ----------------

  /// Kế hoạch hệ thống "Việc lẻ" (`GET /tasks/loose/project`, `tasks.read`):
  /// server lấy hoặc tạo một lần mỗi công ty.
  Future<String> loosePlanId() async =>
      (await _client.get('/tasks/loose/project')).object.strOr('id', '');

  /// Bốn ô đầu màn (`GET /tasks/loose/summary`).
  Future<LooseSummary> looseSummary() async =>
      LooseSummary.fromJson((await _client.get('/tasks/loose/summary')).object);

  /// Tạo việc lẻ (`POST /tasks`, thân [looseCreateBody]). Trả id việc.
  Future<String> createLooseTask(Map<String, Object?> body) async =>
      (await _client.post('/tasks', body: body)).object.strOr('id', '');

  // ---------------- Phiếu dịch vụ ----------------

  /// `GET /kho/services?tab&q&page` — một trang 50 phiếu + ô số + người làm +
  /// quyền.
  Future<ServicePage> services({
    required ServiceTab tab,
    String q = '',
    int page = 1,
  }) async {
    final res = await _client.get(
      '/kho/services',
      query: {
        'tab': tab.wire,
        if (q.trim().isNotEmpty) 'q': q.trim(),
        'page': page,
        'per_page': 50,
      },
    );
    return ServicePage.fromRaw(res.raw);
  }

  /// `GET /kho/services/{id}` — phiếu kèm vật tư (chỉ với `kho.cost`).
  Future<ServiceTicket> service(String id) async => ServiceTicket.fromJson(
    (await _client.get('/kho/services/${pathSegment(id)}')).object,
  );

  /// Tạo phiếu (`POST /kho/services`, `work.services`, `idempotency`).
  Future<ServiceTicket> createService(Map<String, Object?> body) async =>
      ServiceTicket.fromJson(await _idem('POST', '/kho/services', body));

  /// Sửa phiếu (`PUT /kho/services/{id}`, `idempotency`). 409 = phiếu vừa bị
  /// người khác đổi.
  Future<ServiceTicket> updateService(
    String id,
    Map<String, Object?> body,
  ) async => ServiceTicket.fromJson(
    await _idem('PUT', '/kho/services/${pathSegment(id)}', body),
  );

  /// Thu tiền (`POST /kho/services/{id}/collect`, `work.services.manage`,
  /// `idempotency`): một lần đủ phí. 422 theo ô `account_id` / `date` (tháng
  /// đã khoá sổ).
  Future<ServiceTicket> collect(
    String id, {
    required String accountId,
    required String date,
  }) async => ServiceTicket.fromJson(
    await _idem('POST', '/kho/services/${pathSegment(id)}/collect', {
      'account_id': accountId,
      'date': date,
    }),
  );

  /// Xoá phiếu (`DELETE /kho/services/{id}`, `work.services.manage`,
  /// `idempotency`). Đã thu / đã xuất vật tư → 409 kèm câu của API.
  Future<void> deleteService(String id) async {
    final path = '/kho/services/${pathSegment(id)}';
    await _keys.run(
      IdempotencyKeys.signature('DELETE', path),
      (headers) => _client.send('DELETE', path, headers: headers),
    );
  }

  /// Tài khoản nhận tiền (`GET /kho/money-accounts`).
  Future<List<WorkMoneyAccount>> moneyAccounts() async => (await _client.get(
    '/kho/money-accounts',
  )).list.map(WorkMoneyAccount.fromJson).toList();

  /// Tháng đã khoá sổ (`GET /kho/meta` `locked_through`, cần `kho.read`).
  Future<String?> lockedThrough() async =>
      (await _client.get('/kho/meta')).object.str('locked_through');

  // ---------------- Giao hàng và lắp đặt ----------------

  /// `GET /kho/deliveries?tab&page` — đơn chờ giao / đã giao 14 ngày + ô số +
  /// nhà xe + quyền. `by_batch`: đơn chia đợt ra mỗi đợt một dòng.
  Future<DeliveryPage> deliveries({
    required DeliveryTab tab,
    int page = 1,
  }) async {
    final res = await _client.get(
      '/kho/deliveries',
      query: {'tab': tab.wire, 'page': page, 'per_page': 50, 'by_batch': 1},
    );
    return DeliveryPage.fromRaw(res.raw);
  }

  /// Lưu chuyến (`PUT /kho/deliveries/{orderId}`, `work.deliveries`,
  /// `idempotency`): cước > 0 tự ghi Sổ chi phí. 422 theo ô (`date` khi khoá
  /// sổ, `fare` khi về 0 sau khi đã ghi).
  Future<void> saveDelivery(String orderId, Map<String, Object?> body) =>
      _idem('PUT', '/kho/deliveries/${pathSegment(orderId)}', body);

  /// Danh sách nhà xe (`PUT /kho/delivery-carriers`,
  /// `work.deliveries.manage`). Trả danh sách đã lưu.
  Future<List<String>> saveCarriers(List<String> carriers) async {
    final res = await _client.put(
      '/kho/delivery-carriers',
      body: {'carriers': carriers},
    );
    final data = res.raw['data'];
    return data is List
        ? [
            for (final x in data)
              if (x is String) x,
          ]
        : carriers;
  }
}

final workServicesApiProvider = Provider<WorkServicesApi>(
  (ref) => WorkServicesApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  ),
);
