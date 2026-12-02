import 'dart:async';

import 'package:dio/dio.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/chat/data/chat_api.dart';
import 'package:omni_app/modules/chat/domain/chat_media.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';

const me = 'u-me';
const lan = 'u-lan';
const hung = 'u-hung';

Map<String, dynamic> msgJson(
  int seq, {
  String sender = lan,
  String? body,
  String? clientId,
  String room = 'r1',
  bool recalled = false,
  DateTime? at,
  List<Map<String, dynamic>> reactions = const [],
  String kind = 'text',
  Map<String, String>? sticker,
  List<String> mentions = const [],
  bool mentionAll = false,
}) => {
  'id': 'm$seq',
  'room_id': room,
  'seq': seq,
  'sender_id': sender,
  'sender_name': sender == me
      ? 'Tôi'
      : (sender == lan ? 'Trần Thị Lan' : 'Phạm Văn Hùng'),
  'kind': sticker != null ? 'sticker' : kind,
  'body': recalled || sticker != null ? '' : (body ?? 'Tin $seq'),
  'attachments': <Object>[],
  'sticker': recalled ? null : sticker,
  'reply_to': null,
  'mentions': mentions,
  'mention_all': mentionAll,
  'reactions': reactions,
  'system': null,
  'client_message_id': clientId,
  'created_at': (at ?? DateTime.now().toUtc()).toIso8601String(),
  'edited_at': null,
  'recalled': recalled,
};

ChatMessage msg(
  int seq, {
  String sender = lan,
  String? body,
  String? clientId,
  String room = 'r1',
  DateTime? at,
}) => ChatMessage.fromJson(
  msgJson(
    seq,
    sender: sender,
    body: body,
    clientId: clientId,
    room: room,
    at: at,
  ),
);

ChatRoom roomOf({
  String id = 'r1',
  String type = 'group',
  String name = 'Xưởng lên dây',
  int seq = 3,
  int lastRead = 3,
  bool left = false,
  bool pinned = false,
  bool muted = false,
  String? background,
  List<ChatMember>? members,
  bool peerOnline = false,
  DateTime? peerSeen,
}) => ChatRoom.fromJson({
  'id': id,
  'type': type,
  'name': type == 'group' ? name : null,
  'peer': type == 'direct'
      ? {
          'id': lan,
          'name': 'Trần Thị Lan',
          'online': peerOnline,
          'last_seen_at': peerSeen?.toUtc().toIso8601String(),
        }
      : null,
  'seq': seq,
  'last_read_seq': lastRead,
  'unread': seq - lastRead,
  'last_message': {
    'id': 'm$seq',
    'sender_id': lan,
    'sender_name': 'Trần Thị Lan',
    'kind': 'text',
    'preview': 'Tin $seq',
    'recalled': false,
    'at': DateTime.now().toUtc().toIso8601String(),
  },
  'last_message_at': DateTime.now().toUtc().toIso8601String(),
  'my_role': 'owner',
  'muted': muted,
  'pinned': pinned,
  'pinned_at': pinned ? DateTime.now().toUtc().toIso8601String() : null,
  'left': left,
  'my_background': background,
  'member_count': 3,
  'members': [
    for (final m
        in members ??
            const [
              ChatMember(
                userId: me,
                name: 'Tôi',
                role: 'owner',
                lastReadSeq: 3,
              ),
              ChatMember(
                userId: lan,
                name: 'Trần Thị Lan',
                role: 'member',
                lastReadSeq: 3,
              ),
              ChatMember(
                userId: hung,
                name: 'Phạm Văn Hùng',
                role: 'member',
                lastReadSeq: 1,
              ),
            ])
      {
        'user_id': m.userId,
        'name': m.name,
        'role': m.role,
        'last_read_seq': m.lastReadSeq,
        'last_read_at': m.lastReadAt?.toUtc().toIso8601String(),
      },
  ],
});

/// API Nhắn tin giả: tin trong bộ nhớ theo seq, ghi lại mọi lượt gọi.
class FakeChatApi extends ChatApi {
  FakeChatApi({ChatRoom? room, List<ChatMessage>? messages})
    : theRoom = room ?? roomOf(),
      store = messages ?? [msg(1), msg(2), msg(3)],
      super(ApiClient(Dio()));

  ChatRoom theRoom;
  final List<ChatMessage> store;
  List<ChatRoom> roomList = [];
  Object? roomsError;
  Object? roomError;

