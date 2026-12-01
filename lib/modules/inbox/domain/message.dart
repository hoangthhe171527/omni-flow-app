import '../../../core/utils/client_id.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/media_url.dart';

/// `error_code` (tin `failed`) và `code` (422 khi gửi) của kênh không có
/// đường gửi đi — gửi lại không bao giờ thành công
/// (`OutboundCapabilities::ERROR_SEND_UNSUPPORTED`).
const kChannelSendUnsupported = 'channel_send_unsupported';

/// Câu dự phòng khi tin lỗi `channel_send_unsupported` không mang `error`.
const kChannelUnsupportedText =
    'Kênh này chưa hỗ trợ gửi tin đi từ Hộp thư — tin chưa đến khách.';

/// 422 của `POST …/resend` khi tin đã quá hạn chờ gửi
/// (`ResendOutboundMessage::TOO_OLD`).
const kResendTooOld = 'message_too_old_to_resend';

/// 409 của `POST …/resend`: tin không còn ở trạng thái `failed`
/// (`ResendOutboundMessage::NOT_FAILED`).
const kResendNotFailed = 'message_not_failed';

/// `/resend` 404 thật (tin không còn trên server): server chỉ nói
/// "Message not found." bằng tiếng Anh.
const kResendMessageGone =
    'Không tìm thấy tin này trên máy chủ nên không gửi lại được.';

/// 409 `message_not_failed` của `/resend`: một lượt khác đã mở lại (hay đã
/// gửi được) tin này. [current] là tin HIỆN TẠI server gửi kèm (`data`) để
/// thay bong bóng; null khi server không còn tin đó.
class MessageNotFailedException implements Exception {
  const MessageNotFailedException(this.message, {this.current});

  final String message;
  final Message? current;

  @override
  String toString() => 'MessageNotFailedException: $message';
}

enum MessageAuthor { customer, agent, note }

/// Outbound delivery state. Reps chase these — a silently failed send is worse
/// than no send, so `failed` always carries a reason.
enum DeliveryStatus { queued, sent, delivered, read, received, failed, none }

class MessageAttachment {
  const MessageAttachment({
    required this.url,
    required this.type,
    this.name,
    this.stickerId,
  });

  factory MessageAttachment.fromJson(Map<String, dynamic> json) =>
      MessageAttachment(
        url: resolveMediaUrl(json.strOr('url', '')),
        type: json.strOr('type', 'file'),
        name: json.str('name'),
        stickerId: json.str('sticker_id'),
      );

  /// Kết quả `POST /inbox/media`: giữ `url` NGUYÊN VĂN server trả về.
  ///
  /// URL này đi tiếp vào POST /messages và nền tảng (Zalo/FB) tải ảnh từ chính
  /// nó. Dựng lại qua [resolveMediaUrl] là gửi cho khách một URL khác URL server
  /// đã cấp (APP-I1). Chỗ vẽ ảnh tự resolve khi cần đổi host.
  factory MessageAttachment.fromUpload(Map<String, dynamic> json) =>
      MessageAttachment(
        url: json.strOr('url', ''),
        type: json.strOr('type', 'file'),
        name: json.str('name'),
      );

  final String url;
  final String type;
  final String? name;

  /// Mã nhãn dán của nền tảng (LIKE của Messenger, sticker Zalo) — chỉ có khi
  /// [type] là `sticker`.
  final String? stickerId;

  /// Nhãn dán vẽ trần, không bong bóng — không phải ảnh, không phải tệp.
  bool get isSticker => type.toLowerCase() == 'sticker';
  bool get isImage => !isSticker && type.toLowerCase().startsWith('image');
  bool get isVideo => type.toLowerCase().startsWith('video');
  bool get isAudio => type.startsWith('audio');

  Map<String, dynamic> toJson() => {
    'url': url,
    'type': type,
    if (name != null) 'name': name,
    if (stickerId != null) 'sticker_id': stickerId,
  };
}

