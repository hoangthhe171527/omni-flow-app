part of 'thread_controller.dart';

extension _ThreadSync on ThreadController {
  Future<void> _fillGapOnce() async {
    final requested = _gapFrom;
    _gapFrom = null;
    final current = _state.valueOrNull;
    if (_disposed || current == null || current.hasNewer) return;
    final start = requested ?? current.maxSeq;
    if (start == null) return refresh();
    var cursor = start;
    final api = ref.read(inboxApiProvider);
    for (var page = 0; page < ThreadController.gapFillMaxPages; page++) {
      final result = await api.messagesAfterSeq(arg, cursor);
      if (_disposed) return;
      if (result.messages.isNotEmpty) _receive(result.messages);
      final next = result.nextAfterSeq;
      if (!result.hasMore || next == null || next <= cursor) break;
      cursor = next;
    }
  }

  /// Gộp [incoming] vào lịch sử (chèn tin mới, thay tin đã có theo
  /// [Message.mergeServer]) và gỡ mục hàng chờ đã có bản server.
  void _receive(List<Message> incoming) {
    final current = _state.valueOrNull;
    if (current == null || incoming.isEmpty) return;
    final byId = <String, Message>{for (final m in current.messages) m.id: m};
    final ours = {
      for (final m in current.pending)
        if (m.clientId != null && m.clientId!.isNotEmpty) m.clientId,
    };
    for (final raw in incoming) {
      final m = ours.contains(raw.clientId) ? _mine(raw) : raw;
      final held = byId[m.id];
      byId[m.id] = held == null ? m : Message.mergeServer(held, m);
    }
    final settled = {
      for (final m in incoming)
        if (m.clientId != null && m.clientId!.isNotEmpty) m.clientId,
    };
    final nextPending = settled.isEmpty
        ? current.pending
        : [
            for (final m in current.pending)
              if (!settled.contains(m.clientId)) m,
          ];
    if (nextPending.length != current.pending.length) {
      _persistPending(nextPending);
    }
    _state = AsyncData(
      current.copyWith(
        messages: byId.values.toList()..sort(ThreadController.compareMessages),
        pending: nextPending,
      ),
    );
  }

  /// Tin máy này đã gửi: gắn `agent_id` của tôi khi server chưa ghi.
  Message _mine(Message m) {
    if (m.agentId != null && m.agentId!.isNotEmpty) return m;
    String? me;
    // Không dựng phiên chỉ để gắn nhãn (app luôn có phiên sống sẵn).
    if (!ref.exists(sessionProvider)) return m;
    try {
      me = ref.read(sessionProvider).user?.id;
    } on Object {
      me = null;
    }
    return me == null || me.isEmpty ? m : m.copyWith(agentId: me);
  }
}
