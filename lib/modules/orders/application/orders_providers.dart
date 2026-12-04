import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_envelope.dart';
import '../../inventory/inventory.dart';
import '../data/company_profile_api.dart';
import '../data/orders_api.dart';
import '../domain/company_profile.dart';
import '../domain/order_list.dart';
import '../domain/order_units.dart';
import '../domain/preorders.dart';

export '../data/company_profile_api.dart'
    show CompanyProfileApi, companyProfileApiProvider;
export '../data/orders_api.dart' show OrdersApi, ordersApiProvider;

// ---------------------------------------------------------------- đơn theo cây

/// Chi tiết đơn theo cây (TNP_DON_HANG_THEO_CAY §6). Đọc lại khi Kho ghi hoặc
/// việc xưởng đổi (thợ tick, báo vấn đề).
final orderUnitsProvider = FutureProvider.autoDispose
    .family<OrderUnits, String>((ref, orderId) async {
      watchInventoryUnits(ref);
      ref.watch(orderRevisionProvider);
      return ref.watch(ordersApiProvider).orderUnits(orderId);
    });

/// Tăng sau mỗi lượt ghi đơn (ghi thu, tạo đơn) — danh sách và chi tiết đơn
/// đọc lại cùng lúc.
final orderRevisionProvider = StateProvider<int>((ref) => 0);

void bumpOrders(WidgetRef ref) =>
    ref.read(orderRevisionProvider.notifier).state++;

typedef OrderListQuery = ({OrderListFilter filter, String q});

/// Các đơn đã tải của một tab, theo trang server.
@immutable
class OrdersListState {
  const OrdersListState({
    required this.rows,
    required this.page,
    required this.hasMore,
    this.loadingMore = false,
    this.loadFailed = false,
  });

  /// Đơn đã lọc theo tab ("Cần thu" chỉ giữ đơn còn phải thu).
  final List<OrderRow> rows;

  /// Trang server cuối cùng đã tải.
  final int page;

  /// Server còn trang sau.
  final bool hasMore;
  final bool loadingMore;

  /// Lượt tải thêm vừa hỏng: dừng tự tải, chờ người dùng bấm thử lại (không
  /// thì ô "đang tải" cuối danh sách tự gọi lại mãi khi mạng hỏng).
  final bool loadFailed;
}

/// Danh sách đơn (bản mẫu NWUQNP), phân trang 50 đơn, tải thêm khi cuộn tới
/// cuối (sửa 27/11/2026 — trước chỉ có 100 đơn mới nhất).
///
/// "Cần thu" = còn phải thu > 0, chưa huỷ. API chỉ lọc MỘT trạng thái thu mỗi
/// lần nên lọc ở app; một trang có thể không có đơn nào còn nợ, nên mỗi lượt
/// lấy tiếp trang tới khi có thêm [_dueFill] đơn hoặc hết (tối đa
/// [_maxPagesPerStep] trang một lượt).
class OrdersListController
    extends AutoDisposeFamilyAsyncNotifier<OrdersListState, OrderListQuery> {
  static const pageSize = 50;
  static const _dueFill = 20;
  static const _maxPagesPerStep = 6;
  int _generation = 0;

  bool get _due => arg.filter == OrderListFilter.due;

  Future<Paged<OrderRow>> _fetch(int page) {
    final q = arg.q.trim();
    return ref
        .read(ordersApiProvider)
        .listOrders(
          search: q.isEmpty ? null : q,
          // Cần giao = mọi đơn Đã chốt (gồm Sẵn sàng giao): không gửi
          // `split_ready` (API `withReadiness`).
          status: arg.filter == OrderListFilter.deliver ? 'processing' : null,
          page: page,
          perPage: pageSize,
        );
  }

  /// Tải từ trang [from]; [seen] chặn đơn lặp khi đơn mới chen vào làm dịch
  /// trang giữa hai lượt.
  Future<({List<OrderRow> rows, int page, bool hasMore})> _step(
    int from,
    Set<String> seen,
  ) async {
    final rows = <OrderRow>[];
    var page = from;
    var more = true;
    for (var i = 0; i < _maxPagesPerStep; i++) {
      page = from + i;
      final res = await _fetch(page);
      for (final o in res.items) {
        if (_due && o.remaining <= 0) continue;
        if (seen.add(o.id)) rows.add(o);
      }
      more = res.hasMore && res.items.isNotEmpty;
      if (!more || !_due || rows.length >= _dueFill) break;
    }
    return (rows: rows, page: page, hasMore: more);
  }

  @override
  Future<OrdersListState> build(OrderListQuery arg) async {
    ref.watch(orderRevisionProvider);
    ref.watch(inventoryRevisionProvider);
    // Lượt tải thêm đang bay của bản trước bị bỏ (xem loadMore).
    _generation++;
    final r = await _step(1, <String>{});
    return OrdersListState(rows: r.rows, page: r.page, hasMore: r.hasMore);
  }

  Future<void> loadMore() async {
    final cur = state.valueOrNull;
    if (cur == null || cur.loadingMore || !cur.hasMore) return;
    final gen = _generation;
    state = AsyncData(
      OrdersListState(
        rows: cur.rows,
        page: cur.page,
        hasMore: cur.hasMore,
        loadingMore: true,
      ),
    );
    try {
      final r = await _step(cur.page + 1, {for (final o in cur.rows) o.id});
      if (gen != _generation) return;
      state = AsyncData(
        OrdersListState(
          rows: [...cur.rows, ...r.rows],
          page: r.page,
          hasMore: r.hasMore,
        ),
      );
    } catch (_) {
      if (gen != _generation) return;
      state = AsyncData(
        OrdersListState(
          rows: cur.rows,
          page: cur.page,
          hasMore: cur.hasMore,
          loadFailed: true,
        ),
      );
    }
  }
}

