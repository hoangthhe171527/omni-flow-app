import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/formatters.dart';
import '../../../security/session/session_controller.dart';
import '../../inventory/application/kho_moi_providers.dart';
import '../data/nk_api.dart';
import '../domain/nk_format.dart';
import '../domain/nk_history.dart';
import '../domain/nk_models.dart';
import '../domain/nk_pay.dart';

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
    this.cost = false,
    this.audit = false,
    this.payGrid = false,
    this.fx = false,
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

  /// Xem giá vốn / tiền của lô (`kho.cost`).
  final bool cost;

  /// Xem nhật ký hệ thống (`/audit/logs`: `authorization.permissions.read` |
  /// `analytics.executive.read`) — Lịch sử lô có thêm thao tác sửa lô.
  final bool audit;

  /// API có `PUT /kho/lots/{id}/costs` (khả năng `nk.pay-grid`): Giá trên
  /// invoice, đổi vị trí khoản.
  final bool payGrid;

  /// Đọc tỉ giá lần trả gần nhất (`/nk/reports/fx/payments`: `nk.read` +
  /// `kho.cost`, khả năng `nk.dot4`).
  final bool fx;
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
    cost: read && s.policy.can('kho.cost'),
    audit:
        s.policy.can('authorization.permissions.read') ||
        s.policy.can('analytics.executive.read'),
    payGrid: s.apiSupports('nk.pay-grid'),
    fx: read && s.policy.can('kho.cost') && s.apiSupports('nk.dot4'),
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

/// Cài đặt Nhập khẩu: bước quy trình + mẫu dòng Thanh toán lô.
final nkSettingsProvider = FutureProvider.autoDispose<NkSettings>((ref) async {
  if (!ref.watch(nkPermsProvider).read) return const NkSettings();
  return ref.watch(nkApiProvider).settings();
});

final nkStepsProvider = FutureProvider.autoDispose<List<NkStep>>((ref) async {
  return (await ref.watch(nkSettingsProvider.future)).steps;
});

/// Mẫu dòng Thanh toán lô; null = API cũ / chưa tải được (chỉ hiện khoản có).
final nkPayTemplateProvider = FutureProvider.autoDispose<NkPayTemplate?>((
  ref,
) async {
  return (await ref.watch(nkSettingsProvider.future)).payTemplate;
});

/// Tháng đã khoá sổ (`/kho/meta` `locked_through`, `YYYY-MM`); null = chưa
/// khoá / chưa tải.
final nkLockedThroughProvider = Provider.autoDispose<String?>(
  (ref) => ref.watch(khoMetaProvider).valueOrNull?.lockedThrough,
);

/// D4: tỉ giá lần trả ¥ gần nhất của MỌI lô — ước ₫ cho khoản ¥ Dự kiến. Lỗi
/// / không quyền → null (màn rơi về lần trả gần nhất của chính lô).
final nkFxRateProvider = FutureProvider.autoDispose<double?>((ref) async {
  if (!ref.watch(nkPermsProvider).fx) return null;
  try {
    return await ref.watch(nkApiProvider).lastFxRate();
  } on Object {
    return null;
  }
});

/// Lịch sử lô: mốc của lô + nhật ký hệ thống (khi có quyền xem nhật ký).
final nkLotHistoryProvider = FutureProvider.autoDispose
    .family<List<NkHistoryRow>, String>((ref, id) async {
      final lot = await ref.watch(nkLotProvider(id).future);
      final audit = ref.watch(nkPermsProvider).audit
          ? await ref.watch(nkApiProvider).lotAudit(id)
          : const <NkAuditEntry>[];
      return nkLotHistory(lot, audit);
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
