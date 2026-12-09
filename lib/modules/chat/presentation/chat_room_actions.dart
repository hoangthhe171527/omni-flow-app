part of 'chat_room_page.dart';

extension _ChatRoomActions on _ChatRoomPageState {
  // ------------------------------------------------------------- tìm

  void _openSearch() {
    if (_searching) return;
    HapticFeedback.selectionClick();
    _savedOffset = _scroll.hasClients ? _scroll.offset : 0;
    _search.clear();
    _searchText.clear();
    _setState(() {
      _searching = true;
      _hit = 0;
      _hitId = null;
    });
  }

  Future<void> _closeSearch() async {
    _searchDebounce?.cancel();
    final reload = ref.read(chatThreadProvider(widget.roomId)).hasNewer;
    _search.clear();
    _searchText.clear();
    _setState(() {
      _searching = false;
      _hitId = null;
    });
    // Đã nhảy tới một khúc giữa: nạp lại khúc mới nhất rồi về chỗ cũ.
    if (reload) await _thread.load();
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      _scroll.jumpTo(_savedOffset.clamp(0.0, max));
    });
  }

  /// Chờ ngừng gõ 300 ms; dưới 2 chữ là chưa tìm (trừ khi đang lọc).
  void _queryChanged(String text) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      const Duration(milliseconds: 300),
      () => _search.search(text),
    );
  }

  void _querySubmitted(String text) {
    _searchDebounce?.cancel();
    final s = ref.read(chatSearchProvider(widget.roomId));
    if (s.results.isNotEmpty && s.query == text.trim()) {
      _goTo(_hit + 1); // Enter = cũ hơn
    } else {
      _search.search(text);
    }
  }

  Future<void> _pickSender() async {
    final room = ref.read(chatThreadProvider(widget.roomId)).room;
    final myId = ref.read(chatMeProvider).id;
    final current = ref.read(chatSearchProvider(widget.roomId));
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Người gửi'),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                title: 'Mọi người',
                selected: current.sender == null,
                onTap: () => Navigator.of(sheet).pop(''),
              ),
              for (final p in _people(room, myId))
                OmniGroupRow(
                  key: ValueKey('chat-sender-${p.id}'),
                  leading: OmniAvatar(
                    name: p.name,
                    size: 32,
                    borderRadius: 999,
                  ),
                  title: p.name,
                  selected: current.sender == p.id,
                  onTap: () => Navigator.of(sheet).pop(p.id),
                ),
            ],
          ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    await _search.filter(
      sender: pick.isEmpty ? null : pick,
      kind: current.kind,
    );
  }

  /// Người trong phòng cho "Tin của" / lọc người gửi: người khác trước, mình
  /// ("Bạn") cuối.
  List<({String id, String name})> _people(ChatRoom? room, String? myId) {
    final members = room?.members ?? const <ChatMember>[];
    return [
      for (final m in members)
        if (m.userId != myId) (id: m.userId, name: m.name),
      if (myId != null) (id: myId, name: 'Bạn'),
    ];
  }

  /// Tới kết quả thứ [i] (0 = mới nhất). Quá cuối trang thì nạp trang sau.
  Future<void> _goTo(int i) async {
    if (i < 0) return;
    var s = ref.read(chatSearchProvider(widget.roomId));
    if (i >= s.results.length) {
      if (!s.hasMore) return;
      await _search.loadMore();
      if (!mounted) return;
      s = ref.read(chatSearchProvider(widget.roomId));
      if (i >= s.results.length) return;
    }
    final m = s.results[i];
    _setState(() {
      _hit = i;
      _hitId = m.id;
    });
    final t = ref.read(chatThreadProvider(widget.roomId));
    if (!t.messages.any((x) => x.id == m.id)) {
      // Gần khúc đang có thì tải lùi (giữ được chỗ đọc); xa thì nhảy một lượt
      // bằng `around_seq`.
      final first = t.firstSeq;
      if (!t.hasNewer && m.seq < first && first - m.seq <= 120) {
        await _thread.ensureLoaded(m.seq);
      } else {
        await _thread.loadAround(m.seq);
      }
    }
    if (!mounted) return;
    _reveal(m.id);
  }

  void _reveal(String id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[id]?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: .5,
        duration: OmniMotion.enabled(context)
            ? const Duration(milliseconds: 250)
            : Duration.zero,
      );
    });
  }

  Future<void> _showResults() async {
    final s = ref.read(chatSearchProvider(widget.roomId));
    final i = await showChatSearchResults(
      context,
      results: s.results,
      current: _hit,
      myId: ref.read(chatMeProvider).id,
    );
    if (i != null && mounted) await _goTo(i);
  }

  Future<List<ChatLocalFile>> _pick(bool image) async {
    try {
      if (image) {
        final picked = await ImagePicker().pickMultiImage(
          imageQuality: kChatImageQuality,
          maxWidth: kChatImageMaxDimension.toDouble(),
          maxHeight: kChatImageMaxDimension.toDouble(),
          limit: 10,
        );
        return [
          for (final x in picked)
            ChatLocalFile(path: x.path, name: x.name, image: true),
        ];
      }
      final result = await FilePicker.pickFiles(allowMultiple: true);
      return [
        for (final f in result?.files ?? const <PlatformFile>[])
          if (f.path != null) ChatLocalFile(path: f.path!, name: f.name),
      ];
    } on PlatformException {
      if (mounted) {
        showOmniToast(
          context,
          'Không mở được trình chọn. Kiểm tra quyền trong Cài đặt.',
        );
      }
      return const [];
    }
  }

  void _replyTo(ChatMessage m) {
    _setState(() {
      _editing = null;
      _reply = ChatReplyRef(
        id: m.id,
        seq: m.seq,
        senderName: m.senderName,
        preview: ChatFormat.messagePreview(m),
        kind: m.kind,
      );
    });
  }

  /// Thả / gỡ một cảm xúc. Tin đã đủ 12 loại → câu riêng (422
  /// `CHAT_REACTION_LIMIT`), lỗi khác → câu chung.
  Future<void> _react(ChatMessage m, String key) async {
    try {
      await _thread.react(m, key);
    } on AppException catch (e) {
      if (!mounted) return;
      final reason = switch (e) {
        ValidationException(:final reason) => reason,
        RequestRejectedException(:final reason) => reason,
        _ => null,
      };
      showOmniToast(
        context,
        reason == ChatErrors.reactionLimit
            ? 'Tin này đã đủ 12 loại cảm xúc. Chọn một loại đã có.'
            : humanError(e),
      );
    }
  }

  /// Ai đã xem tin [m] (nhóm): Đã xem · giờ / Chưa xem.
  Future<void> _showSeen(ChatMessage m) async {
    final room = ref.read(chatThreadProvider(widget.roomId)).room;
    if (room == null) return;
    final myId = ref.read(chatMeProvider).id;
    final others = [
      for (final mem in room.members ?? const <ChatMember>[])
        if (mem.userId != myId) mem,
    ];
    final seen = others.where((x) => x.lastReadSeq >= m.seq).toList()
      ..sort((a, b) {
        final x = a.lastReadAt, y = b.lastReadAt;
        if (x == null || y == null) return x == null ? 1 : -1;
        return x.compareTo(y);
      });
    final unseen = others.where((x) => x.lastReadSeq < m.seq).toList();
    final at = m.createdAt;
    await showOmniSheet<void>(
      context: context,
      builder: (_) => OmniSheetBody(
        semanticsLabel: 'Người đã xem',
        header: OmniSheetHeader(
          title: 'Đã xem',
          subtitle: at == null ? null : 'Tin lúc ${Formatters.time(at)}',
        ),
        children: [
          OmniGroupSection(
            title: 'Đã xem · ${seen.length}',
            children: [
              for (final mem in seen)
                OmniGroupRow(
                  key: ValueKey('chat-seen-${mem.userId}'),
                  leading: OmniAvatar(
                    name: mem.name,
                    imageUrl: mem.avatar,
                    size: 36,
                    borderRadius: 999,
                  ),
                  title: mem.name,
                  value: ChatFormat.seenAt(mem.lastReadAt),
                  chevron: false,
                ),
            ],
          ),
          if (unseen.isNotEmpty) ...[
            const SizedBox(height: OmniGroupSection.sheetGap),
            OmniGroupSection(
              title: 'Chưa xem · ${unseen.length}',
              children: [
                for (final mem in unseen)
                  OmniGroupRow(
                    key: ValueKey('chat-unseen-${mem.userId}'),
                    leading: Opacity(
                      opacity: .6,
                      child: OmniAvatar(
                        name: mem.name,
                        imageUrl: mem.avatar,
                        size: 36,
                        borderRadius: 999,
                      ),
                    ),
                    title: mem.name,
                    chevron: false,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _menu(ChatMessage m, bool outbound, Widget bubble) async {
    final myId = ref.read(chatMeProvider).id;
    final canModify = m.canModify(myId, DateTime.now());
    final myKey = m.myReactionKey(myId);
    final group = ref.read(chatThreadProvider(widget.roomId)).room?.isGroup;
    await showMessageActions(
      context: context,
      bubble: bubble,
      outbound: outbound,
      reactionChoices: ChatReactions.emojis,
      myReaction: myKey == null ? null : ChatReactions.emojiOf(myKey),
      onReact: (emoji) => _react(m, ChatReactions.keyFor(emoji)),
      onMore: () => _pickReaction(m),
      items: [
        MessageActionItem(
          label: 'Trả lời',
          icon: LucideIcons.reply,
          onTap: () => _replyTo(m),
        ),
        if (m.body.isNotEmpty)
          MessageActionItem(
            label: 'Sao chép',
            icon: LucideIcons.copy,
            onTap: () {
              Clipboard.setData(ClipboardData(text: m.body));
              showOmniToast(context, 'Đã sao chép');
            },
          ),
        if (outbound && (group ?? false) && !m.isPending)
          MessageActionItem(
            label: 'Người đã xem',
            icon: LucideIcons.eye,
            onTap: () => _showSeen(m),
          ),
        if (canModify && m.body.isNotEmpty && !m.isSticker)
          MessageActionItem(
            label: 'Sửa',
            icon: LucideIcons.pencil,
            onTap: () => _setState(() {
              _reply = null;
              _editing = m;
            }),
          ),
        if (canModify)
          MessageActionItem(
            label: 'Thu hồi',
            icon: LucideIcons.undo2,
            onTap: () => _recall(m),
          ),
      ],
    );
  }

  Future<void> _recall(ChatMessage m) async {
    final sure = await showOmniConfirm(
      context: context,
      title: 'Thu hồi tin này?',
      message: m.body.isNotEmpty
          ? m.body
          : 'Tin và tệp đính kèm sẽ bị xoá với mọi người.',
      confirmLabel: 'Thu hồi',
      destructive: true,
    );
    if (sure) await _run(() => _thread.recall(m.id));
  }

  Future<void> _showReactors(ChatMessage m, ChatRoom? room) async {
    final names = {
      for (final mem in room?.members ?? const <ChatMember>[])
        mem.userId: mem.name,
    };
    final me = ref.read(chatMeProvider);
    await showOmniSheet<void>(
      context: context,
      builder: (_) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Cảm xúc'),
        children: [
          OmniGroupSection(
            children: [
              for (final r in m.reactions)
                for (final id in r.userIds)
                  OmniGroupRow(
                    leading: Text(r.emoji, style: OmniChatType.reaction),
                    title: id == me.id ? 'Bạn' : (names[id] ?? 'Thành viên'),
                    chevron: false,
                  ),
            ],
          ),
        ],
      ),
    );
  }

  /// Gọi thoại người kia (phòng 1-1, cờ `chat_call` bật, chưa rời phòng).
  /// Null = không có nút / dòng nhật ký không "Gọi lại". Đang trong cuộc gọi
  /// → chạm = về màn gọi.
  VoidCallback? _callAction(ChatRoom? room) {
    if (room == null || room.isGroup || room.left) return null;
    if (!ref.read(chatCallEnabledProvider)) return null;
    final peer = room.peer;
    if (peer == null) return null;
    return () {
      final call = ref.read(chatCallProvider.notifier);
      if (callBusy(call.call)) {
        call.expand();
        return;
      }
      unawaited(
        call.dial(
          room.id,
          ChatCallParty(id: peer.id, name: peer.name, avatar: peer.avatar),
        ),
      );
    };
  }

  Future<void> _openInfo() async {
    _setVisible(false);
    // Thông tin trả `ChatInfoResult.search` khi người dùng chọn "Tìm tin".
    final result = await context.pushNamed<Object>(
      ChatRoutes.info,
      pathParameters: {'id': widget.roomId},
    );
    if (!mounted) return;
    _setVisible(true);
    switch (result) {
      case ChatRoutes.searchResult:
        _openSearch();
      // "Ảnh, tệp, liên kết" → Đi tới tin nhắn.
      case ChatJumpTo(:final messageId, :final seq):
        await focusOn(messageId, seq);
      // Trạng thái trống "Gửi ảnh" / "Gửi tệp": chọn rồi gửi ngay.
      case ChatComposeRequest(:final image):
        final files = await _pick(image);
        if (!mounted || files.isEmpty) return;
        _thread.send(files: files);
        if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }
}
