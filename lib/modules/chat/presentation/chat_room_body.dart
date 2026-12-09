part of 'chat_room_page.dart';

extension _ChatRoomBody on _ChatRoomPageState {
  /// Thân màn khi đang tìm mà chưa có kết quả: gợi ý / đang tìm / lỗi /
  /// không có.
  Widget _searchState(ChatSearchState s, ChatRoom? room, String? myId) {
    if (s.idle) {
      return ChatSearchIdle(
        people: _people(room, myId),
        onPick: (id) => _search.filter(sender: id, kind: s.kind),
      );
    }
    if (s.loading) return const ChatSearchLoading();
    if (s.error != null) {
      return Center(
        child: OmniEmptyState(
          key: const Key('chat-search-error'),
          compact: true,
          icon: LucideIcons.wifiOff,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa tìm được. Thử lại.',
          actionLabel: 'Thử lại',
          onAction: () => _search.filter(sender: s.sender, kind: s.kind),
        ),
      );
    }
    final noun = s.kind?.noun ?? 'tin';
    final title = s.query.isEmpty
        ? 'Không có $noun nào'
        : 'Không có $noun khớp “${s.query}”';
    final String? clearLabel = s.kind != null
        ? 'Bỏ lọc ${s.kind!.label}'
        : (s.sender != null ? 'Bỏ lọc người gửi' : null);
    return Center(
      child: OmniEmptyState(
        key: const Key('chat-search-empty'),
        compact: true,
        icon: LucideIcons.searchX,
        tone: OmniEmptyTone.neutral,
        title: title,
        message: s.kind != null ? 'Đang lọc: ${s.kind!.label}' : null,
        actionLabel: clearLabel,
        onAction: clearLabel == null
            ? null
            : () => _search.filter(
                sender: s.kind != null ? s.sender : null,
                kind: null,
              ),
      ),
    );
  }

