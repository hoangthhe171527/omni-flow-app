import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../domain/platform_models.dart';

/// Quản trị tổng — `/platform/*`. Máy chủ chặn người không phải quản trị tổng
/// (403); app chỉ ẩn lối vào.
class PlatformApi {
  PlatformApi(this._client);

  final ApiClient _client;

  /// API trần 100 / trang; một trang đủ cho danh sách trên điện thoại (tìm để
  /// thu hẹp).
  static const pageSize = 100;

  Future<PlatformList<PlatformTenant>> tenants({String? search}) async =>
      PlatformList.fromEnvelope(
        await _client.get(
          '/platform/tenants',
          query: {'search': search, 'per_page': pageSize},
        ),
        PlatformTenant.fromJson,
      );

  Future<PlatformTenant> tenant(String id) async => PlatformTenant.fromJson(
    (await _client.get('/platform/tenants/${Uri.encodeComponent(id)}')).object,
  );

  Future<PlatformTenant> suspendTenant(String id) async =>
      PlatformTenant.fromJson(
        (await _client.post(
          '/platform/tenants/${Uri.encodeComponent(id)}/suspend',
        )).object,
      );

  Future<PlatformTenant> activateTenant(String id) async =>
      PlatformTenant.fromJson(
        (await _client.post(
          '/platform/tenants/${Uri.encodeComponent(id)}/activate',
        )).object,
      );

  /// Sao lưu rồi xoá (chạy nền). [confirmName] phải khớp tên công ty.
  Future<void> deleteTenant(String id, String confirmName) => _client.delete(
    '/platform/tenants/${Uri.encodeComponent(id)}',
    body: {'confirm_name': confirmName},
  );

  /// [tenantId]: chỉ thành viên đang hoạt động của công ty đó.
  Future<PlatformList<PlatformUser>> users({
    String? search,
    String? tenantId,
  }) async => PlatformList.fromEnvelope(
    await _client.get(
      '/platform/users',
      query: {'search': search, 'tenant_id': tenantId, 'per_page': pageSize},
    ),
    PlatformUser.fromJson,
  );

  Future<PlatformUser> user(String id) async => PlatformUser.fromJson(
    (await _client.get('/platform/users/${Uri.encodeComponent(id)}')).object,
  );

  Future<PlatformUser> lockUser(String id) async => PlatformUser.fromJson(
    (await _client.post(
      '/platform/users/${Uri.encodeComponent(id)}/lock',
    )).object,
  );

  Future<PlatformUser> unlockUser(String id) async => PlatformUser.fromJson(
    (await _client.post(
      '/platform/users/${Uri.encodeComponent(id)}/unlock',
    )).object,
  );

  /// Mật khẩu tạm — chỉ có trong phản hồi này, app không lưu ở đâu.
  Future<String> temporaryPassword(String id) async =>
      (await _client.post(
        '/platform/users/${Uri.encodeComponent(id)}/temporary-password',
      )).object['password']?.toString() ??
      '';

  Future<int> logoutAll(String id) async {
    final data = (await _client.post(
      '/platform/users/${Uri.encodeComponent(id)}/logout-all',
    )).object;
    final n = data['sessions_revoked'];
    return n is num ? n.toInt() : 0;
  }

  Future<PlatformList<PlatformBackup>> backups() async =>
      PlatformList.fromEnvelope(
        await _client.get('/platform/backups', query: {'per_page': 50}),
        PlatformBackup.fromJson,
      );

  Future<void> createBackup(String tenantId) =>
      _client.post('/platform/backups', body: {'tenant_id': tenantId});
}

final platformApiProvider = Provider<PlatformApi>(
  (ref) => PlatformApi(ref.watch(apiClientProvider)),
);
