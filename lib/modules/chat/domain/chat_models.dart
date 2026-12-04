import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import 'chat_call.dart';

/// Khoá kỹ thuật của **Nhắn tin** (chat nội bộ, omni-flow-docs/api/chat-noi-bo/01-api.md).
abstract final class ChatPermissions {
  /// Cờ công ty (mặc định tắt) — `Session.featureEnabled`.
  static const feature = 'chat';

  /// `data.api_capabilities` của `/auth/context` — API có tính năng.
  static const capability = 'chat';

  /// Quyền dùng (mọi vai mẫu đều có).
  static const use = 'chat.use';

  static const all = [use];
}

/// Mã lỗi nghiệp vụ của API chat (§2).
abstract final class ChatErrors {
  static const notMember = 'CHAT_NOT_MEMBER';
  static const featureDisabled = 'FEATURE_DISABLED';
  static const editWindowPassed = 'CHAT_EDIT_WINDOW_PASSED';

  /// Tin đã đủ 12 loại cảm xúc, thả loại thứ 13 (tuong-tac-api §2).
  static const reactionLimit = 'CHAT_REACTION_LIMIT';

  /// `PATCH` tin nhãn dán (§1).
  static const stickerNotEditable = 'CHAT_STICKER_NOT_EDITABLE';
}

/// Cảm xúc (§3.3 + tuong-tac-api §2): sáu cảm xúc nhanh có khoá cũ
/// (`like`…), mọi emoji khác thì khoá = chính emoji (≤ 12 loại / tin).
abstract final class ChatReactions {
  static const keys = ['like', 'love', 'haha', 'wow', 'sad', 'angry'];
  static const emojis = ['👍', '❤️', '😂', '😮', '😢', '😡'];

  static String? keyOf(String emoji) {
    final i = emojis.indexOf(emoji);
    return i < 0 ? null : keys[i];
  }

  /// Khoá gửi lên URL cho một emoji bất kỳ: sáu cảm xúc nhanh quy về khoá
  /// cũ (máy chủ cũng quy `👍` → `like`), emoji khác giữ nguyên.
  static String keyFor(String emoji) => keyOf(emoji) ?? emoji;

  static String emojiOf(String key) {
    final i = keys.indexOf(key);
    return i < 0 ? key : emojis[i];
  }
}

/// Sửa / thu hồi chỉ trong 24 giờ từ `created_at` (`config/chat.php`).
const chatEditWindow = Duration(hours: 24);

class ChatPeer {
  const ChatPeer({
    required this.id,
    required this.name,
    this.avatar,
    this.lastSeenAt,
    this.online = false,
  });

  factory ChatPeer.fromJson(Map<String, dynamic> json) => ChatPeer(
    id: json.strOr('id', ''),
    name: json.strOr('name', ''),
    avatar: json.str('avatar'),
    lastSeenAt: DateUtilsX.parse(json['last_seen_at']),
    online: json.flag('online'),
  );

  final String id;
  final String name;
  final String? avatar;

  /// Lần cuối thấy (`peer.last_seen_at`, §8.3). null = người đó ẩn, TÔI ẩn,
  /// hoặc chưa từng hoạt động ở công ty này.
  final DateTime? lastSeenAt;

  /// Ảnh chụp lúc tải; sau khi vào kênh presence thì kênh là nguồn.
  final bool online;
}

/// Người trong công ty có thể nhắn (`GET /chat/people`).
class ChatPerson {
  const ChatPerson({
    required this.id,
    required this.name,
    this.avatar,
    this.email,
    this.lastSeenAt,
    this.online = false,
  });

  factory ChatPerson.fromJson(Map<String, dynamic> json) => ChatPerson(
    id: json.strOr('id', ''),
    name: json.strOr('name', ''),
    avatar: json.str('avatar'),
    email: json.str('email'),
    lastSeenAt: DateUtilsX.parse(json['last_seen_at']),
    online: json.flag('online'),
  );