  /// Có thì danh sách phòng chờ tới khi hoàn tất (trạng thái đang tải).
  Completer<void>? roomsGate;

  /// Trang đầu (không before/after) chỉ trả N tin mới nhất.
  int? latestLimit;

  /// Lượt gửi kế tiếp ném lỗi này (rồi xoá).
  AppException? failNextSend;
  final sends = <String>[];

  /// Nhãn dán của từng lượt gửi (null = tin thường).
  final sentStickers = <ChatStickerRef?>[];

  /// (id tin, khoá, bật/gỡ) của từng lượt thả cảm xúc.
  final reacts = <(String, String, bool)>[];

  /// Lượt thả cảm xúc kế tiếp ném lỗi này (rồi xoá).
  AppException? failNextReact;
  final afterCalls = <int>[];
  final beforeCalls = <int>[];
  final reads = <int>[];
  int unread = 0;
  int unreadCalls = 0;
  final pinned = <String, bool>{};

  @override
  Future<ChatRoomBatch> rooms({String? before, int limit = 30}) async {
    final gate = roomsGate;
    if (gate != null) await gate.future;
    if (roomsError != null) throw roomsError!;
    return ChatRoomBatch(rooms: roomList, hasMore: false);
  }

  /// Số lượt đọc chi tiết phòng.
  int roomCalls = 0;

  @override
  Future<ChatRoom> room(String id) async {
    roomCalls++;
    if (roomError != null) throw roomError!;
    return theRoom;
  }

  /// Mã nền của từng lượt `PATCH /me {background}`.
  final backgrounds = <String?>[];

  /// Có thì lượt đổi nền chờ tới khi hoàn tất (kiểm lạc quan).
  Completer<void>? backgroundGate;

  /// Lượt đổi nền kế tiếp ném lỗi này (rồi xoá).
  AppException? failBackground;

  @override
  Future<String?> setBackground(String id, String? code) async {
    backgrounds.add(code);
    final gate = backgroundGate;
    if (gate != null) await gate.future;
    final fail = failBackground;
    if (fail != null) {
      failBackground = null;
      throw fail;
    }
    return code;
  }

  @override
  Future<ChatMessagePage> messages(
    String id, {
    int? beforeSeq,
    int? afterSeq,
    int? aroundSeq,
    int limit = 30,
  }) async {
    var list = List.of(store)..sort((a, b) => a.seq.compareTo(b.seq));
    if (aroundSeq != null) {
      aroundCalls.add(aroundSeq);
      final older = list.where((m) => m.seq <= aroundSeq).toList();
      final newer = list.where((m) => m.seq > aroundSeq).toList();
      final half = (limit + 1) ~/ 2;
      final a = older.skip(older.length > half ? older.length - half : 0);
      final b = newer.take(limit - a.length).toList();
      return ChatMessagePage(
        messages: [...a, ...b],
        hasMore: older.length > half,
        hasMoreAfter: newer.length > b.length,
        roomSeq: list.isEmpty ? 0 : list.last.seq,
      );
    }
    final latest = latestLimit;
    if (afterSeq == null && beforeSeq == null && latest != null) {
      return ChatMessagePage(
        messages: list.skip(list.length - latest).toList(),
        hasMore: list.length > latest,
        roomSeq: list.last.seq,
      );
    }
    if (afterSeq != null) {
      afterCalls.add(afterSeq);
      list = list.where((m) => m.seq > afterSeq).toList();
    } else if (beforeSeq != null) {
      beforeCalls.add(beforeSeq);
      list = list.where((m) => m.seq < beforeSeq).toList();
    }
    return ChatMessagePage(
      messages: list,
      hasMore: false,
      roomSeq: store.isEmpty
          ? 0
          : store.map((m) => m.seq).reduce((a, b) => a > b ? a : b),
    );
  }

  /// Đường dẫn đã tải lên (theo thứ tự gọi).
  final uploads = <String>[];

  /// Tệp nằm trong đây: lượt tải KẾ TIẾP của nó ném lỗi (rồi bỏ khỏi tập).
  final failUploadOnce = <String>{};

  /// attachmentIds của lượt gửi cuối.
  List<String> lastAttachmentIds = const [];

