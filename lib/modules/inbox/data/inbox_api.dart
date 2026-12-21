import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../domain/conversation.dart';
import '../domain/inbox_filter.dart';
import '../domain/message.dart';

/// Related records shown beside a thread — the reason a rep can answer "how much
/// did they quote you?" without leaving the chat.
class ConversationContext {
  const ConversationContext({
    this.opportunities = const [],
    this.timeline = const [],
    this.orders = const [],
    this.debtTotal = 0,
    this.warrantyClaims = const [],
  });

  final List<ContextOpportunity> opportunities;
  final List<TimelineEntry> timeline;
  final List<ContextOrder> orders;
  final int debtTotal;
  final List<ContextWarrantyClaim> warrantyClaims;
}

class ContextOrder {
  const ContextOrder({
    required this.id,
    required this.code,
    this.status = '',
    this.value = 0,
    this.paid = 0,
    this.createdAt,
  });

  factory ContextOrder.fromJson(Map<String, dynamic> json) => ContextOrder(
    id: json.strOr('id', ''),
    code: json.strOr('code', ''),
    status: json.strOr('status', ''),
    value: json.intOr('value'),
    paid: json.intOr('paid'),
    createdAt: DateUtilsX.parse(json['created_at']),
  );

  final String id;
  final String code;
  final String status;
  final int value;
  final int paid;
  final DateTime? createdAt;
}

class ContextWarrantyClaim {
  const ContextWarrantyClaim({
    required this.id,
    required this.code,
    this.kind = '',
    this.status = '',
    this.label = '',
    this.openedOn,
  });

  factory ContextWarrantyClaim.fromJson(Map<String, dynamic> json) =>
      ContextWarrantyClaim(
        id: json.strOr('id', ''),
        code: json.strOr('code', ''),
        kind: json.strOr('kind', ''),
        status: json.strOr('status', ''),
        label: json.strOr('label', ''),
        openedOn: json.str('opened_on'),
      );

  final String id;
  final String code;
  final String kind;
  final String status;
  final String label;
  final String? openedOn;
}

class ContextOpportunity {
  const ContextOpportunity({
    required this.id,
    required this.title,
    this.budget,
    this.stage,
    this.status,
  });

  factory ContextOpportunity.fromJson(Map<String, dynamic> json) =>
      ContextOpportunity(
        id: json.strOr('id', ''),
        title: json.strOr('title', 'Cơ hội'),
        budget: json.dbl('budget'),
        stage: json.str('stage'),
        status: json.str('status'),
      );

  final String id;
  final String title;
  final double? budget;
  final String? stage;
  final String? status;
}

class TimelineEntry {
  const TimelineEntry({
    required this.kind,
    required this.type,
    required this.text,
    this.at,
  });

  factory TimelineEntry.fromJson(Map<String, dynamic> json) => TimelineEntry(
    kind: json.strOr('kind', 'note'),
    type: json.strOr('type', ''),
    text: json.strOr('text', ''),
    at: DateUtilsX.parse(json['at']),
  );

  final String kind;
  final String type;
  final String text;
  final DateTime? at;
}

class MessagePage {
  const MessagePage({required this.messages, required this.cursor});

  final List<Message> messages;
  final CursorPage cursor;
}

/// Trang `after_seq` (API #185): tin có seq > mốc, TĂNG dần (cũ → mới).
/// [hasMore] = còn tin mới hơn, tải tiếp với [nextAfterSeq].
class SeqPage {
  const SeqPage({
    required this.messages,
    required this.hasMore,
    this.nextAfterSeq,
  });

  final List<Message> messages;
  final bool hasMore;
  final int? nextAfterSeq;
}

/// Trang `around=<id>` (API #185): cửa sổ quanh một tin, MỚI NHẤT TRƯỚC như
/// trang thường. Tải cũ hơn bằng `before=`[nextBefore], mới hơn bằng
/// `after_seq=`[nextAfterSeq] khi [hasNewer].
class AroundPage {
  const AroundPage({
    required this.messages,
    required this.anchorId,
    required this.hasMore,
    required this.hasNewer,
    this.nextBefore,
    this.nextAfterSeq,
  });

  final List<Message> messages;
  final String anchorId;
  final bool hasMore;
  final String? nextBefore;
  final bool hasNewer;
  final int? nextAfterSeq;
}

