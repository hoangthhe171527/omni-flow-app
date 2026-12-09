part of 'thread_controller.dart';

extension ThreadReactions on ThreadController {
  Future<bool> togglePin(String messageId) async {
    final current = _state.valueOrNull;
    if (current == null) return false;
    // Only server-stored messages can be pinned; an outbox entry has no id the
    // API would recognise.
    final exists = current.messages.any((item) => item.id == messageId);
    if (!exists) return false;

    final pinned = await ref.read(inboxApiProvider).togglePin(arg, messageId);
    if (_disposed) return pinned;
    final latest = _state.valueOrNull;
    if (latest == null) return pinned;

    _state = AsyncData(
      latest.copyWith(
        messages: [
          for (final item in latest.messages)
            item.id == messageId ? item.copyWith(pinned: pinned) : item,
        ],
      ),
    );
    return pinned;
  }

  /// Thả / bỏ / đổi cảm xúc NỘI BỘ của tôi trên một tin (không gửi cho khách).
  ///
  /// Lạc quan: bỏ mục của tôi, rồi thêm [emoji] nếu nó khác emoji cũ của tôi
  /// (server cũng đảo y như vậy). Server trả lời thì danh sách server THAY
  /// danh sách lạc quan; lỗi thì trả lại danh sách cũ rồi ném tiếp để màn
  /// báo. Tin nháp (chưa có id server) hay không có trên màn thì bỏ qua.
  Future<void> toggleTeamReaction(
    String messageId,
    String emoji, {
    required String myUserId,
    String? myName,
  }) async {
    final current = _state.valueOrNull;
    if (current == null) return;
    final message = current.messages
        .where((item) => item.id == messageId)
        .firstOrNull;
    if (message == null || message.isPending) return;

    final before = message.teamReactions;
    final mine = before.where((r) => r.userId == myUserId).firstOrNull;
    final optimistic = [
      for (final r in before)
        if (r.userId != myUserId) r,
      if (mine?.emoji != emoji)
        TeamReaction(
          userId: myUserId,
          userName: myName,
          emoji: emoji,
          at: DateTime.now(),
        ),
    ];
    // Số thứ tự lượt bấm theo tin: phản hồi (hay lỗi) của lượt CŨ về sau một
    // lượt mới thì bỏ — không đè trạng thái mới hơn.
    final seq = (_reactionSeq[messageId] ?? 0) + 1;
    _reactionSeq[messageId] = seq;
    // Mốc hoàn tác: mục của tôi TRƯỚC lượt đang chờ đầu tiên (không phải
    // trước lượt này — lúc đó nó đã là kết quả lạc quan của lượt trước).
    final pending = _reactionPending[messageId] ?? 0;
    if (pending == 0) {
      _reactionBaseline[messageId] = mine;
      _reactionLatestFailed.remove(messageId);
    }
    _reactionPending[messageId] = pending + 1;
    applyTeamReactions(messageId, optimistic);

    final List<TeamReaction> saved;
    try {
      saved = await ref
          .read(inboxApiProvider)
          .toggleTeamReaction(arg, messageId, emoji);
    } on Object {
      final latest = _reactionSeq[messageId] == seq;
      if (!_disposed && latest) {
        // Chỉ trả lại mục CỦA TÔI: cảm xúc người khác về qua realtime trong
        // lúc chờ vẫn giữ.
        _restoreMine(messageId, myUserId, _reactionBaseline[messageId]);
        _reactionLatestFailed.add(messageId);
      }
      _settleReaction(messageId);
      rethrow;
    }
    // Server đã ghi lượt này: mốc hoàn tác của các lượt sau là kết quả thật.
    final confirmed = saved.where((r) => r.userId == myUserId).firstOrNull;
    _reactionBaseline[messageId] = confirmed;
    final latest = _reactionSeq[messageId] == seq;
    final latestFailed = _reactionLatestFailed.contains(messageId);
    _settleReaction(messageId);
    if (_disposed) return;
    if (latest) {
      applyTeamReactions(messageId, saved);
    } else if (latestFailed) {
      // Lượt mới hơn đã lỗi và đã hoàn tác về mốc cũ; lượt cũ này thì server
      // đã ghi — hiện đúng mục server có.
      _restoreMine(messageId, myUserId, confirmed);
    }
  }

  void _settleReaction(String messageId) {
    final left = (_reactionPending[messageId] ?? 1) - 1;
    if (left > 0) {
      _reactionPending[messageId] = left;
      return;
    }
    _reactionPending.remove(messageId);
    _reactionBaseline.remove(messageId);
    _reactionLatestFailed.remove(messageId);
  }

  void _restoreMine(String messageId, String myUserId, TeamReaction? mine) {
    final current = _state.valueOrNull?.messages
        .where((m) => m.id == messageId)
        .firstOrNull;
    if (current == null) return;
    applyTeamReactions(messageId, [
      for (final r in current.teamReactions)
        if (r.userId != myUserId) r,
      ?mine,
    ]);
  }

  /// Thay cảm xúc nội bộ của một tin đang có trên màn (phản hồi POST hoặc
  /// realtime `message.team_reaction`). Tin chưa tải thì trả `false`: lượt
  /// tải lịch sử sau đã mang sẵn danh sách mới.
  bool applyTeamReactions(String messageId, List<TeamReaction> reactions) {
    if (_disposed) return false;
    final current = _state.valueOrNull;
    if (current == null) return false;
    if (!current.messages.any((item) => item.id == messageId)) return false;
    _state = AsyncData(
      current.copyWith(
        messages: [
          for (final item in current.messages)
            item.id == messageId
                ? item.copyWith(teamReactions: reactions)
                : item,
        ],
      ),
    );
    return true;
  }
}
