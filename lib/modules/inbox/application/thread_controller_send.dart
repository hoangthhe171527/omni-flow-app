part of 'thread_controller.dart';

extension _ThreadSending on ThreadController {
  Future<void> _resend(
    Message failed,
    Future<bool> Function(String serverMessage)? confirmNewSend,
  ) async {
    _replaceStored(failed.id, failed.copyWith(status: DeliveryStatus.queued));
    try {
      final reopened = await ref.read(inboxApiProvider).resend(arg, failed.id);
      if (_disposed) return;
      _replaceStored(failed.id, reopened);
    } on MessageNotFailedException catch (conflict) {
      if (_disposed) return;
      // 409 `message_not_failed`: một lượt khác vừa mở lại (hay đã gửi được)
      // tin này. KHÔNG BAO GIỜ gửi tin mới ở đây: đó là gửi trùng.
      final current = conflict.current;
      if (current != null) {
        // Server gửi kèm tin hiện tại: thay bong bóng, khỏi tải lại.
        _replaceStored(failed.id, current);
        return;
      }
      // Không có tin kèm: trả bong bóng về như trước (không kẹt "đang gửi"
      // nếu tải lại lỗi) rồi lấy trạng thái thật từ server.
      _replaceStored(failed.id, failed);
      try {
        await refresh();
      } on Object {
        // Lượt poll sau sẽ đồng bộ; vẫn không gửi gì thêm.
      }
    } on ValidationException catch (error) {
      if (_disposed) return;
      // 422 `channel_send_unsupported` cũng rơi vào đây: tin mang mã đó nên
      // bong bóng không còn "Gửi lại".
      _replaceStored(failed.id, ThreadController._failedAgain(failed, error));
      if (error.reason == kChannelSendUnsupported) {
        _refreshCapabilities();
      }
      if (error.reason != kResendTooOld || confirmNewSend == null) return;
      final ok = await confirmNewSend(error.message);
      if (!ok || _disposed) return;
      // Tin cũ (đã hỏng, quá hạn) rời lịch sử; tin mới thay chỗ nó.
      return _sendAgain(failed);
    } on NotFoundException catch (error) {
      if (_disposed) return;
      // Không có route `/resend` (API chưa cập nhật): gửi theo đường cũ.
      if (error.routeMissing) return _sendAgain(failed);
      // 404 thật: tin không còn trên server. Câu server là tiếng Anh.
      _replaceStored(
        failed.id,
        failed.copyWith(
          status: DeliveryStatus.failed,
          error: kResendMessageGone,
        ),
      );
    } on AppException catch (error) {
      if (_disposed) return;
      _replaceStored(failed.id, ThreadController._failedAgain(failed, error));
    } on Object {
      // Lỗi ngoài API (phản hồi hỏng…): đừng để bong bóng kẹt "đang gửi".
      if (_disposed) return;
      _replaceStored(failed.id, failed);
    }
  }

  /// Server nói kênh không gửi được (422 `channel_send_unsupported`): khả
  /// năng gửi đã đổi so với lúc mở hội thoại. Nạp lại hội thoại để trang thay
  /// composer bằng dòng "Kênh này chưa gửi tin được".
  void _refreshCapabilities() {
    if (!_disposed) ref.invalidate(conversationProvider(arg));
  }

  /// Thay tại chỗ một tin trong lịch sử (không đụng hộp gửi đi).
  void _replaceStored(String id, Message next) {
    if (_disposed) return;
    final current = _state.valueOrNull;
    if (current == null) return;
    _state = AsyncData(
      current.copyWith(
        messages: [
          for (final item in current.messages) item.id == id ? next : item,
        ],
      ),
    );
  }

  Future<void> _sendAgain(Message failed) {
    final draft = failed.requeued();
    return _dispatch(
      draft: draft,
      replacing: failed.id,
      call: () => ref
          .read(inboxApiProvider)
          .send(
            arg,
            text: draft.text,
            attachments: draft.attachments,
            replyToMessageId: draft.replyToMessageId,
            clientMessageId: draft.clientId,
          ),
    );
  }

  /// Puts [draft] in the outbox, then swaps in whatever the server answers.
  ///
  /// [replacing] is the id of an outbox entry this attempt supersedes (a failed
  /// one being retried); leave it null to add a new entry.
  ///
  /// [surfaceUnsupported] (tin MỚI): 422 `channel_send_unsupported` nghĩa là
  /// server không tạo tin — rút bong bóng và ném lại, để composer giữ nháp và
  /// hiện câu của server. Bong bóng "Gửi lại" không bao giờ thành công thì
  /// không có ích gì.
  Future<void> _dispatch({
    required Message draft,
    required Future<Message> Function() call,
    String? replacing,
    bool surfaceUnsupported = false,
  }) async {
    _enqueue(draft, replacing: replacing);

    try {
      _settle(draft.id, await call());
    } on ValidationException catch (error) {
      if (error.reason == kChannelSendUnsupported) _refreshCapabilities();
      if (surfaceUnsupported && error.reason == kChannelSendUnsupported) {
        discard(draft.id);
        rethrow;
      }
      _fail(
        draft.id,
        error.message,
        errorCode: error.reason == kChannelSendUnsupported
            ? kChannelSendUnsupported
            : null,
      );
    } on AppException catch (error) {
      _fail(draft.id, error.message);
    } on Object catch (error, stackTrace) {
      // Anything that is not an AppException is a bug, not a network condition
      // — but it must still land the bubble on `failed`. Letting it escape left
      // the bubble on "đang gửi" with no error and no retry, which reads to the
      // rep as "sent". The exception is still surfaced for a crash reporter to
      // pick up rather than swallowed.
      _fail(draft.id, 'Không gửi được. Vui lòng thử lại.');
      CrashReporting.recordHandled(
        error,
        stackTrace,
        reason: 'inbox: sending a message',
      );
    }
  }