  final String id;
  final String name;
  final String? avatar;
  final String? email;

  /// Như [ChatPeer.lastSeenAt] / [ChatPeer.online] (`GET /chat/people`).
  final DateTime? lastSeenAt;
  final bool online;
}

class ChatLastMessage {
  const ChatLastMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.kind,
    required this.preview,
    required this.recalled,
    this.at,
    this.call,
  });

  factory ChatLastMessage.fromJson(Map<String, dynamic> json) =>
      ChatLastMessage(
        id: json.strOr('id', ''),
        senderId: json.strOr('sender_id', ''),
        senderName: json.strOr('sender_name', ''),
        kind: json.strOr('kind', 'text'),
        preview: json.strOr('preview', ''),
        recalled: json.flag('recalled'),
        at: DateUtilsX.parse(json['at']),
        call: ChatCallLog.fromJson(json['call']),
      );

  final String id;
  final String senderId;
  final String senderName;
  final String kind;
  final String preview;
  final bool recalled;
  final DateTime? at;

  /// Tin cuối là nhật ký cuộc gọi (`kind=call`, Bổ sung 1 của hợp đồng gọi
  /// thoại): client tự soạn chữ xem trước theo vai.
  final ChatCallLog? call;
}

class ChatMember {
  const ChatMember({
    required this.userId,
    required this.name,
    required this.role,
    required this.lastReadSeq,
    this.avatar,
    this.lastReadAt,
  });

  factory ChatMember.fromJson(Map<String, dynamic> json) => ChatMember(
    userId: json.strOr('user_id', ''),
    name: json.strOr('name', ''),
    avatar: json.str('avatar'),
    role: json.strOr('role', 'member'),
    lastReadSeq: json.intOr('last_read_seq'),
    lastReadAt: DateUtilsX.parse(json['last_read_at']),
  );

  final String userId;
  final String name;
  final String? avatar;
  final String role;
  final int lastReadSeq;

  /// Lúc con trỏ đọc tiến lần cuối (tuong-tac-api §3). Null với bản ghi cũ /
  /// API cũ: chỉ hiện "Đã xem", không giờ.
  final DateTime? lastReadAt;

  bool get isOwner => role == 'owner';

  /// Con trỏ đọc mới từ `read.updated` (`at` = giờ đọc). Seq cũ hơn thì giữ.
  ChatMember withRead(int seq, {DateTime? at}) {
    final forward = seq > lastReadSeq;
    return ChatMember(
      userId: userId,
      name: name,
      avatar: avatar,
      role: role,
      lastReadSeq: forward ? seq : lastReadSeq,
      lastReadAt: forward ? (at ?? lastReadAt) : lastReadAt,
    );
  }
}

/// Phòng (dòng danh sách §3.1, chi tiết §3.2 thêm `members`).
class ChatRoom {
  const ChatRoom({
    required this.id,
    required this.type,
    required this.seq,
    required this.lastReadSeq,
    required this.unread,
    this.name,
    this.avatar,
    this.peer,
    this.lastMessage,
    this.lastMessageAt,
    this.myRole = 'member',
    this.muted = false,
    this.mutedUntil,
    this.pinned = false,
    this.pinnedAt,
    this.left = false,
    this.memberCount,
    this.members,
    this.removedBy,
    this.myBackground,
  });

