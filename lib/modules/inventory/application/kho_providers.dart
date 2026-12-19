import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences_store.dart';
import '../../../core/utils/formatters.dart';
import '../../../security/session/session_controller.dart';
import '../data/kho_api.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../domain/kho_adjust_models.dart';
import '../domain/kho_files.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_models.dart';
import '../domain/kho_report_models.dart';
import '../domain/kho_stock.dart';
import '../domain/kho_suppliers.dart';
import '../domain/kho_transfer.dart';
import 'inventory_providers.dart';

export '../data/kho_api.dart' show KhoApi, khoApiProvider;
export '../domain/kho_adjust_models.dart';
export '../domain/kho_files.dart';
export '../domain/kho_stock.dart';
export '../domain/kho_transfer.dart';

/// Khoá của Kho mới (web `api-capabilities.ts` `kho`).
abstract final class KhoKeys {
  static const capability = 'kho';
  static const read = 'kho.read';
  static const write = 'kho.write';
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
) => supports(KhoKeys.capability) && can(KhoKeys.read);

/// Quyền Kho mới của phiên (thiếu capability / `kho.read` → tất cả false).
@immutable
class KhoPerms {
  const KhoPerms({
    this.read = false,
    this.write = false,
    this.adjust = false,
    this.cost = false,
    this.close = false,
  });

  final bool read;

  /// Nhập, chuyển kho, Dành bán lẻ (`kho.write`).
  final bool write;

  /// Kiểm kê (`kho.adjust`).
  final bool adjust;

  /// Thấy tiền vốn, ¥, tỉ lệ, khoản chi (`kho.cost`).
  final bool cost;

  /// Chốt giá vốn lô (`kho.close` — API đòi thêm `kho.cost`).
  final bool close;
}

final khoPermsProvider = Provider<KhoPerms>((ref) {
  final s = ref.watch(sessionProvider);
  if (!khoReadable(s.apiSupports, s.policy.can)) return const KhoPerms();
  final p = s.policy;
  return KhoPerms(
    read: true,
    write: p.can(KhoKeys.write),
    adjust: p.can(KhoKeys.adjust),
    cost: p.can(KhoKeys.cost),
    close: p.can(KhoKeys.close),
  );
});

final khoMetaProvider = FutureProvider.autoDispose<KhoMeta>((ref) async {
  if (!ref.watch(khoPermsProvider).read) return const KhoMeta();
  return ref.watch(khoApiProvider).meta();
});

/// Khoá năng lực Kho Đợt 4 (API #212): tệp đính kèm, người mua + sửa phiếu
/// điều chỉnh, lọc NCC ở Tồn kho, lọc Lô / Loại ở Hàng đã giao. API cũ thiếu
/// khoá → app ẩn phần mới, chạy như cũ.
const khoDot4Capability = 'kho.dot4';

/// Khoá năng lực Nhập khẩu Đợt 4: chứng từ của lô có loại (NK-14).
const nkDot4Capability = 'nk.dot4';

final khoDot4Provider = Provider<bool>(
  (ref) => ref.watch(sessionProvider).apiSupports(khoDot4Capability),
);

final nkDot4Provider = Provider<bool>(
  (ref) => ref.watch(sessionProvider).apiSupports(nkDot4Capability),
);

/// Ô số + số trên phân đoạn của Tồn kho theo lọc ([KhoStockQuery.summaryKey]
/// — đổi phân đoạn / sắp xếp không tải lại).
final khoStockSummaryProvider = FutureProvider.autoDispose
    .family<KhoUnitSummary, KhoStockQuery>((ref, q) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoPermsProvider).read) return const KhoUnitSummary();
      return ref.watch(khoApiProvider).stockSummary(q);
    });

/// Cây cần gấp (`GET /kho/units/urgent`, Wave 2): đã giữ cho đơn sắp giao
/// nhưng chưa tân trang xong.
final khoUrgentUnitsProvider =
    FutureProvider.autoDispose<List<KhoUrgentUnit>>((ref) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoPermsProvider).read) return const [];
      return ref.watch(khoApiProvider).urgentUnits();
    });

/// Gom theo mã phía server (`GET /kho/units/grouped`, Wave 2). Trả null khi
/// API chưa hỗ trợ để UI tự gom trang đã tải.
final khoGroupedUnitsProvider = FutureProvider.autoDispose
    .family<({List<KhoStockGroup> items, int total})?, KhoStockQuery>((
      ref,
      q,
    ) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoPermsProvider).read) return null;
      return ref.watch(khoApiProvider).stockUnitsGrouped(q);
    });