final ordersListProvider = AsyncNotifierProvider.autoDispose
    .family<OrdersListController, OrdersListState, OrderListQuery>(
      OrdersListController.new,
    );

final ordersDueProvider = FutureProvider.autoDispose<OrdersDue>((ref) async {
  ref.watch(orderRevisionProvider);
  ref.watch(inventoryRevisionProvider);
  return ref.watch(ordersApiProvider).ordersDue();
});

/// Đơn đặt trước (Bán hàng › Thêm, Đợt 5 câu 36): đọc lại khi đơn hoặc Kho
/// đổi (ghi cọc, huỷ đơn, nhận lô).
final preordersProvider = FutureProvider.autoDispose<Preorders>((ref) async {
  ref.watch(orderRevisionProvider);
  ref.watch(inventoryRevisionProvider);
  return ref.watch(ordersApiProvider).preorders();
});

/// Sửa đơn (`PUT /orders/{id}`: trạng thái, huỷ + tiền đã thu, hẹn giao) rồi
/// báo danh sách / chi tiết đơn / Kho đọc lại (Đã giao xuất kho, huỷ trả cây).
Future<void> updateOrder(
  WidgetRef ref,
  String orderId, {
  OrderStatus? status,
  OrderSettlement? settlement,
  DateTime? deliverOn,
  bool clearDeliverOn = false,
  DateTime? holdUntil,
}) async {
  await ref
      .read(ordersApiProvider)
      .update(
        orderId,
        status: status,
        settlement: settlement,
        deliverOn: deliverOn,
        clearDeliverOn: clearDeliverOn,
        holdUntil: holdUntil,
      );
  bumpOrders(ref);
  if (status != null) ref.read(inventoryRevisionProvider.notifier).state++;
}

/// Đổi yêu cầu Đàn điện mặc định cả đơn rồi báo chi tiết đơn đọc lại
/// (`summary.ep` đổi theo).
Future<void> setOrderEpRequestDefault(
  WidgetRef ref,
  String orderId,
  String? request,
) async {
  await ref.read(ordersApiProvider).setEpRequestDefault(orderId, request);
  bumpOrders(ref);
}

/// Giao đơn với ngày giao (`PATCH /orders/{id}/status`, KH-17) rồi báo đơn +
/// Kho đọc lại (cây sang Đã giao, phiếu xuất kho mang ngày giao). Lỗi 422
/// (`delivered_at`: ngày sau hôm nay / tháng đã khoá sổ) ném ra nguyên vẹn
/// để sheet hiện dưới ô ngày; đơn giữ trạng thái cũ nên không đọc lại.
Future<void> deliverOrder(
  WidgetRef ref,
  String orderId, {
  required DateTime deliveredAt,
}) async {
  await ref.read(ordersApiProvider).deliver(orderId, deliveredAt: deliveredAt);
  bumpOrders(ref);
  ref.read(inventoryRevisionProvider.notifier).state++;
}

/// Gỡ một dòng chờ khỏi đơn rồi báo đơn + Kho đọc lại (dòng lô trả về mở
/// bán trước). Trả giá trị đơn sau khi gỡ.
Future<double?> removeOrderPendingLine(
  WidgetRef ref,
  String orderId,
  String lineId,
) async {
  final after = await ref
      .read(ordersApiProvider)
      .removePendingLine(orderId, lineId);
  bumpOrders(ref);
  ref.read(inventoryRevisionProvider.notifier).state++;
  return after;
}

/// Tách đơn rồi báo đơn + Kho đọc lại (cây / phần giữ đổi đơn). Trả id
/// đơn mới.
Future<String> splitOrder(
  WidgetRef ref,
  String orderId, {
  required List<Map<String, Object>> lines,
  DateTime? holdUntil,
}) async {
  final id = await ref
      .read(ordersApiProvider)
      .split(orderId, lines: lines, holdUntil: holdUntil);
  bumpOrders(ref);
  ref.read(inventoryRevisionProvider.notifier).state++;
  return id;
}

/// Ghi một đợt thu cho đơn rồi báo danh sách / chi tiết đơn đọc lại.
Future<void> recordOrderPayment(
  WidgetRef ref,
  String orderId, {
  required int amount,
  required DateTime paidAt,
  required PaymentMethod method,
  String? accountId,
  String? note,
}) async {
  await ref
      .read(ordersApiProvider)
      .recordPayment(
        orderId,
        amount: amount,
        paidAt: paidAt,
        method: method,
        accountId: accountId,
        note: note,
      );
  bumpOrders(ref);
}

// ---------------------------------------------------------------- phiếu in

/// Đầu phiếu in (treo D #49): thông tin công ty + logo đã tải. Không bao giờ
/// lỗi — API cũ (404), mất mạng hay logo hỏng đều rơi về [CompanyBrand.none]
/// / không logo, phiếu in tên công ty + ô chữ cái như trước.
final companyBrandProvider = FutureProvider.autoDispose<CompanyBrand>((
  ref,
) async {
  final api = ref.watch(companyProfileApiProvider);
  final CompanyProfile profile;
  try {
    profile = await api.profile();
  } catch (_) {
    return CompanyBrand.none;
  }
  final url = profile.logoUrl;
  final logo = url == null ? null : await api.logo(url);
  return CompanyBrand(profile: profile, logo: logo);
});