  factory ChatRoom.fromJson(Map<String, dynamic> json) {
    final peer = json['peer'];
    final last = json['last_message'];
    final members = json['members'];
    final me = json['me'];
    final removedBy = me is Map ? me['removed_by'] : null;
    return ChatRoom(
      id: json.strOr('id', ''),
      type: json.strOr('type', 'group'),
      name: json.str('name'),
      avatar: json.str('avatar'),
      peer: peer is Map ? ChatPeer.fromJson(peer.cast()) : null,
      seq: json.intOr('seq'),
      lastReadSeq: json.intOr('last_read_seq'),
      unread: json.intOr('unread'),
      lastMessage: last is Map ? ChatLastMessage.fromJson(last.cast()) : null,
      lastMessageAt: DateUtilsX.parse(json['last_message_at']),
      myRole: json.strOr('my_role', 'member'),
      muted: json.flag('muted'),
      mutedUntil: DateUtilsX.parse(json['muted_until']),
      pinned: json.flag('pinned'),
      pinnedAt: DateUtilsX.parse(json['pinned_at']),
      left: json.flag('left') || (me is Map && me['left'] == true),
      removedBy: removedBy == null || '$removedBy'.isEmpty
          ? null
          : '$removedBy',
      memberCount: json['member_count'] is num
          ? (json['member_count'] as num).toInt()
          : null,
      members: members is List
          ? members
                .whereType<Map>()
                .map((m) => ChatMember.fromJson(m.cast()))
                .toList()
          : null,
      myBackground: _background(json['my_background']),
    );
  }

  static String? _background(Object? v) =>
      v is String && v.isNotEmpty ? v : null;

  /// Đọc `my_background` của một sự kiện / phản hồi: `(có khoá, mã)`. Khoá
  /// vắng ≠ `null` (null = về Mặc định) — sự kiện đổi tên không mang nền.
  static (bool, String?) backgroundIn(Map<String, dynamic> json) =>
      json.containsKey('my_background')
      ? (true, _background(json['my_background']))
      : (false, null);

  final String id;

  /// `direct` | `group`.
  final String type;
  final String? name;
  final String? avatar;
  final ChatPeer? peer;
  final int seq;
  final int lastReadSeq;
  final int unread;
  final ChatLastMessage? lastMessage;
  final DateTime? lastMessageAt;
  final String myRole;
  final bool muted;
  final DateTime? mutedUntil;
  final bool pinned;
  final DateTime? pinnedAt;
  final bool left;
  final int? memberCount;

  /// Chỉ có ở chi tiết phòng; null ở dòng danh sách.
  final List<ChatMember>? members;

  /// `me.removed_by`: ai đã bớt tôi khỏi nhóm (null = tự rời / còn trong
  /// nhóm).
  final String? removedBy;

  /// Nền chat riêng của tôi trong phòng (`my_background`, "Chỉ mình tôi").
  /// `null` = Mặc định; mã lạ cũng vẽ Mặc định (`ChatBackgrounds.of`).
  final String? myBackground;

  bool get isGroup => type == 'group';
  bool get isOwner => myRole == 'owner';

  /// Tên hiện: nhóm theo `name`, 1-1 theo người kia.
  String get title {
    final n = name?.trim() ?? '';
    if (n.isNotEmpty) return n;
    return peer?.name ?? 'Nhắn tin';
  }

  /// Tên cho ô avatar nhóm (2 chữ đầu của thành viên) — khi chưa có chi tiết
  /// thì dùng tên nhóm.
  List<String> get avatarNames {
    final m = members;
    if (m != null && m.isNotEmpty) return m.map((e) => e.name).toList();
    return [title];
  }

  ChatRoom copyWith({
    String? name,
    String? avatar,
    int? seq,
    int? lastReadSeq,
    int? unread,
    ChatLastMessage? lastMessage,
    DateTime? lastMessageAt,
    String? myRole,
    bool? muted,
    DateTime? mutedUntil,
    bool clearMutedUntil = false,
    bool? pinned,
    DateTime? pinnedAt,
    bool? left,
    int? memberCount,
    List<ChatMember>? members,
    String? myBackground,
    bool clearMyBackground = false,
  }) => ChatRoom(
    id: id,
    type: type,
    name: name ?? this.name,
    avatar: avatar ?? this.avatar,
    peer: peer,
    seq: seq ?? this.seq,
    lastReadSeq: lastReadSeq ?? this.lastReadSeq,
    unread: unread ?? this.unread,
    lastMessage: lastMessage ?? this.lastMessage,
    lastMessageAt: lastMessageAt ?? this.lastMessageAt,
    myRole: myRole ?? this.myRole,
    muted: muted ?? this.muted,
    mutedUntil: clearMutedUntil ? null : (mutedUntil ?? this.mutedUntil),
    pinned: pinned ?? this.pinned,
    pinnedAt: pinnedAt ?? this.pinnedAt,
    left: left ?? this.left,
    memberCount: memberCount ?? this.memberCount,
    members: members ?? this.members,
    removedBy: removedBy,
    myBackground: clearMyBackground
        ? null
        : (myBackground ?? this.myBackground),
  );

