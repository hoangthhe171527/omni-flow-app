import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../domain/nk_models.dart';

final nkApiProvider = Provider<NkApi>((ref) {
  return NkApi(ref.watch(apiClientProvider));
});

/// Client app Nhập khẩu: lô đọc từ `GET /kho/lots` (cùng lô với Kho), sửa hành
/// trình + đánh dấu việc qua `/nk/lots/{id}/*`. Đường dẫn tương đối với
/// `/api/v1`; tên khoá đúng `NkShipRequest` / `NkProcRequest`.
class NkApi {
  NkApi(this._api);

  final ApiClient _api;

  static String _e(String id) => Uri.encodeComponent(id);

  Future<List<NkLot>> listLots() async {
    final res = await _api.get('/kho/lots');
    return res.list.map(NkLot.fromJson).toList();
  }

  /// Một lô đủ dữ liệu (cược, tờ khai, khoản chi) — `GET /kho/lots/{id}`.
  Future<NkLot> lot(String id) async {
    final res = await _api.get('/kho/lots/${_e(id)}');
    return NkLot.fromJson(res.object);
  }

  /// Lô mới (`POST /kho/lots`, `kho.write`): mã + nhà cung cấp; cây thêm sau.
  Future<NkLot> createLot({
    required String code,
    required String supplierId,
    String? eta,
  }) async {
    final res = await _api.post(
      '/kho/lots',
      body: {'code': code, 'supplier_id': supplierId, 'eta': ?eta},
    );
    return NkLot.fromJson(res.object);
  }

  /// Ghi cược vỏ (`POST /nk/lots/{id}/deposits`, `nk.write` + `kho.cost`).
  Future<NkLot> addDeposit(
    String lotId, {
    required int amount,
    required String date,
    String? holder,
    String? accountId,
    String? note,
  }) async {
    final res = await _api.post(
      '/nk/lots/${_e(lotId)}/deposits',
      body: {
        'amount': amount,
        'date': date,
        'holder': ?holder,
        'account_id': ?accountId,
        'note': ?note,
      },
    );
    return NkLot.fromJson(res.object);
  }

  /// Hoàn cược: [returned] ≤ số cược, phần trừ thành khoản chi của lô.
  Future<NkLot> returnDeposit(
    String lotId,
    String depositId, {
    required int returned,
    required String date,
    String? accountId,
    String? reason,
  }) async {
    final res = await _api.post(
      '/nk/lots/${_e(lotId)}/deposits/${_e(depositId)}/return',
      body: {
        'returned': returned,
        'date': date,
        'account_id': ?accountId,
        'reason': ?reason,
      },
    );
    return NkLot.fromJson(res.object);
  }

  Future<NkLot> deleteDeposit(String lotId, String depositId) async {
    final res = await _api.delete(
      '/nk/lots/${_e(lotId)}/deposits/${_e(depositId)}',
    );
    return NkLot.fromJson(res.object);
  }

  /// Thêm khoản của lô (`POST /kho/lots/{id}/costs`; `kho.cost` + `kho.write`
  /// hoặc `finance.expenses`).
  Future<NkLot> addCost(String lotId, Map<String, Object?> body) async {
    final res = await _api.post('/kho/lots/${_e(lotId)}/costs', body: body);
    return NkLot.fromJson(res.object);
  }

  /// Sửa một khoản: chỉ gửi trường đổi; `files` thay cả danh sách.
  Future<NkLot> updateCost(
    String lotId,
    String cid,
    Map<String, Object?> changes,
  ) async {
    final res = await _api.put(
      '/kho/lots/${_e(lotId)}/costs/${_e(cid)}',
      body: changes,
    );
    return NkLot.fromJson(res.object);
  }

  Future<NkLot> deleteCost(String lotId, String cid) async {
    final res = await _api.delete('/kho/lots/${_e(lotId)}/costs/${_e(cid)}');
    return NkLot.fromJson(res.object);
  }

  Future<List<NkStep>> process() async {
    final res = await _api.get('/nk/settings');
    return res.object.mapList('process').map(NkStep.fromJson).toList();
  }

  Future<List<NkForwarder>> forwarders() async {
    final res = await _api.get('/nk/forwarders');
    return res.list.map(NkForwarder.fromJson).toList();
  }

  /// `PUT /nk/lots/{id}/ship` — chỉ gửi khoá đã đổi; null = xoá giá trị.
  Future<NkLot> updateShip(String id, Map<String, Object?> changes) async {
    final res = await _api.put('/nk/lots/${_e(id)}/ship', body: changes);
    return NkLot.fromJson(res.object);
  }

  /// `PUT /nk/lots/{id}/proc` `{key, done}` — đánh dấu / bỏ một việc tay.
  Future<NkLot> markProc(String id, String key, bool done) async {
    final res = await _api.put(
      '/nk/lots/${_e(id)}/proc',
      body: {'key': key, 'done': done},
    );
    return NkLot.fromJson(res.object);
  }
}