  @override
  Future<ChatAttachment> upload(
    String roomId, {
    required String path,
    required String name,
    void Function(int sent, int total)? onProgress,
  }) async {
    uploads.add(path);
    onProgress?.call(50, 100);
    if (failUploadOnce.remove(path)) {
      throw const NetworkException('Mất mạng.');
    }
    onProgress?.call(100, 100);
    return ChatAttachment(
      id: 'att-$path',
      name: name,
      url: 'https://cdn.test/$name',
      type: 'image',
      mime: 'image/jpeg',
      size: 1,
    );
  }

  @override
  Future<ChatMessage> send(
    String roomId, {
    required String clientMessageId,
    String? body,
    List<String> attachmentIds = const [],
    String? replyTo,
    List<String> mentions = const [],
    ChatStickerRef? sticker,
  }) async {
    sends.add(clientMessageId);
    sentStickers.add(sticker);
    lastAttachmentIds = attachmentIds;
    final fail = failNextSend;
    if (fail != null) {
      failNextSend = null;
      throw fail;
    }
    final existing = store.where((m) => m.clientMessageId == clientMessageId);
    if (existing.isNotEmpty) return existing.first;
    final seq = store.map((m) => m.seq).fold(0, (a, b) => a > b ? a : b) + 1;
    final m = ChatMessage.fromJson(
      msgJson(
        seq,
        sender: me,
        body: body,
        clientId: clientMessageId,
        sticker: sticker?.toJson(),
      ),
    );
    store.add(m);
    return m;
  }

  @override
  Future<ChatMessage> react(
    String messageId,
    String key, {
    required bool on,
  }) async {
    reacts.add((messageId, key, on));
    final fail = failNextReact;
    if (fail != null) {
      failNextReact = null;
      throw fail;
    }
    final i = store.indexWhere((m) => m.id == messageId);
    final m = store[i];
    final reactions = [
      for (final r in m.reactions)
        ChatReaction(
          key: r.key,
          emoji: r.emoji,
          userIds: [
            for (final u in r.userIds)
              if (u != me) u,
          ],
        ),
    ];
    if (on) {
      final hit = reactions.indexWhere((r) => r.key == key);
      if (hit < 0) {
        reactions.add(
          ChatReaction(
            key: key,
            emoji: ChatReactions.emojiOf(key),
            userIds: const [me],
          ),
        );
      } else {
        reactions[hit] = ChatReaction(
          key: key,
          emoji: reactions[hit].emoji,
          userIds: [...reactions[hit].userIds, me],
        );
      }
    }
    final next = m.copyWith(
      reactions: reactions.where((r) => r.userIds.isNotEmpty).toList(),
    );
    store[i] = next;
    return next;
  }

  @override
  Future<int> markRead(String id, int seq) async {
    reads.add(seq);
    return seq;
  }

  @override
  Future<int> unreadCount() async {
    unreadCalls++;
    return unread;
  }

  @override
  Future<ChatRoom> updateMe(
    String id, {
    bool? pinned,
    DateTime? mutedUntil,
    bool unmute = false,
  }) async {
    if (pinned != null) this.pinned[id] = pinned;
    return roomOf(id: id, pinned: pinned ?? false);
  }

  /// Người của `/chat/people`; null = ba người mặc định, không dấu hoạt động.
  List<ChatPerson>? peopleList;

  @override
  Future<List<ChatPerson>> people({String? q}) async =>
      peopleList ??
      const [
        ChatPerson(id: lan, name: 'Trần Thị Lan'),
        ChatPerson(id: hung, name: 'Phạm Văn Hùng'),
        ChatPerson(id: 'u-tuan', name: 'Lê Minh Tuấn'),
      ];

  // ---- Ai đang hoạt động (§8) ----
  bool presenceVisible = true;

  /// Ném ở `/chat/me` (NotFoundException = API cũ).
  AppException? presenceError;
  AppException? failNextSetPresence;
  int pings = 0;
  int aways = 0;
  final presenceSets = <bool>[];
  final directOpens = <String>[];

  @override
  Future<bool> showPresence() async {
    final e = presenceError;
    if (e != null) throw e;
    return presenceVisible;
  }

  @override
  Future<bool> setShowPresence(bool value) async {
    presenceSets.add(value);
    final fail = failNextSetPresence;
    if (fail != null) {
      failNextSetPresence = null;
      throw fail;
    }
    return presenceVisible = value;
  }

  @override
  Future<bool> presencePing() async {
    pings++;
    final e = presenceError;
    if (e != null) throw e;
    return true;
  }

  @override
  Future<bool> presenceAway() async {
    aways++;
    return true;
  }