  /// Đặt nền riêng ([code] null = Mặc định).
  ChatRoom withBackground(String? code) => code == null
      ? copyWith(clearMyBackground: true)
      : copyWith(myBackground: code);
}

/// Trạng thái tải lên của một tệp trong bong bóng đang gửi (chỉ trên máy).
enum ChatUploadPhase { waiting, uploading, failed }

class ChatAttachment {
  const ChatAttachment({
    required this.id,
    required this.name,
    required this.url,
    required this.type,
    required this.mime,
    required this.size,
    this.thumbUrl = '',
    this.expired = false,
    this.localPath,
    this.phase,
    this.progress,
  });

  factory ChatAttachment.fromJson(Map<String, dynamic> json) => ChatAttachment(
    id: json.strOr('id', ''),
    name: json.strOr('name', ''),
    url: json.strOr('url', ''),
    type: json.strOr('type', 'file'),
    mime: json.strOr('mime', ''),
    size: json.intOr('size'),
    thumbUrl: json.strOr('thumb_url', ''),
    expired: json['expired'] == true,
  );

  /// Ảnh nhỏ máy chủ dựng sẵn (`thumb_url`); còn cả khi bản gốc đã hết hạn.
  final String thumbUrl;

  /// Bản gốc đã bị xoá theo hạn giữ tệp (mặc định 30 ngày): `url` rỗng.
  final bool expired;

  /// Tệp trên máy của bong bóng đang gửi (xem trước trước khi tải xong).
  final String? localPath;

  /// Null = đã trên máy chủ.
  final ChatUploadPhase? phase;

  /// 0..1 khi [phase] là đang tải và biết tiến độ.
  final double? progress;

  bool get isVideo => type == 'video' || mime.startsWith('video/');

  /// Ô trong album (ảnh / video); còn lại là thẻ tệp.
  bool get isMedia => isImage || isVideo;

  final String id;
  final String name;
  final String url;

  /// `image` | `file`.
  final String type;
  final String mime;
  final int size;

  bool get isImage => type == 'image';
}

class ChatReplyRef {
  const ChatReplyRef({
    required this.id,
    required this.seq,
    required this.senderName,
    required this.preview,
    this.kind = 'text',
  });

  factory ChatReplyRef.fromJson(Map<String, dynamic> json) => ChatReplyRef(
    id: json.strOr('id', ''),
    seq: json.intOr('seq'),
    senderName: json.strOr('sender_name', ''),
    preview: json.strOr('preview', ''),
    kind: json.strOr('kind', 'text'),
  );

  final String id;
  final int seq;
  final String senderName;
  final String preview;

  /// Loại tin gốc (`sticker` khi trả lời một nhãn dán).
  final String kind;
}

/// Mã một nhãn dán (`{pack, id}`, tuong-tac-api §1). Ảnh đóng gói sẵn trong
/// app (`ChatStickers`); máy chủ chỉ kiểm mã.
class ChatStickerRef {
  const ChatStickerRef({required this.pack, required this.id});

  static ChatStickerRef? fromJson(Object? json) {
    if (json is! Map) return null;
    final pack = '${json['pack'] ?? ''}';
    final id = '${json['id'] ?? ''}';
    if (pack.isEmpty || id.isEmpty) return null;
    return ChatStickerRef(pack: pack, id: id);
  }

  final String pack;
  final String id;

  Map<String, String> toJson() => {'pack': pack, 'id': id};