int? _intOrNull(Object? raw) => switch (raw) {
  final num v => v.toInt(),
  final String v => int.tryParse(v),
  _ => null,
};

class ConversationAssets {
  const ConversationAssets({
    this.media = const [],
    this.files = const [],
    this.links = const [],
    this.cursor = const CursorPage.empty(),
  });

  factory ConversationAssets.fromJson(Map<String, dynamic> json) {
    List<MessageAttachment> attachments(String key) =>
        (json[key] is List ? json[key] as List : const [])
            .whereType<Map>()
            .map(
              (item) =>
                  MessageAttachment.fromJson(item.cast<String, dynamic>()),
            )
            .toList();
    final rawLinks = json['links'];
    return ConversationAssets(
      media: attachments('media'),
      files: attachments('files'),
      links: rawLinks is List
          ? rawLinks.map((item) => '$item').toList()
          : const [],
      cursor: json['pagination'] is Map
          ? CursorPage.fromJson(
              (json['pagination'] as Map).cast<String, dynamic>(),
            )
          : const CursorPage.empty(),
    );
  }

  final List<MessageAttachment> media;
  final List<MessageAttachment> files;
  final List<String> links;
  final CursorPage cursor;
}

/// A compact server-side catch-up response. It contains no message body because
/// the visible providers remain the source of rendering; its only job is to tell
/// a sleeping/offline client exactly when it must refresh.
class InboxChanges {
  const InboxChanges({required this.cursor, required this.count});

  final String cursor;
  final int count;

  factory InboxChanges.fromJson(
    Map<String, dynamic> json,
    List<dynamic> data,
  ) => InboxChanges(cursor: json.strOr('cursor', ''), count: data.length);
}

/// Mẫu trả lời nhanh của tenant (`GET /inbox/quick-replies`).
class QuickReply {
  const QuickReply({required this.id, required this.title, required this.body});

  factory QuickReply.fromJson(Map<String, dynamic> json) => QuickReply(
    id: json.strOr('id', ''),
    title: json.strOr('title', ''),
    body: json.strOr('body', ''),
  );

  final String id;
  final String title;
  final String body;
}

/// Một tin khớp ô tìm và hội thoại của nó (`GET /inbox/messages/search`).
class MessageSearchHit {
  const MessageSearchHit({required this.message, required this.conversation});

  final Message message;
  final Conversation conversation;
}

class InboxApi {
  InboxApi(this._client);

  static const _base = '/inbox/conversations';

  final ApiClient _client;

  /// Phân trang theo con trỏ như web (APP-I3): trang đầu `cursor=1`, trang
  /// sau `before=<next_before>`. Một hội thoại có tin mới giữa hai lượt tải
  /// nhảy lên đầu mà không đẩy lệch các dòng sau con trỏ, nên cuộn không lặp
  /// cũng không sót (`InboxController::index`).
  Future<CursorPaged<Conversation>> list({
    required Map<String, dynamic> query,
    String? before,
    int perPage = AppConfig.defaultPerPage,
    bool? pinned,
  }) async {
    final response = await _client.get(
      _base,
      query: {
        ...query,
        'per_page': perPage,
        // Hộp thư mobile: `pinned` theo NGƯỜI XEM — `1` = mục "Đã ghim",
        // `0` = danh sách chính (loại hội thoại tôi ghim). Null = không lọc.
        if (pinned != null) 'pinned': pinned ? '1' : '0',
        if (before == null) 'cursor': '1' else 'before': before,
      },
    );
    return CursorPaged(
      items: response.list.map(Conversation.fromJson).toList(),
      cursor: response.cursor ?? const CursorPage.empty(),
    );
  }

  Future<InboxFacets> facets(Map<String, dynamic> query) async {
    final response = await _client.get('$_base/facets', query: query);
    return InboxFacets.fromJson(response.object);
  }

  /// Fetches only changes since the last cursor. On first use the API returns a
  /// cursor and no historical payload, because the normal list fetch is already
  /// the authoritative initial snapshot.
  Future<InboxChanges> changes(String? after, {String? conversationId}) async {
    final response = await _client.get(
      '/inbox/changes',
      query: {
        'after': after,
        if (conversationId != null && conversationId.isNotEmpty)
          'conversation_id': conversationId,
      },
    );
    // `cursor` nằm NGANG `data`: `{success, data:[…], cursor, has_more}` (INB-I19).
    return InboxChanges.fromJson(response.raw, response.list);
  }

