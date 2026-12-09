import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences_store.dart';
import '../../../core/storage/storage_keys.dart';
import '../domain/message.dart';
import 'thread_controller.dart';

/// Hàng chờ tin gửi đi chưa được server xác nhận, ghi xuống ĐĨA.
///
/// [threadProvider] là autoDispose: rời màn chat là provider bị huỷ. Nếu không
/// ghi xuống đĩa, một tin gửi lỗi đang chờ bấm "Gửi lại" (hoặc đang gửi dở lúc
/// nhân viên thoát màn) sẽ biến mất lặng lẽ khi mở lại hội thoại.
class ThreadOutbox {
  const ThreadOutbox(this._store);

  final PreferencesStore _store;

  List<Message> read(String conversationId) {
    final raw = _store.getString(_key(conversationId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [for (final entry in decoded) ?Message.fromOutboxJson(entry)];
    } on FormatException {
      return const [];
    }
  }

  Future<void> write(String conversationId, List<Message> pending) {
    return _store.setString(
      _key(conversationId),
      pending.isEmpty
          ? null
          : jsonEncode([for (final m in pending) m.toOutboxJson()]),
    );
  }

  static String _key(String conversationId) =>
      '${StorageKeys.threadOutbox}.$conversationId';
}

final threadOutboxProvider = Provider<ThreadOutbox>((ref) {
  return ThreadOutbox(ref.watch(preferencesStoreProvider));
});

class ThreadState {
  ThreadState({
    this.messages = const [],
    this.pending = const [],
    this.hasMore = false,
    this.nextBefore,
    this.loadingOlder = false,
    this.hasNewer = false,
    this.nextAfterSeq,
    this.loadingNewer = false,
  });

  /// Server-owned history, oldest first. A refresh replaces this wholesale.
  final List<Message> messages;

  /// This device's outbox: sends the server has not confirmed yet — queued,
  /// waiting on an upload, or failed and awaiting a retry.
  ///
  /// Deliberately NOT part of [messages]. The catch-up poll refreshes history
  /// every few seconds, and anything living in that list is replaced by whatever
  /// the server returns. A failed send silently vanishing while the rep still
  /// believes it went out is the worst thing this screen can do, so the outbox
  /// is kept somewhere a refresh structurally cannot reach.
  final List<Message> pending;

  final bool hasMore;
  final String? nextBefore;
  final bool loadingOlder;

  /// Cửa sổ đang là trang QUANH một tin (nhảy tới kết quả tìm, `around=`):
  /// còn tin mới hơn chưa tải. Tải tiếp bằng `after_seq=`[nextAfterSeq]. Lúc
  /// này tin realtime mới KHÔNG chèn vào (sẽ hở giữa cửa sổ và tin mới).
  final bool hasNewer;
  final int? nextAfterSeq;
  final bool loadingNewer;

  /// Seq lớn nhất đang giữ; null khi chưa tin nào mang seq (API cũ, tin cũ
  /// chưa backfill) — lúc đó bù khoảng hụt rơi về tải trang mới nhất.
  late final int? maxSeq = () {
    int? max;
    for (final m in messages) {
      final seq = m.seq;
      if (seq != null && (max == null || seq > max)) max = seq;
    }
    return max;
  }();

  /// What the thread renders: history plus this device's outbox, in time order.
  ///
  /// Chronological rather than outbox-last because the day separators and the
  /// same-sender grouping in the message list both read neighbouring entries and
  /// assume the list is ordered.
  ///
  /// Tính MỘT lần cho mỗi state (memo `late final`), không phải getter:
  /// `_MessageList` đọc nó trong `build`, và trang chat dựng lại theo từng phím
  /// gõ vào composer — một getter là copy + sort lại cả cửa sổ tin nhắn mỗi
  /// frame để ra cùng một kết quả. Vì thế constructor không còn `const`; đổi
  /// lấy đúng một lần sort cho mỗi lần state đổi. Unmodifiable để không ai sửa
  /// tại chỗ thứ đã được cache.
  ///
  /// Bản đang gửi có `clientId` trùng một tin đã có trong lịch sử thì bỏ: luồng
  /// tải lại (realtime `message.sent`) có thể về TRƯỚC phản hồi POST, và cùng
  /// một tin không được hiện hai bong bóng (Đợt 7 P3).
  late final List<Message> visible = List<Message>.unmodifiable(
    _withQuotes(<Message>[...messages, ..._notYetInHistory(messages, pending)])
      ..sort(ThreadController.compareMessages),
  );

  static Iterable<Message> _notYetInHistory(
    List<Message> messages,
    List<Message> pending,
  ) {
    if (pending.isEmpty) return pending;
    final settled = {
      for (final m in messages)
        if (m.clientId != null && m.clientId!.isNotEmpty) m.clientId,
    };
    if (settled.isEmpty) return pending;
    return pending.where((m) => !settled.contains(m.clientId));
  }

  /// API chỉ trả `reply_to_message_id`; câu trích dẫn lấy từ tin gốc nếu nó
  /// đang có trên màn (backlog report #2). Tin gốc chưa tải thì không có câu —
  /// như web.
  static List<Message> _withQuotes(List<Message> all) {
    final byId = {for (final m in all) m.id: m};
    return [
      for (final m in all)
        if (m.replyToMessageId != null &&
            (m.replyToText ?? '').isEmpty &&
            byId[m.replyToMessageId] != null)
          m.copyWith(
            replyToText: byId[m.replyToMessageId]!.text,
            replyToAuthorName:
                byId[m.replyToMessageId]!.senderName ??
                byId[m.replyToMessageId]!.agentName,
          )
        else
          m,
    ];
  }

  bool get isEmpty => messages.isEmpty && pending.isEmpty;

  ThreadState copyWith({
    List<Message>? messages,
    List<Message>? pending,
    bool? hasMore,
    String? nextBefore,
    bool? loadingOlder,
    bool? hasNewer,
    int? nextAfterSeq,
    bool? loadingNewer,
  }) {
    return ThreadState(
      messages: messages ?? this.messages,
      pending: pending ?? this.pending,
      hasMore: hasMore ?? this.hasMore,
      nextBefore: nextBefore ?? this.nextBefore,
      loadingOlder: loadingOlder ?? this.loadingOlder,
      hasNewer: hasNewer ?? this.hasNewer,
      nextAfterSeq: nextAfterSeq ?? this.nextAfterSeq,
      loadingNewer: loadingNewer ?? this.loadingNewer,
    );
  }
}
