import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/json.dart';
import '../../customers/customers.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart';
import '../domain/receive.dart';

final inventoryApiProvider = Provider<InventoryApi>((ref) {
  return InventoryApi(ref.watch(apiClientProvider));
});

/// Kết quả `PUT /units/{id}` — cây sau khi sửa + cảnh báo serial trùng.
typedef UnitUpdateResult = ({InventoryUnit unit, List<SerialWarning> warnings});

/// Kết quả `POST /tasks/from-units`: số việc đã tạo và id các cây bị bỏ qua
/// (đang có việc tân trang chưa xong).
typedef SendToWorkshopResult = ({int created, List<String> skipped});

/// Kết quả `POST /inventory/units/move`: cây sau khi chuyển, số đã chuyển, số
/// bị bỏ qua.
typedef MoveResult = ({List<InventoryUnit> units, int moved, int skipped});

/// Số của lệnh gỡ một cây khỏi đơn (docs/kho-moi/03): bản xem trước
/// `GET /orders/{id}/units/{unitId}/removal` hoặc `meta` của lệnh gỡ.
/// [blocked] = câu chặn của server (cùng câu 422), null = gỡ được.
typedef OrderUnitRemoval = ({
  double price,
  double valueBefore,
  double valueAfter,
  double paid,
  double deposit,
  bool depositOverValue,
  String? blocked,
});

OrderUnitRemoval _removal(Map<String, dynamic> m) {
  final removed = m['removed'] is Map
      ? (m['removed'] as Map).cast<String, dynamic>()
      : const <String, dynamic>{};
  final blocked = m['blocked'] is Map
      ? (m['blocked'] as Map).cast<String, dynamic>().str('message')
      : null;
  return (
    price: removed.dbl('price') ?? 0,
    valueBefore: m.dbl('value_before') ?? 0,
    valueAfter: m.dbl('value_after') ?? 0,
    paid: m.dbl('paid') ?? 0,
    deposit: m.dbl('deposit') ?? 0,
    depositOverValue: m['deposit_over_value'] == true,
    blocked: blocked,
  );
}

/// Kết quả `POST /lots/{id}/units`.
typedef AddUnitsResult = ({Lot lot, int created, List<SerialWarning> warnings});

/// Client `/inventory/*` (capability `inventory`) + `POST /orders/from-units`
/// + đơn còn mở của khách + tìm / tạo nhanh khách cho luồng bán. Danh sách,
/// chi tiết và ghi thu đơn ở `orders/data/orders_api.dart`. Đường dẫn tương đối với `/api/v1`.
///
/// Body ghi đúng tên khoá của controller API (`UnitController`,
/// `LotController`, `OrderController::fromUnits`).
class InventoryApi {
  InventoryApi(this._api);

  final ApiClient _api;

  static String _e(String id) => Uri.encodeComponent(id);

  static List<SerialWarning> _warnings(ApiEnvelope res) {
    final meta = res.raw['meta'];
    if (meta is! Map) return const [];
    return [
      for (final w in meta.cast<String, dynamic>().mapList('warnings'))
        SerialWarning.fromJson(w),
    ];
  }

  // ---------------- tồn kho ----------------

  /// `GET /inventory/units` — mặc định (không `place`/`lot_id`/`customer_id`)
  /// API trả hàng đang trong kho.
  Future<UnitPage> listUnits({
    String? place,
    String? sale,
    String? category,
    String? lotId,
    String? customerId,
    String? locationId,
    String? q,
    String? condition,
    int limit = 50,
    int offset = 0,
  }) async {
    final res = await _api.get(
      '/inventory/units',
      query: {
        'place': place,
        'sale': sale,
        // `missing`: cây "Không thấy" — API chỉ trả chúng khi lọc đúng khoá này.
        'condition': condition,
        'category': category,
        'lot_id': lotId,
        'customer_id': customerId,
        'location_id': locationId,
        'q': q,
        'limit': limit,
        'offset': offset,
      },
    );
    final meta = res.raw['meta'];
    return UnitPage(
      items: res.list.map(InventoryUnit.fromJson).toList(),
      total: meta is Map
          ? meta.cast<String, dynamic>().intOr('total')
          : res.list.length,
    );
  }

  Future<InventoryUnit> getUnit(String id) async {
    final res = await _api.get('/inventory/units/${_e(id)}');
    return InventoryUnit.fromJson(res.object);
  }

