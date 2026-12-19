import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/json.dart';
import '../domain/opportunity.dart';
import '../domain/pipeline_catalog.dart';

/// `POST /{id}/win` → the won opportunity and its order: the one just created
/// ([orderCreated]) or the one it already had.
typedef WinResult = ({
  Opportunity opportunity,
  String? orderId,
  bool orderCreated,
});

class OpportunitiesApi {
  OpportunitiesApi(this._client);

  static const _base = '/sales-opportunities';

  final ApiClient _client;

  /// The tenant's pipelines and their stages. An API without the endpoint
  /// (before Đợt 4) answers 404 — the app then runs on the six built-in stages
  /// rather than not at all.
  Future<PipelineCatalog> pipelines() async {
    try {
      final response = await _client.get('$_base/pipelines');
      return PipelineCatalog.fromJson(response.object);
    } on NotFoundException {
      return PipelineCatalog.legacy;
    }
  }

  /// Query of `GET /sales-opportunities` (`SalesOpportunityController::index`):
  /// `opportunity_stage` is the raw code, `pipeline` scopes it (the default
  /// pipeline also matches records with no `pipeline`), `owner=me` is the
  /// current user, `status` is OPEN / WON / LOST (no `opportunity_stage` and no
  /// `status` = every record, closed ones included).
  @visibleForTesting
  static Map<String, dynamic> listQuery({
    String? stageCode,
    String? status,
    String? pipeline,
    bool mine = false,
    String? search,
    String? customerId,
    int page = 1,
    int perPage = AppConfig.defaultPerPage,
  }) => {
    if (stageCode != null && stageCode.isNotEmpty)
      'opportunity_stage': stageCode,
    'pipeline': ?pipeline,
    'status': ?status,
    if (mine) 'owner': 'me',
    if (search != null && search.isNotEmpty) 'search': search,
    if (customerId != null && customerId.isNotEmpty) 'customer_id': customerId,
    'page': page,
    'per_page': perPage,
  };

  Future<Paged<Opportunity>> list({
    String? stageCode,
    String? status,
    String? pipeline,
    bool mine = false,
    String? search,
    String? customerId,
    int page = 1,
    int perPage = AppConfig.defaultPerPage,
  }) async {
    final response = await _client.get(
      _base,
      query: listQuery(
        stageCode: stageCode,
        status: status,
        pipeline: pipeline,
        mine: mine,
        search: search,
        customerId: customerId,
        page: page,
        perPage: perPage,
      ),
    );
    return Paged(
      items: response.list.map(Opportunity.fromJson).toList(),
      pagination: response.pagination ?? const ApiPagination.empty(),
    );
  }

  /// Query của `GET /sales-opportunities/summary`: cùng `pipeline`/`owner`/
  /// `search` với [list] (`applyListFilters` + `stringFilters`), để số và tiền
  /// khớp với danh sách đang lọc.
  @visibleForTesting
  static Map<String, dynamic> summaryQuery({
    String? pipeline,
    bool mine = false,
    String? search,
  }) => {
    'pipeline': ?pipeline,
    if (mine) 'owner': 'me',
    if (search != null && search.isNotEmpty) 'search': search,
  };

  /// Per-stage counts and totals without pulling the records. Takes the same
  /// filters as [list], so the tab counts match the columns.
  Future<PipelineSummary> summary({
    String? pipeline,
    bool mine = false,
    String? search,
  }) async {
    final response = await _client.get(
      '$_base/summary',
      query: summaryQuery(pipeline: pipeline, mine: mine, search: search),
    );
    return PipelineSummary.fromJson(response.object);
  }

  Future<Opportunity> get(String id) async {
    final response = await _client.get('$_base/${pathSegment(id)}');
    return Opportunity.fromJson(response.object);
  }

  Future<Opportunity> create(Opportunity draft) async {
    final response = await _client.post(_base, body: draft.toPayload());
    return Opportunity.fromJson(response.object);
  }

  Future<Opportunity> update(String id, Opportunity draft) async {
    final response = await _client.put(
      '$_base/${pathSegment(id)}',
      body: draft.toPayload(),
    );
    return Opportunity.fromJson(response.object);
  }

  /// Dedicated endpoint — moving a stage is not a general edit, and the server
  /// logs it to the customer timeline.
  ///
  /// Sends `opportunity_stage`, plus `lost_reason` when moving to a lost
  /// stage (Bản Chính 6A: the server answers 422 `lost_reason` without it).
  /// The server checks the code against the record's stored pipeline (422
  /// when it is not one of its stages).
  Future<Opportunity> moveStage(
    String id, {
    required String stageCode,
    String? lostReason,
  }) async {
    final response = await _client.patch(
      '$_base/${pathSegment(id)}/stage',
      body: {'opportunity_stage': stageCode, 'lost_reason': ?lostReason},
    );
    return Opportunity.fromJson(response.object);
  }

  /// Lý do khách không mua (`GET /sales-opportunities/lost-reasons`, danh mục
  /// `CRM_LOST_REASON` của công ty, đọc bằng quyền cơ hội).
  Future<List<({String code, String name})>> lostReasons() async {
    final response = await _client.get('$_base/lost-reasons');
    return [
      for (final r in response.list)
        if (r.strOr('code', '').isNotEmpty)
          (
            code: r.strOr('code', ''),
            name: r.strOr('name', r.strOr('code', '')),
          ),
    ];
  }

  Future<WinResult> markWon(String id) async {
    final response = await _client.post('$_base/${pathSegment(id)}/win');
    return parseWin(response.object);
  }

  /// Nạp cơ hội vào giỏ Tạo đơn (`POST /sales-opportunities/{id}/to-draft`, Wave 2).
  /// Nếu giỏ đang có hàng, server trả 409 — gửi lại với `replace: true` để thay.
  Future<void> toOrderDraft(String id, {bool replace = false}) async {
    await _client.post(
      '$_base/${pathSegment(id)}/to-draft',
      body: {if (replace) 'replace': true},
    );
  }

  /// `{opportunity, order_id, order_created, overrides_ignored}`.
  @visibleForTesting
  static WinResult parseWin(Map<String, dynamic> data) {
    final opportunity = data['opportunity'];
    final orderId = data['order_id'];
    return (
      opportunity: Opportunity.fromJson(
        opportunity is Map ? opportunity.cast<String, dynamic>() : const {},
      ),
      orderId: orderId is String && orderId.isNotEmpty ? orderId : null,
      orderCreated: data['order_created'] == true,
    );
  }

  Future<void> delete(String id) => _client.delete('$_base/${pathSegment(id)}');
}

final opportunitiesApiProvider = Provider<OpportunitiesApi>((ref) {
  return OpportunitiesApi(ref.watch(apiClientProvider));
});
