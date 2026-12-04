import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../domain/chat_media.dart';
import '../domain/chat_models.dart';

final chatApiProvider = Provider<ChatApi>((ref) {
  return ChatApi(ref.watch(apiClientProvider));
});

/// Client của **Nhắn tin** (`/api/v1/chat/*`, omni-flow-docs/api/chat-noi-bo/01-api.md §4).
/// Đường dẫn tương đối với `/api/v1`; tên khoá đúng hợp đồng.
class ChatApi {
  ChatApi(this._api);

  final ApiClient _api;

  static String _e(String id) => Uri.encodeComponent(id);

  static Map<String, dynamic> _meta(ApiEnvelope res) {
    final meta = res.raw['meta'];
    return meta is Map ? meta.cast<String, dynamic>() : const {};
  }

  Future<ChatRoomBatch> rooms({String? before, int limit = 30}) async {
    final res = await _api.get(
      '/chat/rooms',
      query: {'before': ?before, 'limit': limit},
    );
    final meta = _meta(res);
    return ChatRoomBatch(
      rooms: res.list.map(ChatRoom.fromJson).toList(),
      hasMore: meta['has_more'] == true,
      nextBefore: meta['next_before']?.toString(),
    );
  }

  Future<ChatRoom> room(String id) async {
    final res = await _api.get('/chat/rooms/${_e(id)}');
    return ChatRoom.fromJson(res.object);
  }

  /// Mở (hoặc lấy lại) phòng 1-1 với [userId].
  Future<ChatRoom> openDirect(String userId) async {
    final res = await _api.post(
      '/chat/rooms/direct',
      body: {'user_id': userId},
    );
    return ChatRoom.fromJson(res.object);
  }

  Future<ChatRoom> createGroup(String name, List<String> memberIds) async {
    final res = await _api.post(
      '/chat/rooms',
      body: {'name': name, 'member_ids': memberIds},
    );
    return ChatRoom.fromJson(res.object);
  }

  Future<ChatRoom> rename(String id, String name) async {
    final res = await _api.patch('/chat/rooms/${_e(id)}', body: {'name': name});
    return ChatRoom.fromJson(res.object);
  }

  /// Quản trị chuyển quyền cho [userId] (`PATCH /rooms/{id}` `owner_id`).
  Future<ChatRoom> transferOwner(String id, String userId) async {
    final res = await _api.patch(
      '/chat/rooms/${_e(id)}',
      body: {'owner_id': userId},
    );
    return ChatRoom.fromJson(res.object);
  }

  /// Quản trị đổi ảnh nhóm (`POST /rooms/{id}/avatar`, multipart `file`
  /// jpg / png / webp ≤ 5 MB) → phòng với `avatar` = URL server sinh.
  Future<ChatRoom> uploadAvatar(String id, String path) async {
    final res = await _api.upload(
      '/chat/rooms/${_e(id)}/avatar',
      field: 'file',
      filePath: path,
    );
    return ChatRoom.fromJson(res.object);
  }

  /// Quản trị xoá ảnh nhóm (`DELETE /rooms/{id}/avatar`).
  Future<ChatRoom> removeAvatar(String id) async {
    final res = await _api.delete('/chat/rooms/${_e(id)}/avatar');
    return ChatRoom.fromJson(res.object);
  }

  /// Tìm tin trong phòng: khớp đầu từ KHÔNG DẤU ("bua" ra "búa"), mới nhất
  /// trước; trang sau gửi `before_seq = meta.next_before_seq`. Lọc người gửi
  /// ([sender]) / loại ([kind] `image|file|link`); có lọc thì [q] được rỗng.
  /// Mỗi kết quả có `snippet` (tuong-tac-api §4).
  Future<ChatSearchPage> search(
    String id,
    String q, {
    int? beforeSeq,
    String? sender,
    String? kind,
    int limit = 30,
  }) async {
    final res = await _api.get(
      '/chat/rooms/${_e(id)}/search',
      query: {
        if (q.isNotEmpty) 'q': q,
        'sender': ?sender,
        'kind': ?kind,
        'before_seq': ?beforeSeq,
        'limit': limit,
      },
    );
    final meta = _meta(res);
    final next = meta['next_before_seq'];
    return ChatSearchPage(
      messages: res.list.map(ChatMessage.fromJson).toList(),
      hasMore: meta['has_more'] == true,
      nextBeforeSeq: next is num ? next.toInt() : int.tryParse('${next ?? ''}'),
    );
  }