  Widget _body(
    ChatThreadState state,
    String? myId, [
    ChatSearchState search = const ChatSearchState(),
  ]) {
    final marks = _searching && search.query.isNotEmpty
        ? foldDiacritics(
            search.query,
          ).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList()
        : const <String>[];
    if (state.loading && state.messages.isEmpty) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (state.error != null && state.room == null) {
      return Center(
        child: OmniEmptyState(
          key: const Key('chat-room-error'),
          icon: LucideIcons.wifiOff,
          tone: OmniEmptyTone.neutral,
          title: 'Không tải được tin nhắn',
          message: 'Kiểm tra kết nối rồi thử lại.',
          actionLabel: 'Thử lại',
          onAction: _thread.load,
        ),
      );
    }
    final room = state.room;
    final messages = state.messages;
    if (messages.isEmpty) {
      return Center(
        child: OmniEmptyState(
          compact: true,
          icon: LucideIcons.messageCircle,
          title: room?.isGroup ?? false
              ? 'Nhóm chưa có tin'
              : 'Chưa có tin nhắn',
          message: 'Gửi lời chào đầu tiên.',
        ),
      );
    }

    // Chỉ tin GẦN NHẤT của cả luồng, khi nó là của tôi: "Đang gửi…" (bong
    // bóng tự báo) → "Đã gửi" → "Đã xem 10:31" (1-1) / "5 người đã xem ›"
    // (nhóm). Người khác đã trả lời sau đó → không dòng trạng thái nào.
    final statusMsg = myId == null
        ? null
        : ChatFormat.statusMessage(messages, myId);
    final lastMine = statusMsg != null && statusMsg.seq > 0 ? statusMsg : null;
    ChatReceipt? receipt;
    if (lastMine != null && room != null) {
      final readers =
          (room.members ?? const <ChatMember>[])
              .where(
                (mem) => mem.userId != myId && mem.lastReadSeq >= lastMine.seq,
              )
              .toList()
            ..sort((a, b) {
              final x = a.lastReadAt, y = b.lastReadAt;
              if (x == null || y == null) return x == null ? 1 : -1;
              return y.compareTo(x);
            });
      if (readers.isEmpty) {
        receipt = const ChatReceipt('Đã gửi');
      } else if (room.isGroup) {
        receipt = ChatReceipt(
          '${readers.length} người đã xem',
          avatars: [for (final r in readers) (name: r.name, avatar: r.avatar)],
          onTap: () => _showSeen(lastMine),
        );
      } else {
        // 1-1 cũng chỉ avatar người kia; giờ xem còn ở nhãn đọc màn hình.
        final r = readers.first;
        final at = ChatFormat.seenAt(r.lastReadAt);
        receipt = ChatReceipt(
          at.isEmpty ? 'Đã xem' : 'Đã xem $at',
          avatars: [(name: r.name, avatar: r.avatar)],
        );
      }
    }

    final group = room?.isGroup ?? false;
    final items = <Widget>[];
    for (var i = 0; i < messages.length; i++) {
      final m = messages[i];
      final prev = i > 0 ? messages[i - 1] : null;
      final next = i < messages.length - 1 ? messages[i + 1] : null;
      final at = m.createdAt;
      final prevAt = prev?.createdAt;
      final newDay =
          at != null &&
          (prevAt == null ||
              VnTime.day(at) != VnTime.day(prevAt) ||
              at.difference(prevAt).inMinutes > 60);
      if (newDay) items.add(ChatDayStamp(text: Formatters.threadStamp(at)));
      if (m.isSystem) {
        items.add(ChatSystemLine(text: m.body));
        continue;
      }
      if (m.isCall) {
        items.add(
          ChatCallLogLine(
            key: ValueKey('call:${m.key}'),
            message: m,
            myId: myId,
            onCallBack: _callAction(room),
          ),
        );
        continue;
      }
      bool sameCluster(ChatMessage? a, ChatMessage b) =>
          a != null &&
          !a.isSystem &&
          !a.isCall &&
          a.senderId == b.senderId &&
          a.createdAt != null &&
          b.createdAt != null &&
          b.createdAt!.difference(a.createdAt!).inMinutes.abs() <= 5;
      final withPrev = sameCluster(prev, m) && !newDay;
      final withNext = next != null && sameCluster(m, next);
      final outbound = m.senderId == myId;
      final key = _keys.putIfAbsent(m.key, GlobalKey.new);

      final bubble = ChatBubble(
        key: key,
        message: m,
        outbound: outbound,
        myId: myId,
        gutter: group && !outbound,
        showSender: group && !outbound && !withPrev,
        showAvatar: group && !outbound && !withNext,
        groupedWithPrevious: withPrev,
        lastInGroup: !withNext,
        highlight: _highlight != null && _highlight == m.id,
        searchHit: _searching && _hitId == m.id,
        marks: marks,
        receipt: identical(m, lastMine) ? receipt : null,
        showSending: identical(m, statusMsg),
        onMenu: () => _menu(
          m,
          outbound,
          ChatBubble(message: m, outbound: outbound, myId: myId),
        ),
        onReply: () => _replyTo(m),
        onLike: () => _react(m, 'like'),
        onRetry: m.clientMessageId == null
            ? null
            : () => _thread.retry(m.clientMessageId!),
        onRetryFile: m.clientMessageId == null
            ? null
            : (a) => _thread.retryFile(m.clientMessageId!, a.localPath ?? ''),
        onDiscard: m.clientMessageId == null
            ? null
            : () => _thread.discard(m.clientMessageId!),
        onReactions: () => _showReactors(m, room),
      );
      items.add(bubble);
    }

    // Ba chấm "đang soạn" cuối luồng — chỉ khi đang ở đáy.
    if (state.typing.isNotEmpty && _atBottom && !_searching) {
      final names = state.typing.values.where((n) => n.isNotEmpty).toList();
      final label = ChatFormat.typing(
        names.map(ChatFormat.shortName).toList(),
        group: group,
      ).replaceAll('…', '');
      items.add(
        ChatTypingRow(
          names: names,
          group: group,
          label: group ? label : '${room?.title ?? ''} $label'.trim(),
        ),
      );
    }

    // Dựng đủ mọi tin (không lười): cuộn tới một tin cũ (kết quả tìm,
    // chuông "nhắc bạn") cần tin đó có mặt trong cây.
    return NotificationListener<ScrollNotification>(
      onNotification: _onThreadScroll,
      child: SingleChildScrollView(
        key: const Key('chat-messages'),
        controller: _scroll,
        reverse: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.only(bottom: 12, top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (state.loadingOlder)
              const Padding(
                padding: EdgeInsets.all(OmniSpacing.lg),
                child: Center(child: CircularProgressIndicator.adaptive()),
              ),
            ...items,
          ],
        ),
      ),
    );
  }
}
