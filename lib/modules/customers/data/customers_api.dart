import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/json.dart';
import '../domain/customer.dart';
import '../domain/customer_activity.dart';
import '../domain/customer_field.dart';
import '../domain/customer_summary.dart';

class DuplicateMatch {
  const DuplicateMatch({
    required this.id,
    required this.name,
    this.phone,
    this.inScope = true,
  });

  final String id;
  final String name;
  final String? phone;

  /// `in_scope` của `check-duplicate`: false = hồ sơ do người khác phụ trách,
  /// mọi khoá liên hệ bị che và mở ra là 403 — không có nút "Xem".
  final bool inScope;
}

class CustomersApi {
  CustomersApi(this._client, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  static const _base = '/customers';

  final ApiClient _client;
  final IdempotencyKeys _keys;

  Future<Paged<Customer>> list({
    Map<String, dynamic> query = const {},
    int page = 1,
    int perPage = AppConfig.defaultPerPage,
  }) async {
    final response = await _client.get(
      _base,
      query: {...query, 'page': page, 'per_page': perPage},
    );
    return Paged(
      items: response.list.map(Customer.fromJson).toList(),
      pagination: response.pagination ?? const ApiPagination.empty(),
    );
  }

  /// Danh sách khách có nợ, hạng và doanh số (`GET /customers/accounts`).
  Future<Paged<Customer>> accounts({
    Map<String, dynamic> query = const {},
    int page = 1,
    int perPage = AppConfig.defaultPerPage,
  }) async {
    final response = await _client.get(
      '$_base/accounts',
      query: {...query, 'page': page, 'per_page': perPage},
    );
    return Paged(
      items: response.list.map(Customer.fromJson).toList(),
      pagination: response.pagination ?? const ApiPagination.empty(),
    );
  }

  /// Số khách của từng viên lọc (`GET /customers/accounts/facets`).
  Future<Map<String, int>> accountCounts(Map<String, dynamic> query) async {
    final response = await _client.get('$_base/accounts/facets', query: query);
    return response.object.countMap('counts');
  }

  /// Giữ khách ở hạng [code]; null = để máy chủ tự xếp.
  Future<Customer> setTier(String id, String? code) async {
    final response = await _client.put(
      '$_base/${pathSegment(id)}',
      body: {'tier_manual': code},
    );
    return Customer.fromJson(response.object);
  }

  Future<Customer> get(String id) async {
    final response = await _client.get('$_base/${pathSegment(id)}');
    return Customer.fromJson(response.object);
  }

  /// `GET /customers/{id}/summary`.
  Future<CustomerSummary> summary(String id) async {
    final response = await _client.get('$_base/${pathSegment(id)}/summary');
    return CustomerSummary.fromJson(response.object);
  }

  /// Danh sách trường tuỳ chỉnh của công ty (`GET /crm/customer-field-config`, Wave 2).
  Future<List<CustomerCustomFieldDef>> customFields() async {
    final response = await _client.get('/crm/customer-field-config');
    return CustomerCustomFieldDef.listOf(response.raw['custom_fields']);
  }

  /// Chuyển người phụ trách khách có ghi audit log (`POST /customers/{id}/transfer-owner`, Wave 2).
  Future<Customer> transferOwner(String id, {required String ownerId}) async {
    final response = await _client.post(
      '$_base/${pathSegment(id)}/transfer-owner',
      body: {'assigned_sales_rep_id': ownerId},
    );
    return Customer.fromJson(response.object);
  }

  /// Gộp khách hàng trùng [sourceId] vào khách chính [targetId] (`POST /customers/{id}/merge`).
  Future<void> merge(String targetId, {required String sourceId}) {
    final path = '$_base/${pathSegment(targetId)}/merge';
    final body = {'source_id': sourceId};
    return _keys.run(
      IdempotencyKeys.signature('POST', path, body),
      (headers) => _client.send('POST', path, body: body, headers: headers),
    );
  }

  /// Nhật ký của khách (`GET /interaction-logs?customer_id=`). `VIEW` (tự ghi
  /// mỗi lần mở hồ sơ) và các hoạt động tự động từ inbox đa kênh (`MESSAGE`,
  /// `ASSIGNMENT`) không hiển thị ở phần hoạt động: máy chủ bỏ qua nhờ
  /// `exclude_types` để không ăn chỗ của `per_page`, và app lọc lại phòng API cũ.
  Future<List<CustomerActivity>> activities(
    String id, {
    int perPage = 20,
  }) async {
    const excluded = {'VIEW', 'MESSAGE', 'ASSIGNMENT'};
    final response = await _client.get(
      '/interaction-logs',
      query: {
        'customer_id': id,
        'exclude_types': 'VIEW,MESSAGE,ASSIGNMENT',
        'per_page': perPage,
      },
    );
    return response.list
        .where((row) => !excluded.contains(row['interaction_type']))
        .map(CustomerActivity.fromJson)
        .toList();
  }

  Future<Customer> create(Customer draft) async {
    final response = await _client.post(_base, body: draft.toPayload());
    return Customer.fromJson(response.object);
  }

  /// Tạo nhanh khách chỉ có tên (+ SĐT) từ ô chọn khách của màn khác (Việc,
  /// Đàn cơ): khách trực tiếp, vào danh sách khách Bán hàng như web.
  Future<Customer> quickCreate({
    required String name,
    String phone = '',
  }) async {
    final response = await _client.post(
      _base,
      body: {
        'legal_name': name,
        'customer_type': 'DIRECT_CLIENT',
        'primary_contact_name': name,
        if (phone.isNotEmpty) 'primary_contact_phone': phone,
      },
    );
    return Customer.fromJson(response.object);
  }

  Future<Customer> update(String id, Customer draft) async {
    final response = await _client.put(
      '$_base/${pathSegment(id)}',
      body: draft.toPayload(),
    );
    return Customer.fromJson(response.object);
  }

  Future<void> delete(String id) => _client.delete('$_base/${pathSegment(id)}');

  /// Warns before a rep creates a second record for someone who already messaged
  /// on another channel — the most common way a CRM turns into two CRMs.
  Future<DuplicateMatch?> checkDuplicate({String? phone, String? email}) async {
    if ((phone == null || phone.isEmpty) && (email == null || email.isEmpty)) {
      return null;
    }
    final response = await _client.get(
      '$_base/check-duplicate',
      query: {'phone': phone, 'email': email},
    );
    final data = response.data;
    final match = data is List
        ? (data.isEmpty ? null : (data.first as Map).cast<String, dynamic>())
        : response.object;
    if (match == null || match.isEmpty) return null;

    final id = match.str('id');
    if (id == null) return null;
    // API cũ không có khoá `in_scope` → coi như trong phạm vi, như trước.
    final inScope = match['in_scope'] != false;
    return DuplicateMatch(
      id: id,
      name: inScope
          ? match.str('display_name') ?? match.strOr('legal_name', 'Khách hàng')
          // Cùng câu với 422 của `/convert` (Đợt 6).
          : 'Hồ sơ do người khác phụ trách',
      phone: match.str('primary_contact_phone'),
      inScope: inScope,
    );
  }
}

final customersApiProvider = Provider<CustomersApi>((ref) {
  return CustomersApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  );
});
