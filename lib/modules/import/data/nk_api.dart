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
