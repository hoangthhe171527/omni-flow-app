import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/error/crash_reporting.dart';
import '../../../core/utils/formatters.dart';
import '../../../security/session/session_controller.dart';
import '../data/inbox_api.dart';
import '../domain/message.dart';
import 'inbox_providers.dart';
import 'thread_state.dart';

export 'thread_state.dart';

part 'thread_controller_send.dart';
part 'thread_controller_sync.dart';
part 'thread_controller_reactions.dart';

/// One chat thread: history paging plus sending.
///
/// Sends are optimistic — the bubble appears immediately as `queued`, then
/// resolves to the server's message or flips to `failed` with the reason the
/// platform gave. A rep must never be left wondering whether a message went out.
class ThreadController
    extends AutoDisposeFamilyAsyncNotifier<ThreadState, String> {
  /// True once this build has been torn down. A send can outlive the screen it
  /// was started from (the rep backs out while the request is in flight), and
  /// writing `state` after disposal throws.
  bool _disposed = false;
  ThreadOutbox? _outbox;

  @override
  Future<ThreadState> build(String conversationId) async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    try {
      _outbox = ref.read(threadOutboxProvider);
    } on Object {
      _outbox = null;
    }

    final page = await ref.watch(inboxApiProvider).messages(conversationId);
    return ThreadState(
      // The API returns newest-first; the thread reads oldest-first.
      messages: page.messages.reversed.toList(),
      pending: _restore(conversationId, page.messages),
      hasMore: page.cursor.hasMore,
      nextBefore: page.cursor.nextBefore,
    );
  }

  /// Pulls the newest page and merges it into history, leaving the outbox and
  /// the already-loaded older pages alone.
  ///
  /// This is what the catch-up poll calls. It used to call
  /// `ref.invalidate(threadProvider(...))`, which rebuilt from scratch every few
  /// seconds and threw away everything the server does not know about: the
  /// outbox (so a failed send disappeared before the rep could retry it), every
  /// older page the rep had scrolled back through, and — when a send was in
  /// flight — the notifier that send was about to write its result to.
  Future<void> refresh() async {
    // Đang xem cửa sổ quanh một kết quả tìm: trang mới nhất không nối được
    // vào cửa sổ đó — tin mới tới qua `loadNewer` / [backToLatest].
    if (state.valueOrNull?.hasNewer ?? false) return;
    final page = await ref.read(inboxApiProvider).messages(arg);
    if (_disposed) return;
    if (state.valueOrNull?.hasNewer ?? false) return;

    // Read state AFTER the request, not before: a send can settle while this is
    // in flight, and writing back a pre-request snapshot would put the bubble
    // back in the outbox after it had already moved into history.
    final current = state.valueOrNull;
    final fresh = page.messages.reversed.toList();
    final history = current?.messages ?? const <Message>[];

    // If nothing in the fresh page is already on screen, more messages arrived
    // than one page holds — typically after a long offline stretch. Merging
    // would leave an invisible hole between the old history and the new page, so
    // start the window over from what the server just returned.
    //
    // An EMPTY page is not that case, and must not be read as one: it means
    // nothing new arrived, so the answer is the history already held. Treating
    // it as a gap would blank a thread the rep is looking at.
    final known = history.map((message) => message.id).toSet();
    final overlaps =
        history.isEmpty ||
        fresh.isEmpty ||
        fresh.any((message) => known.contains(message.id));

    if (!overlaps) {
      state = AsyncData(
        ThreadState(
          messages: fresh,
          pending: current?.pending ?? const [],
          hasMore: page.cursor.hasMore,
          nextBefore: page.cursor.nextBefore,
        ),
      );
      return;
    }

    // Fresh copies win, so a status that advanced server-side (sent → delivered
    // → read) lands on the message already on screen — but never step BACK
    // (a realtime "Đã xem" that beat this page stays).
    final byId = <String, Message>{
      for (final message in history) message.id: message,
    };
    for (final message in fresh) {
      final held = byId[message.id];
      byId[message.id] = held == null
          ? message
          : Message.mergeServer(held, message);
    }

    state = AsyncData(
      ThreadState(
        messages: byId.values.toList()..sort(compareMessages),
        pending: current?.pending ?? const [],
        // Keep the paging cursor: the loaded window reaches further back than
        // this page does, and resetting it would re-fetch history already held.
        hasMore: current?.hasMore ?? page.cursor.hasMore,
        nextBefore: current?.nextBefore ?? page.cursor.nextBefore,
      ),
    );
  }

  /// Lấy lại bản mới của MỌI tin đang giữ, khi link media đã ký hết hạn
  /// (MS-I24: server ký URL ảnh 12 giờ lúc trả tin).
  ///
  /// [refresh] chỉ gộp trang mới nhất — ảnh hết hạn lại nằm ở các trang cũ đã
  /// tải từ lâu. Còn `ref.invalidate` dựng lại từ đầu: mất outbox (tin gửi hỏng
  /// đang chờ gửi lại) và các trang cũ đang xem. Nên ở đây đi từ trang mới
  /// nhất lùi dần tới trang chứa tin cũ nhất đang giữ, bản mới thắng; outbox
  /// và con trỏ phân trang giữ nguyên.
  Future<void> reloadMedia() async {
    final current = state.valueOrNull;
    if (current == null || current.messages.isEmpty) return;
    final oldest = current.messages.first;
    final api = ref.read(inboxApiProvider);

    final fresh = <Message>[];
    String? before;
    // Trần số trang: cửa sổ giữ trên máy không bao giờ lớn tới mức này.
    for (var pages = 0; pages < 20; pages++) {
      final page = await api.messages(arg, before: before);
      if (_disposed) return;
      fresh.addAll(page.messages);
      // Tới tin cũ nhất đang giữ — theo id, hoặc theo giờ khi tin đó đã bị
      // xoá phía server (không thì đi hết trần trang mới dừng).
      final reachedOldest = page.messages.any(
        (m) => m.id == oldest.id || compareMessages(m, oldest) <= 0,
      );
      if (reachedOldest ||
          !page.cursor.hasMore ||
          page.cursor.nextBefore == null) {
        break;
      }
      before = page.cursor.nextBefore;
    }

    // Đọc state SAU khi tải, như refresh(): một lượt gửi có thể đã xong.
    final latest = state.valueOrNull ?? current;
    // Không nới cửa sổ về phía cũ: tin cũ hơn tin cũ nhất đang giữ để
    // loadOlder() lấy theo con trỏ như thường, khỏi lặp hay hở.
    final byId = <String, Message>{
      for (final message in latest.messages) message.id: message,
      for (final message in fresh)
        if (compareMessages(message, oldest) >= 0) message.id: message,
    };
    state = AsyncData(
      latest.copyWith(messages: byId.values.toList()..sort(compareMessages)),
    );
  }

  Future<void> loadOlder() async {
    final current = state.valueOrNull;
    if (current == null ||
        !current.hasMore ||
        current.loadingOlder ||
        current.nextBefore == null) {
      return;
    }

    state = AsyncData(current.copyWith(loadingOlder: true));
    try {
      final page = await ref
          .read(inboxApiProvider)
          .messages(arg, before: current.nextBefore);
      if (_disposed) return;
      // Re-read for the same reason refresh() does: a send may have settled
      // while this page was loading.
      final latest = state.valueOrNull;
      if (latest == null) return;
      final byId = <String, Message>{
        for (final message in [...page.messages.reversed, ...latest.messages])
          message.id: message,
      };
      state = AsyncData(
        latest.copyWith(
          messages: byId.values.toList()..sort(compareMessages),
          hasMore: page.cursor.hasMore,
          nextBefore: page.cursor.nextBefore,
          loadingOlder: false,
        ),
      );
    } catch (_) {
      if (_disposed) return;
      final latest = state.valueOrNull;
      if (latest == null) return;
      state = AsyncData(latest.copyWith(loadingOlder: false));
    }
  }

  // ---------------------------------------------------------------------
  // Realtime (Đợt 2, API #185): sự kiện mang cả tin, seq, bù khoảng hụt.

  /// Sự kiện tin MỚI: chèn nếu chưa có. Các sự kiện còn lại chỉ cập nhật tin
  /// đã có — tin chưa tải (trang cũ chưa cuộn tới) thì bỏ qua, không chèn tin
  /// cũ vào trang mới nhất.
  static const insertEvents = {'message.created', 'message.sent'};
  static const updateEvents = {
    'message.status',
    'message.updated',
    'message.reaction',
    'message.team_reaction',
  };

  /// Trần số trang của một lượt bù: hụt quá nhiều thì lượt sau / poll lo.
  static const gapFillMaxPages = 20;

  /// CHÈN THẲNG tin từ sự kiện realtime — 0 request. `true` khi đã xử lý xong
  /// (người gọi KHÔNG tải lại); `false` khi sự kiện thiếu `message` (tin > 8
  /// KB, API cũ), luồng chưa tải, hay tin của hội thoại khác → đường cũ.
  ///
  /// - tin mang `client_message_id` của một mục hàng chờ: gỡ mục đó (realtime
  ///   có thể về TRƯỚC phản hồi POST) — một tin, một bong bóng;
  /// - tin đã có: thay bằng bản mới, trạng thái không lùi;
  /// - seq nhảy quá seq lớn nhất + 1: bù bằng `after_seq` (có thể chỉ là hở
  ///   số — không có gì để bù thì thôi).
  bool applyEvent(String event, Map<String, dynamic> data) {
    if (_disposed) return false;
    final insert = insertEvents.contains(event);
    if (!insert && !updateEvents.contains(event)) return false;
    final raw = data['message'];
    if (raw is! Map) return false;
    final json = Map<String, dynamic>.from(raw);
    final conv = json['conversation_id'];
    if (conv is String && conv.isNotEmpty && conv != arg) return false;
    final parsed = Message.fromJson(json);
    if (parsed.id.isEmpty) return false;
    final current = state.valueOrNull;
    if (current == null) return false;
    final parsedClient = parsed.clientId;
    // Bản server của một tin trong hàng chờ máy này: tin của tôi.
    final message =
        parsedClient != null &&
            parsedClient.isNotEmpty &&
            current.pending.any((m) => m.clientId == parsedClient)
        ? _mine(parsed)
        : parsed;

    final lastSeq = current.maxSeq;
    final known = current.messages.any((m) => m.id == message.id);
    final clientId = message.clientId;
    final settles =
        clientId != null &&
        clientId.isNotEmpty &&
        current.pending.any((m) => m.clientId == clientId);
    final nextPending = settles
        ? [
            for (final m in current.pending)
              if (m.clientId != clientId) m,
          ]
        : current.pending;
    if (settles) _persistPending(nextPending);

    var nextMessages = current.messages;
    if (known) {
      nextMessages = [
        for (final m in current.messages)
          m.id == message.id ? Message.mergeServer(m, message) : m,
      ];
    } else if (insert && !current.hasNewer) {
      nextMessages = [...current.messages, message]..sort(compareMessages);
    }
    if (!identical(nextMessages, current.messages) || settles) {
      state = AsyncData(
        current.copyWith(messages: nextMessages, pending: nextPending),
      );
    }

    final seq = message.seq;
    if (insert &&
        !known &&
        !current.hasNewer &&
        seq != null &&
        lastSeq != null &&
        seq > lastSeq + 1) {
      unawaited(fillGap(fromSeq: lastSeq).catchError((Object _) {}));
    }
    return true;
  }

  /// `conversation.read` mang `read_at`: khách đã xem tới mốc đó → tin đi đã
  /// gửi trước mốc thành "Đã xem" + giờ, 0 request. Không có `read_at` →
  /// `false` (đường cũ: tải trang mới nhất).
  bool applyRead(Map<String, dynamic> data) {
    if (_disposed) return false;
    final readAt = DateUtilsX.parse(data['read_at']);
    if (readAt == null) return false;
    final current = state.valueOrNull;
    if (current == null) return false;
    var changed = false;
    final next = <Message>[];
    for (final m in current.messages) {
      final sentAt = m.sentAt;
      final reads =
          m.isOutbound &&
          !m.recalled &&
          (m.status == DeliveryStatus.sent ||
              m.status == DeliveryStatus.delivered) &&
          sentAt != null &&
          !sentAt.isAfter(readAt);
      if (reads) {
        changed = true;
        next.add(
          m.copyWith(status: DeliveryStatus.read, readAt: m.readAt ?? readAt),
        );
      } else {
        next.add(m);
      }
    }
    if (changed) state = AsyncData(current.copyWith(messages: next));
    return true;
  }

  Future<void>? _gapRun;
  int? _gapFrom;

  /// BÙ KHOẢNG HỤT: tải mọi tin có seq > [fromSeq] (mặc định seq lớn nhất
  /// đang có) bằng `after_seq`, lặp theo `has_more` tối đa [gapFillMaxPages]
  /// trang. Gọi khi socket nối lại, app trở lại tiền cảnh, hay seq nhảy xa.
  ///
  /// Chưa tin nào mang seq → tải trang mới nhất như cũ ([refresh]). Các lượt
  /// chồng nhau gộp làm một, giữ mốc NHỎ nhất.
  Future<void> fillGap({int? fromSeq}) {
    if (fromSeq != null) {
      final held = _gapFrom;
      _gapFrom = held == null || fromSeq < held ? fromSeq : held;
    }
    final running = _gapRun;
    if (running != null) {
      // Lượt đang chạy có thể đã qua mốc mới: chạy thêm một lượt sau nó.
      final chained = running.then((_) => _fillGapOnce());
      _gapRun = chained;
      return chained.whenComplete(() {
        if (identical(_gapRun, chained)) _gapRun = null;
      });
    }
    final run = _fillGapOnce();
    _gapRun = run;
    return run.whenComplete(() {
      if (identical(_gapRun, run)) _gapRun = null;
    });
  }

  /// Nhảy tới tin [messageId] (kết quả tìm). Tin đã có trên màn → `true`
  /// ngay. Không thì tải trang QUANH nó (`around=`) và thay cửa sổ — trang
  /// cũ hơn tải bằng `before`, mới hơn bằng [loadNewer]. `false` khi server
  /// 404 (tin không thuộc hội thoại) hay API cũ không hiểu `around`.
  Future<bool> jumpTo(String messageId) async {
    final current = state.valueOrNull;
    if (current == null) return false;
    if (current.messages.any((m) => m.id == messageId)) return true;
    final AroundPage page;
    try {
      page = await ref.read(inboxApiProvider).messagesAround(arg, messageId);
    } on NotFoundException {
      return false;
    }
    if (_disposed) return false;
    // API cũ bỏ qua `around` và trả trang mới nhất: không có tin cần tới.
    if (!page.messages.any((m) => m.id == messageId)) return false;
    final latest = state.valueOrNull ?? current;
    state = AsyncData(
      ThreadState(
        messages: page.messages.reversed.toList(),
        pending: latest.pending,
        hasMore: page.hasMore,
        nextBefore: page.nextBefore,
        hasNewer: page.hasNewer && page.nextAfterSeq != null,
        nextAfterSeq: page.nextAfterSeq,
      ),
    );
    return true;
  }

  /// Cửa sổ quanh một tin: tải tiếp phía MỚI hơn (`after_seq`). Tới tin mới
  /// nhất thì cửa sổ nối liền, tin realtime lại chèn thẳng.
  Future<void> loadNewer() async {
    final current = state.valueOrNull;
    final cursor = current?.nextAfterSeq;
    if (current == null ||
        !current.hasNewer ||
        current.loadingNewer ||
        cursor == null) {
      return;
    }
    state = AsyncData(current.copyWith(loadingNewer: true));
    try {
      final page = await ref
          .read(inboxApiProvider)
          .messagesAfterSeq(arg, cursor);
      if (_disposed) return;
      _receive(page.messages);
      final latest = state.valueOrNull;
      if (latest == null) return;
      final next = page.nextAfterSeq;
      final more = page.hasMore && next != null && next > cursor;
      state = AsyncData(
        ThreadState(
          messages: latest.messages,
          pending: latest.pending,
          hasMore: latest.hasMore,
          nextBefore: latest.nextBefore,
          loadingOlder: latest.loadingOlder,
          hasNewer: more,
          nextAfterSeq: more ? next : null,
        ),
      );
    } catch (_) {
      if (_disposed) return;
      final latest = state.valueOrNull;
      if (latest != null) {
        state = AsyncData(latest.copyWith(loadingNewer: false));
      }
    }
  }

  /// Rời cửa sổ quanh kết quả tìm: dựng lại từ trang mới nhất (giữ hàng chờ).
  Future<void> backToLatest() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasNewer) return;
    final page = await ref.read(inboxApiProvider).messages(arg);
    if (_disposed) return;
    final latest = state.valueOrNull ?? current;
    state = AsyncData(
      ThreadState(
        messages: page.messages.reversed.toList(),
        pending: latest.pending,
        hasMore: page.cursor.hasMore,
        nextBefore: page.cursor.nextBefore,
      ),
    );
  }

  Future<void> send(
    String text, {
    List<MessageAttachment> attachments = const [],
    Message? replyTo,
  }) {
    final draft = Message.optimistic(
      text: text,
      attachments: attachments,
      replyTo: replyTo,
    );
    return _dispatch(
      draft: draft,
      surfaceUnsupported: true,
      call: () => ref
          .read(inboxApiProvider)
          .send(
            arg,
            text: text,
            attachments: attachments,
            replyToMessageId: replyTo?.id,
            clientMessageId: draft.clientId,
          ),
    );
  }

  /// Sends a failed bubble again.
  ///
  /// Tin server ĐÃ lưu rồi mới hỏng (id server, nằm trong lịch sử) đi qua
  /// `POST …/resend`: server mở lại chính tin đó và chỉ gửi phần chưa tới
  /// khách — gửi một tin mới sẽ gửi lại cả những tệp khách đã nhận. Quá hạn
  /// (`message_too_old_to_resend`) hay server không còn tin đó thì lùi về
  /// đường cũ.
  ///
  /// Đường cũ (bong bóng chưa từng có id server): the retried bubble replaces
  /// the failed one in place rather than being appended: two bubbles for one
  /// message is exactly the confusion a rep cannot afford, and the old one
  /// carried a failure reason that no longer applies. [Message.requeued]
  /// decides whether the original idempotency key is reused — see it for why
  /// that is not unconditional.
  ///
  /// [confirmNewSend] chỉ được hỏi khi `/resend` trả 422
  /// `message_too_old_to_resend`: gửi thành tin MỚI thì khách có thể nhận lại
  /// những phần đã tới, nên phải có người đồng ý. Null hoặc trả false → tin
  /// vẫn `failed` với câu của server.
  Future<void> retry(
    Message failed, {
    Future<bool> Function(String serverMessage)? confirmNewSend,
  }) {
    final stored =
        !failed.isPending &&
        (state.valueOrNull?.messages.any((m) => m.id == failed.id) ?? false);
    if (stored) return _resend(failed, confirmNewSend);
    return _sendAgain(failed);
  }

  static Message _failedAgain(Message failed, AppException error) =>
      failed.copyWith(
        status: DeliveryStatus.failed,
        error: error.message,
        errorCode: error is ValidationException ? error.reason : null,
      );

  /// Tin [messageId] trên màn thành `failed` với lý do từ realtime
  /// (`message.sent` của worker mang `error`/`error_code`). False khi tin
  /// chưa tải — lượt tải sau đã mang lý do.
  bool applyFailure(String messageId, String? error, String? errorCode) {
    if (_disposed) return false;
    final current = state.valueOrNull;
    if (current == null) return false;
    if (!current.messages.any((m) => m.id == messageId)) return false;
    state = AsyncData(
      current.copyWith(
        messages: [
          for (final item in current.messages)
            item.id == messageId
                ? item.copyWith(
                    status: DeliveryStatus.failed,
                    error: error,
                    errorCode: errorCode,
                  )
                : item,
        ],
      ),
    );
    return true;
  }

  /// Shows the outgoing bubble immediately while large attachments upload.
  /// The resolved server message replaces the temporary bubble once the upload
  /// URLs are ready, so the composer never feels frozen behind network I/O.
  ///
  /// Hai bước (INB-I22). Upload lỗi nghĩa là CHƯA gửi gì: rút bong bóng và ném
  /// lại, để composer giữ chữ lẫn khay ảnh và trang chat báo lý do. Trước đây
  /// bản nháp không có ảnh và lỗi upload bị [_dispatch] nuốt: composer xoá
  /// khay, còn "Gửi lại" gửi body rỗng và nhận 422 mãi. Lỗi ở bước GỬI (sau
  /// khi upload xong) vẫn thành bong bóng `failed` như cũ — lúc đó bong bóng
  /// mang URL ảnh thật của server, nên "Gửi lại" gửi đủ ảnh.
  Future<void> sendAfterUpload(
    String text, {
    required Future<List<MessageAttachment>> attachments,
    Message? replyTo,
  }) async {
    final draft = Message.optimistic(text: text, replyTo: replyTo);
    _enqueue(draft); // bong bóng "đang gửi" hiện ngay như trước
    final List<MessageAttachment> uploaded;
    try {
      uploaded = await attachments;
    } on Object {
      discard(draft.id);
      rethrow;
    }
    return _dispatch(
      draft: draft.copyWith(attachments: uploaded),
      replacing: draft.id,
      surfaceUnsupported: true,
      call: () => ref
          .read(inboxApiProvider)
          .send(
            arg,
            text: text,
            attachments: uploaded,
            replyToMessageId: replyTo?.id,
            clientMessageId: draft.clientId,
          ),
    );
  }

  final _reactionSeq = <String, int>{};
  final _reactionPending = <String, int>{};
  final _reactionBaseline = <String, TeamReaction?>{};
  final _reactionLatestFailed = <String>{};

  /// Applies a realtime delivery receipt (`message.status`) in place.
  ///
  /// A receipt changes one field of one message already on screen; refetching
  /// a whole page of history for that was the single most frequent pointless
  /// request an open thread made. Returns false when the receipt could NOT be
  /// applied — the message is not loaded, or [wireStatus] is not a delivery
  /// state (`recalled` changes content, not delivery) — so the caller falls
  /// back to a refetch instead of silently dropping it.
  bool applyStatus(String messageId, String wireStatus) {
    final status = Message.parseStatus(wireStatus);
    if (status == DeliveryStatus.none) return false;
    final current = state.valueOrNull;
    if (current == null) return false;
    final index = current.messages.indexWhere((item) => item.id == messageId);
    if (index < 0) return false;

    // Receipts can arrive out of order; "đã xem" must not step back to "đã
    // nhận". Handled (true) rather than refetched: the screen is already ahead.
    final before = _deliveryRank(current.messages[index].status);
    final after = _deliveryRank(status);
    if (before > 0 && after > 0 && after < before) return true;

    state = AsyncData(
      current.copyWith(
        messages: [
          for (final item in current.messages)
            item.id == messageId ? item.copyWith(status: status) : item,
        ],
      ),
    );
    return true;
  }

  static int _deliveryRank(DeliveryStatus status) => switch (status) {
    DeliveryStatus.sent => 1,
    DeliveryStatus.delivered => 2,
    DeliveryStatus.read => 3,
    _ => 0,
  };

  void mergeMessages(List<Message> found) {
    final current = state.valueOrNull;
    if (current == null || found.isEmpty) return;
    final byId = <String, Message>{
      for (final message in [...current.messages, ...found])
        message.id: message,
    };
    state = AsyncData(
      current.copyWith(messages: byId.values.toList()..sort(compareMessages)),
    );
  }

  static int compareMessages(Message a, Message b) {
    final left = a.sentAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final right = b.sentAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    return left.compareTo(right);
  }

  /// Drops a failed bubble the rep chose not to retry.
  void discard(String messageId) {
    final current = state.valueOrNull;
    if (current == null) return;
    final nextPending = [
      for (final message in current.pending)
        if (message.id != messageId) message,
    ];
    _persistPending(nextPending);
    state = AsyncData(
      current.copyWith(
        pending: nextPending,
        messages: [
          for (final message in current.messages)
            if (message.id != messageId) message,
        ],
      ),
    );
  }

  /// Cho extension ở file part đọc/ghi `state` (thành viên @protected).
  AsyncValue<ThreadState> get _state => state;
  set _state(AsyncValue<ThreadState> value) => state = value;
}

final threadProvider =
    AutoDisposeAsyncNotifierProvider.family<
      ThreadController,
      ThreadState,
      String
    >(ThreadController.new);
