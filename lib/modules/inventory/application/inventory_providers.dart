import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../../tasks/application/tasks_providers.dart';
import '../data/inventory_api.dart';
import '../domain/inventory_models.dart';
import '../domain/inventory_permissions.dart';

export '../data/inventory_api.dart'
    show InventoryApi, OrderUnitRemoval, inventoryApiProvider;

/// Quyền bán / gỡ cây của phiên hiện tại. Thiếu capability `kho` hoặc quyền
/// `kho.read` → mọi quyền false.
final inventoryPermsProvider = Provider<InventoryPerms>((ref) {
  final session = ref.watch(sessionProvider);
  return InventoryPerms.from(
    supports: session.apiSupports,
    policy: session.policy,
  );
});

/// Ngày hôm nay — override trong test để tuổi tồn cố định.
final inventoryTodayProvider = Provider<DateTime>((ref) => DateTime.now());

/// Tăng sau mỗi lần ghi (bán, kiểm kê, sửa cây, gỡ cây khỏi đơn…) — mọi
/// provider đọc dữ liệu Kho theo dõi số này nên tải lại cùng lúc, không màn
/// nào còn số cũ.
final inventoryRevisionProvider = StateProvider<int>((ref) => 0);

void bumpInventory(WidgetRef ref) =>
    ref.read(inventoryRevisionProvider.notifier).state++;

/// Dữ liệu cây đổi vì Kho ghi ([inventoryRevisionProvider]) HOẶC vì một việc
/// xưởng đổi trạng thái ([unitWorkRevisionProvider] — server đổi tình trạng cây
/// theo việc). Mọi provider đọc cây theo dõi qua đây.
void watchInventoryUnits(Ref ref) {
  ref.watch(inventoryRevisionProvider);
  ref.watch(unitWorkRevisionProvider);
}

/// Tài khoản nhận tiền cho đơn (`/orders/money-accounts`): cọc của đơn mới
/// (tấm Bán), hoàn tiền khi huỷ đơn. Lỗi (thiếu quyền) → rỗng.
final orderMoneyAccountsProvider =
    FutureProvider.autoDispose<List<MoneyAccount>>((ref) async {
      try {
        return await ref.watch(inventoryApiProvider).orderMoneyAccounts();
      } catch (_) {
        return const [];
      }
    });

/// Đơn còn mở của khách (cho "Thêm vào đơn đang mở").
final openOrdersProvider = FutureProvider.autoDispose
    .family<List<OpenOrder>, String>((ref, customerId) async {
      if (!ref.watch(inventoryPermsProvider).sell) return const [];
      return ref.watch(inventoryApiProvider).openOrders(customerId);
    });

final customerSearchProvider = FutureProvider.autoDispose
    .family<List<InventoryCustomer>, String>((ref, q) async {
      return ref.watch(inventoryApiProvider).searchCustomers(q);
    });

/// Công nợ + hạn mức của khách cho tấm Bán (Tạo đơn 9): vượt hạn mức thì
/// "Tạo đơn" hỏi lại. Lỗi (thiếu quyền đọc khách, mạng) → null, không chặn.
final sellCreditProvider = FutureProvider.autoDispose
    .family<({int debt, int? limit})?, String>((ref, customerId) async {
      try {
        return await ref.watch(inventoryApiProvider).customerCredit(customerId);
      } catch (_) {
        return null;
      }
    });

/// "Lưu thành báo giá" của tấm Bán: tính năng `quotes` bật + quyền
/// `crm.quotes.create` (route `POST /quotes`).
final sellQuoteAllowedProvider = Provider<bool>((ref) {
  final s = ref.watch(sessionProvider);
  return s.featureEnabled('quotes') && s.policy.can('crm.quotes.create');
});

/// Dòng của cây trong đơn đang giữ nó (Chi tiết cây › Nguyên kiện, Tạo đơn
/// 9). Lỗi / không có dòng → null (ẩn công tắc).
final khoUnitOrderLineProvider = FutureProvider.autoDispose
    .family<
      ({String lineId, bool intact, bool open})?,
      ({String orderId, String unitId})
    >((ref, k) async {
      watchInventoryUnits(ref);
      try {
        return await ref
            .watch(inventoryApiProvider)
            .orderUnitLine(k.orderId, k.unitId);
      } catch (_) {
        return null;
      }
    });
