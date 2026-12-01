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

  /// Dòng "đang soạn" ở đầu màn: 1-1 "đang soạn…"; nhóm "Lan đang soạn…",
  /// "Lan và Hùng đang soạn…", từ 3 người "Lan và 2 người đang soạn…".
  static String typing(List<String> names, {required bool group}) {
    final n = names.where((s) => s.trim().isNotEmpty).toList();
    if (n.isEmpty) return '';
    if (!group) return 'đang soạn…';
    return switch (n.length) {
      1 => '${n[0]} đang soạn…',
      2 => '${n[0]} và ${n[1]} đang soạn…',
      _ => '${n[0]} và ${n.length - 1} người đang soạn…',
    };
  }

  /// Tin mang dòng trạng thái (Đang gửi… / Đã gửi / Đã xem 10:31 / N người
  /// đã xem): CHỈ tin GẦN NHẤT của cả luồng, và chỉ khi tin đó là của tôi —
  /// người khác đã trả lời sau tin của tôi thì không còn trạng thái nào (luật
  /// người dùng chốt 01/12, giống web `statusMessageId`). Tin hệ thống, tin
  /// đã thu hồi và tin gửi lỗi không tính (tin lỗi tự có dòng "Chưa gửi được
  /// · Gửi lại" ngay dưới nó). Trả `null` khi không tin nào mang trạng thái.
  static ChatMessage? statusMessage(List<ChatMessage> messages, String myId) {
    for (var i = messages.length - 1; i >= 0; i--) {
      final m = messages[i];
      if (m.isSystem || m.recalled || m.sendState == ChatSendState.failed) {
        continue;
      }
      return m.senderId == myId ? m : null;
    }
    return null;
  }

  /// Giờ đã xem: hôm nay `10:31`, hôm qua `Hôm qua 10:31`, cũ hơn `28/11`.
  static String seenAt(DateTime? value, {DateTime? clock}) {
    if (value == null) return '';
    final diff = VnTime.today(clock).difference(VnTime.day(value)).inDays;
    if (diff <= 0) return Formatters.time(value);
    if (diff == 1) return 'Hôm qua ${Formatters.time(value)}';
    return _dayMonth.format(VnTime.of(value));
  }

  /// Giờ của một kết quả tìm: hôm nay `10:21`, khác ngày `28/11 · 09:40`.
  static String searchStamp(DateTime value, {DateTime? clock}) {
    final diff = VnTime.today(clock).difference(VnTime.day(value)).inDays;
    if (diff <= 0) return Formatters.time(value);
    return '${stamp(value, clock: clock)} · ${Formatters.time(value)}';
  }

  /// Chữ ngắn của một tin (dòng danh sách sau khi gửi, trích trả lời).
  static String messagePreview(ChatMessage m) {
    if (m.recalled) return 'Tin nhắn đã được thu hồi';
    if (m.kind == 'sticker' || m.sticker != null) return 'Nhãn dán';
    if (m.body.isNotEmpty) return m.body;
    if (m.attachments.isNotEmpty) return m.attachments.first.name;
    return '';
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