/// Cây đã tải của một truy vấn Tồn kho (tải thêm khi cuộn tới cuối).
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
    extends AutoDisposeFamilyAsyncNotifier<KhoUnitsState, KhoStockQuery> {
  Future<KhoUnitPage> _fetch(int page) =>
      ref.read(khoApiProvider).stockUnits(arg, page: page);

  @override
  Future<KhoUnitsState> build(KhoStockQuery arg) async {
    watchInventoryUnits(ref);
    if (!ref.watch(khoPermsProvider).read) {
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
      // Danh sách đã tải lại trong lúc chờ: bỏ trang này.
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
      KhoStockQuery
    >(KhoUnitsController.new);

/// Giá trị của một cột trong các cây khớp lọc (sheet "Lọc cột …").
final khoUnitValuesProvider = FutureProvider.autoDispose
    .family<List<KhoUnitValue>, (KhoValueField, KhoStockQuery)>((
      ref,
      arg,
    ) async {
      watchInventoryUnits(ref);
      return ref.watch(khoApiProvider).unitValues(arg.$1, arg.$2);
    });

/// Mọi mã Hàng mới (danh sách có trần 2.000 mã ở server); màn lọc tại chỗ.
final khoItemsProvider = FutureProvider.autoDispose<List<KhoItem>>((ref) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoPermsProvider).read) return const [];
  return ref.watch(khoApiProvider).items();
});

/// Cột hiển thị của Tồn kho, lưu tại máy (web `useColumns` lưu
/// localStorage). Thiếu bộ nhớ (test không ghi đè) → mặc định, không lưu.
class KhoStockViewController extends Notifier<KhoStockView> {
  static const storageKey = 'omni.kho.stock.cols.v1';

  PreferencesStore? get _store {
    try {
      return ref.read(preferencesStoreProvider);
    } on Object {
      return null;
    }
  }

  @override
  KhoStockView build() => KhoStockView.decode(_store?.getString(storageKey));

  void set(KhoStockView v) {
    state = v;
    _store?.setString(storageKey, v.isStandard ? null : v.encode()).ignore();
  }
}

final khoStockViewProvider =
    NotifierProvider<KhoStockViewController, KhoStockView>(
      KhoStockViewController.new,
    );

/// Lượt ghi + đọc hàng loạt của màn Tồn kho (KHO-1) — màn chỉ gọi qua đây
/// (`core_layer_test`). Ghi xong báo mọi màn Kho đọc lại.
class KhoStockActions {
  const KhoStockActions(this._ref, this._api);
  final Ref _ref;
  final KhoApi _api;

  void _bump() => _ref.read(inventoryRevisionProvider.notifier).state++;

  /// Tra cây theo danh sách serial (sheet "Thêm nhiều cây bằng serial" của
  /// tấm Bán). Chỉ đọc, không đổi gì trong Kho.
  Future<List<KhoUnit>> unitsBySerials(List<String> serials) =>
      _api.unitsBySerials(serials);

  /// Dành bán lẻ / bỏ cho các cây (≤ [khoRetailMax]); trả số cây đã đổi.
  Future<int> setRetail(List<String> ids, bool on) async {
    final n = await _api.setRetail(ids, on);
    _bump();
    return n;
  }

  /// Đưa nhiều cây vào tân trang hàng loạt (`POST /tasks/refurb/batch`, Wave 2).
  Future<({int created, int skipped})> batchRefurb({
    required List<String> unitIds,
    String? request,
    String? assigneeId,
    String? dueDate,
    String? note,
  }) async {
    final res = await _api.batchRefurb(
      unitIds: unitIds,
      request: request,
      assigneeId: assigneeId,
      dueDate: dueDate,
      note: note,
    );
    _bump();
    return res;
  }

  /// Mở / đổi bán trước hàng loạt nhiều lô (`POST /kho/lots/presale-batch`, Wave 2).
  Future<int> presaleBatch({
    required List<String> lotIds,
    required String presaleMode,
    List<String>? presaleSales,
  }) async {
    final n = await _api.presaleBatch(
      lotIds: lotIds,
      presaleMode: presaleMode,
      presaleSales: presaleSales,
    );
    _bump();
    return n;
  }

