import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/formatters.dart';
import '../../../security/session/session_controller.dart';
import '../data/kho_moi_api.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../domain/kho_adjust_models.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_moi_models.dart';
import '../domain/kho_report_models.dart';
import 'inventory_providers.dart';

export '../data/kho_moi_api.dart' show KhoMoiApi, khoMoiApiProvider;
export '../domain/kho_adjust_models.dart';

/// Khoá của Kho mới (web `api-capabilities.ts` `kho`).
abstract final class KhoMoiKeys {
  static const capability = 'kho';
  static const read = 'kho.read';
  static const adjust = 'kho.adjust';
  static const cost = 'kho.cost';
  static const close = 'kho.close';
}

/// Đọc được Kho: API có capability `kho` VÀ người dùng có `kho.read` — cùng
/// luật web `useKhoAccess`. Kho cũ (`/inventory/*`) đã gỡ ngày 03/12/2026 nên
/// không còn rẽ nhánh theo cờ `kho_moi`.
bool khoReadable(
  bool Function(String capability) supports,
  bool Function(String permission) can,
) => supports(KhoMoiKeys.capability) && can(KhoMoiKeys.read);

/// Quyền Kho mới của phiên (thiếu capability / `kho.read` → tất cả false).
@immutable
class KhoMoiPerms {
  const KhoMoiPerms({
    this.read = false,
    this.adjust = false,
    this.cost = false,
    this.close = false,
  });

  final bool read;

  /// Kiểm kê (`kho.adjust`).
  final bool adjust;

  /// Thấy tiền vốn, ¥, tỉ lệ, khoản chi (`kho.cost`).
  final bool cost;

  /// Chốt giá vốn lô (`kho.close` — API đòi thêm `kho.cost`).
  final bool close;
}

final khoMoiPermsProvider = Provider<KhoMoiPerms>((ref) {
  final s = ref.watch(sessionProvider);
  if (!khoReadable(s.apiSupports, s.policy.can)) return const KhoMoiPerms();
  final p = s.policy;
  return KhoMoiPerms(
    read: true,
    adjust: p.can(KhoMoiKeys.adjust),
    cost: p.can(KhoMoiKeys.cost),
    close: p.can(KhoMoiKeys.close),
  );
});

final khoMetaProvider = FutureProvider.autoDispose<KhoMeta>((ref) async {
  if (!ref.watch(khoMoiPermsProvider).read) return const KhoMeta();
  return ref.watch(khoMoiApiProvider).meta();
});

/// Ô tìm + lọc của Tồn kho (Kho mới) — chung cho ba phân đoạn. Lọc Tân
/// trang chỉ áp cho cây (`?work=`), Loại cho cả cây và Hàng mới.
typedef KhoStockFilter = ({String q, String? kindId, KhoWork? work});

final khoStockFilterProvider = StateProvider.autoDispose<KhoStockFilter>(
  (ref) => (q: '', kindId: null, work: null),
);

final khoUnitSummaryProvider = FutureProvider.autoDispose<KhoUnitSummary>((
  ref,
) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoMoiPermsProvider).read) return const KhoUnitSummary();
  final f = ref.watch(khoStockFilterProvider);
  return ref
      .watch(khoMoiApiProvider)
      .unitSummary(q: f.q, kindId: f.kindId, work: f.work);
});

/// Cây đã tải của một phân đoạn (tải thêm khi cuộn tới cuối).
@immutable
class KhoUnitsState {
  const KhoUnitsState({
    required this.items,
    required this.total,
    required this.page,
    this.loadingMore = false,
  });

  final List<KhoUnit> items;
  final int total;
  final int page;
  final bool loadingMore;

  bool get hasMore => items.length < total;

  /// Đã tải hết — chỉ lúc này mới cộng tiền trên danh sách (cộng một trang là
  /// số sai).
  bool get complete => !hasMore;
}

