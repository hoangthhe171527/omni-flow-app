import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/platform/omni_dialogs.dart';
import '../../application/inventory_providers.dart';
import '../../application/order_unit_removal.dart';
import 'inventory_ui.dart';

/// "Gỡ khỏi đơn" một cây (omni-flow-docs/api/kho-moi/03, artifact NXD3L7 đã duyệt thay
/// 30/11/2026). Dùng ở Chi tiết đơn (vuốt dòng cây) và sheet Chi tiết cây.
///
/// Đọc bản xem trước của server trước khi hỏi: bị chặn (thu vượt, cây đã
/// giao, dòng cuối, đơn đã đóng) → báo đúng câu của server, không hỏi. Còn
/// lại → hộp xác nhận nêu giá bị trừ, giá trị đơn mới, cảnh báo cọc lớn hơn
/// giá trị mới (cọc giữ nguyên). Nút gỡ là nút phá huỷ (không đậm, HIG).
///
/// Trả `true` khi đã gỡ (Kho đã được báo đọc lại).
Future<bool> confirmRemoveFromOrder(
  BuildContext context,
  WidgetRef ref, {
  required String orderId,
  required String unitId,
  required String label,
}) async {
  final api = ref.read(orderUnitRemovalProvider);
  final OrderUnitRemovalView preview;
  try {
    preview = OrderUnitRemovalView(await api.preview(orderId, unitId));
  } catch (e) {
    if (context.mounted) InvUi.toast(context, InvUi.error(e));
    return false;
  }
  if (!context.mounted) return false;
  if (preview.blocked case final why?) {
    InvUi.toast(context, why);
    return false;
  }
  final ok = await showOmniConfirm(
    context: context,
    title: 'Gỡ $label khỏi đơn?',
    message: preview.message,
    confirmLabel: 'Gỡ khỏi đơn',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  try {
    final done = await api.remove(orderId, unitId);
    bumpInventory(ref);
    if (context.mounted) {
      InvUi.toast(
        context,
        'Đã gỡ $label · giá trị đơn còn ${InvUi.vnd(done.valueAfter)}',
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) InvUi.toast(context, InvUi.error(e));
    return false;
  }
}

/// Lời của hộp xác nhận, tách ra để test được không cần dựng hộp thoại.
class OrderUnitRemovalView {
  const OrderUnitRemovalView(this.data);

  final OrderUnitRemoval data;

  String? get blocked => data.blocked;

  String get message {
    final lines = [
      'Trừ ${InvUi.vnd(data.price)}.',
      'Giá trị đơn còn ${InvUi.vnd(data.valueAfter)}.',
    ];
    if (data.depositOverValue) {
      lines.add(
        '\nCọc ${InvUi.vnd(data.deposit)} lớn hơn giá trị mới — cọc giữ '
        'nguyên trên đơn.',
      );
    }
    return lines.join('\n');
  }
}
