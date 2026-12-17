import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_doc.dart';
import '../../domain/order_prints.dart';
import '../../domain/order_units.dart';
import '../print/order_print_page.dart';
import 'order_ui.dart';

/// Tấm "Chứng từ" (Bản Chính đợt 3, artifact A1): hoá đơn bán hàng, phiếu xuất
/// kho (đơn chia đợt thì mỗi đợt một phiếu), phiếu bảo hành, kèm số lần đã in.
/// Chạm một dòng mở bản xem trước; quay lại vẫn ở tấm này.
Future<void> openOrderDocsSheet(
  BuildContext context, {
  required String orderId,
  required OrderUnits order,
}) => showOmniSheet<void>(
  context: context,
  builder: (_) => _OrderDocsSheet(orderId: orderId, order: order),
);

class _OrderDocsSheet extends ConsumerWidget {
  const _OrderDocsSheet({required this.orderId, required this.order});

  final String orderId;
  final OrderUnits order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Đọc lại sau mỗi lượt in: "Đã in N lần" đúng ngay khi quay lại.
    final d = ref.watch(orderUnitsProvider(orderId)).valueOrNull ?? order;
    String stat(OrderDocType t) => (d.prints[t] ?? const OrderPrintStat()).text;
    void open(OrderDocType t, [int? batchNo]) => openOrderPrint(
      context,
      orderId: orderId,
      order: d,
      type: t,
      batchNo: batchNo,
    );
    final hasWarranty = OrderDoc.warrantyLines(d).isNotEmpty;

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Chứng từ',
        subtitle: [
          d.code,
          if (d.customerName.isNotEmpty) d.customerName,
        ].join(' · '),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('order-doc-invoice'),
              icon: LucideIcons.receiptText,
              title: OrderDocType.invoice.label,
              subtitle: stat(OrderDocType.invoice),
              onTap: () => open(OrderDocType.invoice),
            ),
            if (d.batches.isEmpty)
              OmniGroupRow(
                key: const ValueKey('order-doc-delivery'),
                icon: LucideIcons.packageCheck,
                title: OrderDocType.delivery.label,
                subtitle: stat(OrderDocType.delivery),
                onTap: () => open(OrderDocType.delivery),
              )
            else
              for (final b in d.batches)
                OmniGroupRow(
                  key: ValueKey('order-doc-delivery-${b.no}'),
                  icon: LucideIcons.packageCheck,
                  title: '${OrderDocType.delivery.label} đợt ${b.no}',
                  subtitle: switch ((b.deliveredOn, b.dueOn)) {
                    (final on?, _) => [
                      ?b.docCode,
                      'giao ${OrderUi.dmy(on)}',
                    ].join(' · '),
                    (_, final due?) => 'Hẹn ${OrderUi.dmy(due)}',
                    _ => null,
                  },
                  onTap: () => open(OrderDocType.delivery, b.no),
                ),
            OmniGroupRow(
              key: const ValueKey('order-doc-warranty'),
              icon: LucideIcons.shieldCheck,
              title: OrderDocType.warranty.label,
              subtitle: hasWarranty
                  ? stat(OrderDocType.warranty)
                  : 'Không có món nào được bảo hành',
              onTap: hasWarranty ? () => open(OrderDocType.warranty) : null,
            ),
          ],
        ),
      ],
    );
  }
}
