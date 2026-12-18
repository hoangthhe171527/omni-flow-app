import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../domain/sales_process.dart';
import '../domain/sales_summary.dart';
import '../domain/sales_today.dart';
import '../domain/sales_todo.dart';

/// `GET /sales/summary`, `GET /sales/todo`, `GET /sales/process` (Bán hàng mới Đợt 3, API #318). Lỗi đi theo RFC 9457 → [AppException] ở tầng mạng.
class SalesApi {
  SalesApi(this._client);

  final ApiClient _client;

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

  /// `GET /sales/today` (Bản Chính 6B): khối Hôm nay + hàng đợi việc của Tổng
  /// quan, một lượt gọi. [userId] null = cả phạm vi người xem.
  Future<SalesToday> today({String? userId}) async {
    final res = await _client.get('/sales/today', query: {'user_id': ?userId});
    return SalesToday.fromJson(res.object);
  }

  Future<SalesProcess> process() async =>
      SalesProcess.fromJson((await _client.get('/sales/process')).object);
}

final salesApiProvider = Provider<SalesApi>(
  (ref) => SalesApi(ref.watch(apiClientProvider)),
);
