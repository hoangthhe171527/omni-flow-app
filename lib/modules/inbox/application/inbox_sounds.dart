import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat/chat.dart';
import '../domain/conversation.dart';
import '../domain/message.dart';

/// Hội thoại "của tôi" cho âm thanh: giao cho tôi, hoặc chưa giao ai. Hội
/// thoại tắt thông báo hay đã chặn thì im (như web `soundsFor`).
bool inboxSoundsFor(Conversation c, String? myId) {
  if (c.isMuted || c.blockedAt != null) return false;
  final assignee = c.assigneeId;
  if (assignee == null || assignee.isEmpty || c.isUnassigned) return true;
  return myId != null && myId.isNotEmpty && assignee == myId;
}

/// Hội thoại vừa có tin KHÁCH đến, so hai lượt danh sách: số chưa đọc tăng
/// (chỉ tin đến làm tăng — tin mình gửi xoá về 0), hoặc dòng mới xuất hiện đã
/// có chưa đọc. Lượt đầu ([previous] null) không tính: mở Hộp thư không kêu
/// vì tin cũ. Đã lọc theo [inboxSoundsFor].
List<String> inboxInboundArrivals(
  Map<String, int>? previous,
  List<Conversation> next,
  String? myId,
) {
  if (previous == null) return const [];
  return [
    for (final c in next)
      if ((previous[c.id] == null
              ? c.unread > 0
              : c.unread > previous[c.id]!) &&
          inboxSoundsFor(c, myId))
        c.id,
  ];
}

/// Tin khách mới nối vào cuối luồng ĐANG MỞ, sau tin cuối [previousLastId]
/// của lượt trước (hội thoại đang mở được đọc ngay nên số chưa đọc không
/// tăng). Không có mốc (lượt đầu) → không kêu. Tin của tôi, của đồng nghiệp,
/// ghi chú: không phải tin khách.
bool inboxThreadInbound(List<Message> messages, String? previousLastId) {
  if (previousLastId == null) return false;
  final at = messages.indexWhere((m) => m.id == previousLastId);
  if (at < 0) return false;
  return messages
      .skip(at + 1)
      .any((m) => m.author == MessageAuthor.customer && !m.isPending);
}

/// Âm thanh Hộp thư ("Hộp thư mượt" › Âm thanh, chốt 01/12): dùng lại tiếng
/// "ting" và công tắc theo máy của Nhắn tin. Chỉ tin khách đến hội thoại giao
/// cho tôi hoặc chưa giao; không bao giờ cho tin của chính mình; app ở nền
/// không kêu; tối đa một tiếng mỗi [gap].
class InboxSounds {
  InboxSounds({
    required ChatSoundPlayer player,
    required bool Function() enabled,
    bool Function()? foreground,
    DateTime Function()? clock,
    this.gap = const Duration(seconds: 2),
  }) : _player = player,
       _enabled = enabled,
       _foreground = foreground ?? _appInForeground,
       _clock = clock ?? DateTime.now;

  final ChatSoundPlayer _player;
  final bool Function() _enabled;
  final bool Function() _foreground;
  final DateTime Function() _clock;
  final Duration gap;
  DateTime? _last;

  static bool _appInForeground() {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }

  /// Kêu "ting" (đã qua mọi điều kiện của người gọi). Trả `true` khi kêu.
  bool incoming() {
    try {
      if (!_enabled() || !_foreground()) return false;
    } on Object {
      return false;
    }
    final now = _clock();
    final last = _last;
    if (last != null && now.difference(last) < gap) return false;
    _last = now;
    unawaited(_player.play(ChatSound.incoming));
    return true;
  }
}

final inboxSoundsProvider = Provider<InboxSounds>((ref) {
  return InboxSounds(
    player: ref.watch(chatSoundPlayerProvider),
    enabled: () => ref.read(chatSoundEnabledProvider),
  );
});
