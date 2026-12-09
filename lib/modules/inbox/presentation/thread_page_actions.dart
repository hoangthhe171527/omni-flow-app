part of 'thread_page.dart';

extension _ThreadActions on _ThreadPageState {
  /// The catch-up poll, at whichever interval the socket's health calls for.
  ///
  /// Hẹn giờ một lượt rồi tự đặt lại — xem ghi chú ở `inbox_page.dart`.
  void _startRealtimeFallback() {
    _syncTimer?.cancel();
    _syncTimer = null;
    final period = _realtime.pollInterval;
    if (period == null) return;
    _syncTimer = Timer(period, _pollTick);
  }

  Future<void> _catchUpChanges() async {
    if (!mounted || _syncing) return;
    _syncing = true;
    try {
      final changes = await ref
          .read(inboxApiProvider)
          .changes(_syncCursor, conversationId: widget.conversationId);
      if (!mounted) return;
      _syncCursor = changes.cursor.isEmpty ? _syncCursor : changes.cursor;
      if (changes.count > 0) {
        // Chỉ luồng tin cần tươi ngay; hội thoại + số đếm đợi 10 giây (một lượt
        // poll có đổi từng bắn 3 request).
        _refreshThread(immediateSide: false);
      }
    } catch (_) {
      // The next cursor poll retries without clearing the visible thread.
    } finally {
      _syncing = false;
    }
  }

  void _refreshThread({bool immediateSide = true}) {
    // refresh(), not invalidate(). Invalidating rebuilt the thread from the
    // server every few seconds, which erased everything the server does not know
    // about: a failed send waiting to be retried (gone before the rep could act
    // on it), every older page they had scrolled back through, and the notifier
    // an in-flight send was about to write its result to.
    unawaited(
      ref
          .read(threadProvider(widget.conversationId).notifier)
          .refresh()
          .catchError((_) {
            // A refresh that fails leaves what is on screen; the next poll
            // retries. Nothing here should surface as an error to the rep.
          }),
    );
    if (immediateSide) {
      _sideRefreshTimer?.cancel();
      _sideRefreshTimer = null;
      _invalidateSide();
    } else if (!(_sideRefreshTimer?.isActive ?? false)) {
      _sideRefreshTimer = Timer(const Duration(seconds: 10), () {
        _sideRefreshTimer = null;
        if (mounted) _invalidateSide();
      });
    }
  }

  /// Bù khoảng hụt theo seq (Đợt 2): nối lại socket, trở lại tiền cảnh. Luồng
  /// chưa có seq thì bộ điều khiển tự rơi về tải trang mới nhất.
  void _catchUpThread() {
    unawaited(
      ref
          .read(threadProvider(widget.conversationId).notifier)
          .fillGap()
          .catchError((_) {
            // Lỗi mạng: lượt nối lại / poll sau sẽ bù.
          }),
    );
    _invalidateSide();
  }

  void _invalidateSide() {
    ref.invalidate(conversationProvider(widget.conversationId));
    ref.invalidate(inboxFacetsProvider);
  }

  /// URL ký mới của đúng tệp này sau lượt tải lại, tra theo khoá cache (bỏ
  /// `expires`/`signature`) nên bản cũ và bản mới là MỘT tệp.
  String? _freshMediaUrl(String url) {
    final key = mediaCacheKey(resolveMediaUrl(url));
    final state = ref.read(threadProvider(widget.conversationId)).valueOrNull;
    if (state == null) return null;
    for (final message in state.messages) {
      for (final attachment in message.attachments) {
        final candidate = resolveMediaUrl(attachment.url);
        if (mediaCacheKey(candidate) == key) return candidate;
      }
    }
    return null;
  }

