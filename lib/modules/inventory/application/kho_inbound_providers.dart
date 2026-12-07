import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../domain/kho_inbound.dart';
import '../domain/kho_moi_models.dart';
import '../domain/kho_stock_import.dart';
import 'inventory_providers.dart';
import 'kho_moi_providers.dart';

export '../domain/kho_inbound.dart';
export '../domain/kho_stock_import.dart';

/// Nhập hàng của Kho (KHO-4): sổ Nhập kho, Mua trong nước, Nhập lẻ, Thu cũ
/// đổi mới, Nhập tồn từ Excel. Mọi lệnh ghi đi qua [KhoInboundActions] (màn
/// không gọi thẳng `khoMoiApiProvider` — `core_layer_test`); ghi xong tăng
/// [inventoryRevisionProvider] nên mọi màn Kho đọc lại.

/// Khả năng API của Nhập tồn từ Excel (web `API_CAPABILITY.khoNhapTon`).
const khoNhapTonCapability = 'kho.nhap-ton';

/// Quyền của các màn Nhập hàng — đúng cổng `Kho/Interfaces/routes.php`.
@immutable
class KhoInboundPerms {
  const KhoInboundPerms({
    this.read = false,
    this.write = false,
    this.adjust = false,
    this.cost = false,
    this.close = false,
    this.payEdit = false,
    this.import = false,
    this.tradeIn = false,
  });

  final bool read;

  /// Lập phiếu mua / thu mua, nhận lô, nhập hàng mới (`kho.write`).
  final bool write;

  /// Nhập lẻ 1 cây (`POST /kho/units` chỉ `kho.adjust`, như web #274).
  final bool adjust;

  /// Thấy tiền (`kho.cost`).
  final bool cost;

  /// Xoá phiếu mua (`kho.close`).
  final bool close;

  /// Ghi trả tiền phiếu mua: `kho.cost` VÀ (`kho.write` | `finance.expenses`).
  final bool payEdit;

  /// Nhập tồn từ Excel: capability `kho.nhap-ton` + `kho.adjust`.
  final bool import;

  /// Thu cũ đổi mới từ đơn: capability `kho.dot3a` + `kho.write`.
  final bool tradeIn;

  /// Có ít nhất một cách nhập (nút "Nhập hàng").
  bool get canInbound => write || adjust;
}

final khoInboundPermsProvider = Provider<KhoInboundPerms>((ref) {
  final k = ref.watch(khoMoiPermsProvider);
  if (!k.read) return const KhoInboundPerms();
  final s = ref.watch(sessionProvider);
  final p = s.policy;
  return KhoInboundPerms(
    read: true,
    write: k.write,
    adjust: k.adjust,
    cost: k.cost,
    close: k.close,
    payEdit: k.cost && (k.write || p.can('finance.expenses')),
    import: k.adjust && s.apiSupports(khoNhapTonCapability),
    tradeIn: k.write && s.apiSupports(khoDot3aCapability),
  );
});

/// Một trang chứng từ nhập (100 mới nhất khớp lọc) — máy lọc tiếp nguồn
/// Mua trong nước / Thu mua (cùng loại `PM`).
final khoInDocsProvider = FutureProvider.autoDispose
    .family<({List<KhoInDoc> items, int total}), KhoInQuery>((ref, q) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoMoiPermsProvider).read) {
        return (items: const <KhoInDoc>[], total: 0);
      }
      final r = await ref.watch(khoMoiApiProvider).inboundDocs(q);
      return (
        items: [
          for (final d in r.items)
            if (q.keeps(d)) d,
        ],
        total: r.total,
      );
    });

/// Ô số của sổ Nhập kho (`/kho/docs/summary`). Lọc Mua trong nước / Thu mua
/// riêng thì máy chủ không tách được (cùng loại `PM`) → null, màn cộng trên
/// danh sách.
final khoInSummaryProvider = FutureProvider.autoDispose
    .family<KhoDocsSummary?, KhoInQuery>((ref, q) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoMoiPermsProvider).read) return null;
      if (q.source == KhoInSource.domestic || q.source == KhoInSource.buyback) {
        return null;
      }
      return ref.watch(khoMoiApiProvider).inboundSummary(q);
    });

/// Lọc của Mua trong nước: tab (`domestic` | `buyback` | null) + ô tìm.
typedef KhoPurchasesQuery = ({String? source, String q});

final khoPurchasesProvider = FutureProvider.autoDispose
    .family<KhoPurchaseList, KhoPurchasesQuery>((ref, q) async {
      watchInventoryUnits(ref);
      return ref.watch(khoMoiApiProvider).purchases(source: q.source, q: q.q);
    });

final khoPurchaseProvider = FutureProvider.autoDispose
    .family<KhoPurchase, String>((ref, id) async {
      watchInventoryUnits(ref);
      return ref.watch(khoMoiApiProvider).purchase(id);
    });

/// Nhà cung cấp TRONG NƯỚC đang giao dịch (ô chọn của phiếu mua — web lọc
/// `type === domestic && !off`; API chặn NCC ngừng: 422 `supplier_id`).
final khoDomesticSuppliersProvider =
    FutureProvider.autoDispose<List<({String id, String name})>>((ref) async {
      final all = await ref.watch(khoSuppliersProvider.future);
      return [
        for (final s in all)
          if (s.type == 'domestic' && !s.off) (id: s.id, name: s.name),
      ];
    });

final khoImportTemplateProvider = FutureProvider.autoDispose<KhoImportTemplate>(
  (ref) => ref.watch(khoMoiApiProvider).importTemplate(),
);

final khoImportHistoryProvider = FutureProvider.autoDispose<List<KhoImport>>((
  ref,
) async {
  watchInventoryUnits(ref);
  return ref.watch(khoMoiApiProvider).imports();
});

/// Lệnh của các màn Nhập hàng.
class KhoInboundActions {
  KhoInboundActions(this._ref);
  final Ref _ref;

  KhoMoiApi get _api => _ref.read(khoMoiApiProvider);

  Future<T> _bump<T>(Future<T> f) async {
    final out = await f;
    _ref.read(inventoryRevisionProvider.notifier).state++;
    return out;
  }

  Future<KhoPurchase> createPurchase(Map<String, Object?> body) =>
      _bump(_api.createPurchase(body));

  Future<KhoPurchase> payPurchase(
    String id, {
    required int amount,
    required String method,
    required String date,
    String? accountId,
  }) => _bump(
    _api.payPurchase(
      id,
      amount: amount,
      method: method,
      date: date,
      accountId: accountId,
    ),
  );

  Future<void> deletePurchase(String id) => _bump(_api.deletePurchase(id));

  Future<KhoUnit> createUnit(Map<String, Object?> body) =>
      _bump(_api.createUnit(body));

  Future<KhoImportPreview> importPreview(Map<String, Object?> body) =>
      _api.importPreview(body);

  Future<KhoImportResult> importCommit(Map<String, Object?> body) =>
      _bump(_api.importCommit(body));

  Future<KhoImportResult> importOf(String id) => _api.importOf(id);

  Future<KhoImport> undoImport(String id) => _bump(_api.undoImport(id));
}

final khoInboundActionsProvider = Provider<KhoInboundActions>(
  KhoInboundActions.new,
);