  /// Đưa [draft] vào hộp gửi đi (phần đầu của [_dispatch]), thay bản có id
  /// [replacing] nếu có.
  void _enqueue(Message draft, {String? replacing}) {
    final current = _state.valueOrNull ?? ThreadState();
    final superseded = replacing ?? draft.id;
    final nextPending = [
      for (final message in current.pending)
        if (message.id != superseded) message,
      draft,
    ];
    _persistPending(nextPending);
    _state = AsyncData(
      current.copyWith(
        pending: [
          for (final message in current.pending)
            if (message.id != superseded) message,
          draft,
        ],
        // A retry of a message the server had already stored and rejected drops
        // the settled failure from history; the new attempt stands in for it.
        messages: [
          for (final message in current.messages)
            if (message.id != superseded) message,
        ],
      ),
    );
  }

  /// The send succeeded: move the bubble out of the outbox and into history.
  void _settle(String draftId, Message resolved) {
    if (_disposed) {
      _removePersistedDraft(draftId);
      return;
    }
    final current = _state.valueOrNull;
    if (current == null) return;

    final draft = current.pending.cast<Message?>().firstWhere(
      (message) => message?.id == draftId,
      orElse: () => null,
    );

    // The API does not echo quoted-reply metadata for every channel, so carry
    // over what the draft knew rather than losing the quote on resolution.
    final carried = draft != null && resolved.replyToMessageId == null
        ? resolved.copyWith(
            replyToMessageId: draft.replyToMessageId,
            replyToText: draft.replyToText,
            replyToAuthorName: draft.replyToAuthorName,
          )
        : resolved;
    // Phản hồi POST của CHÍNH máy này: tin của tôi, kể cả khi server chưa
    // ghi `agent_id`.
    final saved = _mine(carried);

    // Realtime có thể đã chèn bản server (cùng id) TRƯỚC phản hồi POST, với
    // trạng thái đi xa hơn ("Đã xem"): không kéo lùi.
    final byId = <String, Message>{
      for (final message in current.messages) message.id: message,
    };
    final held = byId[saved.id];
    byId[saved.id] = held == null ? saved : Message.mergeServer(held, saved);
    final nextPending = [
      for (final message in current.pending)
        if (message.id != draftId) message,
    ];
    _persistPending(nextPending);

    _state = AsyncData(
      current.copyWith(
        messages: byId.values.toList()..sort(ThreadController.compareMessages),
        pending: nextPending,
      ),
    );
  }

  /// The send failed: keep the bubble in the outbox, carrying the reason.
  void _fail(String draftId, String reason, {String? errorCode}) {
    if (_disposed) {
      _failPersistedDraft(draftId, reason, errorCode: errorCode);
      return;
    }
    final current = _state.valueOrNull;
    if (current == null) return;

    final nextPending = [
      for (final message in current.pending)
        if (message.id == draftId)
          message.copyWith(
            status: DeliveryStatus.failed,
            error: reason,
            errorCode: errorCode,
          )
        else
          message,
    ];
    _persistPending(nextPending);

    _state = AsyncData(current.copyWith(pending: nextPending));
  }

  List<Message> _restore(String conversationId, List<Message> serverMessages) {
    final outbox = _outbox;
    if (outbox == null) return const [];
    try {
      final saved = outbox.read(conversationId);
      if (saved.isEmpty) return const [];
      final settled = {
        for (final m in serverMessages)
          if (m.clientId != null && m.clientId!.isNotEmpty) m.clientId,
      };
      final unconfirmed = [
        for (final m in saved)
          if (!settled.contains(m.clientId)) m,
      ];
      if (unconfirmed.length != saved.length) {
        unawaited(outbox.write(conversationId, unconfirmed));
      }
      return unconfirmed;
    } on Object {
      return const [];
    }
  }

  void _persistPending(List<Message> pending) {
    final outbox = _outbox;
    if (outbox == null) return;
    try {
      unawaited(outbox.write(arg, pending));
    } on Object {
      // Cố ý nuốt: lỗi lưu trữ phụ không được chặn thao tác gửi tin chính.
    }
  }

  void _removePersistedDraft(String draftId) {
    final outbox = _outbox;
    if (outbox == null) return;
    try {
      final saved = outbox.read(arg);
      if (saved.isEmpty) return;
      unawaited(
        outbox.write(arg, [
          for (final m in saved)
            if (m.id != draftId) m,
        ]),
      );
    } on Object {
      // Cố ý nuốt: lỗi lưu trữ phụ không được chặn thao tác chính.
    }
  }

  void _failPersistedDraft(String draftId, String reason, {String? errorCode}) {
    final outbox = _outbox;
    if (outbox == null) return;
    try {
      final saved = outbox.read(arg);
      if (saved.isEmpty) return;
      unawaited(
        outbox.write(arg, [
          for (final m in saved)
            if (m.id == draftId)
              m.copyWith(
                status: DeliveryStatus.failed,
                error: reason,
                errorCode: errorCode,
              )
            else
              m,
        ]),
      );
    } on Object {
      // Cố ý nuốt: lỗi lưu trữ phụ không được chặn thao tác chính.
    }
  }
}
