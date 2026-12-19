import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../inventory/inventory_domain.dart';
import '../../inventory/inventory.dart' show inventoryRevisionProvider;
import '../data/nk_api.dart';
import '../domain/nk_costs.dart';
import '../domain/nk_forwarders.dart';
import '../domain/nk_lot_grid.dart';
import '../domain/nk_lot_ops.dart';
import '../domain/nk_models.dart';
import 'nk_providers.dart';

/// Mọi lượt ghi của app Nhập khẩu — màn chỉ gọi qua đây
/// (`test/architecture/core_layer_test`). Ghi xong báo các màn đọc lại.
final nkActionsProvider = Provider<NkActions>(
  (ref) => NkActions(ref, ref.watch(nkApiProvider)),
);

class NkActions {
  const NkActions(this._ref, this._api);

  final Ref _ref;
  final NkApi _api;

  Future<T> _bump<T>(Future<T> run) async {
    final out = await run;
    _ref.read(nkRevisionProvider.notifier).state++;
    return out;
  }

  /// Ghi lô (đầu lô, cây): màn Kho cùng đọc lại.
  Future<T> _bumpAll<T>(Future<T> run) async {
    final out = await _bump(run);
    _ref.read(inventoryRevisionProvider.notifier).state++;
    return out;
  }

  // ---------------- lô ----------------

  /// Lô hàng mới đủ ô (`POST /kho/lots`).
  Future<KhoLot> createLot(Map<String, Object?> body) =>
      _bumpAll(_api.createLotFull(body));

  /// Sửa đầu lô và / hoặc hàng của lô (`PUT /kho/lots/{id}`).
  Future<KhoLot> updateLot(String id, Map<String, Object?> body) =>
      _bumpAll(_api.updateLot(id, body));

  /// Xoá lô (`DELETE /kho/lots/{id}`): 422 `errors.id` = lý do chặn.
  Future<void> deleteLot(String id, String confirmCode) =>
      _bumpAll(_api.deleteLot(id, confirmCode));

  // ---------------- nhận hàng · ngày nhận · chốt (NK-3) ----------------

  /// Nhập kho (`POST /kho/lots/{id}/receive`, idempotency).
  Future<NkReceiveResult> receive(String id, Map<String, Object?> body) =>
      _bumpAll(_api.receive(id, body));

  Future<KhoLot> setReceivedAt(String id, String date) =>
      _bumpAll(_api.setReceivedAt(id, date));

  Future<KhoLot> unreceive(String id, String confirmCode) =>
      _bumpAll(_api.unreceive(id, confirmCode));

  Future<KhoLot> reopen(String id, String reason, String? note) =>
      _bumpAll(_api.reopen(id, reason, note));

  Future<KhoLot> close(
    String id, {
    required double rate,
    String? overrideReason,
    bool confirmRateChange = false,
  }) => _bumpAll(
    _api.close(
      id,
      rate: rate,
      overrideReason: overrideReason,
      confirmRateChange: confirmRateChange,
    ),
  );

  /// Bỏ cây không về khỏi lô (Bản Chính đợt 5): lô + đơn đặt trước đọc lại.
  Future<KhoLot> dropRows(String id, List<String> iids) =>
      _bumpAll(_api.dropRows(id, iids));

  /// Báo cây không về cho người sửa được lô (không đổi lô).
  Future<void> reportMissing(String id, List<String> iids, String? note) =>
      _api.reportMissing(id, iids, note);

  /// Xem trước chốt giá vốn (chỉ đọc).
  Future<NkClosePreview> closePreview(String id, double? rate) =>
      _api.closePreview(id, rate);

  /// Thay cả danh sách tệp của lô.
  Future<KhoLot> saveFiles(String id, List<KhoFile> files) =>
      _bumpAll(_api.saveFiles(id, files));

  /// Mở bán trước: mức (`presale_mode`) hoặc sale được bán (`presale_sales`)
  /// — `PUT /kho/lots/{id}` chỉ gửi khoá đổi.
  Future<KhoLot> setPresale(String id, Map<String, Object?> body) =>
      _bumpAll(_api.updateLot(id, body));

  // ---------------- đặt trước ----------------

  /// Đơn của cây đặt trước (chỉ đọc).
  Future<NkPreOrder> preOrder(String orderId) => _api.preOrder(orderId);

  Future<void> repricePre(
    String orderId,
    String lineId, {
    required int price,
    String? note,
  }) => _bumpAll(_api.repricePre(orderId, lineId, price: price, note: note));

  /// Bỏ đặt trước: đơn còn mở → gỡ dòng chờ; đơn huỷ / mất → gỡ đặt trước mồ
  /// côi của cây (web `LotPreEditDialog.release`).
  Future<void> releasePre({
    required String lotId,
    required String iid,
    NkPreOrder? order,
    NkPendingLine? line,
  }) => _bumpAll(
    order != null && !order.cancelled && line != null
        ? _api.removePreLine(order.id, line.lineId)
        : _api.releasePre(lotId, iid),
  );