  @override
  bool operator ==(Object other) =>
      other is ChatStickerRef && other.pack == pack && other.id == id;

  @override
  int get hashCode => Object.hash(pack, id);
}

class ChatReaction {
  const ChatReaction({
    required this.key,
    required this.emoji,
    required this.userIds,
  });

  factory ChatReaction.fromJson(Map<String, dynamic> json) {
    final key = json.strOr('key', '');
    return ChatReaction(
      key: key,
      emoji: json.str('emoji') ?? ChatReactions.emojiOf(key),
      userIds: json.strList('user_ids'),
    );
  }

  final String key;
  final String emoji;
  final List<String> userIds;

  int get count => userIds.length;
}

/// Trạng thái gửi của một bong bóng của tôi.
enum ChatSendState { sent, sending, failed }

/// Tin (§3.3). Bong bóng chưa có trên server (đang gửi / gửi lỗi) cũng là một
/// [ChatMessage] với `id` rỗng, `seq` 0 và [clientMessageId] — gộp theo cả hai
/// khoá để không bao giờ có hai bong bóng cho một tin.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.roomId,
    required this.seq,
    required this.senderId,
    required this.senderName,
    required this.kind,
    required this.body,
    this.senderAvatar,
    this.attachments = const [],
    this.sticker,
    this.replyTo,
    this.mentions = const [],
    this.mentionAll = false,
    this.reactions = const [],
    this.systemAction,
    this.systemActorId,
    this.systemUserIds = const [],
    this.clientMessageId,
    this.createdAt,
    this.editedAt,
    this.recalled = false,
    this.sendState = ChatSendState.sent,
    this.sendError,
    this.snippet,
    this.call,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final reply = json['reply_to'];
    final system = json['system'];
    return ChatMessage(
      id: json.strOr('id', ''),
      roomId: json.strOr('room_id', ''),
      seq: json.intOr('seq'),
      senderId: json.strOr('sender_id', ''),
      senderName: json.strOr('sender_name', ''),
      senderAvatar: json.str('sender_avatar'),
      kind: json.strOr('kind', 'text'),
      body: json.strOr('body', ''),
      attachments: json
          .mapList('attachments')
          .map(ChatAttachment.fromJson)
          .toList(),
      sticker: ChatStickerRef.fromJson(json['sticker']),
      replyTo: reply is Map ? ChatReplyRef.fromJson(reply.cast()) : null,
      mentions: json.strList('mentions'),
      mentionAll: json.flag('mention_all'),
      reactions: json.mapList('reactions').map(ChatReaction.fromJson).toList(),
      systemAction: system is Map ? '${system['action'] ?? ''}' : null,
      systemActorId: system is Map && system['actor_id'] != null
          ? '${system['actor_id']}'
          : null,
      systemUserIds: system is Map && system['user_ids'] is List
          ? [for (final u in system['user_ids'] as List) '$u']
          : const [],
      clientMessageId: json.str('client_message_id'),
      createdAt: DateUtilsX.parse(json['created_at']),
      editedAt: DateUtilsX.parse(json['edited_at']),
      recalled: json.flag('recalled'),
      snippet: json.str('snippet'),
      call: ChatCallLog.fromJson(json['call']),
    );
  }

  final String id;
  final String roomId;
  final int seq;
  final String senderId;
  final String senderName;
  final String? senderAvatar;

  /// `text` | `file` | `sticker` | `system` | `call`.
  final String kind;
  final String body;
  final List<ChatAttachment> attachments;

  /// Nhãn dán (`kind = sticker`); null với tin khác và tin đã thu hồi.
  final ChatStickerRef? sticker;
  final ChatReplyRef? replyTo;
  final List<String> mentions;
  final bool mentionAll;
  final List<ChatReaction> reactions;
  final String? systemAction;

  /// `system.actor_id` / `system.user_ids` của tin hệ thống.
  final String? systemActorId;
  final List<String> systemUserIds;
  final String? clientMessageId;
  final DateTime? createdAt;
  final DateTime? editedAt;
  final bool recalled;
  final ChatSendState sendState;

  /// Câu lỗi của lượt gửi hỏng (chỉ bong bóng [ChatSendState.failed]).
  final String? sendError;

  /// Chỉ ở kết quả tìm: đoạn ≤ 140 ký tự quanh chỗ khớp ("…" khi cắt).
  final String? snippet;

  bool get isSystem => kind == 'system';

  /// Nhật ký cuộc gọi thoại (`kind=call`, `call: {id, status, duration_s,
  /// caller_id, end_reason}`) — vẽ thành dòng nhật ký, không bong bóng.
  bool get isCall => kind == 'call';

  /// `call` của tin nhật ký cuộc gọi; null với tin khác.
  final ChatCallLog? call;

  /// Tin nhãn dán còn hiện ảnh (chưa thu hồi).
  bool get isSticker => sticker != null && !recalled;
  bool get isPending => id.isEmpty;
  bool get edited => editedAt != null;

  /// Khoá ổn định cho widget: id server, không thì id của client.
  String get key => id.isNotEmpty ? id : 'c:${clientMessageId ?? ''}';

  /// Sửa / thu hồi được: tin của tôi, chưa thu hồi, không phải tin hệ thống,
  /// trong 24 giờ.
  bool canModify(String? myId, DateTime now) =>
      !isPending &&
      !recalled &&
      !isSystem &&
      myId != null &&
      senderId == myId &&
      createdAt != null &&
      now.difference(createdAt!) <= chatEditWindow;

  String? myReactionKey(String? myId) {
    if (myId == null) return null;
    for (final r in reactions) {
      if (r.userIds.contains(myId)) return r.key;
    }
    return null;
  }

  /// Tôi đã thả cảm xúc [key] chưa (cảm xúc tự do: một người có thể ở nhiều
  /// nhóm).
  bool reactedWith(String key, String? myId) =>
      myId != null &&
      reactions.any((r) => r.key == key && r.userIds.contains(myId));

  ChatMessage copyWith({
    List<ChatReaction>? reactions,
    ChatSendState? sendState,
    String? sendError,
    String? body,
  }) => ChatMessage(
    id: id,
    roomId: roomId,
    seq: seq,
    senderId: senderId,
    senderName: senderName,
    senderAvatar: senderAvatar,
    kind: kind,
    body: body ?? this.body,
    attachments: attachments,
    sticker: sticker,
    replyTo: replyTo,
    mentions: mentions,
    mentionAll: mentionAll,
    reactions: reactions ?? this.reactions,
    systemAction: systemAction,
    systemActorId: systemActorId,
    systemUserIds: systemUserIds,
    clientMessageId: clientMessageId,
    createdAt: createdAt,
    editedAt: editedAt,
    recalled: recalled,
    sendState: sendState ?? this.sendState,
    sendError: sendError,
    call: call,
  );
}

/// Một trang tin (`GET …/messages`): seq tăng dần.
class ChatMessagePage {
  const ChatMessagePage({
    required this.messages,
    required this.hasMore,
    required this.roomSeq,
    this.hasMoreAfter = false,
  });

  final List<ChatMessage> messages;
  final bool hasMore;
  final int roomSeq;

  /// Chỉ trang `around_seq`: còn tin mới hơn trang này.
  final bool hasMoreAfter;
}

/// Một trang kết quả tìm trong phòng (`GET …/search`): mới nhất trước.
class ChatSearchPage {
  const ChatSearchPage({
    required this.messages,
    required this.hasMore,
    this.nextBeforeSeq,
  });

  final List<ChatMessage> messages;
  final bool hasMore;
  final int? nextBeforeSeq;
}

/// Một trang danh sách phòng (`GET /chat/rooms`).
class ChatRoomBatch {
  const ChatRoomBatch({
    required this.rooms,
    required this.hasMore,
    this.nextBefore,
  });

  final List<ChatRoom> rooms;
  final bool hasMore;
  final String? nextBefore;
}