  /// Ảnh và video / Tệp / Liên kết của phòng (`GET /rooms/{id}/media`), mới
  /// nhất trước; trang sau gửi `before = meta.next_before`. [q] tìm theo tên
  /// tệp (file) / địa chỉ (link), bỏ qua với image. Không thành viên → 404.
  Future<ChatMediaBatch> media(
    String id, {
    required ChatMediaKind kind,
    int? before,
    String? q,
    int limit = 60,
  }) async {
    final res = await _api.get(
      '/chat/rooms/${_e(id)}/media',
      query: {
        'kind': kind.key,
        'before': ?before,
        if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
        'limit': limit,
      },
    );
    final next = _meta(res)['next_before'];
    return ChatMediaBatch(
      items: res.list.map(ChatMediaItem.fromJson).toList(),
      nextBefore: next is num ? next.toInt() : int.tryParse('${next ?? ''}'),
    );
  }

  Future<ChatRoom> addMembers(String id, List<String> userIds) async {
    final res = await _api.post(
      '/chat/rooms/${_e(id)}/members',
      body: {'user_ids': userIds},
    );
    return ChatRoom.fromJson(res.object);
  }

  /// [userId] là mình → rời nhóm; người khác → quản trị bớt.
  Future<ChatRoom> removeMember(String id, String userId) async {
    final res = await _api.delete(
      '/chat/rooms/${_e(id)}/members/${_e(userId)}',
    );
    return ChatRoom.fromJson(res.object);
  }

  /// `PATCH /rooms/{id}/me` — chỉ gửi khoá đổi. `mutedUntil: null` kèm
  /// [unmute] = bật lại thông báo.
  Future<ChatRoom> updateMe(
    String id, {
    bool? pinned,
    DateTime? mutedUntil,
    bool unmute = false,
  }) async {
    final res = await _api.patch(
      '/chat/rooms/${_e(id)}/me',
      body: {
        'pinned': ?pinned,
        if (mutedUntil != null)
          'muted_until': mutedUntil.toUtc().toIso8601String()
        else if (unmute)
          'muted_until': null,
      },
    );
    return ChatRoom.fromJson(res.object);
  }

  /// `PATCH /rooms/{id}/me {background}` — nền riêng ("Chỉ mình tôi").
  /// [code] null = Mặc định. Trả mã API đã lưu (phản hồi thiếu khoá thì coi
  /// như lưu đúng mã gửi — không âm thầm về Mặc định).
  Future<String?> setBackground(String id, String? code) async {
    final res = await _api.patch(
      '/chat/rooms/${_e(id)}/me',
      body: {'background': code},
    );
    final (has, saved) = ChatRoom.backgroundIn(res.object);
    return has ? saved : code;
  }

  /// `POST /rooms/{id}/read {seq}` → con trỏ đọc mới.
  Future<int> markRead(String id, int seq) async {
    final res = await _api.post(
      '/chat/rooms/${_e(id)}/read',
      body: {'seq': seq},
    );
    final v = res.object['last_read_seq'];
    return v is num ? v.toInt() : seq;
  }

  /// Trang tin tăng dần. [aroundSeq] (nhảy tới kết quả tìm): tin đó và cũ
  /// hơn chiếm nửa trang, `meta.has_more_after` = còn tin mới hơn; không dùng
  /// chung với [beforeSeq] / [afterSeq].
  Future<ChatMessagePage> messages(
    String id, {
    int? beforeSeq,
    int? afterSeq,
    int? aroundSeq,
    int limit = 30,
  }) async {
    final res = await _api.get(
      '/chat/rooms/${_e(id)}/messages',
      query: {
        'before_seq': ?beforeSeq,
        'after_seq': ?afterSeq,
        'around_seq': ?aroundSeq,
        'limit': limit,
      },
    );
    final meta = _meta(res);
    final roomSeq = meta['room_seq'];
    return ChatMessagePage(
      messages: res.list.map(ChatMessage.fromJson).toList(),
      hasMore: meta['has_more'] == true,
      hasMoreAfter: meta['has_more_after'] == true,
      roomSeq: roomSeq is num ? roomSeq.toInt() : 0,
    );
  }