  Future<List<String>> labels() async {
    final response = await _client.get('/inbox/labels');
    final data = response.data;
    return data is List ? data.map((e) => '$e').toList() : const [];
  }

  Future<Conversation> get(String id) async {
    final response = await _client.get('$_base/${pathSegment(id)}');
    return Conversation.fromJson(response.object);
  }

  /// Newest-first, cursor-paginated. The thread renders reversed, so "older"
  /// means fetching with the oldest loaded message as `before`.
  Future<MessagePage> messages(
    String id, {
    String? before,
    int perPage = AppConfig.messagePageSize,
  }) async {
    final response = await _client.get(
      '$_base/${pathSegment(id)}/messages',
      query: {'per_page': perPage, 'before': before},
    );
    return MessagePage(
      messages: response.list.map(Message.fromJson).toList(),
      cursor: response.cursor ?? const CursorPage.empty(),
    );
  }

  /// Bù khoảng hụt (API #185): tin có seq > [afterSeq], tăng dần. Ba chế độ
  /// `before` / `after_seq` / `around` loại trừ nhau — chỉ gửi một.
  Future<SeqPage> messagesAfterSeq(
    String id,
    int afterSeq, {
    int perPage = AppConfig.messagePageSize,
  }) async {
    final response = await _client.get(
      '$_base/${pathSegment(id)}/messages',
      query: {'after_seq': afterSeq, 'per_page': perPage},
    );
    final p = response.raw['pagination'];
    final page = p is Map
        ? p.cast<String, dynamic>()
        : const <String, dynamic>{};
    return SeqPage(
      messages: response.list.map(Message.fromJson).toList(),
      hasMore: page['has_more'] == true,
      nextAfterSeq: _intOrNull(page['next_after_seq']),
    );
  }

  /// Trang quanh tin [messageId] (nhảy tới kết quả tìm). Tin không thuộc hội
  /// thoại → server 404 ([NotFoundException]).
  Future<AroundPage> messagesAround(
    String id,
    String messageId, {
    int perPage = AppConfig.messagePageSize,
  }) async {
    final response = await _client.get(
      '$_base/${pathSegment(id)}/messages',
      query: {'around': messageId, 'per_page': perPage},
    );
    final p = response.raw['pagination'];
    final page = p is Map
        ? p.cast<String, dynamic>()
        : const <String, dynamic>{};
    return AroundPage(
      messages: response.list.map(Message.fromJson).toList(),
      anchorId: page['anchor_id'] is String
          ? page['anchor_id'] as String
          : messageId,
      hasMore: page['has_more'] == true,
      nextBefore: page['next_before'] is String
          ? page['next_before'] as String
          : null,
      hasNewer: page['has_newer'] == true,
      nextAfterSeq: _intOrNull(page['next_after_seq']),
    );
  }

  Future<ConversationAssets> assets(
    String id, {
    String? before,
    int perPage = 80,
  }) async {
    final response = await _client.get(
      '$_base/${pathSegment(id)}/assets',
      query: {'before': before, 'per_page': perPage},
    );
    return ConversationAssets.fromJson(response.object);
  }

  Future<List<Message>> searchMessages(String id, String query) async {
    final response = await _client.get(
      '$_base/${pathSegment(id)}/messages/search',
      query: {'q': query.trim(), 'limit': 50},
    );
    return response.list.map(Message.fromJson).toList();
  }

  /// Tìm NỘI DUNG tin trên mọi hội thoại người xem thấy (bug sheet 12/11/2026,
  /// `GET /inbox/messages/search`). [filter] là cùng query của danh sách (trừ
  /// `search`), để kết quả theo đúng bộ lọc đang chọn. Chỉ gọi khi API khai
  /// `ApiCapability.inboxMessageSearch`.
  Future<List<MessageSearchHit>> searchAllMessages(
    String query, {
    Map<String, dynamic> filter = const {},
  }) async {
    final response = await _client.get(
      '/inbox/messages/search',
      query: {...filter, 'search': null, 'q': query.trim(), 'limit': 20},
    );
    return [
      for (final row in response.list)
        if (row['conversation'] is Map<String, dynamic>)
          MessageSearchHit(
            message: Message.fromJson(row['message'] as Map<String, dynamic>),
            conversation: Conversation.fromJson(
              row['conversation'] as Map<String, dynamic>,
            ),
          ),
    ];
  }