  /// `PUT /inventory/units/{id}` — chỉ gửi khoá có trong [fields] (`serial`,
  /// `condition`, `list_price`, `yen_price`, `color`, `category`, `note`,
  /// `place`, `defect_tags`). Giá trị null = xoá. `defect_tags` chỉ nhận nhãn
  /// có trong [defectTags] (API trả 422 nếu lạ).
  Future<UnitUpdateResult> updateUnit(
    String id,
    Map<String, Object?> fields,
  ) async {
    final res = await _api.put('/inventory/units/${_e(id)}', body: fields);
    return (unit: InventoryUnit.fromJson(res.object), warnings: _warnings(res));
  }

  /// `POST /inventory/units/reserve` — giữ / đặt trước cho khách, hoặc "Để
  /// bán lẻ" (`retail: true`, không khách). Cọc ghi vào cây đầu tiên.
  Future<List<InventoryUnit>> reserve({
    required List<String> unitIds,
    String? customerId,
    bool retail = false,
    Map<String, num>? prices,
    num? deposit,
    String? note,
    String? depositPaidAt,
    String? moneyAccountId,
    String? expiresAt,
  }) async {
    final res = await _api.post(
      '/inventory/units/reserve',
      body: {
        'unit_ids': unitIds,
        if (retail) 'retail': true,
        if (!retail) 'customer_id': customerId,
        if (prices != null && prices.isNotEmpty) 'prices': prices,
        if (!retail && deposit != null) 'deposit': deposit,
        'note': ?note,
        // Đợt B (`inventory.reservations`): ngày nhận cọc, nguồn tiền, hạn
        // giữ (Y-m-d) — chỉ gửi khi có, API cũ không biết các khoá này.
        if (!retail) 'deposit_paid_at': ?depositPaidAt,
        if (!retail) 'money_account_id': ?moneyAccountId,
        if (!retail) 'expires_at': ?expiresAt,
      },
    );
    return res.list.map(InventoryUnit.fromJson).toList();
  }

  /// `POST /inventory/units/release` — bỏ giữ.
  Future<List<InventoryUnit>> release(List<String> unitIds) async {
    final res = await _api.post(
      '/inventory/units/release',
      body: {'unit_ids': unitIds},
    );
    return res.list.map(InventoryUnit.fromJson).toList();
  }

  /// `GET /inventory/units/summary` — app chỉ đọc `multi_location`.
  Future<StockSummary> stockSummary() async {
    final res = await _api.get('/inventory/units/summary');
    return StockSummary.fromJson(res.object);
  }

  // ---------------- vị trí, thẻ kho (Đợt A) ----------------

  /// `GET /inventory/locations` — cả vị trí đã lưu trữ (lọc ở chỗ dùng).
  Future<List<StockLocation>> listLocations() async {
    final res = await _api.get('/inventory/locations');
    return res.list.map(StockLocation.fromJson).toList();
  }

  /// `POST /inventory/units/move` — chuyển nhiều cây sang [toLocationId]. Cây
  /// đã ở nơi đến / đang về / đã giao bị bỏ qua (`meta.skipped`).
  Future<MoveResult> moveUnits({
    required List<String> unitIds,
    required String toLocationId,
  }) async {
    final res = await _api.post(
      '/inventory/units/move',
      body: {'unit_ids': unitIds, 'to_location_id': toLocationId},
    );
    final meta = res.raw['meta'];
    final m = meta is Map
        ? meta.cast<String, dynamic>()
        : const <String, dynamic>{};
    return (
      units: res.list.map(InventoryUnit.fromJson).toList(),
      moved: m.strList('moved').length,
      skipped: m.strList('skipped').length,
    );
  }

  /// `GET /inventory/units/{id}/ledger` — thẻ kho, mới nhất trước.
  Future<List<LedgerRow>> unitLedger(String id) async {
    final res = await _api.get('/inventory/units/${_e(id)}/ledger');
    return res.list.map(LedgerRow.fromJson).toList();
  }

  // ---------------- ảnh, nhãn lỗi (Đợt A) ----------------

  Future<List<UnitPhoto>> unitPhotos(String id) async {
    final res = await _api.get('/inventory/units/${_e(id)}/photos');
    return res.list.map(UnitPhoto.fromJson).toList();
  }