  /// Chuyển cây sang kho khác (phiếu CK, `Idempotency-Key`); trả mã phiếu.
  Future<String?> transfer(
    List<String> unitIds,
    String toWarehouseId, {
    String? note,
  }) async {
    final code = await _api.transferUnits(unitIds, toWarehouseId, note: note);
    _bump();
    return code;
  }

  /// Phiếu chuyển kho đủ (KHO-5, kho-move-new): cây + hàng mới. Thân
  /// [khoTransferBody].
  Future<KhoTransferResult> transferDoc(Map<String, Object?> body) async {
    final r = await _api.transfer(body);
    _bump();
    return r;
  }

  /// Một trang cây theo phân đoạn (chọn cây của phiếu chuyển / điều chỉnh).
  Future<List<KhoUnit>> unitsOf({
    required String tab,
    String? q,
    String? warehouseId,
    int perPage = 50,
  }) async => (await _api.units(
    tab: tab,
    q: q,
    warehouseId: warehouseId,
    perPage: perPage,
  )).items;

  /// Sửa nhanh Màu / Size / Pedal / Giá sỉ / Giá lẻ (`PUT /kho/units/{id}`,
  /// `kho.adjust`) — [changes] chỉ gồm trường đổi.
  Future<KhoUnit> quickEdit(String id, Map<String, Object?> changes) async {
    final u = await _api.updateUnit(id, changes);
    _bump();
    return u;
  }

  /// Mọi cây khớp [query] (Xuất Excel — không chỉ trang đang xem, như web
  /// `fetchAllKhoUnits`). Trần [maxPages] trang 100 cây.
  Future<List<KhoUnit>> fetchAll(
    KhoStockQuery query, {
    int maxPages = 50,
  }) async {
    final out = <KhoUnit>[];
    for (var page = 1; page <= maxPages; page++) {
      final p = await _api.stockUnits(query, page: page);
      out.addAll(p.items);
      if (p.items.isEmpty || out.length >= p.total) break;
    }
    return out;
  }

  /// Tìm cây theo serial (màn Quét): mọi phân đoạn, serial trùng khớp lên
  /// đầu.
  Future<List<KhoUnit>> findSerial(String serial) async {
    final s = serial.trim();
    if (s.isEmpty) return const [];
    final p = await _api.stockUnits(
      KhoStockQuery(tab: KhoStockTab.all, q: s),
      perPage: 20,
    );
    final exact = s.toLowerCase();
    return [...p.items]..sort(
      (a, b) =>
          (a.serial.toLowerCase() == exact ? 0 : 1) -
          (b.serial.toLowerCase() == exact ? 0 : 1),
    );
  }
}

final khoStockActionsProvider = Provider<KhoStockActions>(
  (ref) => KhoStockActions(ref, ref.watch(khoApiProvider)),
);

final khoUnitProvider = FutureProvider.autoDispose
    .family<KhoUnitDetail, String>((ref, id) async {
      watchInventoryUnits(ref);
      return ref.watch(khoApiProvider).unit(id);
    });

// ---------------- ghi một cây (treo C + D) ----------------

/// Chuyển cây sang kho khác (`POST /kho/transfers`, `Idempotency-Key`).
Future<void> transferKhoUnits(
  WidgetRef ref,
  List<String> unitIds,
  String toWarehouseId,
) => ref.read(khoApiProvider).transferUnits(unitIds, toWarehouseId);

/// Tài khoản nhận tiền thanh lý (`GET /kho/money-accounts`). Thiếu quyền /
/// API cũ / mất mạng → rỗng: phiếu vẫn ghi, không kèm tài khoản (API nhận
/// thiếu, Sổ quỹ để "Chưa chọn").
Future<List<MoneyAccount>> khoMoneyAccounts(WidgetRef ref) async {
  try {
    return await ref.read(khoApiProvider).moneyAccounts();
  } catch (_) {
    return const [];
  }
}

/// Tài khoản tiền (id → tên) cho dòng "Tài khoản nhận" của phiếu điều chỉnh.
final khoMoneyAccountsProvider = FutureProvider.autoDispose<List<MoneyAccount>>(
  (ref) async {
    try {
      return await ref.watch(khoApiProvider).moneyAccounts();
    } catch (_) {
      return const [];
    }
  },
);

