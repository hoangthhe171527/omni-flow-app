import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../../inventory/application/kho_moi_providers.dart';
import '../../inventory/domain/kho_lot_models.dart';
import '../../inventory/inventory.dart' show watchInventoryUnits;
import '../data/nk_api.dart';
import '../domain/nk_costs.dart';
import 'nk_providers.dart';

/// Quyền của màn Chi phí nhập hàng (NK-5) — một màn cho cả Kho (`kho_costs`)
/// và Nhập khẩu (`nk_costs`) như web `costs-page.tsx`.
class NkCostPerms {
  const NkCostPerms({
    this.view = false,
    this.split = false,
    this.pay = false,
    this.lot = false,
    this.close = false,
  });

  /// Xem màn: đọc được lô (`kho.read`) + `kho.cost` (web `common.costHidden`).
  final bool view;

  /// Chia khoản chi nhiều lô (`/kho/cost-splits`): (`kho.write` |
  /// `finance.expenses`) + `kho.cost` — cùng cổng route API.
  final bool split;

  /// "Thêm khoản thanh toán": mở Thanh toán lô của Nhập khẩu để ghi khoản
  /// (`NkPerms.payEdit`, app Nhập khẩu bật).
  final bool pay;

  /// Mở Chi tiết lô / Thanh toán lô của Nhập khẩu (`nk.read`); thiếu thì mở
  /// lô Kho.
  final bool lot;

  /// Chốt giá vốn (`kho.close` + `kho.cost`).
  final bool close;
}

final nkCostPermsProvider = Provider<NkCostPerms>((ref) {
  final s = ref.watch(sessionProvider);
  final nk = ref.watch(nkPermsProvider);
  final kho = ref.watch(khoMoiPermsProvider);
  final p = s.policy;
  final view = (kho.read || nk.lotsRead) && p.can('kho.cost');
  return NkCostPerms(
    view: view,
    split: view && (p.can('kho.write') || p.can('finance.expenses')),
    pay: view && nk.payEdit,
    lot: view && nk.read,
    close: view && p.can('kho.close'),
  );
});

/// Mọi lô (`GET /kho/lots`, đủ `totals` + khoản chi): màn tự lọc và tính thẻ
/// như API `KhoLots::costSummary`. Đọc lại khi Nhập khẩu hoặc Kho ghi.
final nkCostLotsProvider = FutureProvider.autoDispose<List<KhoLot>>((
  ref,
) async {
  ref.watch(nkRevisionProvider);
  watchInventoryUnits(ref);
  if (!ref.watch(nkCostPermsProvider).view) return const [];
  return ref.watch(khoMoiApiProvider).lots();
});

/// Các khoản chia nhiều lô; không quyền → rỗng (không gọi API).
final nkCostSplitsProvider = FutureProvider.autoDispose<List<NkCostSplit>>((
  ref,
) async {
  ref.watch(nkRevisionProvider);
  if (!ref.watch(nkCostPermsProvider).split) return const [];
  return ref.watch(nkApiProvider).costSplits();
});
