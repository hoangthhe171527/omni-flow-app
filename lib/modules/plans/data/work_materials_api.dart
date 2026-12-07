import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../domain/work_materials.dart';

/// Lời gọi API của Vật tư xưởng (VIEC-5).
///
/// Nguồn: `omni-flow-api/modules/Kho/Interfaces/routes.php` — `GET
/// /kho/materials` (`kho.read`); `POST /kho/materials/in`, `POST
/// /kho/materials/out`, `PUT /kho/materials/{id}` (`kho.write`, cả ba có
/// middleware `idempotency`) → gửi `Idempotency-Key`: một khoá cho một lượt
/// gửi, bấm lại khi lượt trước chưa có trả lời dùng lại khoá.
class WorkMaterialsApi {
  WorkMaterialsApi(this._client, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _client;
  final IdempotencyKeys _keys;

  Future<Map<String, dynamic>> _idem(
    String method,
    String path,
    Map<String, Object?> body,
  ) async {
    final res = await _keys.run(
      IdempotencyKeys.signature(method, path, body),
      (headers) => _client.send(method, path, body: body, headers: headers),
    );
    return res.object;
  }

  /// Danh sách, bốn số, 40 lượt nhập / xuất gần đây, phiếu dịch vụ để chọn.
  Future<WorkMaterialsData> list() async =>
      WorkMaterialsData.fromJson((await _client.get('/kho/materials')).object);

  /// Nhập vật tư (thân [materialInBody]). Trả lượt nhập. 422 theo ô (`date`
  /// khi tháng đã khoá sổ, `account_id`, `name`, `qty`).
  Future<MaterialMove> receive(Map<String, Object?> body) async =>
      MaterialMove.fromJson(await _idem('POST', '/kho/materials/in', body));

  /// Xuất vật tư (thân [materialOutBody]). 422 theo ô (`qty` khi không đủ
  /// tồn, `unit_id`, `service_id`, `date`).
  Future<MaterialMove> issue(Map<String, Object?> body) async =>
      MaterialMove.fromJson(await _idem('POST', '/kho/materials/out', body));

  /// Sửa tên / đơn vị / tồn tối thiểu (thân [materialInfoBody]). 422 `name`
  /// khi trùng tên.
  Future<WorkMaterial> update(String id, Map<String, Object?> body) async =>
      WorkMaterial.fromJson(
        await _idem('PUT', '/kho/materials/${pathSegment(id)}', body),
      );
}

final workMaterialsApiProvider = Provider<WorkMaterialsApi>(
  (ref) => WorkMaterialsApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  ),
);
