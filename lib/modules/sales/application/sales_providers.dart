import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../data/sales_api.dart';
import '../domain/sales_process.dart';
import '../domain/sales_todo.dart';

/// Người đang đăng nhập dùng được gì của Bán hàng trên app.
@immutable
class SalesAccess {
  const SalesAccess({
    required this.todo,
    required this.approve,
    required this.process,
  });

  /// Đơn cần xử lý: cờ `crm_sales_action` + `analytics.sales_action.read`
  /// (như route API). Thợ không có quyền này nên thẻ không hiện ở tab Việc.
  final bool todo;

  /// Nút Duyệt: `orders.write`.
  final bool approve;

  /// Quy trình bán hàng: một trong ba quyền của `GET /sales/process`.
  final bool process;

  @override
  bool operator ==(Object other) =>
      other is SalesAccess &&
      other.todo == todo &&
      other.approve == approve &&
      other.process == process;

  @override
  int get hashCode => Object.hash(todo, approve, process);
}

final salesAccessProvider = Provider<SalesAccess>((ref) {
  final s = ref.watch(sessionProvider);
  final p = s.policy;
  return SalesAccess(
    todo:
        s.featureEnabled(salesTodoFeature) && p.can(SalesPermissions.todoRead),
    approve: p.can(SalesPermissions.ordersWrite),
    process: p.canAny(SalesPermissions.processRead),
  );
});

/// `GET /sales/todo` theo người: null = cả phạm vi người xem.
final salesTodoProvider = FutureProvider.autoDispose.family<SalesTodo, String?>(
  (ref, userId) {
    ref.watch(sessionProvider.select((s) => s.tenant?.id));
    return ref.watch(salesApiProvider).todo(userId: userId);
  },
);

/// Người đang xem ở màn Đơn cần xử lý: null = "Cả đội" (hoặc chính mình khi
/// không chọn được người). Giữ suốt phiên như web giữ lựa chọn.
final salesTodoWhoProvider = StateProvider<String?>((ref) {
  ref.watch(sessionProvider.select((s) => s.tenant?.id));
  return null;
});

/// `GET /sales/process` (các bước + mốc ghi công).
final salesProcessProvider = FutureProvider.autoDispose<SalesProcess>((ref) {
  ref.watch(sessionProvider.select((s) => s.tenant?.id));
  return ref.watch(salesApiProvider).process();
});

/// Lệnh ghi của Bán hàng — màn không gọi thẳng API (`core_layer_test`).
class SalesActions {
  SalesActions(this._ref);

  final Ref _ref;

  /// Duyệt đơn (chốt đơn) rồi nạp lại mọi nhóm của Đơn cần xử lý (cả thẻ ở
  /// tab Việc). Lỗi ([AppException]) để nơi gọi báo.
  Future<void> approve(String orderId) async {
    await _ref.read(salesApiProvider).approve(orderId);
    _ref.invalidate(salesTodoProvider);
  }
}

final salesActionsProvider = Provider<SalesActions>(SalesActions.new);
