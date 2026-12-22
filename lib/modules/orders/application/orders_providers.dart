import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/network/paged_list.dart';
import '../../../security/session/session_controller.dart';
import '../../inventory/inventory.dart';
import '../data/orders_api.dart';
import '../domain/cancel_settlement.dart';
import '../domain/order_list.dart';
import '../domain/order_merge.dart';
import '../domain/order_prints.dart';
import '../domain/order_units.dart';
import '../domain/preorders.dart';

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

/// Một danh sách đơn: tab + ô tìm + tấm lọc (trạng thái thu, ngày chốt, loại khách).
typedef OrderListQuery = ({
  OrderListFilter filter,
  String q,
  OrderPayStatus? pay,
  OrderWhen? when,
  OrderCustomerTier? tier,
});

/// Danh sách đơn theo tab (`group`), trạng thái thu, ngày và loại khách: server
/// lọc, tải thêm khi cuộn tới cuối.
class OrdersListController
    extends PagedListController<OrderRow, OrderListQuery> {
  @override
  void watchChanges() {
    ref.watch(orderRevisionProvider);
    ref.watch(inventoryRevisionProvider);
  }

  @override
  Future<Paged<OrderRow>> fetch(int page) {
    final q = arg.q.trim();
    final range = arg.when?.range(ref.read(inventoryTodayProvider));
    return ref
        .read(ordersApiProvider)
        .listOrders(
          search: q.isEmpty ? null : q,
          group: arg.filter.name,
          payStatus: arg.pay?.name,
          closedFrom: range?.$1,
          closedTo: range?.$2,
          customerTier: arg.tier?.wire,
          page: page,
          perPage: PagedListController.pageSize,
        );
  }

  @override
  String idOf(OrderRow row) => row.id;
}

final ordersListProvider = AsyncNotifierProvider.autoDispose
    .family<OrdersListController, PagedListState<OrderRow>, OrderListQuery>(
      OrdersListController.new,
    );

typedef OrderCountsQuery = ({
  OrderPayStatus? pay,
  OrderWhen? when,
  OrderCustomerTier? tier,
});

/// Số đơn mỗi tab theo tấm lọc đang áp.
final orderTabCountsProvider = FutureProvider.autoDispose
    .family<OrderTabCounts, OrderCountsQuery>((ref, q) async {
      ref.watch(orderRevisionProvider);
      ref.watch(inventoryRevisionProvider);
      final range = q.when?.range(ref.watch(inventoryTodayProvider));
      return ref
          .watch(ordersApiProvider)
          .tabCounts(
            payStatus: q.pay?.name,
            closedFrom: range?.$1,
            closedTo: range?.$2,
            customerTier: q.tier?.wire,
          );
    });

/// Dữ liệu tổng hợp 2×2 (`GET /orders/summary`); trả null an toàn nếu API/mock cũ lỗi.
final ordersSummaryProvider = FutureProvider.autoDispose
    .family<OrderSummaryData?, OrderCountsQuery>((ref, q) async {
      ref.watch(orderRevisionProvider);
      ref.watch(inventoryRevisionProvider);
      final range = q.when?.range(ref.watch(inventoryTodayProvider));
      try {
        return await ref
            .watch(ordersApiProvider)
            .summary(
              payStatus: q.pay?.name,
              closedFrom: range?.$1,
              closedTo: range?.$2,
              customerTier: q.tier?.wire,
            );
      } on Object {
        return null;
      }
    });

/// Danh sách đơn giữ hàng quá hạn chưa cọc (`sales_policy.unpaidHoldDays`).
final ordersOverdueHoldProvider = FutureProvider.autoDispose<List<OrderRow>>((
  ref,
) async {
  ref.watch(orderRevisionProvider);
  ref.watch(inventoryRevisionProvider);
  final holdDays = ref.watch(
    sessionProvider.select((s) => s.salesPolicy.unpaidHoldDays),
  );
  if (holdDays == null) return const [];
  final today = ref.watch(inventoryTodayProvider);
  final cutoff = DateTime(
    today.year,
    today.month,
    today.day,
  ).subtract(Duration(days: holdDays));
  try {
    return await ref.watch(ordersApiProvider).overdueHoldOrders(cutoff);
  } on Object {
    return const [];
  }
});

// --------------------------------------------------------------------- duyệt

/// Duyệt / từ chối đơn (`orders.approve`, vai Quản lý trở lên).
final canApproveOrdersProvider = Provider<bool>(
  (ref) => ref.watch(accessProvider).can('orders.approve'),
);

/// Cảnh báo đọc lại lúc mở tấm Duyệt (nợ của khách đổi theo ngày).
final orderApprovalFlagsProvider = FutureProvider.autoDispose
    .family<List<OrderFlag>, String>(
      (ref, id) => ref.watch(ordersApiProvider).approvalFlags(id),
    );