/// Sửa thông tin cây (`PUT /kho/units/{id}`, treo D #50) rồi báo Kho đọc
/// lại. [changes] chỉ gồm trường đổi.
Future<KhoUnit> updateKhoUnit(
  WidgetRef ref,
  String unitId,
  Map<String, Object?> changes,
) async {
  final u = await ref.read(khoApiProvider).updateUnit(unitId, changes);
  bumpInventory(ref);
  return u;
}

/// Xoá cây (`DELETE /kho/units/{id}`) rồi báo Kho đọc lại. Lỗi 422 (cây đã
/// có sổ chuyển động) ném ra nguyên vẹn.
Future<void> deleteKhoUnit(WidgetRef ref, String unitId) async {
  await ref.read(khoApiProvider).deleteUnit(unitId);
  bumpInventory(ref);
}

/// Lượt ghi của trang cây (KHO-2): ảnh đàn, Dành bán lẻ, tân trang đàn điện,
/// tạo việc lẻ — màn chỉ gọi qua đây (`core_layer_test`). Ghi xong báo Kho
/// đọc lại (cây, Tồn kho).
class KhoUnitActions {
  const KhoUnitActions(this._ref, this._api);
  final Ref _ref;
  final KhoApi _api;

  void _bump() => _ref.read(inventoryRevisionProvider.notifier).state++;

  /// Thay cả danh sách ảnh của cây (`PUT /kho/units/{id} {photos}`,
  /// `kho.adjust`).
  Future<KhoUnit> savePhotos(String unitId, List<KhoFile> photos) async {
    final u = await _api.updateUnit(unitId, {
      'photos': [for (final p in photos) p.toJson()],
    });
    _bump();
    return u;
  }

  /// Tải một ảnh lên `/kho/files` (chưa gắn vào cây).
  Future<KhoFile> upload(String path, {String? filename}) =>
      _api.uploadFile(path, filename: filename);

  /// Báo lỗi / bỏ lỗi cây (Bản Chính W4-c, `PUT /kho/units/{id} {fault_note}`,
  /// `kho.adjust`); [note] null = Đã sửa xong. Cây có lỗi không bán được.
  Future<KhoUnit> setFault(String unitId, String? note) async {
    final u = await _api.updateUnit(unitId, {'fault_note': note});
    _bump();
    return u;
  }

  /// Dành bán lẻ / bỏ cho một cây (`POST /kho/units-retail`, `kho.write`);
  /// trả số cây đã đổi (0 = cây đang giữ cho đơn, API bỏ qua).
  Future<int> setRetail(String unitId, bool on) async {
    final n = await _api.setRetail([unitId], on);
    _bump();
    return n;
  }

  /// Đưa cây vào tân trang đàn điện với yêu cầu [request].
  Future<KhoRefurbResult> refurb(String unitId, String request) async {
    final r = await _api.refurbFromUnit(unitId, request);
    _bump();
    return r;
  }

  /// Mở lại việc Đàn điện đã duyệt (lý do trống = không gửi).
  Future<void> reopen(String taskId, String reason) async {
    await _api.refurbReopen(taskId, reason);
    _bump();
  }

  /// Tạo việc lẻ gắn cây; trả id việc.
  Future<String> createTask({
    required String unitId,
    required String title,
    required String kind,
    String? dueDate,
    int? cost,
  }) async {
    try {
      return await _api.createUnitTask(
        unitId: unitId,
        title: title,
        kind: kind,
        dueDate: dueDate,
        cost: cost,
      );
    } finally {
      _bump();
    }
  }
}

final khoUnitActionsProvider = Provider<KhoUnitActions>(
  (ref) => KhoUnitActions(ref, ref.watch(khoApiProvider)),
);

// ---------------- báo cáo (Đợt 5, câu 33–34, 40) ----------------

/// Tồn lâu theo kho / loại (KHO-7: viên "Kho · Loại"); `(null, null)` = mọi
/// kho, mọi loại.
final khoAgedProvider = FutureProvider.autoDispose
    .family<KhoAged, ({String? warehouseId, String? kindId})>((ref, q) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoPermsProvider).read) return const KhoAged();
      return ref
          .watch(khoApiProvider)
          .aged(warehouseId: q.warehouseId, kindId: q.kindId);
    });

/// Thẻ kho của cây trong chi tiết cây: cả đời cây (từ 2000), mọi kho.
final khoUnitCardProvider = FutureProvider.autoDispose.family<KhoCard, String>((
  ref,
  id,
) async {
  watchInventoryUnits(ref);
  return ref.watch(khoApiProvider).unitCard(id, from: '2000-01-01');
});