  /// `POST /inventory/units/{id}/photos` multipart `files[]` (ảnh đã nén ở
  /// máy). Trả lại toàn bộ ảnh của cây.
  Future<List<UnitPhoto>> uploadPhotos(
    String id,
    List<({String path, String name})> files,
  ) async {
    final res = await _api.uploadMany(
      '/inventory/units/${_e(id)}/photos',
      files: [
        for (final f in files)
          (field: 'files[]', path: f.path, filename: f.name),
      ],
    );
    return res.list.map(UnitPhoto.fromJson).toList();
  }

  /// `DELETE …/photos/{photoId}` — chỉ ảnh kho; xoá ảnh đại diện thì ảnh kế
  /// tiếp lên thay.
  Future<List<UnitPhoto>> deletePhoto(String id, String photoId) async {
    final res = await _api.delete(
      '/inventory/units/${_e(id)}/photos/${_e(photoId)}',
    );
    return res.list.map(UnitPhoto.fromJson).toList();
  }

  Future<List<UnitPhoto>> setCover(String id, String photoId) async {
    final res = await _api.put(
      '/inventory/units/${_e(id)}/cover',
      body: {'photo_id': photoId},
    );
    return res.list.map(UnitPhoto.fromJson).toList();
  }

  /// Nhãn lỗi của tenant (`GET /inventory/settings` → `defect_tags`).
  Future<List<String>> defectTags() async {
    final res = await _api.get('/inventory/settings');
    return res.object.strList('defect_tags');
  }

  // ---------------- Đợt B: danh mục, hàng số lượng, phiếu giữ ----------------

  /// Tên bậc giá (`GET /inventory/settings` → `price_tiers`, đủ ba bậc).
  Future<List<PriceTier>> priceTiers() async {
    final res = await _api.get('/inventory/settings');
    return PriceTier.listFrom(res.object);
  }

  /// `GET /inventory/categories` — danh sách phẳng, cả đã lưu trữ.
  Future<List<InvCategory>> listCategories() async {
    final res = await _api.get('/inventory/categories');
    return res.list.map(InvCategory.fromJson).toList();
  }

  /// `GET /inventory/products` — lọc loại gồm cả loại con; kèm `on_hand`.
  Future<List<InvProduct>> listProducts({
    String? categoryId,
    String? q,
    ProductTracking? tracking,
    int limit = 500,
  }) async {
    final res = await _api.get(
      '/inventory/products',
      query: {
        'category_id': categoryId,
        'q': q,
        'tracking': tracking?.wire,
        'limit': limit,
      },
    );
    return res.list.map(InvProduct.fromJson).toList();
  }

  /// `PUT /inventory/products/{id}` — app chỉ sửa tên và giá theo bậc
  /// ([prices]: bậc không gửi giữ giá cũ; giá trị null = xoá giá bậc đó).
  Future<InvProduct> updateProduct(
    String id, {
    String? name,
    Map<PriceTierKey, num?>? prices,
  }) async {
    final res = await _api.put(
      '/inventory/products/${_e(id)}',
      body: {
        if (name != null) 'name': name.trim(),
        if (prices != null && prices.isNotEmpty)
          'prices': {for (final e in prices.entries) e.key.wire: e.value},
      },
    );
    return InvProduct.fromJson(res.object);
  }

  /// `POST /inventory/stock/receive` — nhập hàng số lượng. Không gửi
  /// [locationId] thì vào vị trí mặc định; [unitCost] ghim làm giá vốn (chỉ
  /// người có `inventory.cost`).
  Future<InvProduct> receiveStock({
    required String productId,
    required int qty,
    String? locationId,
    num? unitCost,
    String? note,
  }) async {
    final res = await _api.post(
      '/inventory/stock/receive',
      body: {
        'product_id': productId,
        'qty': qty,
        'location_id': ?locationId,
        'unit_cost': ?unitCost,
        'note': ?note,
      },
    );
    return InvProduct.fromJson(res.object);
  }

  /// `POST /inventory/stock/transfer` — chuyển giữa hai vị trí.
  Future<InvProduct> transferStock({
    required String productId,
    required String from,
    required String to,
    required int qty,
  }) async {
    final res = await _api.post(
      '/inventory/stock/transfer',
      body: {'product_id': productId, 'from': from, 'to': to, 'qty': qty},
    );
    return InvProduct.fromJson(res.object);
  }

