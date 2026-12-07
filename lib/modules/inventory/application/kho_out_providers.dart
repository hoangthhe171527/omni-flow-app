import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../domain/kho_out.dart';
import '../domain/kho_report_models.dart' show KhoHoldOrder;
import 'inventory_providers.dart';
import 'kho_moi_providers.dart';

export '../domain/kho_out.dart';

/// Xuất hàng của Kho (KHO-6): Hàng đã giao, Khách trả hàng, Xuất hóa đơn VAT.
/// Màn chỉ đọc / ghi qua đây (`core_layer_test`); ghi xong tăng
/// [inventoryRevisionProvider] nên mọi màn Kho đọc lại.

/// Khả năng API của màn Xuất hóa đơn VAT (web `API_CAPABILITY.khoInvoices`).
const khoInvoicesCapability = 'kho.invoices';

/// Quyền của các màn Xuất hàng — đúng cổng `Kho/Interfaces/routes.php`.
@immutable
class KhoOutPerms {
  const KhoOutPerms({
    this.read = false,
    this.write = false,
    this.cost = false,
    this.close = false,
    this.dot3a = false,
    this.dot4 = false,
    this.invoices = false,
    this.invoiceEdit = false,
  });

  final bool read;

  /// Nhận hàng khách trả (`POST /kho/returns`, `kho.write`).
  final bool write;

  /// Thấy tiền: giá bán, vốn, lãi, còn phải thu, hóa đơn (`kho.cost`).
  final bool cost;
  final bool close;
  final bool dot3a;

  /// Lọc Lô / Loại của Hàng đã giao (`kho.dot4`).
  final bool dot4;

  /// API có màn Xuất hóa đơn VAT (`kho.invoices`).
  final bool invoices;

  /// Ghi hóa đơn: `kho.cost` VÀ (`kho.write` | `finance.expenses`) — như
  /// route `/kho/units/{id}/invoice`, `invoice-mark`, `invoice-rate`.
  final bool invoiceEdit;

  /// Huỷ phiếu khách trả: `kho.close` + `kho.dot3a` (web `canCancel`).
  bool get cancelReturn => close && dot3a;

  /// Xem màn Xuất hóa đơn VAT: `kho.cost` + capability `kho.invoices`.
  bool get vat => cost && invoices;
}

final khoOutPermsProvider = Provider<KhoOutPerms>((ref) {
  final k = ref.watch(khoMoiPermsProvider);
  if (!k.read) return const KhoOutPerms();
  final s = ref.watch(sessionProvider);
  final invoices = s.apiSupports(khoInvoicesCapability);
  return KhoOutPerms(
    read: true,
    write: k.write,
    cost: k.cost,
    close: k.close,
    dot3a: s.apiSupports(khoDot3aCapability),
    dot4: s.apiSupports(khoDot4Capability),
    invoices: invoices,
    invoiceEdit:
        invoices && k.cost && (k.write || s.policy.can('finance.expenses')),
  );
});

/// Danh sách tải theo trang (cuộn tới cuối thì tải trang sau) — Hàng đã
/// giao, Khách trả hàng, Hóa đơn VAT. [meta] là phần đi kèm trang mới nhất
/// (ô số của màn VAT).
@immutable
class KhoPaged<T> {
  const KhoPaged({
    required this.items,
    required this.total,
    required this.page,
    required this.perPage,
    this.loadingMore = false,
    this.meta,
  });

  final List<T> items;

  /// Tổng số bản ghi của máy chủ (phiếu / cây) khớp lọc.
  final int total;
  final int page;
  final int perPage;
  final bool loadingMore;
  final Object? meta;

  bool get hasMore => page * perPage < total;

  KhoPaged<T> copyWith({bool? loadingMore}) => KhoPaged(
    items: items,
    total: total,
    page: page,
    perPage: perPage,
    loadingMore: loadingMore ?? this.loadingMore,
    meta: meta,
  );
}

/// Một trang đọc được: bản ghi, tổng số khớp lọc, phần đi kèm.
typedef KhoPageResult<T> = ({List<T> items, int total, Object? meta});

