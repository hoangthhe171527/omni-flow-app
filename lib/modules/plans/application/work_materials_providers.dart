import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../data/work_materials_api.dart';
import '../domain/work_materials.dart';

/// Quyền Vật tư xưởng theo route API: xem `kho.read`; nhập / xuất / sửa
/// `kho.write`; thấy tiền (giá, giá trị, tài khoản trả) `kho.cost`.
class MaterialPerms {
  const MaterialPerms({
    this.read = false,
    this.write = false,
    this.cost = false,
  });

  final bool read;
  final bool write;
  final bool cost;
}

final materialPermsProvider = Provider<MaterialPerms>((ref) {
  final p = ref.watch(sessionProvider).policy;
  final read = p.can('kho.read');
  return MaterialPerms(
    read: read,
    write: read && p.can('kho.write'),
    cost: read && p.can('kho.cost'),
  );
});

/// `GET /kho/materials` (danh sách + bốn số + 40 lượt gần đây).
final workMaterialsProvider = FutureProvider.autoDispose<WorkMaterialsData>(
  (ref) => ref.watch(workMaterialsApiProvider).list(),
);

/// Các lượt GHI của Vật tư xưởng: ghi xong làm mới danh sách (màn đóng giữa
/// chừng vẫn làm mới được). Màn không gọi thẳng `workMaterialsApiProvider`.
class WorkMaterialsActions {
  const WorkMaterialsActions(this._ref, this._api);

  final Ref _ref;
  final WorkMaterialsApi _api;

  Future<MaterialMove> receive(Map<String, Object?> body) async {
    final m = await _api.receive(body);
    _ref.invalidate(workMaterialsProvider);
    return m;
  }

  Future<MaterialMove> issue(Map<String, Object?> body) async {
    final m = await _api.issue(body);
    _ref.invalidate(workMaterialsProvider);
    return m;
  }

  Future<WorkMaterial> update(String id, Map<String, Object?> body) async {
    final m = await _api.update(id, body);
    _ref.invalidate(workMaterialsProvider);
    return m;
  }
}

final workMaterialsActionsProvider = Provider<WorkMaterialsActions>(
  (ref) => WorkMaterialsActions(ref, ref.watch(workMaterialsApiProvider)),
);
