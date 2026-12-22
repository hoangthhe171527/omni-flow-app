import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../inventory/inventory.dart';
import '../domain/cancel_settlement.dart';
import '../domain/order_batches.dart';
import '../domain/order_lines.dart';
import '../domain/order_list.dart';
import '../domain/order_merge.dart';
import '../domain/order_note.dart';
import '../domain/order_prints.dart';
import '../domain/order_units.dart';
import '../domain/payment_plan.dart';
import '../domain/preorders.dart';

final ordersApiProvider = Provider<OrdersApi>((ref) {
  return OrdersApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  );
});

/// Client `/orders/*` của app: danh sách, chi tiết theo cây, ghi thu. Tách
/// khỏi `InventoryApi` ngày 29/11/2026; tạo đơn từ cây (`POST
/// /orders/from-units`) vẫn nằm ở Kho vì nó đi từ màn bán của Kho.
class OrdersApi {
  OrdersApi(this._api, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _api;

  /// Khoá chống gửi lặp cho lệnh thêm dòng khác (`idempotency`).
  final IdempotencyKeys _keys;

  static String _e(String id) => Uri.encodeComponent(id);

  /// Khoá lọc chung của danh sách và số đếm tab.
  static Map<String, Object?> _filters({
    String? search,
    String? payStatus,
    DateTime? closedFrom,
    DateTime? closedTo,
    String? customerTier,
  }) => {
    'search': search,
    'pay_status': payStatus,
    'closed_from': closedFrom == null
        ? null
        : InventoryFormat.isoDay(closedFrom),
    'closed_to': closedTo == null ? null : InventoryFormat.isoDay(closedTo),
    'customer_tier': customerTier,
  };

  /// Chi tiết đơn theo cây (TNP_DON_HANG_THEO_CAY §4.1): `GET /orders/{id}`
  /// (mã, khách, giá trị, đã thu) + `GET /orders/{id}/units` (cây theo nhóm).
  Future<OrderUnits> orderUnits(String orderId) async {
    final id = _e(orderId);
    final (order, units) = await (
      _api.get('/orders/$id'),
      _api.get('/orders/$id/units'),
    ).wait;
    final o = order.object;
    final data = units.object;
    // Thành tiền từng dòng: chỉ người có quyền giá đơn nhận `cost.lines`.
    final lines = o.child('cost').mapList('lines');
    final amounts = <String, double>{
      for (final l in lines)
        ?l.str('id'): (l.dbl('qty') ?? 1) * (l.dbl('unit_price') ?? 0),
    };
    final pending = o
        .mapList('pending_lines')
        .map((j) => OrderPendingLine.fromJson(j, amounts: amounts))
        .toList();
    final unitLines = data.mapList('units');
    final summary = data['summary'];
    const holdKinds = {'unit', 'sku', 'lot', 'lot_item'};
    final meta = o.child('metadata');
    final vatAmount = o.dbl('vat_amount') ?? 0;
    return OrderUnits(
      code: o.str('code') ?? orderId,
      customerName: o.str('customer_name') ?? '',
      value: o.dbl('value') ?? 0,
      vat: vatAmount,
      vatMode: o.str('vat_mode') ?? (vatAmount > 0 ? 'custom' : 'none'),
      vatRate: o.dbl('vat_rate')?.round(),
      paid: o.dbl('paid') ?? 0,
      status: OrderStatus.parse(o['status']),
      payStatus: OrderPayStatus.parse(o['pay_status']),
      payments: o.mapList('payments').map(OrderPayment.fromJson).toList(),
      units: unitLines.map(OrderUnit.fromJson).toList(),
      inShopSummary: switch (summary) {
        {'in_shop': final num n} => n.toInt(),
        _ => null,
      },
      epSummary: OrderEpSummary.fromSummary(summary),
      epRequestDefault: readOrderWorkRequestDefault(o),
      deliverOn: o.day('deliver_on'),
      deliveredOn: o.day('delivered_on'),
      ownerId: o.str('owner_id'),
      ownerName: o.str('owner_name'),
      shipTo: OrderShipTo.parse(o['ship_to']),
      settlement: CancelSettlement.parse(o['cancel_settlement']),
      plan: o.mapList('payment_plan').map(PlanItem.fromJson).toList(),
      unplanned: o.intOr('unplanned'),
      mergedInto: orderRef(o['merged_into']),
      mergedSnapshot: MergedSnapshot.parse(o['merged_snapshot']),
      mergedFrom: o.mapList('merged_from').map(orderRef).nonNulls.toList(),
      customerPhone: switch (o.str('customer_phone')) {
        final p? when p.trim().isNotEmpty => p.trim(),
        _ => null,
      },
      holdUntil: o.day('hold_until'),
      flags: OrderFlag.listOf(o),
      cancellation: OrderCancellation.parse(o['cancellation']),
      approvedByName: o.str('approved_by_name'),
      customerId: o.str('customer_id'),
      priceMode: o.str('price_mode'),
      // Như API `OrderHold::hasDeposit`: đã thu hoặc cọc ghi trên đơn.
      hasDeposit: (o.dbl('paid') ?? 0) > 0 || (meta.dbl('deposit') ?? 0) > 0,
      holdsStock:
          unitLines.isNotEmpty ||
          pending.any((p) => p.kind != OrderPendingKind.pick) ||
          lines.any((l) => holdKinds.contains(l.child('item_ref').str('kind'))),
      pending: pending,
      lines: o.mapList('lines').map(OrderLine.fromJson).toList(),
      batches: o.mapList('batches').map(OrderBatch.fromJson).toList(),
      prints: parseOrderPrints(o.child('prints')),
      costChanges: OrderCostChange.listOf(o),
      note: meta.str('note'),
      orderedOn: DateUtilsX.parse(o['closed_at'] ?? o['created_at']),
    );
  }

  /// Đổi yêu cầu mặc định cả đơn (`PATCH /orders/{id}/ep-request`, API Đợt 3b
  /// DD-22): cây không đặt riêng đổi theo, việc Đàn điện đang mở của chúng
  /// cũng đổi. 422 khi đơn đã huỷ / mã ngoài danh mục; 403 khi không được sửa
  /// đơn.
  Future<void> setEpRequestDefault(String orderId, String? request) =>
      _api.patch(
        '/orders/${_e(orderId)}/ep-request',
        body: orderWorkRequestDefaultBody(request),
      );

  /// Thân lượt đổi yêu cầu mặc định (Đợt 3a `03-YEU-CAU-XU-LY.md` §3.1):
  /// chỉ `work_request {value} | null` — không gửi `ep_request` để API gỡ được
  /// trường cũ ở bước "contract" (§7).
  static Map<String, Object?> orderWorkRequestDefaultBody(String? request) => {
    'work_request': request == null ? null : {'value': request},
  };

  /// Chia / sửa các đợt giao (`PUT /orders/{id}/batches`, Bản Chính đợt 3);
  /// [batches] từ `OrderBatchPlan.body`, rỗng = đơn giao một lần. 422 mang câu
  /// của server (khoá `batches`), 409 khi người khác vừa sửa đơn.
  Future<void> saveBatches(
    String orderId,
    List<Map<String, Object?>> batches,
  ) => _api.put('/orders/${_e(orderId)}/batches', body: {'batches': batches});

  /// Giao một đợt: xuất kho hàng của đợt, [deliveredAt] là ngày phiếu. Lỗi ngày
  /// như [deliver].
  Future<void> deliverBatch(
    String orderId,
    int no, {
    required DateTime deliveredAt,
  }) => _api.post(
    '/orders/${_e(orderId)}/batches/$no/deliver',
    body: {'delivered_at': InventoryFormat.isoDay(deliveredAt)},
  );

  /// Bỏ giao đợt giao gần nhất: hàng về kho, vẫn giữ cho đơn, phiếu xuất huỷ.
  Future<void> undeliverBatch(String orderId, int no) =>
      _api.post('/orders/${_e(orderId)}/batches/$no/undeliver');

  /// Đếm một lượt in chứng từ (`POST /orders/{id}/prints/{type}`).
  Future<void> countPrint(String orderId, OrderDocType type) =>
      _api.post('/orders/${_e(orderId)}/prints/${type.name}');

  /// Một trang ghi chú nội bộ, mới nhất trước; [cursor] từ trang trước.
  Future<OrderNotes> notes(String orderId, {String? cursor}) async {
    final res = await _api.get(
      '/orders/${_e(orderId)}/notes',
      query: {'cursor': cursor},
    );
    return OrderNotes(
      res.list.map(OrderNote.fromJson).toList(),
      res.raw.str('next_cursor'),
    );
  }

  /// Người xem được đơn này.
  Future<List<NotePerson>> notePeople(String orderId) async => (await _api.get(
    '/orders/${_e(orderId)}/note-people',
  )).list.map(notePerson).toList();

  /// Viết ghi chú, nhắc [mentions]. Trả về người được nhắc mà không xem được
  /// đơn: họ không nhận thông báo.
  Future<List<NotePerson>> addNote(
    String orderId,
    String body,
    List<String> mentions,
  ) async {
    final path = '/orders/${_e(orderId)}/notes';
    final payload = {'body': body, 'mentions': mentions};
    final res = await _keys.run(
      IdempotencyKeys.signature('POST', path, payload),
      (headers) => _api.send('POST', path, body: payload, headers: headers),
    );
    return res.raw.mapList('skipped_mentions').map(notePerson).toList();
  }

  Future<void> removeNote(String orderId, String noteId) =>
      _api.delete('/orders/${_e(orderId)}/notes/${_e(noteId)}');

  /// Đơn đặt trước (`GET /sales/preorders`, Đợt 5 câu 36): đơn còn hàng chưa
  /// về, gom theo lô + lô còn mở bán trước.
  Future<Preorders> preorders() async =>
      Preorders.fromJson((await _api.get('/sales/preorders')).object);

  /// Một TRANG đơn (`GET /orders`, mới nhất trước; server cắt `per_page`
  /// ở 100). [group] = tab (`OrderListFilter.name`), server lọc — kể cả "Còn
  /// nợ" (trước 17/12/2026 app tự lọc trên từng trang).
  ///
  /// `with_units=1` (câu 15): mỗi đơn kèm `units_progress` — số cây x/y và
  /// "Sẵn sàng giao" (suy) cho dòng danh sách.
  Future<Paged<OrderRow>> listOrders({
    String? search,
    String? group,
    String? payStatus,
    DateTime? closedFrom,
    DateTime? closedTo,
    String? customerTier,
    int page = 1,
    int perPage = 50,
  }) async {
    final res = await _api.get(
      '/orders',
      query: {
        ..._filters(
          search: search,
          payStatus: payStatus,
          closedFrom: closedFrom,
          closedTo: closedTo,
          customerTier: customerTier,
        ),
        'group': group,
        'page': page,
        'per_page': perPage,
        'with_units': 1,
      },
    );
    final items = res.list.map(OrderRow.fromJson).toList();
    return Paged(
      items: items,
      // API cũ không gửi `pagination`: coi là trang cuối, không lặp mãi.
      pagination:
          res.pagination ??
          ApiPagination(
            currentPage: page,
            lastPage: page,
            perPage: perPage,
            total: items.length,
          ),
    );
  }

  /// Số đơn mỗi tab (`GET /orders/summary` `by_group`), cùng bộ lọc với danh
  /// sách, bỏ riêng tab.
  Future<OrderTabCounts> tabCounts({
    String? payStatus,
    DateTime? closedFrom,
    DateTime? closedTo,
    String? customerTier,
  }) async {
    final data = await summary(
      payStatus: payStatus,
      closedFrom: closedFrom,
      closedTo: closedTo,
      customerTier: customerTier,
    );
    return data.tabCounts;
  }

  /// Tổng hợp danh sách đơn (`GET /orders/summary`): số tab + tiền cho dải 2×2.
  Future<OrderSummaryData> summary({
    String? payStatus,
    DateTime? closedFrom,
    DateTime? closedTo,
    String? customerTier,
  }) async {
    final res = await _api.get(
      '/orders/summary',
      query: _filters(
        payStatus: payStatus,
        closedFrom: closedFrom,
        closedTo: closedTo,
        customerTier: customerTier,
      ),
    );
    final obj = res.object;
    final groups = obj.child('by_group');
    final value = obj.dbl('total_value') ?? 0;
    final vat = obj.dbl('total_vat') ?? 0;
    final paid = obj.dbl('total_paid') ?? 0;
    final outstanding = obj.dbl('outstanding') ?? (value + vat - paid);
    return OrderSummaryData(
      tabCounts: {
        for (final f in OrderListFilter.values) f: groups.intOr(f.name),
      },
      total: obj.intOr('total'),
      totalValue: value,
      totalVat: vat,
      totalPaid: paid,
      outstanding: outstanding < 0 ? 0 : outstanding,
    );
  }

  /// Đơn giữ hàng quá hạn chưa cọc (`status=processing&pay_status=unpaid&closed_to=...`).
  Future<List<OrderRow>> overdueHoldOrders(DateTime cutoff) async {
    final res = await _api.get(
      '/orders',
      query: {
        'status': 'processing',
        'pay_status': 'unpaid',
        'closed_to': InventoryFormat.isoDay(cutoff),
        'per_page': 20,
        'sort': 'closed',
        'sort_dir': 'asc',
      },
    );
    return res.list.map(OrderRow.fromJson).toList();
  }

  /// Cảnh báo tính lại ngay lúc duyệt (`GET /orders/{id}/approval`).
  Future<List<OrderFlag>> approvalFlags(String orderId) async =>
      OrderFlag.listOf(
        (await _api.get('/orders/${_e(orderId)}/approval')).object,
      );

  /// Duyệt một hoặc nhiều đơn (`POST /orders/approve`, tối đa 50, quyền
  /// `orders.approve`). Đơn lỗi (người khác vừa duyệt, vừa huỷ) không chặn đơn
  /// khác: kết quả trả theo từng đơn.
  Future<List<OrderApproveResult>> approve(List<String> ids) async {
    const path = '/orders/approve';
    final body = {'ids': ids};
    final res = await _keys.run(
      IdempotencyKeys.signature('POST', path, body),
      (headers) => _api.send('POST', path, body: body, headers: headers),
    );
    return [
      for (final r in res.list)
        (
          id: r.strOr('id', ''),
          code: r.strOr('code', ''),
          ok: r['ok'] == true,
          message: r.str('message'),
        ),
    ];
  }

  /// Từ chối duyệt: `PATCH /orders/{id}/status` `{status: cancelled,
  /// cancellation: {kind: rejected, reason}}`; đơn đã thu cọc kèm cách chia
  /// tiền [split] ngày [on] (API 422 khi thiếu).
  Future<void> reject(
    String orderId, {
    required String reason,
    CancelSplit? split,
    DateTime? on,
  }) async {
    final path = '/orders/${_e(orderId)}/status';
    final body = {
      'status': OrderStatus.cancelled.wire,
      'cancellation': {'kind': 'rejected', 'reason': reason.trim()},
      if (split != null && on != null)
        'settlement': split.settlementBody(InventoryFormat.isoDay(on)),
    };
    await _keys.run(
      IdempotencyKeys.signature('PATCH', path, body),
      (headers) => _api.send('PATCH', path, body: body, headers: headers),
    );
  }

  /// Huỷ đơn (`POST /orders/{id}/cancel`): hàng mở bán lại; đơn đã thu tiền
  /// kèm cách chia [split]. 422 mang câu của server theo ô.
  Future<void> cancel(
    String orderId, {
    required String reason,
    CancelSplit? split,
  }) => _api.post(
    '/orders/${_e(orderId)}/cancel',
    body: {'reason': reason.trim(), ...?split?.cancelBody},
  );

  /// Gia hạn giữ hàng (`POST /orders/{id}/extend-hold`, Bản Chính 6A): từ
  /// hôm nay; đơn chưa cọc không quá số ngày công ty cho phép (422 theo ô
  /// `hold_until`).
  Future<void> extendHold(String orderId, DateTime until) => _api.post(
    '/orders/${_e(orderId)}/extend-hold',
    body: {'hold_until': InventoryFormat.isoDay(until)},
  );

  /// Nhả hàng (`POST /orders/{id}/release-hold`): đơn quá hạn giữ mà khách
  /// chưa cọc → huỷ, hàng mở bán lại. Chưa quá hạn / đã cọc → 422 `id`.
  Future<void> releaseHold(String orderId) =>
      _api.post('/orders/${_e(orderId)}/release-hold');

  /// Hoàn nốt tiền còn nợ khách của đơn đã huỷ
  /// (`POST /orders/{id}/cancel-refunds`).
  Future<void> refundCancelled(
    String orderId, {
    required int amount,
    required DateTime on,
    String? accountId,
  }) => _api.post(
    '/orders/${_e(orderId)}/cancel-refunds',
    body: {
      'amount': amount,
      'date': InventoryFormat.isoDay(on),
      'account_id': ?accountId,
    },
  );

  /// Ghi cả lịch thu (`PUT /orders/{id}/payment-plan`); rỗng = bỏ lịch.
  Future<void> savePaymentPlan(
    String orderId,
    List<Map<String, Object?>> plan,
  ) => _api.put('/orders/${_e(orderId)}/payment-plan', body: {'plan': plan});

  /// Đơn chưa giao của cùng khách, đơn [orderId] đứng đầu.
  Future<List<MergeCandidate>> mergeCandidates(String orderId) async {
    final o = (await _api.get(
      '/orders/${_e(orderId)}/merge-candidates',
    )).object;
    return [
      MergeCandidate.fromJson(o.child('order')),
      ...o.mapList('candidates').map(MergeCandidate.fromJson),
    ];
  }

  static Map<String, Object?> _mergeBody(List<String> ids, MergeVat? vat) => {
    'order_ids': ids,
    'vat_mode': ?vat?.wire,
  };

  /// Đơn mới sẽ ra sao, chưa ghi gì.
  Future<MergePreview> mergePreview(List<String> ids, MergeVat? vat) async =>
      MergePreview.fromJson(
        (await _api.post(
          '/orders/merge/preview',
          body: _mergeBody(ids, vat),
        )).object,
      );

  /// Gộp các đơn thành một đơn mới (quyền `orders.approve`).
  Future<OrderRef> merge(List<String> ids, MergeVat? vat) async =>
      _newOrder(await _api.post('/orders/merge', body: _mergeBody(ids, vat)));

  /// Người bán gửi yêu cầu gộp cho quản trị.
  Future<void> requestMerge(List<String> ids, String reason) => _api.post(
    '/order-merge-requests',
    body: {'order_ids': ids, 'reason': reason.trim()},
  );

  /// Yêu cầu gộp đang chờ; [orderId] = chỉ yêu cầu có đơn đó.
  Future<List<MergeRequest>> mergeRequests({String? orderId}) async =>
      (await _api.get(
        '/order-merge-requests',
        query: {'status': 'pending', 'order_id': orderId, 'per_page': 20},
      )).list.map(MergeRequest.fromJson).toList();

  Future<MergeRequest> mergeRequest(String id) async => MergeRequest.fromJson(
    (await _api.get('/order-merge-requests/${_e(id)}')).object,
  );

  /// Chấp nhận yêu cầu: gộp ngay. Đơn đã đổi sau khi gửi → 409.
  Future<OrderRef> approveMerge(String id, MergeVat? vat) async => _newOrder(
    await _api.post(
      '/order-merge-requests/${_e(id)}/approve',
      body: {'vat_mode': ?vat?.wire},
    ),
  );

  Future<void> rejectMerge(String id, String note) => _api.post(
    '/order-merge-requests/${_e(id)}/reject',
    body: {'note': note.trim()},
  );

  Future<void> withdrawMerge(String id) =>
      _api.post('/order-merge-requests/${_e(id)}/withdraw');

  static OrderRef _newOrder(ApiEnvelope res) =>
      orderRef(res.object) ?? (id: '', code: 'đơn mới');

  /// Sửa đơn: `PUT /orders/{id}` — đổi trạng thái (Mở lại) hoặc hẹn giao. App chỉ gửi trạng thái trong
  /// `OrderStatus.wire` (không bao giờ `awaiting` / `partial`); sai thứ tự,
  /// cây chưa giữ / chưa về → 422 mang câu của server.
  Future<void> update(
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
    await _api.put(
      '/orders/${_e(orderId)}',
      body: {
        'status': ?status?.wire,
        if (deliverOn != null)
          'deliver_on': InventoryFormat.isoDay(deliverOn)
        else if (clearDeliverOn)
          'deliver_on': null,
        // Giữ hàng đến (Đợt 5, câu 37): ngày không trước hôm nay (422).
        if (holdUntil != null) 'hold_until': InventoryFormat.isoDay(holdUntil),
        'vat_mode': ?vatMode,
        'vat_amount': ?vatAmount,
        'value': ?value,
        'owner_id': ?ownerId,
        if (confirmOwnerChange) 'confirm_owner_change': true,
        if (shipTo != null)
          'ship_to': shipTo.toJson()
        else if (clearShipTo)
          'ship_to': null,
      },
    );
  }

  /// Giao đơn (bước "Đã giao", rà soát Kho 03/12 KH-17, D:671-673):
  /// `PATCH /orders/{id}/status` `{status: delivered, delivered_at}` —
  /// [deliveredAt] là ngày phiếu xuất kho. Ngày sau hôm nay hoặc thuộc tháng
  /// đã khoá sổ → 422 `delivered_at`, đơn giữ trạng thái cũ (API #199; API
  /// cũ bỏ qua `delivered_at` và ghi hôm nay). Cây chưa giữ / chưa về → 422
  /// `status` như `PUT`.
  Future<void> deliver(String orderId, {required DateTime deliveredAt}) async {
    await _api.patch(
      '/orders/${_e(orderId)}/status',
      body: {
        'status': OrderStatus.delivered.wire,
        'delivered_at': InventoryFormat.isoDay(deliveredAt),
      },
    );
  }

  /// Gỡ một dòng chờ khỏi đơn còn mở (`DELETE /orders/{id}/lines/{lineId}`,
  /// treo A1): dòng lô trả cây / số lượng về mở bán trước. 422 mang câu của
  /// server (đơn đã giao / huỷ, dòng cuối, đã thu vượt giá trị mới).
  /// Trả giá trị đơn sau khi gỡ (`meta.value_after`).
  Future<double?> removePendingLine(String orderId, String lineId) async {
    final res = await _api.delete('/orders/${_e(orderId)}/lines/${_e(lineId)}');
    final meta = res.raw['meta'];
    return meta is Map ? (meta['value_after'] as num?)?.toDouble() : null;
  }

  /// Thêm một "Dòng khác" vào đơn còn mở (`POST /orders/{id}/extra-lines`,
  /// Tạo đơn 9): phí, phụ kiện gõ tay — không chạm kho. Một khoá cho một
  /// lượt gửi: bấm lại khi chưa có câu trả lời không thêm hai dòng.
  Future<void> addExtraLine(String orderId, SellExtra line) async {
    final path = '/orders/${_e(orderId)}/extra-lines';
    final body = line.toJson();
    await _keys.run(
      IdempotencyKeys.signature('POST', path, body),
      (headers) => _api.send('POST', path, body: body, headers: headers),
    );
  }

  /// Gỡ một dòng khác (`DELETE /orders/{id}/extra-lines/{lineId}`). 422 mang
  /// câu của server (đơn đã giao / huỷ, đã thu vượt giá trị mới).
  Future<void> removeExtraLine(String orderId, String lineId) =>
      _api.delete('/orders/${_e(orderId)}/extra-lines/${_e(lineId)}');

  /// Ghi một đợt thu: `POST /orders/{id}/payments` (như web). [accountId]
  /// = tài khoản nhận (Sổ quỹ); null thì không gửi (API nhận thiếu). Tháng đã
  /// khoá sổ → 422 `paid_at` mang câu của server.
  Future<void> recordPayment(
    String orderId, {
    required int amount,
    required DateTime paidAt,
    required PaymentMethod method,
    String? accountId,
    String? note,
  }) async {
    await _api.post(
      '/orders/${_e(orderId)}/payments',
      body: {
        'amount': amount,
        'paid_at': InventoryFormat.isoDay(paidAt),
        'method': method.wire,
        'account_id': ?accountId,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
  }
}
