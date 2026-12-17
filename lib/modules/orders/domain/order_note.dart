import 'package:flutter/foundation.dart';

import '../../../core/utils/formatters.dart' show DateUtilsX;
import '../../../core/utils/json.dart';

typedef NotePerson = ({String id, String name});

NotePerson notePerson(Map<String, dynamic> j) =>
    (id: j.strOr('id', ''), name: j.strOr('name', 'Nhân viên'));

/// Một ghi chú nội bộ của đơn (`GET /orders/{id}/notes`).
@immutable
class OrderNote {
  OrderNote.fromJson(Map<String, dynamic> j)
    : id = j.strOr('id', ''),
      body = j.strOr('body', ''),
      deleted = j.flag('deleted'),
      mentions = j.mapList('mentions').map(notePerson).toList(),
      author = j.strOr('created_by_name', 'Nhân viên'),
      at = DateUtilsX.parse(j['created_at']),
      mine = j.flag('mine'),
      fromOrderCode = j.child('from_order').str('code');

  final String id;
  final String body;

  /// Đã xoá: còn người viết và giờ, mất nội dung.
  final bool deleted;

  /// Người được nhắc.
  final List<NotePerson> mentions;
  final String author;
  final DateTime? at;

  /// Của người đang xem: xoá được.
  final bool mine;

  /// Ghi chú mang theo từ đơn cũ khi gộp.
  final String? fromOrderCode;
}

/// Các ghi chú đã tải, mới nhất trước.
@immutable
class OrderNotes {
  const OrderNotes(this.rows, this.next);

  final List<OrderNote> rows;

  /// Con trỏ trang cũ hơn; null = đã hết.
  final String? next;
}