  /// `POST /inventory/stock/adjust` — đặt số thật sau kiểm đếm (bắt buộc ghi
  /// chú). Trả mã hàng sau khi ghi + chênh lệch (`meta.delta`). Tồn đổi giữa
  /// lúc đọc và ghi → 409.
  Future<({InvProduct product, int delta})> adjustStock({
    required String productId,
    required String locationId,
    required int qty,
    required String note,
  }) async {
    final res = await _api.post(
      '/inventory/stock/adjust',
      body: {
        'product_id': productId,
        'location_id': locationId,
        'qty': qty,
        'note': note.trim(),
      },
    );
    final meta = res.raw['meta'];
    return (
      product: InvProduct.fromJson(res.object),
      delta: meta is Map ? meta.cast<String, dynamic>().intOr('delta') : 0,
    );
  }

  /// `GET /inventory/reservations?status=` — mới nhất trước.
  Future<List<Reservation>> listReservations({
    ReservationStatus? status,
    int limit = 100,
  }) async {
    final res = await _api.get(
      '/inventory/reservations',
      query: {'status': status?.wire, 'limit': limit},
    );
    return res.list.map(Reservation.fromJson).toList();
  }

  // ---------------- Đợt C: trả hàng, kiểm kê, phiếu xuất ----------------

  /// `POST /inventory/units/{id}/return` — cây đã giao về kho, bán lại được.
  /// Không gửi [locationId] = vị trí mặc định; [condition] null = Chưa kiểm
  /// (API không nhận `missing`).
  Future<InventoryUnit> returnUnit(
    String id, {
    String? locationId,
    UnitCondition? condition,
    String? note,
  }) async {
    final n = note?.trim() ?? '';
    final res = await _api.post(
      '/inventory/units/${_e(id)}/return',
      body: {
        'location_id': ?locationId,
        'condition': ?condition?.wire,
        if (n.isNotEmpty) 'note': n,
      },
    );
    return InventoryUnit.fromJson(res.object);
  }

  /// `POST /inventory/units/{id}/found` — cây "Không thấy" (đã nhận) về kho,
  /// thẻ kho thêm dòng thấy lại (TNP_KHO_DOT_B_C §2.9). Không gửi [locationId]
  /// = vị trí mặc định; [condition] null = Chưa kiểm. Cây không `missing` hoặc
  /// chưa từng nhận → 422.
  Future<InventoryUnit> foundUnit(
    String id, {
    String? locationId,
    UnitCondition? condition,
    String? note,
  }) async {
    final n = note?.trim() ?? '';
    final res = await _api.post(
      '/inventory/units/${_e(id)}/found',
      body: {
        'location_id': ?locationId,
        'condition': ?condition?.wire,
        if (n.isNotEmpty) 'note': n,
      },
    );
    return InventoryUnit.fromJson(res.object);
  }

  /// `GET /inventory/counts?location_id=&status=` — mới nhất trước.
  Future<List<StockCount>> listCounts({
    String? locationId,
    CountStatus? status,
  }) async {
    final res = await _api.get(
      '/inventory/counts',
      query: {'location_id': locationId, 'status': status?.wire},
    );
    return res.list.map(StockCount.fromJson).toList();
  }

  /// `POST /inventory/counts {location_id}` — vị trí đang có phiên chưa duyệt
  /// thì API trả lại phiên đó.
  Future<StockCount> openCount(String locationId) async {
    final res = await _api.post(
      '/inventory/counts',
      body: {'location_id': locationId},
    );
    return StockCount.fromJson(res.object);
  }

  Future<StockCount> getCount(String id) async {
    final res = await _api.get('/inventory/counts/${_e(id)}');
    return StockCount.fromJson(res.object);
  }

  /// `PUT /inventory/counts/{id}` — gửi khoá nào thay khoá đó (cây thấy, số
  /// đếm hàng số lượng). Phiên không còn mở → 409.
  Future<StockCount> saveCount(
    String id, {
    List<String>? seenUnitIds,
    Map<String, int>? qty,
  }) async {
    final res = await _api.put(
      '/inventory/counts/${_e(id)}',
      body: {
        'seen_unit_ids': ?seenUnitIds,
        if (qty != null)
          'qty': [
            for (final e in qty.entries) {'product_id': e.key, 'qty': e.value},
          ],
      },
    );
    return StockCount.fromJson(res.object);
  }