class Message {
  const Message({
    required this.id,
    required this.author,
    required this.text,
    required this.sentAt,
    this.clientId,
    this.status = DeliveryStatus.none,
    this.error,
    this.recalled = false,
    this.pinned = false,
    this.reaction,
    this.agentName,
    this.senderName,
    this.senderAvatar,
    this.replyToMessageId,
    this.replyToText,
    this.replyToAuthorName,
    this.attachments = const [],
    this.teamReactions = const [],
    this.errorCode,
    this.seq,
    this.readAt,
    this.agentId,
  });

  factory Message.fromJson(Map<String, dynamic> json) {
    final direction = json.str('direction');
    final from = json.str('from');
    return Message(
      id: json.strOr('id', ''),
      clientId: json.str('client_message_id'),
      author: _author(from, direction),
      text: json.strOr('text', ''),
      sentAt:
          DateUtilsX.parse(json['sent_at']) ??
          DateUtilsX.parse(json['created_at']),
      status: parseStatus(json.str('status')),
      error: json.str('error'),
      errorCode: json.str('error_code'),
      recalled: json.flag('recalled'),
      pinned: json.flag('pinned'),
      reaction: json.str('reaction'),
      agentName: json.str('agent_name'),
      senderName: json.str('sender_name'),
      senderAvatar: json.str('sender_avatar'),
      replyToMessageId:
          json.str('reply_to_message_id') ?? json.str('reply_to_id'),
      replyToText: json.str('reply_to_text') ?? json.str('quoted_text'),
      replyToAuthorName:
          json.str('reply_to_author_name') ?? json.str('quoted_author'),
      attachments: json
          .mapList('attachments')
          .map(MessageAttachment.fromJson)
          .toList(),
      teamReactions: json
          .mapList('team_reactions')
          .map(TeamReaction.fromJson)
          .toList(),
      seq: _seqOf(json['seq']),
      readAt: DateUtilsX.parse(json['read_at']),
      agentId: json.str('agent_id'),
    );
  }

  static int? _seqOf(Object? raw) => switch (raw) {
    final int v => v,
    final num v => v.toInt(),
    final String v => int.tryParse(v),
    _ => null,
  };

  final String id;

  /// Idempotency key this message was sent under, echoed back by the API.
  ///
  /// Set on every message the app itself sent — including while it is still an
  /// optimistic bubble, where it equals [id]. Null on inbound messages and on
  /// anything sent before this field existed.
  final String? clientId;

  final MessageAuthor author;
  final String text;
  final DateTime? sentAt;
  final DeliveryStatus status;
  final String? error;
  final bool recalled;
  final bool pinned;
  final String? reaction;
  final String? agentName;

  /// Group threads only: which member sent this message.
  final String? senderName;
  final String? senderAvatar;

  /// The message this message is replying to, when the channel/API supports
  /// native quoted replies.
  final String? replyToMessageId;
  final String? replyToText;
  final String? replyToAuthorName;

  final List<MessageAttachment> attachments;

  /// Cảm xúc NỘI BỘ của đội (không gửi ra nền tảng). Tách khỏi [reaction] —
  /// cảm xúc của KHÁCH.
  final List<TeamReaction> teamReactions;

  /// Mã máy của lỗi gửi (`channel_send_unsupported`…); null khi không lỗi.
  final String? errorCode;

  /// Số thứ tự của tin trong hội thoại (API #185). CÓ THỂ HỞ SỐ — một số
  /// nhảy không có nghĩa là thiếu tin. Null ở tin cũ chưa backfill và ở bản
  /// lạc quan.
  final int? seq;

  /// Khách đã xem lúc nào (kênh báo đã xem: Zalo OA, Messenger) — "Đã xem
  /// 10:42". Null khi kênh không báo.
  final DateTime? readAt;

  /// Nhân viên đã gửi tin (`agent_id`). Null ở tin khách, tin gửi từ app của
  /// kênh hay tự động — những tin đó KHÔNG phải của tôi.
  final String? agentId;

  /// Tin của tôi: bản lạc quan của máy này, hoặc tin đi mang `agent_id` là
  /// tôi. Tin không `agent_id` không bao giờ là của tôi.
  bool isMineFor(String? userId) {
    if (isPending) return true;
    if (!isOutbound) return false;
    final agent = agentId;
    return agent != null &&
        agent.isNotEmpty &&
        userId != null &&
        userId.isNotEmpty &&
        agent == userId;
  }

