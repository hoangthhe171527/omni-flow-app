import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/formatters.dart';
import '../../../security/session/session_controller.dart';
import '../data/nk_api.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';

/// Quyền app Nhập khẩu của người đang đăng nhập. Đọc lô cần cả `nk.read` và
/// `kho.read` (lô nằm ở `/kho/lots`), cờ `kho_moi` + `nhap_khau` và khả năng
/// API `nhap_khau`.
class NkPerms {
  const NkPerms({
    required this.read,
    required this.write,
    this.money = false,
    this.createLot = false,
    this.payEdit = false,
    this.files = false,
  });

  final bool read;
  final bool write;

  /// Ghi tiền của lô — cược, tờ khai, bảng kê (`nk.write` + `kho.cost`).
  final bool money;

  /// Tạo lô mới (`kho.write`).
  final bool createLot;

  /// Sửa khoản thanh toán của lô: `kho.cost` VÀ (`kho.write` HOẶC
  /// `finance.expenses`) — cùng cổng route `/kho/lots/{id}/costs`.
  final bool payEdit;

  /// Tải tệp kèm (`POST /kho/files`: `kho.write` | `kho.adjust` | `nk.write`).
  final bool files;
}

final nkPermsProvider = Provider<NkPerms>((ref) {
  final s = ref.watch(sessionProvider);
  final on =
      s.apiSupports(NkPermissions.capability) &&
      s.featureEnabled('kho_moi') &&
      s.featureEnabled(NkPermissions.feature);
  final read =
      on && s.policy.can(NkPermissions.read) && s.policy.can('kho.read');
  final write = read && s.policy.can(NkPermissions.write);
  return NkPerms(
    read: read,
    write: write,
    money: write && s.policy.can('kho.cost'),
    createLot: read && s.policy.can('kho.write'),
    payEdit:
        read &&
        s.policy.can('kho.cost') &&
        (s.policy.can('kho.write') || s.policy.can('finance.expenses')),
    files:
        read &&
        (write || s.policy.can('kho.write') || s.policy.can('kho.adjust')),
  );
});

/// Đổi khi app Nhập khẩu ghi — các provider dưới đọc lại.
final nkRevisionProvider = StateProvider<int>((ref) => 0);

/// Hôm nay theo giờ Việt Nam, `YYYY-MM-DD` (test ghi đè để cố định ngày).
final nkTodayProvider = Provider<String>((ref) => NkFormat.ymd(VnTime.now()));

final nkLotsProvider = FutureProvider.autoDispose<List<NkLot>>((ref) async {
  ref.watch(nkRevisionProvider);
  if (!ref.watch(nkPermsProvider).read) return const [];
  return ref.watch(nkApiProvider).listLots();
});

/// Một lô đủ dữ liệu cho màn Chi tiết lô.
final nkLotProvider = FutureProvider.autoDispose.family<NkLot, String>((
  ref,
  id,
) async {
  ref.watch(nkRevisionProvider);
  return ref.watch(nkApiProvider).lot(id);
});

final nkStepsProvider = FutureProvider.autoDispose<List<NkStep>>((ref) async {
  if (!ref.watch(nkPermsProvider).read) return const [];
  return ref.watch(nkApiProvider).process();
});

final nkForwardersProvider = FutureProvider.autoDispose<List<NkForwarder>>((
  ref,
) async {
  if (!ref.watch(nkPermsProvider).read) return const [];
  return ref.watch(nkApiProvider).forwarders();
});

/// Lưu thay đổi của khay lô: hành trình trước, rồi từng việc quy trình. Trả lô
/// sau lần ghi cuối. Lỗi giữa chừng ném ra; phần đã ghi vẫn giữ (màn tải lại).
class NkLotSaver {
  const NkLotSaver(this._api);

  final NkApi _api;

  Future<NkLot> save(
    NkLot lot, {
    required Map<String, Object?> ship,
    required Map<String, bool> proc,
  }) async {
    var next = lot;
    if (ship.isNotEmpty) next = await _api.updateShip(next.id, Map.of(ship));
    for (final e in proc.entries) {
      next = await _api.markProc(next.id, e.key, e.value);
    }
    return next;
  }
}

final nkLotSaverProvider = Provider<NkLotSaver>(
  (ref) => NkLotSaver(ref.watch(nkApiProvider)),
);