/// Đơn đang giữ cây (mã + khách); null khi không đọc được đơn (thiếu
/// `orders.read`, đơn đã xoá) — dòng vẫn hiện "Giữ cho đơn".
final khoHoldOrderProvider = FutureProvider.autoDispose
    .family<KhoHoldOrder?, String>((ref, orderId) async {
      try {
        return await ref.watch(khoApiProvider).holdOrder(orderId);
      } catch (_) {
        return null;
      }
    });

final khoCountsProvider = FutureProvider.autoDispose<List<KhoCount>>((
  ref,
) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoPermsProvider).read) return const [];
  return ref.watch(khoApiProvider).counts();
});

final khoCountProvider = FutureProvider.autoDispose.family<KhoCount, String>((
  ref,
  id,
) async {
  watchInventoryUnits(ref);
  return ref.watch(khoApiProvider).count(id);
});

/// Lượt ghi của màn Kiểm kê (Kho mới) — màn chỉ gọi qua đây, không gọi thẳng
/// API (`core_layer_test`).
class KhoCountActions {
  const KhoCountActions(this._api, [this._ref]);
  final KhoApi _api;
  final Ref? _ref;

  void _bump() => _ref?.read(inventoryRevisionProvider.notifier).state++;

  Future<KhoCount> open({String? warehouseId}) =>
      _api.openCount(warehouseId: warehouseId);

  Future<KhoScan> scan(String countId, String serial) =>
      _api.scan(countId, serial);

  Future<KhoCount> mark(String countId, String unitId, KhoCountMark m) =>
      _api.updateCount(countId, marks: {unitId: m});

  /// "Đánh dấu tất cả là Có": một lượt PUT cho mọi cây [unitIds].
  Future<KhoCount> markAll(String countId, List<String> unitIds) =>
      _api.updateCount(
        countId,
        marks: {for (final id in unitIds) id: KhoCountMark.seen},
      );

  /// "Lưu số đếm": mọi số đếm hàng mới đã đổi trong một lượt.
  Future<KhoCount> saveCounted(String countId, Map<String, int?> counted) =>
      _api.updateCount(countId, counted: counted);

  Future<KhoCount> fixSerial(String countId, String unitId, String serial) =>
      _api.fixCountSerial(countId, unitId, serial);

  Future<KhoCount> complete(String countId, {required bool fixSerials}) async {
    final c = await _api.completeCount(countId, fixSerials: fixSerials);
    _bump();
    return c;
  }

  Future<void> discard(String countId) async {
    await _api.deleteCount(countId);
    _bump();
  }
}

final khoCountActionsProvider = Provider<KhoCountActions>(
  (ref) => KhoCountActions(ref.watch(khoApiProvider), ref),
);

/// Tìm cây để chọn vào phiếu (KHO-5): [tab] `all` (còn trong kho — phiếu
/// chuyển, web `moves-page.tsx:170`) hoặc `available` (Còn bán — phiếu điều
/// chỉnh), [warehouseId] kho của phiếu điều chỉnh. Một trang 50 cây.
typedef KhoUnitPickQuery = ({String tab, String q, String? warehouseId});

final khoUnitPickProvider = FutureProvider.autoDispose
    .family<List<KhoUnit>, KhoUnitPickQuery>((ref, q) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoPermsProvider).read) return const [];
      return (await ref
              .watch(khoApiProvider)
              .units(
                tab: q.tab,
                q: q.q,
                warehouseId: q.warehouseId,
                perPage: 50,
              ))
          .items;
    });

/// Lọc của danh sách Chuyển kho: khoảng ngày + ô tìm.
typedef KhoMovesQuery = ({String? from, String? to, String q});

final khoMovesProvider = FutureProvider.autoDispose
    .family<({List<KhoMoveDoc> items, int total}), KhoMovesQuery>((
      ref,
      q,
    ) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoPermsProvider).read) {
        return (items: const <KhoMoveDoc>[], total: 0);
      }
      return ref.watch(khoApiProvider).moves(from: q.from, to: q.to, q: q.q);
    });