abstract class _PagedController<T, A>
    extends AutoDisposeFamilyAsyncNotifier<KhoPaged<T>, A> {
  int get perPage;

  /// Khoá trùng giữa hai trang (phiếu mới chen vào đầu trong lúc cuộn).
  String keyOf(T item);

  Future<KhoPageResult<T>> fetch(int page);

  @override
  Future<KhoPaged<T>> build(A arg) async {
    watchInventoryUnits(ref);
    if (!ref.watch(khoMoiPermsProvider).read) {
      return KhoPaged(items: const [], total: 0, page: 1, perPage: perPage);
    }
    final p = await fetch(1);
    return KhoPaged(
      items: p.items,
      total: p.total,
      page: 1,
      perPage: perPage,
      meta: p.meta,
    );
  }

  Future<void> loadMore() async {
    final cur = state.valueOrNull;
    if (cur == null || cur.loadingMore || !cur.hasMore) return;
    state = AsyncData(cur.copyWith(loadingMore: true));
    try {
      final p = await fetch(cur.page + 1);
      final now = state.valueOrNull;
      // Danh sách đã tải lại trong lúc chờ: bỏ trang này.
      if (now == null || !identical(now.items, cur.items)) return;
      final seen = {for (final x in cur.items) keyOf(x)};
      state = AsyncData(
        KhoPaged(
          items: [
            ...cur.items,
            ...p.items.where((x) => !seen.contains(keyOf(x))),
          ],
          total: p.total,
          page: cur.page + 1,
          perPage: perPage,
          meta: p.meta ?? cur.meta,
        ),
      );
    } catch (_) {
      state = AsyncData(cur.copyWith(loadingMore: false));
      rethrow;
    }
  }
}

// ---------------------------------------------------------------- Hàng đã giao

class KhoOutController extends _PagedController<KhoOutRow, KhoOutQuery> {
  @override
  int get perPage => KhoMoiApi.maxPerPage;

  @override
  String keyOf(KhoOutRow item) => item.key;

  @override
  Future<KhoPageResult<KhoOutRow>> fetch(int page) async {
    final r = await ref
        .read(khoMoiApiProvider)
        .outDocs(arg, today: ref.read(khoTodayProvider), page: page);
    return (items: r.rows, total: r.total, meta: null);
  }
}

/// Dòng phiếu XK theo [KhoOutQuery] (một trang 100 phiếu, tải thêm khi cuộn).
final khoOutListProvider =
    AutoDisposeAsyncNotifierProviderFamily<
      KhoOutController,
      KhoPaged<KhoOutRow>,
      KhoOutQuery
    >(KhoOutController.new);

/// Ô tổng của Hàng đã giao (khoá không gồm ô tìm — gõ không tải lại).
final khoOutSummaryProvider = FutureProvider.autoDispose
    .family<KhoOutSummary, KhoOutQuery>((ref, q) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoMoiPermsProvider).read) return const KhoOutSummary();
      return ref
          .watch(khoMoiApiProvider)
          .outSummary(q, today: ref.watch(khoTodayProvider));
    });

// ---------------------------------------------------------------- Khách trả

class KhoReturnsController extends _PagedController<KhoReturnDoc, String> {
  @override
  int get perPage => 20;

  @override
  String keyOf(KhoReturnDoc item) => item.id;

  @override
  Future<KhoPageResult<KhoReturnDoc>> fetch(int page) async {
    final r = await ref
        .read(khoMoiApiProvider)
        .returns(q: arg, page: page, perPage: perPage);
    return (items: r.items, total: r.total, meta: null);
  }
}

/// Phiếu khách trả theo ô tìm (mã phiếu, serial, tên hàng).
final khoReturnsProvider =
    AutoDisposeAsyncNotifierProviderFamily<
      KhoReturnsController,
      KhoPaged<KhoReturnDoc>,
      String
    >(KhoReturnsController.new);

final khoReturnsSummaryProvider = FutureProvider.autoDispose<KhoReturnsSummary>(
  (ref) async {
    watchInventoryUnits(ref);
    if (!ref.watch(khoMoiPermsProvider).read) {
      return const KhoReturnsSummary();
    }
    return ref.watch(khoMoiApiProvider).returnsSummary();
  },
);

/// Lần giao (phiếu XK) theo ô tìm của form Nhận hàng khách trả.
final khoDeliveriesProvider = FutureProvider.autoDispose
    .family<({List<KhoDelivery> items, int total}), String>((ref, q) async {
      watchInventoryUnits(ref);
      return ref.watch(khoMoiApiProvider).deliveries(q: q);
    });

/// Trần hoàn tiền cho phần đang chọn (`POST /kho/returns/preview`).
final khoReturnPreviewProvider = FutureProvider.autoDispose
    .family<({int value, int refundMax}), KhoReturnPreviewKey>((ref, k) {
      return ref.watch(khoMoiApiProvider).returnPreview(k.body);
    });