  Future<bool> togglePin(String conversationId, String messageId) async {
    final response = await _client.post(
      '$_base/${pathSegment(conversationId)}/messages/${pathSegment(messageId)}/pin',
    );
    // API trả `{success, pinned}` ở gốc (INB-I21).
    return (response.raw['pinned'] ?? response.object['pinned']) == true;
  }

  /// [clientMessageId] is the send's idempotency key. A retry MUST reuse the key
  /// of the attempt it is retrying: the API then resolves it to the message
  /// already queued instead of delivering a second copy to the customer.
  Future<Message> send(
    String id, {
    String? text,
    List<MessageAttachment> attachments = const [],
    String? replyToMessageId,
    String? clientMessageId,
  }) async {
    final response = await _client.post(
      '$_base/${pathSegment(id)}/messages',
      body: {
        if (text != null && text.isNotEmpty) 'text': text,
        if (clientMessageId != null && clientMessageId.isNotEmpty)
          'client_message_id': clientMessageId,
        if (attachments.isNotEmpty)
          'attachments': [
            for (final attachment in attachments)
              {
                'url': attachment.url,
                'type': attachment.type,
                'name': ?attachment.name,
              },
          ],
        if (replyToMessageId != null && replyToMessageId.isNotEmpty)
          'reply_to_message_id': replyToMessageId,
      },
    );
    return Message.fromJson(response.object);
  }

  /// "Gửi lại" một tin đi ĐÃ có trên server mà `failed`: mở lại chính tin đó,
  /// server chỉ gửi các phần chưa tới khách (`ResendOutboundMessage`, API
  /// 0cd1713). 409 `message_not_failed` (tin không còn hỏng) thành
  /// [MessageNotFailedException] mang tin HIỆN TẠI server gửi kèm; 422
  /// `message_too_old_to_resend` (quá hạn — gửi tin mới) đi ra như lỗi API.
  Future<Message> resend(String id, String messageId) async {
    try {
      final response = await _client.post(
        '$_base/${pathSegment(id)}/messages/${pathSegment(messageId)}/resend',
      );
      return Message.fromJson(response.object);
    } on RequestRejectedException catch (error) {
      if (error.code != '409' || error.reason != kResendNotFailed) rethrow;
      final data = error.data;
      throw MessageNotFailedException(
        error.message,
        current: data is Map
            ? Message.fromJson(Map<String, dynamic>.from(data))
            : null,
      );
    }
  }

  Future<void> markRead(String id) =>
      _client.post('$_base/${pathSegment(id)}/read');

  // ── Hộp thư mobile (API `feat/hop-thu-mobile`) ─────────────────────────

  /// Mỗi tin tối đa 10 tệp (ảnh + tệp). Server đã BỎ trần này
  /// (`SendMessageRequest`); app giữ làm giới hạn UX cho khay đính kèm.
  static const maxAttachmentsPerMessage = 10;

  /// `POST /inbox/media` `max:25600` (KB) — từ chối trước khi tải lên.
  static const maxUploadBytes = 25 * 1024 * 1024;

  /// Đánh dấu chưa đọc (dùng chung cả đội). Trả `unread_count` mới (≥ 1).
  Future<int> markUnread(String id) async {
    final response = await _client.post('$_base/${pathSegment(id)}/unread');
    return response.object.intOr('unread_count', 1);
  }

  /// Ghim/bỏ ghim cho RIÊNG người gọi. Trả trạng thái thật server ghi.
  /// Vượt trần → 422 `ValidationException.reason == 'pin_limit_reached'`.
  Future<bool> setPinned(String id, bool on) async {
    final path = '$_base/${pathSegment(id)}/pin';
    final response = on ? await _client.post(path) : await _client.delete(path);
    return response.object.flag('is_pinned');
  }

  /// Tắt (`on`) / bật thông báo cho riêng người gọi.
  Future<bool> setMuted(String id, bool on) async {
    final path = '$_base/${pathSegment(id)}/mute';
    final response = on ? await _client.post(path) : await _client.delete(path);
    return response.object.flag('is_muted');
  }

