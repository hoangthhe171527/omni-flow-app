import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/json.dart';
import '../../inventory/inventory.dart' show KhoFile;
import '../domain/warranty.dart';

final warrantyApiProvider = Provider<WarrantyApi>(
  (ref) => WarrantyApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  ),
);

/// Client `/kho/warranty/*`.
class WarrantyApi {
  WarrantyApi(this._api, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _api;
  final IdempotencyKeys _keys;

  static const _base = '/kho/warranty';

  static String _claim(String id, [String tail = '']) =>
      '$_base/claims/${Uri.encodeComponent(id)}$tail';

  Future<WarrantySummary> summary() async =>
      WarrantySummary.fromJson((await _api.get('$_base/summary')).object);

  Future<Paged<WarrantyUnit>> units({
    UnitTab tab = UnitTab.all,
    String? search,
    String? customerId,
    int page = 1,
    int perPage = 50,
  }) async => _page(
    await _api.get(
      '$_base/units',
      query: {
        'state': tab.wire,
        'search': ?_text(search),
        'customer_id': ?customerId,
        'page': page,
        'per_page': perPage,
      },
    ),
    WarrantyUnit.fromJson,
  );

  Future<Paged<WarrantyClaim>> claims({
    ClaimTab tab = ClaimTab.all,
    String? search,
    String? assigneeId,
    String? unitId,
    String? orderId,
    int page = 1,
    int perPage = 50,
  }) async => _page(
    await _api.get(
      '$_base/claims',
      query: {
        'status': tab.wire,
        'search': ?_text(search),
        'assignee_id': ?assigneeId,
        'unit_id': ?unitId,
        'order_id': ?orderId,
        'page': page,
        'per_page': perPage,
      },
    ),
    WarrantyClaim.fromJson,
  );

  Future<WarrantyClaimDetail> claim(String id) async =>
      WarrantyClaimDetail.fromJson((await _api.get(_claim(id))).object);

  Future<List<Technician>> technicians() async => [
    for (final j in (await _api.get('$_base/technicians')).list)
      Technician.fromJson(j),
  ];

  Future<WarrantyClaimDetail> open({
    required String unitId,
    required String description,
    List<KhoFile> files = const [],
    int? charge,
    String? outOfScopeReason,
  }) => _once('$_base/claims', {
    'unit_id': unitId,
    'description': description,
    'files': [for (final f in files) f.toJson()],
    'customer_charge': ?charge,
    if (outOfScopeReason != null && outOfScopeReason.trim().isNotEmpty)
      'out_of_scope_reason': outOfScopeReason.trim(),
  });

  /// Lệnh trên một yêu cầu: [action] là `assign`, `complete`, `reject`,
  /// `reopen`, `collect` hoặc `pay-fee`.
  Future<WarrantyClaimDetail> run(
    WarrantyClaim claim,
    String action,
    Map<String, Object?> body,
  ) => _once(_claim(claim.id, '/$action'), {'rev': claim.rev, ...body});

  /// Bấm lại khi lượt trước chưa có câu trả lời dùng chung khoá chống lặp.
  Future<WarrantyClaimDetail> _once(String path, Map<String, Object?> body) =>
      _keys.run(
        IdempotencyKeys.signature('POST', path, body),
        (headers) async => WarrantyClaimDetail.fromJson(
          (await _api.send('POST', path, body: body, headers: headers)).object,
        ),
      );

  static String? _text(String? q) {
    final t = q?.trim() ?? '';
    return t.isEmpty ? null : t;
  }

  /// Danh sách Bảo hành trả `meta {page, per_page, total, last_page}`.
  static Paged<T> _page<T>(
    ApiEnvelope res,
    T Function(Map<String, dynamic>) of,
  ) {
    final meta = res.raw.child('meta');
    return Paged(
      items: [for (final j in res.list) of(j)],
      pagination: ApiPagination(
        currentPage: meta.intOr('page', 1),
        lastPage: meta.intOr('last_page', 1),
        perPage: meta.intOr('per_page'),
        total: meta.intOr('total'),
      ),
      counts: res.raw.countMap('counts'),
    );
  }
}