  @override
  Future<ChatRoom> openDirect(String userId) async {
    directOpens.add(userId);
    return roomOf(id: 'dm-$userId', type: 'direct');
  }

  final searches = <(String, int?)>[];

  /// (người gửi, loại) của từng lượt tìm.
  final searchFilters = <(String?, String?)>[];
  final aroundCalls = <int>[];

  /// Lượt tìm kế tiếp ném lỗi này (rồi xoá).
  AppException? failNextSearch;
  final removed = <String>[];
  final owners = <String>[];

  /// Trang tìm: tin chứa q (không phân biệt hoa thường), mới nhất trước,
  /// mỗi trang [searchPageSize] tin.
  int searchPageSize = 30;

  @override
  Future<ChatSearchPage> search(
    String id,
    String q, {
    int? beforeSeq,
    String? sender,
    String? kind,
    int limit = 30,
  }) async {
    searches.add((q, beforeSeq));
    searchFilters.add((sender, kind));
    final fail = failNextSearch;
    if (fail != null) {
      failNextSearch = null;
      throw fail;
    }
    final hits =
        store
            .where((m) => m.body.toLowerCase().contains(q.toLowerCase()))
            .where((m) => sender == null || m.senderId == sender)
            .where((m) => kind == null || m.attachments.isNotEmpty)
            .where((m) => beforeSeq == null || m.seq < beforeSeq)
            .toList()
          ..sort((a, b) => b.seq.compareTo(a.seq));
    final page = hits.take(searchPageSize).toList();
    final more = hits.length > page.length;
    return ChatSearchPage(
      messages: page,
      hasMore: more,
      nextBeforeSeq: more ? page.last.seq : null,
    );
  }

  // ---- Ảnh, tệp, liên kết (`/media`) ----
  /// JSON phần tử theo loại (như API); chưa đặt = trống.
  final mediaJson = <ChatMediaKind, List<Map<String, dynamic>>>{};

  /// Số TIN mỗi trang (API đếm theo tin).
  int mediaPageSize = 60;

  /// (loại, before, q, limit) của từng lượt.
  final mediaCalls = <(ChatMediaKind, int?, String?, int)>[];

  /// Ném ở mọi lượt `/media` (tới khi xoá).
  AppException? mediaError;

  @override
  Future<ChatMediaBatch> media(
    String id, {
    required ChatMediaKind kind,
    int? before,
    String? q,
    int limit = 60,
  }) async {
    mediaCalls.add((kind, before, q, limit));
    final e = mediaError;
    if (e != null) throw e;
    final needle = (q ?? '').toLowerCase();
    final rows =
        (mediaJson[kind] ?? const [])
            .where((j) => before == null || (j['seq'] as int) < before)
            .where((j) {
              if (needle.isEmpty || kind == ChatMediaKind.image) return true;
              final a = j['attachment'] as Map?;
              final l = j['link'] as Map?;
              return '${a?['name'] ?? l?['url']}'.toLowerCase().contains(
                needle,
              );
            })
            .toList()
          ..sort((a, b) => (b['seq'] as int).compareTo(a['seq'] as int));
    final seqs = <int>[];
    for (final r in rows) {
      final s = r['seq'] as int;
      if (!seqs.contains(s)) seqs.add(s);
    }
    final n = limit < mediaPageSize ? limit : mediaPageSize;
    final take = seqs.take(n).toSet();
    return ChatMediaBatch(
      items: [
        for (final r in rows)
          if (take.contains(r['seq'])) ChatMediaItem.fromJson(r),
      ],
      nextBefore: seqs.length > n ? seqs[n - 1] : null,
    );
  }

  final photos = <String>[];
  int photoRemovals = 0;

  /// Lượt tải ảnh nhóm kế tiếp ném lỗi này.
  AppException? failPhoto;

  @override
  Future<ChatRoom> uploadAvatar(String id, String path) async {
    final fail = failPhoto;
    if (fail != null) {
      failPhoto = null;
      throw fail;
    }
    photos.add(path);
    return theRoom;
  }

  @override
  Future<ChatRoom> removeAvatar(String id) async {
    photoRemovals++;
    return theRoom;
  }

  @override
  Future<ChatRoom> removeMember(String id, String userId) async {
    removed.add(userId);
    return theRoom;
  }

  @override
  Future<ChatRoom> transferOwner(String id, String userId) async {
    owners.add(userId);
    return theRoom;
  }
}
