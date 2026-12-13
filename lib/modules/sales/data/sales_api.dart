import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../domain/sales_process.dart';
import '../domain/sales_summary.dart';
import '../domain/sales_todo.dart';

/// `GET /sales/summary`, `GET /sales/todo`, `GET /sales/process` (Bán hàng mới Đợt 3, API #318) và
/// duyệt đơn. Lỗi đi theo RFC 9457 → [AppException] ở tầng mạng.
class SalesApi {
  SalesApi(this._client, this._keys);

  final ApiClient _client;
  final IdempotencyKeys _keys;

  /// Tổng quan bán hàng của tháng [month] (`yyyy-MM`). [userId] null = cả
  /// phạm vi người xem; có = chi tiết một người (chuỗi 6 tháng + đơn gần đây
  /// của người đó).
  Future<SalesSummary> summary(String month, {String? userId}) async {
    final res = await _client.get(
      '/sales/summary',
      query: {'month': month, 'user_id': ?userId},
    );
    return SalesSummary.fromJson(res.object);
  }

  /// [userId] null = cả phạm vi người xem (chính mình, hoặc cả đội khi có
  /// quyền xem đội).
  Future<SalesTodo> todo({String? userId}) async {
    final res = await _client.get('/sales/todo', query: {'user_id': ?userId});
    return SalesTodo.fromJson(res.object);
  }

  Future<SalesProcess> process() async =>
      SalesProcess.fromJson((await _client.get('/sales/process')).object);

  /// Duyệt = chốt đơn (`PATCH /orders/{id}/status` `{status: processing}`),
  /// cùng luồng với nút Chốt đơn của chi tiết đơn (web `ApproveDialog`).
  /// Route có `idempotency`: bấm lại sau khi mất mạng dùng lại khoá cũ.
  Future<void> approve(String orderId) {
    final path = '/orders/${pathSegment(orderId)}/status';
    const body = {'status': 'processing'};
    return _keys.run(
      IdempotencyKeys.signature('PATCH', path, body),
      (headers) => _client.send('PATCH', path, body: body, headers: headers),
    );
  }
}

final salesApiProvider = Provider<SalesApi>(
  (ref) => SalesApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  ),
);