  /// `POST …/submit` — chốt: cây không tick thành "Không thấy", chưa đổi sổ.
  Future<StockCount> submitCount(String id) async {
    final res = await _api.post('/inventory/counts/${_e(id)}/submit');
    return StockCount.fromJson(res.object);
  }

  /// `POST …/approve` (`inventory.settings`) — ghi sổ theo kết quả đã chốt.
  Future<StockCount> approveCount(String id) async {
    final res = await _api.post('/inventory/counts/${_e(id)}/approve');
    return StockCount.fromJson(res.object);
  }

  /// Cây theo sổ ở một vị trí: trong kho, trừ cây đã "Không thấy" (đọc hết
  /// các trang).
  Future<List<InventoryUnit>> countUnits(String locationId) async {
    const page = 200;
    final all = <InventoryUnit>[];
    for (var offset = 0; offset < 5000; offset += page) {
      final p = await listUnits(
        place: UnitPlace.inStock.wire,
        locationId: locationId,
        limit: page,
        offset: offset,
      );
      all.addAll(p.items);
      if (p.items.length < page || all.length >= p.total) break;
    }
    return [
      for (final u in all)
        if (u.condition != UnitCondition.missing) u,
    ];
  }

  /// `GET /inventory/slips/{no}` — phiếu xuất (dòng hàng, serial, ĐVT, tiền).
  Future<Slip> getSlip(String no) async {
    final res = await _api.get('/inventory/slips/${_e(no)}');
    return Slip.fromJson(res.object);
  }

  // ---------------- nhà cung cấp ----------------

  Future<List<Supplier>> listSuppliers() async {
    final res = await _api.get('/inventory/suppliers');
    return res.list.map(Supplier.fromJson).toList();
  }

  /// Danh sách đủ hồ sơ (+ số nợ khi có `inventory.lot_payments`).
  Future<List<SupplierDetail>> listSupplierDetails() async {
    final res = await _api.get('/inventory/suppliers');
    return res.list.map(SupplierDetail.fromJson).toList();
  }

  /// Chi tiết: thêm `lots` còn nợ / trả dư khi có quyền thanh toán lô.
  Future<SupplierDetail> getSupplier(String id) async {
    final res = await _api.get('/inventory/suppliers/${_e(id)}');
    return SupplierDetail.fromJson(res.object);
  }

  /// `PUT /inventory/suppliers/{id}` (cần `inventory.suppliers`).
  Future<SupplierDetail> updateSupplier(String id, SupplierInput input) async {
    final res = await _api.put(
      '/inventory/suppliers/${_e(id)}',
      body: input.toPayload(),
    );
    return SupplierDetail.fromJson(res.object);
  }

  /// `PUT /inventory/claims/{id}` (cần `inventory.lot_payments`) — đổi cách
  /// xử lý / đánh dấu đã giải quyết. Lô tự tính lại nợ và giá vốn.
  Future<LotClaim> updateClaim(String id, ClaimInput input) async {
    final res = await _api.put(
      '/inventory/claims/${_e(id)}',
      body: input.toPayload(),
    );
    return LotClaim.fromJson(res.object);
  }

  /// `POST /inventory/suppliers` — mã (tối đa 30 ký tự) + tên đầy đủ.
  Future<Supplier> createSupplier(String name) async {
    final n = name.trim();
    final res = await _api.post(
      '/inventory/suppliers',
      body: {'code': n.length > 30 ? n.substring(0, 30).trim() : n, 'name': n},
    );
    return Supplier.fromJson(res.object);
  }

  // ---------------- lô ----------------

  /// `POST /inventory/lots` — lô mới ở trạng thái Đã đặt hàng. [rate] chỉ có
  /// tác dụng với quyền thanh toán lô; `fees_from_previous` chép thuế phí dự
  /// kiến của lô trước cùng nhà cung cấp.
  Future<Lot> createLot({
    required String code,
    String? supplierId,
    String? orderedAt,
    String? eta,
    double? rate,
    bool feesFromPrevious = true,
  }) async {
    final res = await _api.post(
      '/inventory/lots',
      body: {
        'code': code.trim(),
        'supplier_id': supplierId,
        'ordered_at': orderedAt,
        'eta': eta,
        'rate': ?rate,
        'fees_from_previous': feesFromPrevious,
      },
    );
    return Lot.fromJson(res.object);
  }