/// Đơn đang chờ duyệt, mới nhất trước: một lượt duyệt tối đa 50 đơn.
Future<List<OrderRow>> waitingOrders(WidgetRef ref) async =>
    (await ref
            .read(ordersApiProvider)
            .listOrders(group: OrderListFilter.wait.name))
        .items;

/// Tìm đơn trên máy chủ ở mọi trạng thái (đơn cũ, đã huỷ, đã gộp cũng ra).
Future<List<OrderRow>> searchOrders(WidgetRef ref, String text) async =>
    (await ref.read(ordersApiProvider).listOrders(search: text.trim())).items;

/// Duyệt đơn rồi báo danh sách / chi tiết / Kho đọc lại.
Future<List<OrderApproveResult>> approveOrders(
  WidgetRef ref,
  List<String> ids,
) async {
  final results = await ref.read(ordersApiProvider).approve(ids);
  bumpOrders(ref);
  ref.read(inventoryRevisionProvider.notifier).state++;
  return results;
}

/// Đơn và Kho đọc lại sau khi đơn đổi hàng hoặc đổi tiền.
void _bumpAll(WidgetRef ref) {
  bumpOrders(ref);
  ref.read(inventoryRevisionProvider.notifier).state++;
}

/// Từ chối duyệt: đơn huỷ, hàng mở bán lại.
Future<void> rejectOrder(
  WidgetRef ref,
  String orderId, {
  required String reason,
  CancelSplit? split,
}) async {
  await ref
      .read(ordersApiProvider)
      .reject(
        orderId,
        reason: reason,
        split: split,
        on: ref.read(inventoryTodayProvider),
      );
  _bumpAll(ref);
}

// ----------------------------------------------------- huỷ, hoàn, lịch thu

/// Huỷ đơn; đã thu tiền thì kèm cách chia [split].
Future<void> cancelOrder(
  WidgetRef ref,
  String orderId, {
  required String reason,
  CancelSplit? split,
}) async {
  await ref
      .read(ordersApiProvider)
      .cancel(orderId, reason: reason, split: split);
  _bumpAll(ref);
}

/// Gia hạn giữ hàng của đơn chưa cọc.
Future<void> extendOrderHold(
  WidgetRef ref,
  String orderId,
  DateTime until,
) async {
  await ref.read(ordersApiProvider).extendHold(orderId, until);
  bumpOrders(ref);
}

/// Nhả hàng của đơn quá hạn giữ, chưa cọc: đơn huỷ, cây mở bán lại (Kho
/// đọc lại như huỷ đơn).
Future<void> releaseOrderHold(WidgetRef ref, String orderId) async {
  await ref.read(ordersApiProvider).releaseHold(orderId);
  _bumpAll(ref);
}

/// Hoàn nốt tiền còn nợ khách của đơn đã huỷ.
Future<void> refundCancelledOrder(
  WidgetRef ref,
  String orderId, {
  required int amount,
  required DateTime on,
  String? accountId,
}) async {
  await ref
      .read(ordersApiProvider)
      .refundCancelled(orderId, amount: amount, on: on, accountId: accountId);
  bumpOrders(ref);
}

/// Ghi lịch thu; rỗng = bỏ lịch.
Future<void> saveOrderPaymentPlan(
  WidgetRef ref,
  String orderId,
  List<Map<String, Object?>> plan,
) async {
  await ref.read(ordersApiProvider).savePaymentPlan(orderId, plan);
  bumpOrders(ref);
}

// ------------------------------------------------------------------ gộp đơn

final mergeCandidatesProvider = FutureProvider.autoDispose
    .family<List<MergeCandidate>, String>((ref, orderId) {
      ref.watch(orderRevisionProvider);
      return ref.watch(ordersApiProvider).mergeCandidates(orderId);
    });

/// [ids] nối bằng dấu phẩy để làm khoá.
typedef MergeQuery = ({String ids, MergeVat? vat});

final mergePreviewProvider = FutureProvider.autoDispose
    .family<MergePreview, MergeQuery>((ref, q) {
      ref.watch(orderRevisionProvider);
      return ref.watch(ordersApiProvider).mergePreview(q.ids.split(','), q.vat);
    });

/// Yêu cầu gộp đang chờ của một đơn (null = mọi đơn người này thấy).
final pendingMergesProvider = FutureProvider.autoDispose
    .family<List<MergeRequest>, String?>((ref, orderId) {
      ref.watch(orderRevisionProvider);
      return ref.watch(ordersApiProvider).mergeRequests(orderId: orderId);
    });

final mergeRequestProvider = FutureProvider.autoDispose
    .family<MergeRequest, String>((ref, id) {
      ref.watch(orderRevisionProvider);
      return ref.watch(ordersApiProvider).mergeRequest(id);
    });

