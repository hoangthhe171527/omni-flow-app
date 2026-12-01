import 'package:flutter/material.dart';

import '../../../../design/components/components.dart';
import '../../../inventory/inventory.dart';
import '../../domain/order_list.dart';

/// Mẩu chữ + nhãn dùng chung của Đơn hàng (artifact Bán hàng Đợt 2 › App).
abstract final class OrderUi {
  /// Tiền đủ số, ký hiệu "₫" sau số (câu 20): `38.500.000 ₫`.
  static String vnd(num? n) =>
      n == null ? '—' : '${InventoryFormat.number(n.round())} ₫';

  /// `05/12`.
  static String dm(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  /// `05/12/2026`.
  static String dmy(DateTime d) => '${dm(d)}/${d.year}';

  /// Giọng nhãn bước đơn (một trục): Sẵn sàng giao xanh lá (xong / sẵn sàng —
  /// quy tắc màu 26/11), Đã chốt xanh thông tin, còn lại xám.
  static OmniTone stageTone(OrderStage s) => switch (s) {
    OrderStage.ready || OrderStage.completed => OmniTone.success,
    OrderStage.confirmed => OmniTone.info,
    OrderStage.newOrder ||
    OrderStage.delivered ||
    OrderStage.cancelled => OmniTone.neutral,
  };

  static Widget stageLabel(OrderStage s, {Key? key}) =>
      OmniStatusLabel(key: key, label: s.label, tone: stageTone(s));

  /// Chip trục thu: còn tiền phải thu vàng, đủ xanh lá.
  static Widget payLabel(OrderPayStatus p, {Key? key}) => OmniStatusLabel(
    key: key,
    label: p.label,
    tone: p == OrderPayStatus.paid ? OmniTone.success : OmniTone.warning,
  );
}