  Future<List<Lot>> listLots() async {
    final res = await _api.get('/inventory/lots');
    return res.list.map(Lot.fromJson).toList();
  }

  Future<Lot> getLot(String id) async {
    final res = await _api.get('/inventory/lots/${_e(id)}');
    return Lot.fromJson(res.object);
  }

  /// `PUT /inventory/lots/{id}` `{expected_jpy}` — tổng ¥ dự kiến (API bỏ
  /// khoá với người thiếu quyền thanh toán lô). null = xoá.
  Future<Lot> setExpectedJpy(String id, num? yen) async {
    final res = await _api.put(
      '/inventory/lots/${_e(id)}',
      body: {'expected_jpy': yen},
    );
    return Lot.fromJson(res.object);
  }

  Future<List<InventoryUnit>> lotUnits(String id) async {
    final res = await _api.get('/inventory/lots/${_e(id)}/units');
    return res.list.map(InventoryUnit.fromJson).toList();
  }

  Future<AddUnitsResult> addUnits(
    String lotId,
    List<NewUnitInput> units,
  ) async {
    final res = await _api.post(
      '/inventory/lots/${_e(lotId)}/units',
      body: {'units': units.map((u) => u.toPayload()).toList()},
    );
    final meta = res.raw['meta'];
    return (
      lot: Lot.fromJson(res.object),
      created: meta is Map ? meta.cast<String, dynamic>().intOr('created') : 0,
      warnings: _warnings(res),
    );
  }

  /// `POST /inventory/lots/{id}/receive` — mặc định mọi cây "Đã nhận"; chỉ gửi
  /// cây thiếu / lỗi hoặc có serial bổ sung ([ReceiveLine.toPayload]).
  /// [locationId] chỉ gửi khi tenant có từ hai vị trí (không có thì API nhận
  /// vào vị trí mặc định).
  Future<({Lot lot, Map<String, int> counts})> receive(
    String lotId, {
    required String receivedAt,
    UnitCondition? condition,
    required List<ReceiveLine> results,
    String? locationId,
  }) async {
    final res = await _api.post(
      '/inventory/lots/${_e(lotId)}/receive',
      body: {
        'received_at': receivedAt,
        'condition': condition?.wire,
        'results': [for (final r in results) r.toPayload()],
        'location_id': ?locationId,
      },
    );
    final meta = res.raw['meta'];
    return (
      lot: Lot.fromJson(res.object),
      counts: meta is Map
          ? meta.cast<String, dynamic>().countMap('counts')
          : const <String, int>{},
    );
  }

  /// `PUT /inventory/lots/{id}/rate` — số = sửa tay; null = dùng ước tính.
  Future<Lot> setRate(String lotId, num? rate) async {
    final res = await _api.put(
      '/inventory/lots/${_e(lotId)}/rate',
      body: {'rate': rate},
    );
    return Lot.fromJson(res.object);
  }

  Future<Lot> addCost(String lotId, CostInput input) async {
    final res = await _api.post(
      '/inventory/lots/${_e(lotId)}/costs',
      body: input.toPayload(),
    );
    return Lot.fromJson(res.object);
  }

  Future<Lot> updateCost(String costId, CostInput input) async {
    final res = await _api.put(
      '/inventory/lot-costs/${_e(costId)}',
      body: input.toPayload(),
    );
    return Lot.fromJson(res.object);
  }

  Future<Lot> deleteCost(String costId) async {
    final res = await _api.delete('/inventory/lot-costs/${_e(costId)}');
    return Lot.fromJson(res.object);
  }

  /// `POST /inventory/lots/{id}/costs/pay` — ghi đã trả nhiều khoản dự kiến
  /// cùng ngày, cùng nguồn tiền. [amounts]: số ₫ từng khoản (id → ₫).
  Future<Lot> payCosts(
    String lotId, {
    required List<String> costIds,
    required String paidAt,
    String? moneyAccountId,
    Map<String, num>? amounts,
  }) async {
    final res = await _api.post(
      '/inventory/lots/${_e(lotId)}/costs/pay',
      body: {
        'cost_ids': costIds,
        'paid_at': paidAt,
        'money_account_id': moneyAccountId,
        if (amounts != null && amounts.isNotEmpty) 'amounts': amounts,
      },
    );
    return Lot.fromJson(res.object);
  }

