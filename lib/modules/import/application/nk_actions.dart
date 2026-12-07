import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/nk_api.dart';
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

  // ---------------- lô ----------------

  Future<NkLot> createLot({
    required String code,
    required String supplierId,
    String? eta,
  }) => _bump(_api.createLot(code: code, supplierId: supplierId, eta: eta));

  Future<NkLot> updateShip(String id, Map<String, Object?> changes) =>
      _bump(_api.updateShip(id, changes));

  Future<NkLot> markProc(String id, String key, bool done) =>
      _bump(_api.markProc(id, key, done));

  // ---------------- cược vỏ ----------------

  Future<NkLot> addDeposit(
    String lotId, {
    required int amount,
    required String date,
    String? holder,
    String? accountId,
    String? note,
  }) => _bump(
    _api.addDeposit(
      lotId,
      amount: amount,
      date: date,
      holder: holder,
      accountId: accountId,
      note: note,
    ),
  );

  Future<NkLot> returnDeposit(
    String lotId,
    String depositId, {
    required int returned,
    required String date,
    String? accountId,
    String? reason,
  }) => _bump(
    _api.returnDeposit(
      lotId,
      depositId,
      returned: returned,
      date: date,
      accountId: accountId,
      reason: reason,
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