  /// Thứ bậc giao nhận: một bản về muộn không kéo trạng thái lùi.
  static int? deliveryRank(DeliveryStatus status) => switch (status) {
    DeliveryStatus.queued => 0,
    DeliveryStatus.sent => 1,
    DeliveryStatus.delivered || DeliveryStatus.received => 2,
    DeliveryStatus.read => 3,
    _ => null,
  };

  /// Bản server MỚI [next] thay bản đang có [current] (cùng id): lấy mọi
  /// trường của bản mới, trừ trạng thái không lùi (queued < sent < delivered
  /// < read; `failed` đi theo bản mới) và `read_at` đã biết không bị xoá bởi
  /// một bản thiếu nó. Giống `mergeServerMessage` của web.
  static Message mergeServer(Message current, Message next) {
    if (identical(current, next)) return current;
    final a = deliveryRank(current.status);
    final b = deliveryRank(next.status);
    final keepStatus = a != null && b != null && a > b;
    final readAt = next.readAt ?? current.readAt;
    if (!keepStatus && identical(readAt, next.readAt)) return next;
    return next.copyWith(
      status: keepStatus ? current.status : null,
      readAt: readAt,
    );
  }

  /// Tin lỗi vì kênh không có đường gửi đi: gửi lại không bao giờ thành công.
  bool get isChannelUnsupported => errorCode == kChannelSendUnsupported;

  bool get isOutbound => author == MessageAuthor.agent;
  bool get isNote => author == MessageAuthor.note;
  bool get hasAttachments => attachments.isNotEmpty;

  /// Still an optimistic bubble: the server has never answered for it, so [id]
  /// is the locally generated key rather than a server id.
  bool get isPending => clientId != null && clientId == id;

  /// The same message, queued for another attempt.
  ///
  /// Whether the original key is reused is the whole point of this method:
  ///
  ///  * A bubble that never got a server id ([isPending]) has an *unknown*
  ///    outcome — the request may well have been accepted and only its response
  ///    lost. Reusing the key lets the API recognise the retry and hand back the
  ///    message it already queued, instead of delivering a second copy.
  ///  * A bubble the server did answer for is a message the server definitely
  ///    stored and the platform then rejected. Reusing the key there would
  ///    resolve to that same failure forever, leaving a retry button that can
  ///    never succeed — so this starts a genuinely new attempt.
  Message requeued() {
    final key = isPending ? (clientId ?? id) : newClientId();
    return Message(
      id: key,
      clientId: key,
      author: author,
      text: text,
      sentAt: DateTime.now(),
      // Ghi chú không bao giờ hiện trong luồng tin nên không có nút gửi lại.
      status: DeliveryStatus.queued,
      replyToMessageId: replyToMessageId,
      replyToText: replyToText,
      replyToAuthorName: replyToAuthorName,
      attachments: attachments,
    );
  }

  static MessageAuthor _author(String? from, String? direction) {
    if (from == 'note') return MessageAuthor.note;
    if (from == 'agent') return MessageAuthor.agent;
    if (from == 'customer') return MessageAuthor.customer;
    return direction == 'out' ? MessageAuthor.agent : MessageAuthor.customer;
  }

  /// Wire name → [DeliveryStatus]; unknown or null is [DeliveryStatus.none].
  /// Public because realtime receipts (`message.status`) carry the same names.
  static DeliveryStatus parseStatus(String? value) => switch (value) {
    'queued' => DeliveryStatus.queued,
    'sent' => DeliveryStatus.sent,
    'delivered' => DeliveryStatus.delivered,
    'read' => DeliveryStatus.read,
    'received' => DeliveryStatus.received,
    'failed' => DeliveryStatus.failed,
    _ => DeliveryStatus.none,
  };

  /// Optimistic local echo, shown the instant the rep hits send.
  ///
  /// The bubble's [id] *is* its [clientId] until the server answers, so the two
  /// identifiers never have to be kept in sync. Pass [clientId] to reuse the key
  /// of an earlier attempt — that is what makes "Gửi lại" a retry of the same
  /// send rather than a second one the customer would also receive.
  static Message optimistic({
    required String text,
    String? clientId,
    List<MessageAttachment> attachments = const [],
    Message? replyTo,
  }) {
    final key = clientId ?? newClientId();
    return Message(
      id: key,
      clientId: key,
      author: MessageAuthor.agent,
      text: text,
      sentAt: DateTime.now(),
      status: DeliveryStatus.queued,
      replyToMessageId: replyTo?.id,
      replyToText: replyTo?.text,
      replyToAuthorName: replyTo?.senderName,
      attachments: attachments,
    );
  }