/// Phiếu chuyển đang chở, chờ kho đến nhận (Bản Chính 5B-2, mọi ngày) — mục
/// "Chờ nhận" đầu màn Chuyển kho. Lỗi / API cũ → rỗng.
final khoMovesWaitingProvider = FutureProvider.autoDispose<List<KhoMoveDoc>>((
  ref,
) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoPermsProvider).read) return const [];
  try {
    return (await ref
            .watch(khoApiProvider)
            .moves(status: 'in_transit', perPage: 20))
        .items
        // API cũ bỏ qua `status`: chỉ giữ phiếu thật sự đang chở.
        .where((d) => d.inTransit)
        .toList();
  } on Object {
    return const [];
  }
});

/// Đọc cây còn bán cho sheet chọn hàng (màn không gọi thẳng API).
class KhoUnitsReader {
  const KhoUnitsReader(this._api);
  final KhoApi _api;

  Future<List<KhoUnit>> available({
    String? q,
    String? kindId,
    int perPage = 50,
  }) async => (await _api.units(
    tab: 'available',
    q: q,
    kindId: kindId,
    perPage: perPage,
  )).items;
}

final khoUnitsReaderProvider = Provider<KhoUnitsReader>(
  (ref) => KhoUnitsReader(ref.watch(khoApiProvider)),
);

// ---------------- lô hàng (câu 25) ----------------

/// Hôm nay theo giờ Việt Nam, `YYYY-MM-DD` (test ghi đè để cố định ngày).
final khoTodayProvider = Provider<String>(
  (ref) => InventoryFormat.isoDay(VnTime.now()),
);

final khoLotsProvider = FutureProvider.autoDispose<List<KhoLot>>((ref) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoPermsProvider).read) return const [];
  return ref.watch(khoApiProvider).lots();
});

final khoLotProvider = FutureProvider.autoDispose.family<KhoLot, String>((
  ref,
  id,
) async {
  watchInventoryUnits(ref);
  return ref.watch(khoApiProvider).lot(id);
});

// ---------------- nhà cung cấp ----------------

/// Nhà cung cấp Kho mới (`/kho/suppliers`) — thay sổ cũ `/inventory/suppliers`.
final khoSuppliersProvider = FutureProvider.autoDispose<List<KhoSupplier>>((
  ref,
) async {
  if (!ref.watch(khoPermsProvider).read) return const [];
  return ref.watch(khoApiProvider).suppliers();
});

final khoSupplierProvider = FutureProvider.autoDispose
    .family<KhoSupplier, String>((ref, id) async {
      return ref.watch(khoApiProvider).supplier(id);
    });

/// Lô của một nhà cung cấp (chi tiết NCC → chạm để mở lô).
final khoSupplierLotsProvider = FutureProvider.autoDispose
    .family<List<KhoLot>, String>((ref, supplierId) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoPermsProvider).read) return const [];
      return ref.watch(khoApiProvider).lots(supplierId: supplierId);
    });

/// Thêm nhà cung cấp (`kho.write`).
final khoCanWriteProvider = Provider<bool>((ref) {
  final s = ref.watch(sessionProvider);
  return ref.watch(khoPermsProvider).read && s.policy.can('kho.write');
});

/// Quyền màn Nhà cung cấp — đúng cổng `Kho/Interfaces/routes.php`: đọc
/// `kho.read`, thêm / sửa / ngừng `kho.write`, xoá `kho.settings`; tiền
/// (¥, còn phải trả, tỉ lệ) chỉ khi `kho.cost`; Lịch sử sửa khi xem được
/// nhật ký hệ thống (web `AUDIT_VIEW_ANY`).
@immutable
class KhoSupplierPerms {
  const KhoSupplierPerms({
    this.read = false,
    this.write = false,
    this.settings = false,
    this.cost = false,
    this.audit = false,
  });

  final bool read;
  final bool write;
  final bool settings;
  final bool cost;
  final bool audit;
}

final khoSupplierPermsProvider = Provider<KhoSupplierPerms>((ref) {
  final kho = ref.watch(khoPermsProvider);
  if (!kho.read) return const KhoSupplierPerms();
  final p = ref.watch(sessionProvider).policy;
  return KhoSupplierPerms(
    read: true,
    write: p.can('kho.write'),
    settings: p.can('kho.settings'),
    cost: kho.cost,
    audit:
        p.can('authorization.permissions.read') ||
        p.can('analytics.executive.read'),
  );
});

/// Lịch sử sửa của một NCC (nhật ký hệ thống); rỗng khi không có quyền.
final khoSupplierAuditProvider = FutureProvider.autoDispose
    .family<List<KhoAuditEntry>, String>((ref, id) async {
      if (!ref.watch(khoSupplierPermsProvider).audit) return const [];
      return ref.watch(khoApiProvider).supplierAudit(id);
    });

