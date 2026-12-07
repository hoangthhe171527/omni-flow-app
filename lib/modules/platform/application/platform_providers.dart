import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/platform_api.dart';
import '../domain/platform_models.dart';

/// Ô tìm của từng phần (Công ty / Tài khoản); chuỗi đã cắt khoảng trắng.
final platformTenantSearchProvider = StateProvider.autoDispose<String>(
  (_) => '',
);
final platformUserSearchProvider = StateProvider.autoDispose<String>((_) => '');

final platformTenantsProvider =
    FutureProvider.autoDispose<PlatformList<PlatformTenant>>((ref) {
      final q = ref.watch(platformTenantSearchProvider);
      return ref.watch(platformApiProvider).tenants(search: q);
    });

/// [tenantId] null = mọi tài khoản; có = thành viên của một công ty.
final platformUsersProvider = FutureProvider.autoDispose
    .family<PlatformList<PlatformUser>, String?>((ref, tenantId) {
      final q = ref.watch(platformUserSearchProvider);
      return ref
          .watch(platformApiProvider)
          .users(search: q, tenantId: tenantId);
    });

final platformTenantProvider = FutureProvider.autoDispose
    .family<PlatformTenant, String>(
      (ref, id) => ref.watch(platformApiProvider).tenant(id),
    );

final platformUserProvider = FutureProvider.autoDispose
    .family<PlatformUser, String>(
      (ref, id) => ref.watch(platformApiProvider).user(id),
    );

/// Sao lưu chạy nền (lượt mỗi phút ở máy chủ): còn bản chờ / đang chạy thì tự
/// đọc lại sau 10 giây.
final platformBackupsProvider =
    FutureProvider.autoDispose<PlatformList<PlatformBackup>>((ref) async {
      final page = await ref.watch(platformApiProvider).backups();
      final busy = page.items.any(
        (b) =>
            b.status == BackupStatus.queued || b.status == BackupStatus.running,
      );
      if (busy) {
        final timer = Timer(const Duration(seconds: 10), ref.invalidateSelf);
        ref.onDispose(timer.cancel);
      }
      return page;
    });

/// Mọi thao tác ghi của Quản trị tổng: gọi API rồi đọc lại cả khu (số đếm,
/// danh sách, chi tiết). Màn chỉ gọi qua đây, không gọi thẳng API.
class PlatformActions {
  PlatformActions(this._ref);

  final Ref _ref;

  PlatformApi get _api => _ref.read(platformApiProvider);

  Future<T> _write<T>(Future<T> Function(PlatformApi api) run) async {
    final result = await run(_api);
    _ref
      ..invalidate(platformTenantsProvider)
      ..invalidate(platformUsersProvider)
      ..invalidate(platformTenantProvider)
      ..invalidate(platformUserProvider)
      ..invalidate(platformBackupsProvider);
    return result;
  }

  /// Sheet "Tạo sao lưu": tìm công ty (chỉ đọc).
  Future<PlatformList<PlatformTenant>> searchTenants(String q) =>
      _api.tenants(search: q);

  Future<void> createBackup(String tenantId) =>
      _write((api) => api.createBackup(tenantId));

  Future<void> suspendTenant(String id) =>
      _write((api) => api.suspendTenant(id));

  Future<void> activateTenant(String id) =>
      _write((api) => api.activateTenant(id));

  Future<void> deleteTenant(String id, String confirmName) =>
      _write((api) => api.deleteTenant(id, confirmName));

  Future<void> lockUser(String id) => _write((api) => api.lockUser(id));

  Future<void> unlockUser(String id) => _write((api) => api.unlockUser(id));

  Future<String> temporaryPassword(String id) =>
      _write((api) => api.temporaryPassword(id));

  Future<int> logoutAll(String id) => _write((api) => api.logoutAll(id));
}

final platformActionsProvider = Provider.autoDispose<PlatformActions>(
  PlatformActions.new,
);
