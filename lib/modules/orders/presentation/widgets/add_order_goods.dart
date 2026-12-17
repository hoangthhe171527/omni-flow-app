import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../customers/customers.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_units.dart';

/// "Thêm hàng" ở đơn còn mở: chọn trong kho theo bảng giá của đơn, thêm thẳng
/// vào đơn (giỏ đang soạn không đổi).
Future<void> addOrderGoods(
  BuildContext context,
  WidgetRef ref, {
  required String orderId,
  required OrderUnits order,
}) async {
  final customerId = order.customerId;
  if (customerId == null) return;
  try {
    final customer = await ref.read(customerProvider(customerId).future);
    if (!context.mounted) return;
    final picks = await showPickStockSheet(
      context,
      buyer: buyerOf(customer, order.priceMode),
      taken: {for (final u in order.units) 'u:${u.id}'},
    );
    if (picks == null || picks.isEmpty || !context.mounted) return;
    final warning = await addToOpenOrder(
      ref,
      customerId: customerId,
      orderId: orderId,
      picks: picks,
    );
    bumpOrders(ref);
    if (context.mounted) {
      InvUi.toast(
        context,
        warning ??
            (picks.length == 1
                ? 'Đã thêm ${picks.first.hint.label}.'
                : 'Đã thêm ${picks.length} món.'),
      );
    }
  } catch (e) {
    if (context.mounted) InvUi.toast(context, InvUi.error(e));
  }
}
