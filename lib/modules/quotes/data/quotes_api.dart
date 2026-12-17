import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/json.dart';
import '../domain/quote.dart';

final quotesApiProvider = Provider<QuotesApi>(
  (ref) => QuotesApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  ),
);

/// Client `/quotes/*`. Soạn báo giá mới đi từ tấm Bán của Kho.
class QuotesApi {
  QuotesApi(this._api, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _api;
  final IdempotencyKeys _keys;

  static String _path(String id, [String tail = '']) =>
      '/quotes/${Uri.encodeComponent(id)}$tail';

  Future<Paged<Quote>> list({
    QuoteStatus? status,
    String? search,
    int page = 1,
    int perPage = 50,
  }) async {
    final res = await _api.get(
      '/quotes',
      query: {
        'status': ?status?.name,
        'search': ?search,
        'sort': 'created_at',
        'sort_dir': 'desc',
        'page': page,
        'per_page': perPage,
      },
    );
    return Paged(
      items: [for (final j in res.list) Quote.fromJson(j)],
      pagination: res.pagination ?? const ApiPagination.empty(),
    );
  }

  Future<Quote> get(String id) async =>
      Quote.fromJson((await _api.get(_path(id))).object);

  Future<Quote> update(String id, Map<String, Object?> body) async =>
      Quote.fromJson((await _api.put(_path(id), body: body)).object);

  Future<Quote> create(Map<String, Object?> body) async =>
      Quote.fromJson((await _once('/quotes', body)).object);

  /// Khách đồng ý (chỉ từ Đã gửi).
  Future<Quote> approve(String id) async =>
      Quote.fromJson((await _once(_path(id, '/approve'))).object);

  Future<Quote> reject(String id, String reason) async => Quote.fromJson(
    (await _api.post(_path(id, '/reject'), body: {'reason': reason})).object,
  );

  Future<void> delete(String id) => _api.delete(_path(id));

  /// Lên đơn: giữ đúng món, giá, VAT. `created: false` = cơ hội của báo giá đã
  /// có đơn, máy chủ trả đơn đó. Hàng nhiều lô thì mỗi lô một đơn.
  Future<({List<String> orderIds, bool created})> convert(String id) async {
    final o = (await _once(_path(id, '/convert-to-order'))).object;
    final ids = o.strList('order_ids');
    return (
      orderIds: ids.isEmpty ? [o.strOr('order_id', '')] : ids,
      created: o.flag('order_created', fallback: true),
    );
  }

  /// Bấm lại khi lượt trước chưa có câu trả lời dùng chung khoá chống lặp.
  Future<ApiEnvelope> _once(String path, [Map<String, Object?>? body]) =>
      _keys.run(
        IdempotencyKeys.signature('POST', path, body),
        (headers) => _api.send('POST', path, body: body, headers: headers),
      );
}
