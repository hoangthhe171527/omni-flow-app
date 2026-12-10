import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../security/session/session_controller.dart';
import '../data/pay_items_api.dart';
import '../domain/hr_permissions.dart';
import '../domain/pay_items.dart';

/// Sửa khoản lương: cờ `hr_payroll` + khả năng `hr.payroll` + quyền
/// `hr.settings.manage` — y như web `usePayrollAccess().items`.
final payItemsAccessProvider = Provider<bool>((ref) {
  final s = ref.watch(sessionProvider);
  return s.featureEnabled(HrFlags.payroll) &&
      s.apiSupports(HrCapabilities.payroll) &&
      s.policy.can(HrPermissions.settingsManage);
});

final payItemsProvider = FutureProvider.autoDispose<List<PayItem>>((ref) {
  if (!ref.watch(payItemsAccessProvider)) return const <PayItem>[];
  return ref.watch(payItemsApiProvider).items();
});

final payPeopleProvider = FutureProvider.autoDispose<List<PayPerson>>((ref) {
  if (!ref.watch(payItemsAccessProvider)) return const <PayPerson>[];
  return ref.watch(payItemsApiProvider).people();
});

final payUnitsProvider = FutureProvider.autoDispose<List<PayUnit>>((ref) {
  if (!ref.watch(payItemsAccessProvider)) return const <PayUnit>[];
  return ref.watch(payItemsApiProvider).units();
});

/// Lượt GHI của Phụ cấp & khoản lương — màn không gọi thẳng API
/// (`core_layer_test`). Mỗi lượt ghi làm mới danh sách khoản.
class PayItemsActions {
  const PayItemsActions(this._ref, this._api);

  final Ref _ref;
  final PayItemsApi _api;

  Future<PayItem> save(String? id, Map<String, dynamic> body) async {
    final it = await _api.save(id, body);
    _ref.invalidate(payItemsProvider);
    return it;
  }

  Future<void> delete(String id) async {
    await _api.delete(id);
    _ref.invalidate(payItemsProvider);
  }

  /// Tính thử tháng: bộ khoản đang sửa và bộ khoản đang dùng.
  Future<({PayPreview now, PayPreview base})> preview(
    List<Map<String, dynamic>> items,
  ) async {
    final r = await Future.wait([_api.preview(items), _api.preview()]);
    return (now: r[0], base: r[1]);
  }
}

final payItemsActionsProvider = Provider<PayItemsActions>(
  (ref) => PayItemsActions(ref, ref.watch(payItemsApiProvider)),
);