  Message copyWith({
    DeliveryStatus? status,
    String? error,
    String? id,
    String? clientId,
    String? replyToMessageId,
    String? replyToText,
    String? replyToAuthorName,
    bool? pinned,
    List<MessageAttachment>? attachments,
    List<TeamReaction>? teamReactions,
    String? errorCode,
    int? seq,
    DateTime? readAt,
    String? agentId,
  }) {
    return Message(
      id: id ?? this.id,
      clientId: clientId ?? this.clientId,
      author: author,
      text: text,
      sentAt: sentAt,
      status: status ?? this.status,
      error: error ?? this.error,
      recalled: recalled,
      pinned: pinned ?? this.pinned,
      reaction: reaction,
      agentName: agentName,
      senderName: senderName,
      senderAvatar: senderAvatar,
      replyToMessageId: replyToMessageId ?? this.replyToMessageId,
      replyToText: replyToText ?? this.replyToText,
      replyToAuthorName: replyToAuthorName ?? this.replyToAuthorName,
      attachments: attachments ?? this.attachments,
      teamReactions: teamReactions ?? this.teamReactions,
      // Mã lỗi chỉ có nghĩa với tin `failed`: biên nhận đổi sang trạng thái
      // khác (gửi lại thành công) thì bỏ mã cũ, không thì tin đã gửi được vẫn
      // bị coi là "kênh không gửi được".
      errorCode:
          errorCode ??
          (status != null && status != DeliveryStatus.failed
              ? null
              : this.errorCode),
      seq: seq ?? this.seq,
      readAt: readAt ?? this.readAt,
      agentId: agentId ?? this.agentId,
    );
  }

  Map<String, dynamic> toOutboxJson() => {
    'id': id,
    'client_id': clientId ?? id,
    'text': text,
    if (sentAt != null) 'sent_at': sentAt!.toIso8601String(),
    if (error != null) 'error': error,
    if (errorCode != null) 'error_code': errorCode,
    if (replyToMessageId != null) 'reply_to_message_id': replyToMessageId,
    if (replyToText != null) 'reply_to_text': replyToText,
    if (replyToAuthorName != null) 'reply_to_author_name': replyToAuthorName,
    if (attachments.isNotEmpty)
      'attachments': [for (final a in attachments) a.toJson()],
  };

  static Message? fromOutboxJson(Object? raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final id = json.strOr('id', '');
    final clientId = json.strOr('client_id', id);
    if (id.isEmpty || clientId.isEmpty) return null;
    return Message(
      id: id,
      clientId: clientId,
      author: MessageAuthor.agent,
      text: json.strOr('text', ''),
      sentAt: DateUtilsX.parse(json['sent_at']),
      status: DeliveryStatus.failed,
      error: json.str('error') ?? 'Lần trước chưa gửi xong — bấm Gửi lại.',
      errorCode: json.str('error_code'),
      replyToMessageId: json.str('reply_to_message_id'),
      replyToText: json.str('reply_to_text'),
      replyToAuthorName: json.str('reply_to_author_name'),
      attachments: json
          .mapList('attachments')
          .map(MessageAttachment.fromUpload)
          .toList(),
    );
  }
}

/// Một cảm xúc nội bộ (`team_reactions[]`): mỗi người tối đa một emoji.
class TeamReaction {
  const TeamReaction({
    required this.userId,
    required this.emoji,
    this.userName,
    this.at,
  });

  factory TeamReaction.fromJson(Map<String, dynamic> json) => TeamReaction(
    userId: json.strOr('user_id', ''),
    userName: json.str('user_name'),
    emoji: json.strOr('emoji', ''),
    at: DateUtilsX.parse(json['at']),
  );

  final String userId;
  final String? userName;
  final String emoji;
  final DateTime? at;
}