  Future<List<MoneyAccount>> moneyAccounts() async {
    final res = await _api.get('/inventory/money-accounts');
    return res.list.map(MoneyAccount.fromJson).toList();
  }

  /// Tài khoản nhận tiền của Sổ chi phí cho đơn (`GET /orders/money-accounts`,
  /// quyền ghi đơn hoặc ghi thu): cọc của đơn mới, hoàn tiền khi huỷ.
  Future<List<MoneyAccount>> orderMoneyAccounts() async {
    final res = await _api.get('/orders/money-accounts');
    return res.list.map(MoneyAccount.fromJson).toList();
  }

  // ---------------- xưởng ----------------

  /// `POST /tasks/from-units` `{project_id, unit_ids[], section_id?}` — đưa cây
  /// vào xưởng, vào nhóm việc `sectionId` (bỏ trống: server chọn nhóm đầu):
  /// mỗi cây một việc của kế hoạch (`TaskUnitController::fromUnits`). 201
  /// `{data: việc[], meta: {created, skipped}}`; 403 không quản lý được kế
  /// hoạch; 404 cây không còn.
  ///
  /// Gọi từ tầng data của Kho (như web) thay vì qua `TasksApi`: Kho chỉ cần
  /// hai con số trong `meta`, không cần kiểu `Task`.
  Future<SendToWorkshopResult> sendToWorkshop({
    required String projectId,
    required List<String> unitIds,
    String? sectionId,
  }) async {
    final res = await _api.post(
      '/tasks/from-units',
      body: {
        'project_id': projectId,
        'unit_ids': unitIds,
        if (sectionId != null && sectionId.isNotEmpty) 'section_id': sectionId,
      },
    );
    final meta = res.raw['meta'];
    final m = meta is Map
        ? meta.cast<String, dynamic>()
        : const <String, dynamic>{};
    return (
      // Thiếu `meta.created` (không nên xảy ra) thì đếm mảng việc trả về.
      created: m['created'] == null ? res.list.length : m.intOr('created'),
      skipped: m.strList('skipped'),
    );
  }

  // ---------------- bán ----------------