class KhoUnitsController
    extends AutoDisposeFamilyAsyncNotifier<KhoUnitsState, KhoStockTab> {
  Future<KhoUnitPage> _fetch(int page) {
    final f = ref.read(khoStockFilterProvider);
    return ref
        .read(khoMoiApiProvider)
        .units(
          tab: arg.wire,
          q: f.q,
          kindId: f.kindId,
          work: f.work,
          page: page,
        );
  }

  @override
  Future<KhoUnitsState> build(KhoStockTab arg) async {
    watchInventoryUnits(ref);
    ref.watch(khoStockFilterProvider);
    if (!ref.watch(khoMoiPermsProvider).read) {
      return const KhoUnitsState(items: [], total: 0, page: 1);
    }
    final p = await _fetch(1);
    return KhoUnitsState(items: p.items, total: p.total, page: 1);
  }

  Future<void> loadMore() async {
    final cur = state.valueOrNull;
    if (cur == null || cur.loadingMore || !cur.hasMore) return;
    state = AsyncData(
      KhoUnitsState(
        items: cur.items,
        total: cur.total,
        page: cur.page,
        loadingMore: true,
      ),
    );
    try {
      final p = await _fetch(cur.page + 1);
      final now = state.valueOrNull;
      // Ô tìm đổi trong lúc chờ (danh sách đã tải lại): bỏ trang này.
      if (now == null || !identical(now.items, cur.items)) return;
      final seen = {for (final u in cur.items) u.id};
      state = AsyncData(
        KhoUnitsState(
          items: [...cur.items, ...p.items.where((u) => !seen.contains(u.id))],
          total: p.total,
          page: cur.page + 1,
        ),
      );
    } catch (_) {
      state = AsyncData(
        KhoUnitsState(items: cur.items, total: cur.total, page: cur.page),
      );
      rethrow;
    }
  }
}

final khoUnitsProvider =
    AutoDisposeAsyncNotifierProviderFamily<
      KhoUnitsController,
      KhoUnitsState,
      KhoStockTab
    >(KhoUnitsController.new);

final khoItemsProvider = FutureProvider.autoDispose<List<KhoItem>>((ref) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoMoiPermsProvider).read) return const [];
  final f = ref.watch(khoStockFilterProvider);
  return ref.watch(khoMoiApiProvider).items(q: f.q, kindId: f.kindId);
});

final khoUnitProvider = FutureProvider.autoDispose
    .family<KhoUnitDetail, String>((ref, id) async {
      watchInventoryUnits(ref);
      return ref.watch(khoMoiApiProvider).unit(id);
    });

// ---------------- ghi một cây (treo C + D) ----------------

/// Chuyển cây sang kho khác (`POST /kho/transfers`).
Future<void> transferKhoUnits(
  WidgetRef ref,
  List<String> unitIds,
  String toWarehouseId,
) => ref.read(khoMoiApiProvider).transferUnits(unitIds, toWarehouseId);

/// Điều chỉnh xuất cây khỏi kho (`POST /kho/adjustments`); trả `status`
/// của phiếu (`posted` | `pending`). [accountId]: tài khoản nhận tiền thanh lý.
Future<String> adjustKhoUnits(
  WidgetRef ref,
  List<String> unitIds,
  String reason, {
  int? amount,
  String? accountId,
}) => ref
    .read(khoMoiApiProvider)
    .adjustUnits(unitIds, reason, amount: amount, accountId: accountId);

/// Tài khoản nhận tiền thanh lý (`GET /kho/money-accounts`). Thiếu quyền /
/// API cũ / mất mạng → rỗng: phiếu vẫn ghi, không kèm tài khoản (API nhận
/// thiếu, Sổ quỹ để "Chưa chọn").
Future<List<MoneyAccount>> khoMoneyAccounts(WidgetRef ref) async {
  try {
    return await ref.read(khoMoiApiProvider).moneyAccounts();
  } catch (_) {
    return const [];
  }
}

/// Sửa thông tin cây (`PUT /kho/units/{id}`, treo D #50) rồi báo Kho đọc
/// lại. [changes] chỉ gồm trường đổi.
Future<KhoUnit> updateKhoUnit(
  WidgetRef ref,
  String unitId,
  Map<String, Object?> changes,
) async {
  final u = await ref.read(khoMoiApiProvider).updateUnit(unitId, changes);
  bumpInventory(ref);
  return u;
}

/// Xoá cây (`DELETE /kho/units/{id}`) rồi báo Kho đọc lại. Lỗi 422 (cây đã
/// có sổ chuyển động) ném ra nguyên vẹn.
Future<void> deleteKhoUnit(WidgetRef ref, String unitId) async {
  await ref.read(khoMoiApiProvider).deleteUnit(unitId);
  bumpInventory(ref);
}

// ---------------- báo cáo (Đợt 5, câu 33–34, 40) ----------------

final khoAgedProvider = FutureProvider.autoDispose<KhoAged>((ref) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoMoiPermsProvider).read) return const KhoAged();
  return ref.watch(khoMoiApiProvider).aged();
});

