import 'dart:math' as math;

import '../../tasks/tasks_domain.dart';

/// `order` để gửi khi thả [moving] vào [column] tại chỗ chèn [index].
///
/// [column] là các thẻ cột đích KHÔNG gồm [moving]. Chỉ hàng xóm CÙNG nhóm
/// ghim với [moving] được tính: server xếp khối ghim riêng, nên một thẻ thường
/// thả ngay dưới khối ghim phải lấy `order` của thẻ thường đầu tiên − 1, không
/// phải trung bình với thẻ ghim.
///
/// null = không có hàng xóm hợp lệ (cột rỗng, hoặc chỉ có nhóm kia): chỉ gửi
/// `section_id`, để server tự xếp cuối.
///
/// Cũng null khi một hàng xóm dùng để tính CHƯA có `order` trên server
/// ([Task.hasOrder] false, như việc tạo từ app): Mongo xếp việc thiếu khoá
/// trước mọi số, nên coi nó là 0 rồi gửi 0 / −1 là thẻ nhảy chỗ khi tải lại.
double? boardDropOrder(List<Task> column, Task moving, int index) {
  Task? at(int i) =>
      i >= 0 && i < column.length && column[i].isPinned == moving.isPinned
      ? column[i]
      : null;

  final b = at(index - 1);
  final a = at(index);
  if ((b != null && !b.hasOrder) || (a != null && !a.hasOrder)) return null;
  final before = b?.order;
  final after = a?.order;
  if (before != null && after != null) return (before + after) / 2;
  if (after != null) return after - 1;
  if (before != null) return before + 1;

  return null;
}

/// Kẹp chỗ chèn [index] vào đúng vùng ghim của thẻ đang kéo trong [target]
/// (không gồm thẻ ấy; server xếp khối ghim lên đầu): thẻ ghim không xuống
/// dưới thẻ thường đầu tiên, thẻ thường không lên trên thẻ ghim cuối. Khớp
/// `clampToPinZone` của web — ô chỗ trống hiện đúng chỗ thẻ sẽ nằm, và
/// [boardDropOrder] luôn có hàng xóm cùng vùng.
int clampToPinZone(List<Task> target, bool movingPinned, int index) {
  final pinned = target.where((t) => t.isPinned).length;

  return movingPinned ? math.min(index, pinned) : math.max(index, pinned);
}