/// Chạy một lệnh gộp rồi báo đơn và Kho đọc lại. Lỗi cũng đọc lại: thường là
/// đơn hoặc yêu cầu vừa đổi ở nơi khác.
Future<T> runMerge<T>(
  WidgetRef ref,
  Future<T> Function(OrdersApi api) write,
) async {
  // Tấm có thể đã đóng khi máy chủ trả lời.
  final orders = ref.read(orderRevisionProvider.notifier);
  final stock = ref.read(inventoryRevisionProvider.notifier);
  try {
    return await write(ref.read(ordersApiProvider));
  } finally {
    orders.state++;
    stock.state++;
  }
}

/// Đơn đặt trước (Bán hàng › Thêm, Đợt 5 câu 36): đọc lại khi đơn hoặc Kho
/// đổi (ghi cọc, huỷ đơn, nhận lô).
final preordersProvider = FutureProvider.autoDispose<Preorders>((ref) async {
  ref.watch(orderRevisionProvider);
  ref.watch(inventoryRevisionProvider);
  return ref.watch(ordersApiProvider).preorders();
});

/// Sửa đơn (`PUT /orders/{id}`: trạng thái, hẹn giao, hạn giữ, VAT, Sale, địa chỉ giao)
/// rồi báo danh sách / chi tiết đơn / Kho đọc lại.
Future<void> updateOrder(
  WidgetRef ref,
  String orderId, {
  OrderStatus? status,
  DateTime? deliverOn,
  bool clearDeliverOn = false,
  DateTime? holdUntil,
  String? vatMode,
  int? vatAmount,
  int? value,
  String? ownerId,
  bool confirmOwnerChange = false,
  OrderShipTo? shipTo,
  bool clearShipTo = false,
}) async {
  await ref
      .read(ordersApiProvider)
      .update(
        orderId,
        status: status,
        deliverOn: deliverOn,
        clearDeliverOn: clearDeliverOn,
        holdUntil: holdUntil,
        vatMode: vatMode,
        vatAmount: vatAmount,
        value: value,
        ownerId: ownerId,
        confirmOwnerChange: confirmOwnerChange,
        shipTo: shipTo,
        clearShipTo: clearShipTo,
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

/// Giao cả đơn (`PATCH /orders/{id}/status`, KH-17) hoặc một đợt ([batchNo],
/// `POST /orders/{id}/batches/{no}/deliver`) với ngày giao, rồi báo đơn + Kho
/// đọc lại (cây sang Đã giao, phiếu xuất kho mang ngày giao). Lỗi 422
/// (`delivered_at`: ngày sau hôm nay / tháng đã khoá sổ) ném ra nguyên vẹn
/// để sheet hiện dưới ô ngày; đơn giữ trạng thái cũ nên không đọc lại.
Future<void> deliverOrder(
  WidgetRef ref,
  String orderId, {
  required DateTime deliveredAt,
  int? batchNo,
}) async {
  final api = ref.read(ordersApiProvider);
  await (batchNo == null
      ? api.deliver(orderId, deliveredAt: deliveredAt)
      : api.deliverBatch(orderId, batchNo, deliveredAt: deliveredAt));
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

/// Chia / sửa các đợt giao rồi báo đơn đọc lại (hàng trong kho không đổi).
Future<void> saveOrderBatches(
  WidgetRef ref,
  String orderId,
  List<Map<String, Object?>> batches,
) async {
  await ref.read(ordersApiProvider).saveBatches(orderId, batches);
  bumpOrders(ref);
}

/// Bỏ giao đợt gần nhất rồi báo đơn + Kho đọc lại.
Future<void> undeliverOrderBatch(WidgetRef ref, String orderId, int no) async {
  await ref.read(ordersApiProvider).undeliverBatch(orderId, no);
  bumpOrders(ref);
  ref.read(inventoryRevisionProvider.notifier).state++;
}

/// Thêm một dòng khác vào đơn rồi báo đơn đọc lại (không chạm kho).
Future<void> addOrderExtraLine(
  WidgetRef ref,
  String orderId,
  SellExtra line,
) async {
  await ref.read(ordersApiProvider).addExtraLine(orderId, line);
  bumpOrders(ref);
}

/// Gỡ một dòng khác khỏi đơn rồi báo đơn đọc lại.
Future<void> removeOrderExtraLine(
  WidgetRef ref,
  String orderId,
  String lineId,
) async {
  await ref.read(ordersApiProvider).removeExtraLine(orderId, lineId);
  bumpOrders(ref);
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

/// Đếm một lượt in chứng từ rồi đọc lại đơn ("Đã in N lần"). Lỗi bỏ qua: giấy
/// đã ra máy in, không có gì để người dùng làm lại.
Future<void> countOrderPrint(
  WidgetRef ref,
  String orderId,
  OrderDocType type,
) async {
  // Màn in có thể đã đóng khi máy chủ trả lời.
  final revision = ref.read(orderRevisionProvider.notifier);
  try {
    await ref.read(ordersApiProvider).countPrint(orderId, type);
    revision.state++;
  } catch (_) {}
}