// ---------------------------------------------------------------- Hóa đơn VAT

class KhoInvoicesController
    extends _PagedController<KhoInvoiceRow, KhoInvoiceFilter> {
  @override
  int get perPage => 50;

  @override
  String keyOf(KhoInvoiceRow item) => item.id;

  @override
  Future<KhoPaged<KhoInvoiceRow>> build(KhoInvoiceFilter arg) async {
    if (!ref.watch(khoOutPermsProvider).vat) {
      watchInventoryUnits(ref);
      return KhoPaged(items: const [], total: 0, page: 1, perPage: perPage);
    }
    return super.build(arg);
  }

  @override
  Future<KhoPageResult<KhoInvoiceRow>> fetch(int page) async {
    final r = await ref
        .read(khoMoiApiProvider)
        .invoices(arg, page: page, perPage: perPage);
    return (items: r.rows, total: r.total, meta: r);
  }
}

/// Cây của màn Xuất hóa đơn VAT theo lọc; [KhoPaged.meta] là
/// [KhoInvoicePage] mới nhất (đếm tab, ô số).
final khoInvoicesProvider =
    AutoDisposeAsyncNotifierProviderFamily<
      KhoInvoicesController,
      KhoPaged<KhoInvoiceRow>,
      KhoInvoiceFilter
    >(KhoInvoicesController.new);

// ---------------------------------------------------------------- ghi + đọc

/// Lượt ghi / đọc hàng loạt của các màn Xuất hàng.
class KhoOutActions {
  const KhoOutActions(this._ref, this._api);
  final Ref _ref;
  final KhoMoiApi _api;

  void _bump() => _ref.read(inventoryRevisionProvider.notifier).state++;

  /// Nhận hàng khách trả (thân [khoReturnBody]); trả phiếu TH.
  Future<KhoReturnDoc> createReturn(Map<String, Object?> body) async {
    final d = await _api.createReturn(body);
    _bump();
    return d;
  }

  Future<void> cancelReturn(String id) async {
    await _api.cancelReturn(id);
    _bump();
  }

  /// Sửa hóa đơn một cây; [changes] chỉ trường đã đổi.
  Future<KhoInvoiceRow> updateInvoice(
    String unitId,
    Map<String, Object?> changes,
  ) async {
    final r = await _api.updateInvoice(unitId, changes);
    _bump();
    return r;
  }

  Future<({int updated, int locked})> markInvoices(
    List<String> ids, {
    required bool issued,
  }) async {
    final r = await _api.markInvoices(ids, issued: issued);
    _bump();
    return r;
  }

  Future<int> fillInvoiceRate(
    KhoInvoiceFilter f, {
    required double? rate,
    required bool onlyEmpty,
  }) async {
    final n = await _api.fillInvoiceRate(f, rate: rate, onlyEmpty: onlyEmpty);
    _bump();
    return n;
  }

  /// Mọi dòng phiếu XK khớp [q] (Xuất Excel — không chỉ phần đã tải). Trần
  /// [maxPages] trang 100 phiếu.
  Future<List<KhoOutRow>> fetchAllOut(
    KhoOutQuery q, {
    int maxPages = 50,
  }) async {
    final today = _ref.read(khoTodayProvider);
    final out = <KhoOutRow>[];
    var docs = 0;
    for (var page = 1; page <= maxPages; page++) {
      final p = await _api.outDocs(q, today: today, page: page);
      out.addAll(p.rows);
      docs += p.docs;
      if (p.docs == 0 || docs >= p.total) break;
    }
    return out;
  }

  /// Mã đơn + khách của các đơn (`GET /orders/{id}`); đơn không đọc được
  /// (thiếu `orders.read`, đã xoá) bỏ qua.
  Future<Map<String, KhoHoldOrder>> orders(Iterable<String> ids) async {
    final out = <String, KhoHoldOrder>{};
    final list = ids.toSet().toList();
    for (var i = 0; i < list.length; i += 6) {
      final chunk = list.sublist(i, i + 6 > list.length ? list.length : i + 6);
      final got = await Future.wait([
        for (final id in chunk)
          _api
              .holdOrder(id)
              .then<KhoHoldOrder?>((o) => o)
              .catchError((_) => null),
      ]);
      for (final o in got) {
        if (o != null) out[o.id] = o;
      }
    }
    return out;
  }
}

final khoOutActionsProvider = Provider<KhoOutActions>(
  (ref) => KhoOutActions(ref, ref.watch(khoMoiApiProvider)),
);
