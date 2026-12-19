import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/customers_api.dart';
import '../domain/customer.dart';
import '../domain/customer_field.dart';
import 'customers_providers.dart';

/// Ghi MỘT trường của khách đang xem. Body chỉ chứa khoá của trường đó (xem
/// [Customer.patch] / [Customer.toPayload]); lỗi máy chủ (`AppException`) được
/// ném lại để ô hiện lỗi tại chỗ.
class CustomerEditor {
  CustomerEditor(this._ref);

  final Ref _ref;

  Future<Customer> save(
    Customer loaded,
    CustomerField field,
    Object? value,
  ) async {
    final draft = loaded.patch(field, value);
    if (draft.toPayload().isEmpty) return loaded;
    final saved = await _ref
        .read(customersApiProvider)
        .update(loaded.id, draft);
    refreshCustomers(_ref.invalidate);
    return saved;
  }

  /// Giữ khách ở hạng [code]; null = tự xếp theo doanh số.
  Future<void> setTier(String id, String? code) async {
    await _ref.read(customersApiProvider).setTier(id, code);
    refreshCustomers(_ref.invalidate);
    _ref.invalidate(customerProvider(id));
    _ref.invalidate(customerSummaryProvider(id));
  }

  /// Chuyển phụ trách khách sang [ownerId] (`POST /customers/{id}/transfer-owner`).
  Future<Customer> transferOwner(String id, {required String ownerId}) async {
    final saved = await _ref
        .read(customersApiProvider)
        .transferOwner(id, ownerId: ownerId);
    refreshCustomers(_ref.invalidate);
    _ref.invalidate(customerProvider(id));
    _ref.invalidate(customerSummaryProvider(id));
    return saved;
  }
}

final customerEditorProvider = Provider<CustomerEditor>(CustomerEditor.new);