/// Lệnh ghi của màn Nhà cung cấp (artifact nk-supplier-form · nk-supplier-del):
/// mỗi lệnh có `Idempotency-Key` ([KhoApi]) và làm mới danh sách + hồ sơ.
class KhoSupplierActions {
  const KhoSupplierActions(this._ref, this._api);

  final Ref _ref;
  final KhoApi _api;

  void _refresh(String id) {
    _ref
      ..invalidate(khoSuppliersProvider)
      ..invalidate(khoSupplierProvider(id))
      ..invalidate(khoSupplierAuditProvider(id));
  }

  Future<KhoSupplier> create(KhoSupplierDraft d) async {
    final s = await _api.createSupplier(d.body());
    _refresh(s.id);
    return s;
  }

  Future<KhoSupplier> update(String id, KhoSupplierDraft d) async {
    final s = await _api.updateSupplier(id, d.body());
    _refresh(id);
    return s;
  }

  /// Ngừng giao dịch (`true`) / Giao dịch lại (`false`).
  Future<KhoSupplier> setOff(String id, bool off) async {
    final s = await _api.updateSupplier(id, {'off': off});
    _refresh(id);
    return s;
  }

  Future<void> delete(String id) async {
    await _api.deleteSupplier(id);
    _ref.invalidate(khoSuppliersProvider);
  }
}

final khoSupplierActionsProvider = Provider<KhoSupplierActions>(
  (ref) => KhoSupplierActions(ref, ref.watch(khoApiProvider)),
);

/// Lượt ghi của màn lô (Kho mới): app chỉ chốt giá vốn — nhập / sửa lô làm
/// trên web (câu 24).
class KhoLotActions {
  const KhoLotActions(this._api);
  final KhoApi _api;

  Future<KhoLot> close(String id, {required double rate, String? reason}) =>
      _api.closeLot(id, rate: rate, overrideReason: reason);
}

final khoLotActionsProvider = Provider<KhoLotActions>(
  (ref) => KhoLotActions(ref.watch(khoApiProvider)),
);

// Hàng đã giao, Khách trả hàng, Hóa đơn VAT (KHO-6): `kho_out_providers.dart`.

// ---------------- phiếu điều chỉnh (Đợt 3a KH-16) ----------------

/// Khoá năng lực của Đợt 3a: thiếu thì app không có màn Điều chỉnh.
const khoDot3aCapability = 'kho.dot3a';

/// Lọc danh sách phiếu điều chỉnh: [status] `pending` · `posted` · null,
/// [reason] lý do (lọc ở máy chủ, API #278).
typedef KhoAdjustQuery = ({String? status, String? reason});

/// Phiếu điều chỉnh theo [KhoAdjustQuery].
final khoAdjustListProvider = FutureProvider.autoDispose
    .family<({List<KhoAdjustDoc> items, int total}), KhoAdjustQuery>((
      ref,
      q,
    ) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoPermsProvider).read) {
        return (items: const <KhoAdjustDoc>[], total: 0);
      }
      return ref
          .watch(khoApiProvider)
          .adjustments(status: q.status, reason: q.reason);
    });

/// Khối tổng theo lý do (phiếu đã ghi), lọc theo lý do nếu có.
final khoAdjustSummaryProvider = FutureProvider.autoDispose
    .family<KhoAdjustSummary, String?>((ref, reason) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoPermsProvider).read) return const KhoAdjustSummary();
      return ref.watch(khoApiProvider).adjustSummary(reason: reason);
    });

final khoAdjustDocProvider = FutureProvider.autoDispose
    .family<KhoAdjustDoc, String>((ref, id) async {
      watchInventoryUnits(ref);
      return ref.watch(khoApiProvider).adjustment(id);
    });

/// Số phiếu Chờ duyệt cho người DUYỆT ĐƯỢC (`/kho/meta` `can['adjust.approve']`):
/// dải đầu Tồn kho + chấm đỏ ở "Thêm". Người khác, API cũ, lỗi mạng → 0.
final khoAdjustPendingCountProvider = Provider.autoDispose<int>((ref) {
  final s = ref.watch(sessionProvider);
  if (!s.apiSupports(khoDot3aCapability)) return 0;
  final meta = ref.watch(khoMetaProvider).valueOrNull;
  if (meta?.canApproveAdjust != true) return 0;
  return ref
          .watch(khoAdjustListProvider((status: 'pending', reason: null)))
          .valueOrNull
          ?.total ??
      0;
});