  /// Danh mục hàng cho "Điền theo danh mục" (chỉ đọc).
  Future<List<NkCatalogRef>> catalog() => _api.catalog();

  Future<NkLot> updateShip(String id, Map<String, Object?> changes) =>
      _bump(_api.updateShip(id, changes));

  Future<NkLot> markProc(String id, String key, bool done) =>
      _bump(_api.markProc(id, key, done));

  // ---------------- quy trình (NK-8) ----------------

  /// Lưu quy trình + VAT vào giá vốn (`PUT /nk/settings`). Việc của lô tính
  /// lại theo quy trình mới: lô đọc lại, cài đặt đọc lại.
  Future<NkSettings> saveSettings(Map<String, Object?> body) async {
    final out = await _bump(_api.saveSettings(body));
    _ref.invalidate(nkSettingsProvider);
    return out;
  }

  // ---------------- tờ khai hải quan (NK-7) ----------------

  /// Lưu tờ khai; đưa vào chi phí thì khoản của lô đổi: lô Kho cùng đọc lại.
  Future<NkCustomsSaved> saveCustoms(String lotId, Map<String, Object?> body) =>
      _bumpAll(_api.saveCustoms(lotId, body));

  // ---------------- cược vỏ ----------------

  Future<NkLot> addDeposit(
    String lotId, {
    required int amount,
    required String date,
    String? holder,
    String? accountId,
    String? note,
    List<Map<String, Object?>>? pays,
  }) => _bump(
    _api.addDeposit(
      lotId,
      amount: amount,
      date: date,
      holder: holder,
      accountId: accountId,
      note: note,
      pays: pays,
    ),
  );

  Future<NkLot> returnDeposit(
    String lotId,
    String depositId, {
    required int returned,
    required String date,
    String? accountId,
    String? reason,
    List<Map<String, Object?>>? pays,
  }) => _bump(
    _api.returnDeposit(
      lotId,
      depositId,
      returned: returned,
      date: date,
      accountId: accountId,
      reason: reason,
      pays: pays,
    ),
  );

  Future<NkLot> deleteDeposit(String lotId, String depositId) =>
      _bump(_api.deleteDeposit(lotId, depositId));

  // ---------------- khoản thanh toán (NK-B) ----------------

  Future<NkLot> addCost(String lotId, Map<String, Object?> body) =>
      _bump(_api.addCost(lotId, body));

  Future<NkLot> updateCost(
    String lotId,
    String cid,
    Map<String, Object?> changes,
  ) => _bump(_api.updateCost(lotId, cid, changes));

  Future<NkLot> deleteCost(String lotId, String cid) =>
      _bump(_api.deleteCost(lotId, cid));

  // ---------------- chia khoản chi nhiều lô (NK-5) ----------------

  /// Tạo / sửa khoản chia nhiều lô: lô Kho cùng đọc lại.
  Future<NkCostSplit> saveCostSplit(String? sid, Map<String, Object?> body) =>
      _bumpAll(_api.saveCostSplit(sid, body));

  Future<void> deleteCostSplit(String sid) =>
      _bumpAll(_api.deleteCostSplit(sid));

  // ---------------- đại lý hải quan + bảng kê (NK-6) ----------------

  /// Thêm ([id] null) / sửa đại lý, cả báo giá (`quotes`).
  Future<NkForwarder> saveForwarder(String? id, Map<String, Object?> body) =>
      _bump(_api.saveForwarder(id, body));

  /// Xoá đại lý: 422 `id` khi còn lô / có bảng kê.
  Future<void> deleteForwarder(String id) => _bump(_api.deleteForwarder(id));

  /// Nhập / bỏ ghi trả bảng kê — khoản của lô đổi theo: lô Kho cùng đọc lại.
  Future<NkForwarder> saveBill(String fid, Map<String, Object?> body) =>
      _bumpAll(_api.saveBill(fid, body));

  Future<NkForwarder> payBill(
    String fid,
    String billId, {
    required String paidAt,
    required List<NkBillPay> pays,
  }) => _bumpAll(_api.payBill(fid, billId, paidAt: paidAt, pays: pays));

  Future<NkForwarder> deleteBill(String fid, String billId) =>
      _bumpAll(_api.deleteBill(fid, billId));

  /// Thứ tự khoản / Giá trên invoice (`PUT /kho/lots/{id}/costs`).
  Future<NkLot> saveCostGrid(
    String lotId, {
    required List<String> cids,
    List<({String name, bool yen})>? payRows,
    bool setInvoice = false,
    int? invoiceYen,
  }) => _bump(
    _api.saveCostGrid(
      lotId,
      cids: cids,
      payRows: payRows,
      setInvoice: setInvoice,
      invoiceYen: invoiceYen,
    ),
  );
}