  /// `POST /orders/from-units` — tạo đơn mới cho khách, hoặc thêm vào đơn đang
  /// mở ([orderId]). Trả mã đơn.
  ///
  /// Đợt B (`inventory.stock_qty`): [items] thêm dòng hàng số lượng (cùng
  /// hoặc thay [unitIds]); không có cây thì không gửi `unit_ids`.
  Future<({String id, String code, List<PriceWarning> warnings})> sell({
    required String customerId,
    required List<String> unitIds,
    Map<String, num>? prices,
    String? orderId,
    num? deposit,
    List<SellItem> items = const [],
    List<Map<String, Object?>> lotLines = const [],
    String? depositPaidAt,
    String? depositMethod,
    String? depositAccountId,
    String? deliverOn,
    String? note,
    String? holdUntil,
  }) async {
    final res = await _api.post(
      '/orders/from-units',
      body: {
        'customer_id': customerId,
        if (unitIds.isNotEmpty || (items.isEmpty && lotLines.isEmpty))
          'unit_ids': unitIds,
        if (items.isNotEmpty) 'items': [for (final i in items) i.toPayload()],
        // Đặt trước theo lô (treo A1): cây `{lot_id, iid}`, hàng mới chờ lô
        // `{lot_id, nid, qty}`; lỗi 422 `lot_lines.N.*`.
        if (lotLines.isNotEmpty) 'lot_lines': lotLines,
        if (prices != null && prices.isNotEmpty) 'prices': prices,
        'order_id': ?orderId,
        if (deposit != null && deposit > 0) ...{
          'deposit': deposit,
          // Cọc thành đợt thu "Cọc" thật (rà soát Bán hàng §4.1): ngày nhận,
          // hình thức, tài khoản. Không gửi ngày = cọc chỉ nằm ở metadata.
          'deposit_paid_at': ?depositPaidAt,
          'deposit_method': ?depositMethod,
          'deposit_account_id': ?depositAccountId,
        },
        'deliver_on': ?deliverOn,
        // Giữ hàng đến (Đợt 5, câu 37): đơn mới chưa cọc. Thiếu → API đặt
        // hôm nay + 7.
        'hold_until': ?holdUntil,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
    final o = res.object;
    return (
      id: o.strOr('id', ''),
      code: o.str('code') ?? o.strOr('id', ''),
      // Dưới giá sàn / dưới vốn (câu 39 + 41): cảnh báo, không chặn.
      warnings: o.mapList('price_warnings').map(PriceWarning.fromJson).toList(),
    );
  }

  /// Xem trước lệnh gỡ một cây khỏi đơn — không ghi (hộp xác nhận).
  Future<OrderUnitRemoval> orderUnitRemoval(
    String orderId,
    String unitId,
  ) async {
    final res = await _api.get(
      '/orders/${_e(orderId)}/units/${_e(unitId)}/removal',
    );
    return _removal(res.object);
  }

  /// Gỡ một cây khỏi đơn còn sống: `DELETE /orders/{id}/units/{unitId}`
  /// (quyền `orders.write` + `inventory.reserve`). Cây về Còn bán, giá trị đơn
  /// giảm đúng giá dòng; 422 mang câu của server (thu vượt, cây đã giao…).
  Future<OrderUnitRemoval> removeFromOrder(
    String orderId,
    String unitId,
  ) async {
    final res = await _api.delete('/orders/${_e(orderId)}/units/${_e(unitId)}');
    final meta = res.raw['meta'];
    return _removal(
      meta is Map ? meta.cast<String, dynamic>() : const <String, dynamic>{},
    );
  }

  /// Trạng thái đơn đã đóng với việc thêm hàng (`OrderLifecycle::isOpen` của
  /// API): đã giao, hoàn tất, huỷ. Đơn cũ `awaiting`/`partial` vẫn mở.
  static const _closedOrderStatuses = {'delivered', 'completed', 'cancelled'};

  /// Đơn còn mở (chưa giao, chưa huỷ) của một khách.
  Future<List<OpenOrder>> openOrders(String customerId) async {
    final res = await _api.get(
      '/orders',
      query: {'customer_id': customerId, 'per_page': 20},
    );
    return [
      for (final o in res.list)
        if (!_closedOrderStatuses.contains(o.str('status')))
          OpenOrder(
            id: o.strOr('id', ''),
            code: o.str('code') ?? o.strOr('id', ''),
            value: o.dbl('value') ?? 0,
          ),
    ];
  }

  /// Tìm khách theo tên / SĐT (`GET /customers?search=`).
  Future<List<InventoryCustomer>> searchCustomers(String search) async {
    final res = await _api.get(
      '/customers',
      query: {'search': search.trim(), 'page': 1, 'per_page': 6},
    );
    return [
      for (final row in res.list)
        if (Customer.fromJson(row) case final c)
          InventoryCustomer(
            id: c.id,
            name: c.name,
            phone: c.phone,
            priceTier: row.str('price_tier'),
          ),
    ];
  }

  /// Khách đã có SĐT này (`GET /customers/check-duplicate`) — null nếu chưa
  /// có hoặc hồ sơ thuộc người khác (không mở được).
  Future<InventoryCustomer?> customerByPhone(String phone) async {
    if (InventoryFormat.digits(phone).length < 6) return null;
    final res = await _api.get(
      '/customers/check-duplicate',
      query: {'phone': phone.trim()},
    );
    final data = res.data;
    final match = data is List
        ? (data.isEmpty ? null : (data.first as Map).cast<String, dynamic>())
        : res.object;
    if (match == null || match.isEmpty || match['in_scope'] == false) {
      return null;
    }
    final id = match.str('id');
    if (id == null) return null;
    return InventoryCustomer(
      id: id,
      name: match.str('display_name') ?? match.strOr('legal_name', 'Khách'),
      phone: match.strOr('primary_contact_phone', phone.trim()),
    );
  }

  /// Tạo nhanh khách lẻ (`POST /customers`, `DIRECT_CLIENT`).
  Future<InventoryCustomer> createCustomer({
    required String name,
    String? phone,
  }) async {
    final n = name.trim();
    final p = phone?.trim() ?? '';
    final res = await _api.post(
      '/customers',
      body: {
        'legal_name': n,
        'display_name': n,
        'customer_type': 'DIRECT_CLIENT',
        'primary_contact_name': n,
        if (p.isNotEmpty) 'primary_contact_phone': p,
      },
    );
    final c = Customer.fromJson(res.object);
    return InventoryCustomer(
      id: c.id,
      name: c.name.isEmpty ? n : c.name,
      phone: c.phone.isEmpty ? p : c.phone,
    );
  }
}