/// Lượt ghi của màn Điều chỉnh; ghi xong báo Kho đọc lại (danh sách, cây).
class KhoAdjustActions {
  const KhoAdjustActions(this._ref, this._api);
  final Ref _ref;
  final KhoApi _api;

  void _bump() => _ref.read(inventoryRevisionProvider.notifier).state++;

  Future<void> approve(String id) async {
    await _api.approveAdjustment(id);
    _bump();
  }

  Future<void> reject(String id, {String? reason}) async {
    await _api.rejectAdjustment(id, reason: reason);
    _bump();
  }

  /// Lập phiếu (thân [khoAdjustBody]); trả phiếu (Đã ghi / Chờ duyệt).
  Future<KhoAdjustDoc> create(Map<String, Object?> body) async {
    final d = await _api.createAdjustment(body);
    _bump();
    return d;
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
  (ref) => KhoAdjustActions(ref, ref.watch(khoApiProvider)),
);

/// Huỷ / xin huỷ / duyệt huỷ chung cho mọi phiếu kho (Bản Chính 5B-2,
/// `/kho/docs/{id}/void-request`) + kho đến nhận phiếu chuyển. Ghi xong báo
/// Kho đọc lại.
class KhoVoidActions {
  const KhoVoidActions(this._ref, this._api);
  final Ref _ref;
  final KhoApi _api;

  void _bump() => _ref.read(inventoryRevisionProvider.notifier).state++;

  /// `true` = chỉ gửi yêu cầu huỷ (thiếu `kho.close`).
  Future<bool> voidDoc(String id, String reason) async {
    final requested = await _api.voidDoc(id, reason);
    _bump();
    return requested;
  }

  Future<void> approve(String id) async {
    await _api.approveVoid(id);
    _bump();
  }

  Future<void> reject(String id, {String? note}) async {
    await _api.rejectVoid(id, note: note);
    _bump();
  }

  Future<void> receive(
    String id, {
    List<String> missingUnitIds = const [],
    List<String> missingItemIds = const [],
    String? note,
  }) async {
    await _api.receiveTransfer(
      id,
      missingUnitIds: missingUnitIds,
      missingItemIds: missingItemIds,
      note: note,
    );
    _bump();
  }
}

final khoVoidActionsProvider = Provider<KhoVoidActions>(
  (ref) => KhoVoidActions(ref, ref.watch(khoApiProvider)),
);

// ---------------- Đợt 4: tệp, sửa phiếu, sửa NCC ----------------

/// Lượt ghi Đợt 4 (Kho KH-33, Nhập khẩu NK-14) và sửa NCC — màn chỉ gọi qua
/// đây (`core_layer_test`). Ghi xong báo màn liên quan đọc lại.
class KhoDot4Actions {
  const KhoDot4Actions(this._ref, this._api);
  final Ref _ref;
  final KhoApi _api;

  void _bump() => _ref.read(inventoryRevisionProvider.notifier).state++;

  /// Tải một tệp lên `/kho/files` (chưa gắn vào chứng từ nào).
  Future<KhoFile> upload(String path, {String? filename}) =>
      _api.uploadFile(path, filename: filename);

  /// Sửa phiếu điều chỉnh Đã ghi; trả phiếu mới.
  Future<KhoAdjustDoc> updateAdjustment(
    String id,
    Map<String, Object?> changes,
  ) async {
    final d = await _api.updateAdjustment(id, changes);
    _bump();
    return d;
  }

  /// Thay cả danh sách tệp của phiếu điều chỉnh.
  Future<KhoAdjustDoc> saveAdjustmentFiles(
    String id,
    List<KhoFile> files,
  ) async {
    final d = await _api.saveAdjustmentFiles(id, files);
    _ref.invalidate(khoAdjustDocProvider(id));
    return d;
  }

  /// Thay cả danh sách chứng từ của lô.
  Future<KhoLot> saveLotFiles(String id, List<KhoFile> files) async {
    final l = await _api.saveLotFiles(id, files);
    _ref.invalidate(khoLotProvider(id));
    return l;
  }
}

final khoDot4ActionsProvider = Provider<KhoDot4Actions>(
  (ref) => KhoDot4Actions(ref, ref.watch(khoApiProvider)),
);
