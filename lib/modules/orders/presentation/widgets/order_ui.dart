import 'package:flutter/material.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/order_list.dart';

/// Mẩu chữ + nhãn dùng chung của Đơn hàng (artifact Bán hàng Đợt 2 › App).
abstract final class OrderUi {
  /// Tiền đủ số, ký hiệu "₫" sau số (câu 20): `38.500.000 ₫`.
  static String vnd(num? n) => Formatters.money(n, suffix: ' ₫');

  /// Số lượng: số nguyên không phần lẻ; lẻ thì dấu phẩy.
  static String qty(double q) => q == q.roundToDouble()
      ? '${q.round()}'
      : q.toString().replaceAll('.', ',');

  /// Chữ của câu nhắc nằm ngoài nhóm.
  static TextStyle note(BuildContext context) => OmniType.bodySm.copyWith(
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    fontFeatures: OmniType.tabular,
  );

  /// `05/12`.
  static String dm(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  /// `05/12/2026`.
  static String dmy(DateTime d) => '${dm(d)}/${d.year}';

  /// Giọng nhãn bước đơn (một trục): Sẵn sàng giao xanh lá (xong / sẵn sàng —
  /// quy tắc màu 26/11), Chờ duyệt vàng (cần người xử lý), Đã xác nhận xanh
  /// thông tin, còn lại xám.
  static OmniTone stageTone(OrderStage s) => switch (s) {
    OrderStage.ready ||
    OrderStage.delivered ||
    OrderStage.completed => OmniTone.success,
    OrderStage.confirmed => OmniTone.info,
    OrderStage.newOrder => OmniTone.warning,
    OrderStage.cancelled || OrderStage.merged => OmniTone.neutral,
  };

  static Widget stageLabel(OrderStage s, {Key? key}) =>
      OmniStatusLabel(key: key, label: s.label, tone: stageTone(s));

  /// Bảng giá của đơn / báo giá (`price_mode`); null = không ghi.
  static String? priceMode(String? raw) => switch (raw) {
    'wholesale' => 'Giá sỉ',
    'retail' => 'Giá lẻ',
    'custom' => 'Tự nhập',
    _ => null,
  };

  /// Chip trục thu: còn tiền phải thu vàng, đủ xanh lá.
  static Widget payLabel(OrderPayStatus p, {Key? key}) => OmniStatusLabel(
    key: key,
    label: p.label,
    tone: p == OrderPayStatus.paid ? OmniTone.success : OmniTone.warning,
  );
}
