import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../domain/kho_catalog.dart';
import '../domain/kho_moi_models.dart';
import '../domain/kho_report_models.dart';
import 'inventory_providers.dart';
import 'kho_moi_providers.dart';

export '../domain/kho_catalog.dart';

/// Hàng mới + Danh mục hàng đủ như web (KHO-3). Mọi lệnh ghi đi qua
/// [KhoCatalogActions] (màn không gọi thẳng `khoMoiApiProvider`); ghi xong
/// tăng [inventoryRevisionProvider] nên mọi màn Kho đọc lại.

/// Quyền cài đặt Kho (`kho.settings`): thêm / sửa / xoá loại hàng, mã hàng,
/// lấy mã từ tồn, nhập danh mục từ Excel.
final khoSettingsPermProvider = Provider<bool>((ref) {
  final s = ref.watch(sessionProvider);
  return ref.watch(khoMoiPermsProvider).read && s.policy.can('kho.settings');
});

/// API có Kho Đợt 3a (`kho.dot3a`): cột / ô "Dành bán lẻ" của hàng mới.
final khoDot3aProvider = Provider<bool>(
  (ref) => ref.watch(sessionProvider).apiSupports(khoDot3aCapability),
);

/// Lọc gửi lên `GET /kho/items` (web lọc Loại hàng + Kho ở máy chủ).
typedef KhoItemsFilter = ({String? kindId, String? warehouseId});

final khoItemsFilteredProvider = FutureProvider.autoDispose
    .family<List<KhoItem>, KhoItemsFilter>((ref, f) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoMoiPermsProvider).read) return const [];
      return ref
          .watch(khoMoiApiProvider)
          .items(kindId: f.kindId, warehouseId: f.warehouseId);
    });

/// Một mã hàng mới kèm sổ.
final khoItemProvider = FutureProvider.autoDispose
    .family<KhoItemDetail, String>((ref, id) async {
      watchInventoryUnits(ref);
      return ref.watch(khoMoiApiProvider).item(id);
    });

/// 10 dòng nhập xuất hàng mới mới nhất, mọi model (K-15).
final khoItemsLedgerProvider =
    FutureProvider.autoDispose<List<KhoItemLedgerRow>>((ref) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoMoiPermsProvider).read) return const [];
      return ref.watch(khoMoiApiProvider).itemsLedger();
    });

/// Kỳ + kho của thẻ kho một mã hàng mới.
@immutable
class KhoItemCardQuery {
  const KhoItemCardQuery(this.itemId, {required this.from, this.warehouseId});

  final String itemId;

  /// `YYYY-MM-DD`.
  final String from;
  final String? warehouseId;

  @override
  bool operator ==(Object other) =>
      other is KhoItemCardQuery &&
      other.itemId == itemId &&
      other.from == from &&
      other.warehouseId == warehouseId;

  @override
  int get hashCode => Object.hash(itemId, from, warehouseId);
}

final khoItemCardProvider = FutureProvider.autoDispose
    .family<KhoCard, KhoItemCardQuery>((ref, q) async {
      watchInventoryUnits(ref);
      return ref
          .watch(khoMoiApiProvider)
          .itemCard(q.itemId, from: q.from, warehouseId: q.warehouseId);
    });

/// Loại hàng đủ trường (ngưỡng tồn lâu, bảo hành, tân trang mặc định).
final khoKindsProvider = FutureProvider.autoDispose<List<KhoKind>>((ref) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoMoiPermsProvider).read) return const [];
  return ref.watch(khoMoiApiProvider).kinds();
});

final khoKindUsageProvider = FutureProvider.autoDispose
    .family<KhoKindUsage, String>((ref, id) async {
      watchInventoryUnits(ref);
      return ref.watch(khoMoiApiProvider).kindUsage(id);
    });

/// Mọi mã của danh mục (lọc loại / tìm tại máy).
final khoCatalogProvider = FutureProvider.autoDispose<List<KhoCatalogEntry>>((
  ref,
) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoMoiPermsProvider).read) return const [];
  return ref.watch(khoMoiApiProvider).catalog();
});

final khoStatsProvider = FutureProvider.autoDispose<KhoStats>((ref) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoMoiPermsProvider).read) return const KhoStats();
  return ref.watch(khoMoiApiProvider).stats();
});

final khoCatalogPullProvider =
    FutureProvider.autoDispose<List<KhoPullCandidate>>((ref) async {
      watchInventoryUnits(ref);
      return ref.watch(khoMoiApiProvider).catalogPullPreview();
    });

/// Lệnh ghi của Hàng mới + Danh mục hàng.
class KhoCatalogActions {
  KhoCatalogActions(this._ref);
  final Ref _ref;

  KhoMoiApi get _api => _ref.read(khoMoiApiProvider);

  Future<T> _bump<T>(Future<T> f) async {
    final out = await f;
    _ref.read(inventoryRevisionProvider.notifier).state++;
    return out;
  }

  /// Nhập hàng mới (idempotency). Trả mã phiếu NK.
  Future<String?> receiveNewGoods(Map<String, Object?> body) =>
      _bump(_api.receiveNewGoods(body));

  Future<KhoItem> updateItem(String id, Map<String, Object?> body) =>
      _bump(_api.updateItem(id, body));

  Future<void> deleteItem(String id) => _bump(_api.deleteItem(id));

  Future<KhoItem> setRetailQty(String id, int qty) =>
      _bump(_api.setItemRetailQty(id, qty));

  Future<KhoKind> saveKind(String? id, Map<String, Object?> body) =>
      _bump(id == null ? _api.createKind(body) : _api.updateKind(id, body));

  Future<void> deleteKind(String id) => _bump(_api.deleteKind(id));

  Future<KhoCatalogEntry> saveCatalog(String? id, Map<String, Object?> body) =>
      _bump(
        id == null ? _api.createCatalog(body) : _api.updateCatalog(id, body),
      );

  Future<void> deleteCatalog(String id) => _bump(_api.deleteCatalog(id));

  Future<int> pullCatalog(List<String> keys) => _bump(_api.catalogPull(keys));

  /// Mọi mã của danh mục ngay lúc này (xuất Excel, so trùng khi nhập).
  Future<List<KhoCatalogEntry>> catalogNow() => _api.catalog();

  /// Nhập từng dòng đã đọc (web gửi từng mã, không có endpoint hàng loạt):
  /// [onProgress] sau mỗi dòng. Trả số mã nhập được + câu lỗi từng dòng.
  Future<({int ok, List<String> failed})> importCatalog(
    List<KhoCatalogImportRow> rows, {
    void Function(int done)? onProgress,
    String Function(Object error)? describe,
  }) async {
    var ok = 0;
    final failed = <String>[];
    var done = 0;
    for (final r in rows) {
      final body = r.body;
      if (body == null || r.skip != null) continue;
      try {
        if (r.id != null) {
          await _api.updateCatalog(r.id!, body);
        } else {
          await _api.createCatalog(body);
        }
        ok++;
      } on Object catch (e) {
        failed.add('Dòng ${r.line}: ${describe?.call(e) ?? '$e'}');
      }
      done++;
      onProgress?.call(done);
    }
    _ref.read(inventoryRevisionProvider.notifier).state++;
    return (ok: ok, failed: failed);
  }
}

final khoCatalogActionsProvider = Provider<KhoCatalogActions>(
  KhoCatalogActions.new,
);