/// Thẻ kho của cây trong chi tiết cây: cả đời cây (từ 2000), mọi kho.
final khoUnitCardProvider = FutureProvider.autoDispose.family<KhoCard, String>((
  ref,
  id,
) async {
  watchInventoryUnits(ref);
  return ref.watch(khoMoiApiProvider).unitCard(id, from: '2000-01-01');
});

/// Đơn đang giữ cây (mã + khách); null khi không đọc được đơn (thiếu
/// `orders.read`, đơn đã xoá) — dòng vẫn hiện "Giữ cho đơn".
final khoHoldOrderProvider = FutureProvider.autoDispose
    .family<KhoHoldOrder?, String>((ref, orderId) async {
      try {
        return await ref.watch(khoMoiApiProvider).holdOrder(orderId);
      } catch (_) {
        return null;
      }
    });

final khoCountsProvider = FutureProvider.autoDispose<List<KhoCount>>((
  ref,
) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoMoiPermsProvider).read) return const [];
  return ref.watch(khoMoiApiProvider).counts();
});

final khoCountProvider = FutureProvider.autoDispose.family<KhoCount, String>((
  ref,
  id,
) async {
  watchInventoryUnits(ref);
  return ref.watch(khoMoiApiProvider).count(id);
});

/// Lượt ghi của màn Kiểm kê (Kho mới) — màn chỉ gọi qua đây, không gọi thẳng
/// API (`core_layer_test`).
class KhoCountActions {
  const KhoCountActions(this._api);
  final KhoMoiApi _api;

  Future<KhoCount> open({String? warehouseId}) =>
      _api.openCount(warehouseId: warehouseId);

  Future<KhoScan> scan(String countId, String serial) =>
      _api.scan(countId, serial);

  Future<KhoCount> mark(String countId, String unitId, KhoCountMark m) =>
      _api.updateCount(countId, marks: {unitId: m});

  Future<KhoCount> setCounted(String countId, String itemId, int? n) =>
      _api.updateCount(countId, counted: {itemId: n});

  Future<KhoCount> complete(String countId) => _api.completeCount(countId);
}

final khoCountActionsProvider = Provider<KhoCountActions>(
  (ref) => KhoCountActions(ref.watch(khoMoiApiProvider)),
);

/// Đọc cây còn bán của Kho mới cho tấm "Chọn đàn" của Đơn hàng (màn không gọi
/// thẳng API).
class KhoMoiUnitsReader {
  const KhoMoiUnitsReader(this._api);
  final KhoMoiApi _api;

  Future<List<KhoUnit>> available({String? q, int perPage = 50}) async =>
      (await _api.units(tab: 'available', q: q, perPage: perPage)).items;
}

final khoMoiUnitsReaderProvider = Provider<KhoMoiUnitsReader>(
  (ref) => KhoMoiUnitsReader(ref.watch(khoMoiApiProvider)),
);

// ---------------- lô hàng (câu 25) ----------------

/// Hôm nay theo giờ Việt Nam, `YYYY-MM-DD` (test ghi đè để cố định ngày).
final khoTodayProvider = Provider<String>(
  (ref) => InventoryFormat.isoDay(VnTime.now()),
);

final khoLotsProvider = FutureProvider.autoDispose<List<KhoLot>>((ref) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoMoiPermsProvider).read) return const [];
  return ref.watch(khoMoiApiProvider).lots();
});

final khoLotProvider = FutureProvider.autoDispose.family<KhoLot, String>((
  ref,
  id,
) async {
  watchInventoryUnits(ref);
  return ref.watch(khoMoiApiProvider).lot(id);
});

// ---------------- nhà cung cấp ----------------

/// Nhà cung cấp Kho mới (`/kho/suppliers`) — thay sổ cũ `/inventory/suppliers`.
final khoSuppliersProvider = FutureProvider.autoDispose<List<KhoSupplier>>((
  ref,
) async {
  if (!ref.watch(khoMoiPermsProvider).read) return const [];
  return ref.watch(khoMoiApiProvider).suppliers();
});

final khoSupplierProvider = FutureProvider.autoDispose
    .family<KhoSupplier, String>((ref, id) async {
      return ref.watch(khoMoiApiProvider).supplier(id);
    });

