import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../domain/order_batches.dart';
import 'order_ui.dart';

/// Một đợt giao ở chi tiết đơn (Bản Chính đợt 3, artifact A1 › Đợt giao): ngày
/// hẹn / ngày giao, hàng của đợt, tiền đợt, phiếu xuất kho, nút giao. Bỏ giao
/// chỉ có ở đợt giao gần nhất (luật API).
class OrderBatchSection extends StatelessWidget {
  const OrderBatchSection({
    super.key,
    required this.batch,
    required this.rows,
    required this.today,
    this.onDeliver,
    this.onUndeliver,
    this.onPrint,
  });

  final OrderBatch batch;

  /// Dòng hàng của đợt, màn dựng sẵn (cây, dòng chờ, hàng mới, dòng khác).
  final List<Widget> rows;
  final DateTime today;
  final VoidCallback? onDeliver;
  final VoidCallback? onUndeliver;
  final VoidCallback? onPrint;

  @override
  Widget build(BuildContext context) {
    final b = batch;
    return OmniGroupSection(
      key: ValueKey('order-batch-${b.no}'),
      title: b.name,
      trailingTitle: _state(),
      dividerIndent: 16,
      children: [
        OmniGroupRow(
          title: b.delivered ? 'Ngày giao' : 'Hẹn giao',
          value: switch (b.deliveredOn ?? b.dueOn) {
            final on? => OrderUi.dmy(on),
            _ => '—',
          },
        ),
        ...rows,
        if (b.total > 0)
          OmniGroupRow(title: 'Tiền đợt', value: OrderUi.vnd(b.total)),
        if (b.due > 0 && b.block != OrderBatchBlock.orderClosed)
          OmniGroupRow(
            key: ValueKey('order-batch-due-${b.no}'),
            title: b.delivered ? 'Còn phải thu' : 'Phải thu khi giao',
            value: OrderUi.vnd(b.due),
          ),
        if (b.docCode case final code? when onPrint != null)
          OmniGroupRow(
            key: ValueKey('order-batch-doc-${b.no}'),
            title: 'Phiếu xuất kho',
            value: code,
            onTap: onPrint,
          ),
        if (onDeliver case final tap?)
          OmniGroupRow.add(
            key: ValueKey('order-batch-deliver-${b.no}'),
            icon: LucideIcons.truck,
            title: 'Giao đợt ${b.no}',
            onTap: tap,
          ),
        if (onUndeliver case final tap?)
          OmniGroupRow(
            key: ValueKey('order-batch-undeliver-${b.no}'),
            title: 'Bỏ giao đợt ${b.no}',
            destructive: true,
            onTap: tap,
          ),
      ],
    );
  }

  Widget? _state() {
    final b = batch;
    if (b.delivered) {
      return const OmniStatusLabel(label: 'Đã giao', tone: OmniTone.success);
    }
    if (b.block == OrderBatchBlock.orderClosed) return null;
    if (b.block == OrderBatchBlock.linesPending) {
      return const OmniStatusLabel(label: 'Chờ lô về', tone: OmniTone.info);
    }
    final due = b.dueOn;
    if (due == null) return null;
    final late = DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime.utc(due.year, due.month, due.day)).inDays;
    return late > 0
        ? OmniStatusLabel(label: 'Trễ $late ngày', tone: OmniTone.danger)
        : null;
  }
}