  /// "Chặn hội thoại" — chỉ trong CRM (ẩn khỏi Hộp thư cả đội, tin đến không
  /// báo), KHÔNG chặn trên nền tảng. Idempotent; trả hội thoại đầy đủ như
  /// `GET {id}`.
  Future<Conversation> setBlocked(String id, bool on) async {
    final path = '$_base/${pathSegment(id)}/block';
    final response = on ? await _client.post(path) : await _client.delete(path);
    return Conversation.fromJson(response.object);
  }

  /// Thả/bỏ/đổi cảm xúc nội bộ của tôi trên tin. Cùng emoji = bỏ, khác = thay.
  /// Trả danh sách cảm xúc nội bộ mới của tin.
  Future<List<TeamReaction>> toggleTeamReaction(
    String conversationId,
    String messageId,
    String emoji,
  ) async {
    final response = await _client.post(
      '$_base/${pathSegment(conversationId)}/messages/${pathSegment(messageId)}/team-reactions',
      body: {'emoji': emoji},
    );
    return response.object
        .mapList('team_reactions')
        .map(TeamReaction.fromJson)
        .toList();
  }

  Future<Conversation> assign(
    String id,
    String? assigneeId, {
    String? note,
  }) async {
    final response = await _client.post(
      '$_base/${pathSegment(id)}/assign',
      body: {'assignee_id': assigneeId, 'note': ?note},
    );
    return Conversation.fromJson(response.object);
  }

  Future<Conversation> update(String id, Map<String, dynamic> body) async {
    final response = await _client.put('$_base/${pathSegment(id)}', body: body);
    return Conversation.fromJson(response.object);
  }

  /// "Lưu trữ" trên app = đóng hội thoại (`status: closed`); "Mở lại" =
  /// `open`. Máy chủ không có trạng thái lưu trữ riêng (UpdateInboxRequest).
  Future<Conversation> setStatus(String id, ConversationStatus status) =>
      update(id, {'status': status.name});

  /// Mẫu trả lời của tenant; `null` khi tenant chưa cài bộ nào.
  Future<List<QuickReply>?> quickReplies() async {
    final response = await _client.get('/inbox/quick-replies');
    final data = response.raw['data'];
    if (data is! List) return null;
    return data
        .whereType<Map>()
        .map((e) => QuickReply.fromJson(e.cast<String, dynamic>()))
        .where((r) => r.body.isNotEmpty)
        .toList();
  }

  /// Materialises the contact into a CRM customer server-side (lead-first, with
  /// phone/email dedup). Idempotent — returns the existing customer if linked.
  Future<({String customerId, bool created, bool linkedExisting})> convert(
    String id,
  ) async {
    final response = await _client.post('$_base/${pathSegment(id)}/convert');
    final json = response.object;
    return (
      customerId: json.strOr('customer_id', ''),
      created: json.flag('created'),
      linkedExisting: json.flag('linked_existing'),
    );
  }

  Future<int> setLabels(
    List<String> conversationIds,
    List<String> labels, {
    String mode = 'add',
  }) async {
    final response = await _client.post(
      '$_base/labels',
      body: {
        'conversation_ids': conversationIds,
        'labels': labels,
        'mode': mode,
      },
    );
    return response.object.intOr('updated');
  }

  Future<ConversationContext> context(String id) async {
    final response = await _client.get('$_base/${pathSegment(id)}/context');
    final json = response.object;
    return ConversationContext(
      opportunities: json
          .mapList('opportunities')
          .map(ContextOpportunity.fromJson)
          .toList(),
      timeline: json.mapList('timeline').map(TimelineEntry.fromJson).toList(),
      orders: json.mapList('orders').map(ContextOrder.fromJson).toList(),
      debtTotal: json.child('debt_summary').intOr('debt_total'),
      warrantyClaims: json
          .mapList('warranty_claims')
          .map(ContextWarrantyClaim.fromJson)
          .toList(),
    );
  }

  /// Uploads an attachment and returns a URL the platform can fetch.
  /// Note the path: `/inbox/media`, not under `/inbox/conversations` — the
  /// latter would be captured by the `{id}` route.
  Future<MessageAttachment> uploadMedia(
    String filePath, {
    String? filename,
  }) async {
    final response = await _client.upload(
      '/inbox/media',
      field: 'file',
      filePath: filePath,
      filename: filename,
    );
    return MessageAttachment.fromUpload(response.object);
  }
}

final inboxApiProvider = Provider<InboxApi>((ref) {
  return InboxApi(ref.watch(apiClientProvider));
});