  Future<ChatMessage> send(
    String roomId, {
    required String clientMessageId,
    String? body,
    List<String> attachmentIds = const [],
    String? replyTo,
    List<String> mentions = const [],
    ChatStickerRef? sticker,
  }) async {
    final res = await _api.post(
      '/chat/rooms/${_e(roomId)}/messages',
      body: {
        'client_message_id': clientMessageId,
        // Nhãn dán (tuong-tac-api §1): `kind` + `{pack, id}`, không chữ/tệp.
        if (sticker != null) ...{
          'kind': 'sticker',
          'sticker': sticker.toJson(),
        },
        if (body != null && body.isNotEmpty) 'body': body,
        if (attachmentIds.isNotEmpty) 'attachments': attachmentIds,
        'reply_to': ?replyTo,
        if (mentions.isNotEmpty) 'mentions': mentions,
      },
    );
    return ChatMessage.fromJson(res.object);
  }

  /// `POST /rooms/{id}/attachments` (multipart `file`) → id tệp để gửi kèm.
  Future<ChatAttachment> upload(
    String roomId, {
    required String path,
    required String name,
    void Function(int sent, int total)? onProgress,
  }) async {
    final res = await _api.upload(
      '/chat/rooms/${_e(roomId)}/attachments',
      field: 'file',
      filePath: path,
      filename: name,
      onSendProgress: onProgress,
    );
    return ChatAttachment.fromJson(res.object);
  }

  Future<ChatMessage> edit(String messageId, String body) async {
    final res = await _api.patch(
      '/chat/messages/${_e(messageId)}',
      body: {'body': body},
    );
    return ChatMessage.fromJson(res.object);
  }

  Future<ChatMessage> recall(String messageId) async {
    final res = await _api.delete('/chat/messages/${_e(messageId)}');
    return ChatMessage.fromJson(res.object);
  }

  /// Thả / gỡ cảm xúc. [key] = khoá cũ (`like`…) hoặc chính emoji (mã hoá
  /// phần trăm trên URL); quá 12 loại → 422 `CHAT_REACTION_LIMIT`.
  Future<ChatMessage> react(
    String messageId,
    String key, {
    required bool on,
  }) async {
    final path = '/chat/messages/${_e(messageId)}/reactions/${_e(key)}';
    final res = on ? await _api.put(path) : await _api.delete(path);
    return ChatMessage.fromJson(res.object);
  }

  /// `{total, rooms}` — tổng chưa đọc, không tính phòng tắt tiếng.
  Future<int> unreadCount() async {
    final res = await _api.get('/chat/unread-count');
    final v = res.object['total'];
    return v is num ? v.toInt() : 0;
  }

  Future<List<ChatPerson>> people({String? q}) async {
    final res = await _api.get(
      '/chat/people',
      query: {if (q != null && q.isNotEmpty) 'q': q},
    );
    return res.list.map(ChatPerson.fromJson).toList();
  }

  /// Cài đặt Nhắn tin CỦA TÔI (theo tài khoản, app ↔ web chung):
  /// `show_presence` — chưa đặt = true (tuong-tac-api §8.4).
  Future<bool> showPresence() async {
    final res = await _api.get('/chat/me');
    return res.object['show_presence'] != false;
  }

  /// Bật / tắt "Hiện trạng thái hoạt động". Server phát `chat.me.updated`
  /// cho mọi máy của tôi. Trả giá trị server giữ.
  Future<bool> setShowPresence(bool value) async {
    final res = await _api.patch('/chat/me', body: {'show_presence': value});
    return res.object['show_presence'] != false;
  }

  /// Nhịp "còn ở đây" (60 s khi app ở tiền cảnh). Server gộp ≥ 30 s mỗi người;
  /// `recorded` = có ghi `last_seen_at` không.
  Future<bool> presencePing() async {
    final res = await _api.post('/chat/presence/ping');
    return res.object['recorded'] == true;
  }

  /// App vào nền: ghi lần cuối thấy ngay, người khác thấy "Hoạt động … trước".
  Future<bool> presenceAway() async {
    final res = await _api.post('/chat/presence/away');
    return res.object['recorded'] == true;
  }
}
