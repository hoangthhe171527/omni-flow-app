import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../domain/pay_items.dart';

/// Khoản lương (`/hr/payroll-items*`, quyền `hr.settings.manage`, cờ
/// `hr_payroll`) + danh sách bộ phận để "Giao cho nhóm". Bộ phận đọc thẳng
/// `/org-units` ở đây vì module `plans` (chủ màn Cơ cấu tổ chức) đã phụ thuộc
/// `hr` — import ngược sẽ thành vòng.
class PayItemsApi {
  PayItemsApi(this._client);

  final ApiClient _client;

  static const _maxPages = 20;

  Future<List<PayItem>> items() async => [
    for (final j in (await _client.get('/hr/payroll-items')).list)
      PayItem.fromJson(j),
  ];

  /// Tạo (`id` null) hoặc sửa. Khoản hệ thống: API bỏ qua `calc`, `kind`.
  Future<PayItem> save(String? id, Map<String, dynamic> body) async =>
      PayItem.fromJson(
        (id == null
                ? await _client.post('/hr/payroll-items', body: body)
                : await _client.put(
                    '/hr/payroll-items/${Uri.encodeComponent(id)}',
                    body: body,
                  ))
            .object,
      );

  Future<void> delete(String id) =>
      _client.delete('/hr/payroll-items/${Uri.encodeComponent(id)}');

  /// Người đang làm + mức riêng trong hồ sơ lương (trần 1000 người).
  Future<List<PayPerson>> people() async => [
    for (final j in _peopleOf(
      (await _client.get('/hr/payroll-items/allowances')).object,
    ))
      PayPerson.fromJson(j),
  ];

  static List<Map<String, dynamic>> _peopleOf(Map<String, dynamic> o) =>
      (o['people'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();

  /// Tính thử tháng vừa qua với bộ khoản [items] (null = bộ đang lưu).
  Future<PayPreview> preview([List<Map<String, dynamic>>? items]) async =>
      PayPreview.fromJson(
        (await _client.post(
          '/hr/payroll-items/preview',
          body: items == null ? const {} : {'items': items},
        )).object,
      );

  /// Bộ phận đang hoạt động (phân trang tới hết, trần [_maxPages]).
  Future<List<PayUnit>> units() async {
    final all = <PayUnit>[];
    var page = 1;
    while (page <= _maxPages) {
      final r = await _client.get(
        '/org-units',
        query: {'page': page, 'per_page': AppConfig.maxPerPage},
      );
      for (final j in r.list) {
        if ((j['status'] ?? 'active') != 'archived') {
          all.add(PayUnit.fromJson(j));
        }
      }
      final p = r.pagination;
      if (p == null || !p.hasMore || p.nextPage <= page) break;
      page = p.nextPage;
    }
    return all;
  }
}

final payItemsApiProvider = Provider<PayItemsApi>(
  (ref) => PayItemsApi(ref.watch(apiClientProvider)),
);