/// Lô của một nhà cung cấp (chi tiết NCC → chạm để mở lô).
final khoSupplierLotsProvider = FutureProvider.autoDispose
    .family<List<KhoLot>, String>((ref, supplierId) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoMoiPermsProvider).read) return const [];
      return ref.watch(khoMoiApiProvider).lots(supplierId: supplierId);
    });

/// Thêm nhà cung cấp (`kho.write`).
final khoCanWriteProvider = Provider<bool>((ref) {
  final s = ref.watch(sessionProvider);
  return ref.watch(khoMoiPermsProvider).read && s.policy.can('kho.write');
});

/// Lượt ghi của màn lô (Kho mới): app chỉ chốt giá vốn — nhập / sửa lô làm
/// trên web (câu 24).
class KhoLotActions {
  const KhoLotActions(this._api);
  final KhoMoiApi _api;

  Future<KhoLot> close(String id, {required double rate, String? reason}) =>
      _api.closeLot(id, rate: rate, overrideReason: reason);
}

final khoLotActionsProvider = Provider<KhoLotActions>(
  (ref) => KhoLotActions(ref.watch(khoMoiApiProvider)),
);

// ---------------- hàng đã giao ----------------

/// Hàng đã giao trong [days] ngày gần nhất (web `OutPage`: 30 · 90 · 365).
final khoOutProvider = FutureProvider.autoDispose.family<KhoOut, int>((
  ref,
  days,
) async {
  watchInventoryUnits(ref);
  final today =
      DateTime.tryParse(ref.watch(khoTodayProvider)) ?? DateTime.now();
  final from = InventoryFormat.isoDay(
    DateTime(today.year, today.month, today.day - days),
  );
  return ref.watch(khoMoiApiProvider).out(from: from);
});

// ---------------- phiếu điều chỉnh (Đợt 3a KH-16) ----------------

/// Khoá năng lực của Đợt 3a: thiếu thì app không có màn Điều chỉnh.
const khoDot3aCapability = 'kho.dot3a';

/// Phiếu điều chỉnh: `true` = chỉ Chờ duyệt, `false` = tất cả.
final khoAdjustListProvider = FutureProvider.autoDispose
    .family<List<KhoAdjustDoc>, bool>((ref, pending) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoMoiPermsProvider).read) return const [];
      return ref.watch(khoMoiApiProvider).adjustments(pending: pending);
    });

final khoAdjustDocProvider = FutureProvider.autoDispose
    .family<KhoAdjustDoc, String>((ref, id) async {
      watchInventoryUnits(ref);
      return ref.watch(khoMoiApiProvider).adjustment(id);
    });

/// Số phiếu Chờ duyệt cho người DUYỆT ĐƯỢC (`/kho/meta` `can['adjust.approve']`):
/// dải đầu Tồn kho + chấm đỏ ở "Thêm". Người khác, API cũ, lỗi mạng → 0.
final khoAdjustPendingCountProvider = Provider.autoDispose<int>((ref) {
  final s = ref.watch(sessionProvider);
  if (!s.apiSupports(khoDot3aCapability)) return 0;
  final meta = ref.watch(khoMetaProvider).valueOrNull;
  if (meta?.canApproveAdjust != true) return 0;
  return ref.watch(khoAdjustListProvider(true)).valueOrNull?.length ?? 0;
});

/// Lượt ghi của màn Điều chỉnh; ghi xong báo Kho đọc lại (danh sách, cây).
class KhoAdjustActions {
  const KhoAdjustActions(this._ref, this._api);
  final Ref _ref;
  final KhoMoiApi _api;

  void _bump() => _ref.read(inventoryRevisionProvider.notifier).state++;

  Future<void> approve(String id) async {
    await _api.approveAdjustment(id);
    _bump();
  }

  Future<void> reject(String id, {String? reason}) async {
    await _api.rejectAdjustment(id, reason: reason);
    _bump();
  }

  /// Mã đơn + khách của đơn đã giao cây (sheet Khách báo lỗi); lỗi → null.
  Future<KhoHoldOrder?> orderOf(String orderId) async {
    try {
      return await _api.holdOrder(orderId);
    } catch (_) {
      return null;
    }
  }

  /// Khách báo lỗi một cây đàn điện đã giao (DD-07) — không đổi dữ liệu Kho.
  Future<void> customerDefect(String unitId, String note) =>
      _api.customerDefect(unitId, note);
}

final khoAdjustActionsProvider = Provider<KhoAdjustActions>(
  (ref) => KhoAdjustActions(ref, ref.watch(khoMoiApiProvider)),
);
