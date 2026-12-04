import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'inventory_providers.dart';

/// Gỡ một cây khỏi đơn còn sống (omni-flow-docs/api/kho-moi/03): xem trước rồi gỡ. Màn chỉ
/// đi qua đây, không gọi thẳng API (chốt `core_layer_test`).
final orderUnitRemovalProvider = Provider<OrderUnitRemovalService>(
  (ref) => OrderUnitRemovalService(ref.watch(inventoryApiProvider)),
);

class OrderUnitRemovalService {
  const OrderUnitRemovalService(this._api);

  final InventoryApi _api;

  /// Bản xem trước (không ghi): giá trừ, giá trị mới, cảnh báo cọc, lý do chặn.
  Future<OrderUnitRemoval> preview(String orderId, String unitId) =>
      _api.orderUnitRemoval(orderId, unitId);

  /// `DELETE /orders/{id}/units/{unitId}`.
  Future<OrderUnitRemoval> remove(String orderId, String unitId) =>
      _api.removeFromOrder(orderId, unitId);
}
