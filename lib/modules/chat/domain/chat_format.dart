import 'package:intl/intl.dart';

import '../../../core/utils/formatters.dart';
import 'chat_models.dart';

/// Chữ của Nhắn tin — một chỗ, để dòng danh sách, đầu màn và bong bóng nói
/// cùng một giọng.
abstract final class ChatFormat {
  static final _dayMonth = DateFormat('dd/MM', 'vi_VN');
  static final _dayMonthYear = DateFormat('dd/MM/yyyy', 'vi_VN');

  /// Giờ ở dòng danh sách (như Zalo / iMessage): hôm nay `09:41`, `Hôm qua`,
  /// cùng năm `28/11`, khác năm `28/11/2025`. Giờ VN.
  static String stamp(DateTime? value, {DateTime? clock}) {
    if (value == null) return '';
    final diff = VnTime.today(clock).difference(VnTime.day(value)).inDays;
    if (diff <= 0) return Formatters.time(value);
    if (diff == 1) return 'Hôm qua';
    final local = VnTime.of(value);
    if (local.year == VnTime.now(clock).year) return _dayMonth.format(local);
    return _dayMonthYear.format(local);
  }

  /// Dòng xem trước: "Bạn: …" cho tin của tôi, "Lan: …" trong nhóm.
  static String preview(ChatRoom room, String? myId) {
    final last = room.lastMessage;
    if (last == null) return '';
    final text = last.recalled ? 'Tin nhắn đã được thu hồi' : last.preview;
    if (last.kind == 'system') return text;
    if (myId != null && last.senderId == myId) return 'Bạn: $text';
    if (room.isGroup && last.senderName.isNotEmpty) {
      return '${shortName(last.senderName)}: $text';
    }
    return text;
  }

  /// Tên gọi trong nhóm: chữ cuối ("Phạm Văn Hùng" → "Hùng").
  static String shortName(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.isEmpty ? name : parts.last;
  }

  /// `PDF · 290 KB` — dòng phụ của thẻ tệp.
  static String fileMeta(ChatAttachment a) {
    final dot = a.name.lastIndexOf('.');
    final ext = dot >= 0 && dot < a.name.length - 1
        ? a.name.substring(dot + 1).toUpperCase()
        : (a.mime.split('/').lastOrNull ?? '').toUpperCase();
    final size = bytes(a.size);
    return [ext, size].where((s) => s.isNotEmpty).join(' · ');
  }

  static String bytes(int size) {
    if (size <= 0) return '';
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).round()} KB';
    final mb = size / (1024 * 1024);
    return '${mb.toStringAsFixed(mb < 10 ? 1 : 0).replaceAll('.', ',')} MB';
  }

  /// Phụ đề đầu màn: nhóm "6 người", 1-1 trống.
  /// [removed] = bị người khác bớt ra (sự kiện realtime), bổ sung cho
  /// `room.removedBy` đọc từ API.
  static String roomSubtitle(ChatRoom room, {bool removed = false}) {
    if (!room.isGroup) return '';
    if (room.left) {
      return removed || room.removedBy != null
          ? 'Được mời ra khỏi nhóm'
          : 'Đã rời nhóm';
    }
    final members = room.members;
    final n = members != null && members.isNotEmpty
        ? members.length
        : room.memberCount;
    return n == null ? 'Nhóm' : '$n người';
  }
}