  /// Lượt state mới của luồng: tin nào vừa về SAU tin server cuối lần trước?
  /// - đang ở đáy: theo xuống (tin mới nằm ngay chỗ mắt nhìn);
  /// - đang đọc phía trên: giữ chỗ, đếm tin khách vào viên "N tin mới";
  /// - tin khách tới hội thoại giao cho tôi / chưa giao: "ting".
  void _onThreadChanged(ThreadState state) {
    final messages = state.messages;
    final previous = _lastServerId;
    _lastServerId = messages.isEmpty ? null : messages.last.id;
    if (previous == null || previous == _lastServerId || state.hasNewer) {
      return;
    }
    final at = messages.indexWhere((m) => m.id == previous);
    if (at < 0) return;
    final myId = ref.read(sessionProvider).user?.id;
    final arrived = [
      for (final m in messages.skip(at + 1))
        if (!m.isNote && !m.isMineFor(myId)) m,
    ];
    if (arrived.isEmpty) return;
    final conversation = ref
        .read(conversationProvider(widget.conversationId))
        .valueOrNull;
    if (conversation != null &&
        inboxSoundsFor(conversation, myId) &&
        inboxThreadInbound(messages, previous)) {
      ref.read(inboxSoundsProvider).incoming();
    }
    if (_atBottom) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _atBottom) _scrollToBottom();
      });
    } else {
      final customers = arrived
          .where((m) => m.author == MessageAuthor.customer)
          .length;
      if (customers > 0 && mounted) _setState(() => _unseen += customers);
    }
  }

  /// Viên "N tin mới": về đáy (rời cửa sổ tìm nếu đang ở đó).
  Future<void> _jumpToLatest() async {
    _setState(() => _unseen = 0);
    final controller = ref.read(threadProvider(widget.conversationId).notifier);
    if (ref.read(threadProvider(widget.conversationId)).valueOrNull?.hasNewer ??
        false) {
      try {
        await controller.backToLatest();
      } on Object {
        // Giữ cửa sổ đang có; lượt sau thử lại.
      }
    }
    if (mounted) _scrollToBottom();
  }

  /// Nháp theo hội thoại (giữ khi rời hội thoại, dòng "Nháp: …" ở danh sách).
  void _saveDraft(String text) {
    final drafts = ref.read(chatDraftsProvider);
    final had = drafts[_draftKey];
    if (text.trim().isEmpty) {
      if (had == null) return;
      ref.read(chatDraftsProvider.notifier).state = Map.of(drafts)
        ..remove(_draftKey);
      return;
    }
    if (had == text) return;
    ref.read(chatDraftsProvider.notifier).state = {...drafts, _draftKey: text};
  }

  /// Tin đã biết từ dòng danh sách, CHỈ khi chắc là tin khách (hội thoại còn
  /// chưa đọc) — đoán sai bên là tệ hơn không hiện.
  String? _knownPreview() {
    final items = ref.read(inboxListProvider).valueOrNull?.items;
    final row = items?.where((c) => c.id == widget.conversationId).firstOrNull;
    if (row == null || row.unread <= 0) return null;
    return row.lastMessage;
  }

  /// Tải từng tệp lên `POST /inbox/media` rồi gửi tin. Dùng cho cả composer
  /// (chữ + ảnh + tệp) lẫn ghi âm (một tệp `voice`, không chữ). `type` của
  /// tệp là cái server trả từ upload (MIME dò được), không đoán theo đuôi —
  /// bản ghi WAV về thành `audio`.
  Future<void> _sendWithAttachments(
    String text,
    List<PendingAttachment> attachments,
    Message? replyTo,
  ) async {
    final controller = ref.read(threadProvider(widget.conversationId).notifier);
    final api = ref.read(inboxApiProvider);
    if (_sendError != null) _setState(() => _sendError = null);
    try {
      final upload = Future.wait(
        attachments.map((a) => api.uploadMedia(a.path, filename: a.name)),
      );
      final sending = controller.sendAfterUpload(
        text,
        attachments: upload,
        replyTo: replyTo,
      );
      // Tự gửi → xuống đáy NGAY (bong bóng "Đang gửi…" đã vào luồng).
      _unseen = 0;
      if (ref
              .read(threadProvider(widget.conversationId))
              .valueOrNull
              ?.hasNewer ??
          false) {
        unawaited(controller.backToLatest().catchError((Object _) {}));
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToBottom();
      });
      await sending;
    } on AppException catch (error) {
      if (error is ValidationException &&
          error.reason == kChannelSendUnsupported) {
        // Server không tạo tin: báo NGAY trong composer, nháp giữ nguyên
        // (composer giữ khi onSend ném).
        if (mounted) _setState(() => _sendError = error.message);
      } else {
        _toast(error.message);
      }
      rethrow;
    } on Object {
      // Lỗi ngoài API (đọc tệp hỏng…): vẫn báo, và ném lại để composer giữ
      // chữ và khay ảnh (INB-I22).
      _toast('Không tải tệp lên được. Vui lòng thử lại.');
      rethrow;
    }
    if (mounted) _setState(() => _replyingTo = null);
    _scrollToBottom();
  }

  void _pruneMessageKeys(ThreadState state) {
    _messageKeys.prune({
      for (final message in state.visible) message.id,
      // Kết quả tìm kiếm cần key để cuộn tới, kể cả khi tin đó vừa được
      // mergeMessages vào cửa sổ.
      for (final message in _searchResults) message.id,
    });
  }

  Future<void> _togglePin(Message message) async {
    try {
      final pinned = await ref
          .read(threadProvider(widget.conversationId).notifier)
          .togglePin(message.id);
      if (mounted) {
        _toast(pinned ? 'Đã ghim tin nhắn.' : 'Đã bỏ ghim tin nhắn.');
      }
    } on AppException catch (error) {
      _toast(error.message);
    }
  }

  /// Thả / bỏ cảm xúc nội bộ. Bộ điều khiển cập nhật lạc quan và tự hoàn tác
  /// khi lỗi; ở đây chỉ báo. Messenger lấy TRƯỚC khi chờ.
  Future<void> _react(
    Message message,
    String emoji, {
    required String myUserId,
    String? myName,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final controller = ref.read(threadProvider(widget.conversationId).notifier);
    try {
      await controller.toggleTeamReaction(
        message.id,
        emoji,
        myUserId: myUserId,
        myName: myName,
      );
    } on Object {
      if (!mounted) return;
      showToastAboveBar(
        null,
        'Không thả được cảm xúc. Vui lòng thử lại.',
        barKey: _bottomBarKey,
        messenger: messenger,
      );
    }
  }

  /// Tiêu đề việc từ một tin: dòng đầu, tối đa 80 ký tự. Tin không có chữ
  /// (chỉ ảnh/tệp) thì để trống cho người dùng tự đặt.
  void _createTaskFrom(Message message) {
    final firstLine = message.text.trim().split('\n').first.trim();
    context.pushNamed(
      TaskRoutes.create,
      extra: CreateTaskArgs(
        initialTitle: firstLine.isEmpty
            ? null
            : firstLine.characters.take(80).toString(),
      ),
    );
  }

  void _createOpportunityFrom(Message message) {
    final customerId = ref
        .read(conversationProvider(widget.conversationId))
        .valueOrNull
        ?.customerId;
    context.pushNamed(
      OpportunityRoutes.create,
      queryParameters: {
        if (customerId != null && customerId.isNotEmpty) 'customer': customerId,
      },
    );
  }

  /// Mẫu trả lời của tenant; chưa có (hoặc lỗi mạng) thì dùng bộ câu mở đầu
  /// mặc định — đừng để khay trống chỉ vì máy chủ chưa cấu hình.
  Future<List<String>> _loadTemplates() async {
    try {
      final replies = await ref.read(quickRepliesProvider.future);
      if (replies == null || replies.isEmpty) return _defaultTemplates;
      return [for (final q in replies) q.body];
    } catch (_) {
      return _defaultTemplates;
    }
  }

  /// "Gửi lại": tin đã có id server đi qua `/resend` (bộ điều khiển quyết).
  /// Quá hạn thì chỉ gửi thành tin MỚI khi người dùng đồng ý — khách có thể
  /// nhận lại phần đã tới.
  void _retry(Message message) {
    final controller = ref.read(threadProvider(widget.conversationId).notifier);
    unawaited(
      controller.retry(
        message,
        confirmNewSend: (serverMessage) async {
          if (!mounted) return false;
          return showOmniConfirm(
            context: context,
            title: 'Gửi thành tin mới?',
            message:
                '$serverMessage Gửi tin mới thì khách có thể nhận lại '
                'những phần đã tới.',
            confirmLabel: 'Gửi tin mới',
          );
        },
      ),
    );
  }

  /// Trình chọn ảnh/tệp nằm ở `attachment_picking.dart` (thử được bằng trình
  /// chọn giả). Không mở được (từ chối quyền, máy ảnh bận) thì báo, không im.
  Future<List<PendingAttachment>> _pickImages(
    int remaining,
    OutboundCapabilities? capabilities,
  ) async {
    try {
      return await pickInboxImages(ImagePicker(), remaining, capabilities);
    } on PickerUnavailable catch (e) {
      _toast(e.message);
      return const [];
    }
  }

  Future<PendingAttachment?> _takePhoto(
    OutboundCapabilities? capabilities,
  ) async {
    try {
      return await takeInboxPhoto(ImagePicker(), capabilities);
    } on PickerUnavailable catch (e) {
      _toast(e.message);
      return null;
    }
  }

  Future<List<PendingAttachment>> _pickFiles(int remaining) async {
    try {
      return await pickInboxFiles();
    } on PickerUnavailable catch (e) {
      _toast(e.message);
      return const [];
    }
  }
}
