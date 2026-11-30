import 'dart:async';

import 'package:dio/dio.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/chat/data/chat_api.dart';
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
}) => {
  'id': 'm$seq',
  'room_id': room,
  'seq': seq,
  'sender_id': sender,
  'sender_name': sender == me
      ? 'Tôi'
      : (sender == lan ? 'Trần Thị Lan' : 'Phạm Văn Hùng'),
  'kind': 'text',
  'body': recalled ? '' : (body ?? 'Tin $seq'),
  'attachments': <Object>[],
  'reply_to': null,
  'mentions': <Object>[],
  'mention_all': false,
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
  List<ChatMember>? members,
}) => ChatRoom.fromJson({
  'id': id,
  'type': type,
  'name': type == 'group' ? name : null,
  'peer': type == 'direct' ? {'id': lan, 'name': 'Trần Thị Lan'} : null,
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

  @override
  Future<ChatRoom> room(String id) async {
    if (roomError != null) throw roomError!;
    return theRoom;
  }

  @override
  Future<ChatMessagePage> messages(
    String id, {
    int? beforeSeq,
    int? afterSeq,
    int limit = 30,
  }) async {
    var list = List.of(store)..sort((a, b) => a.seq.compareTo(b.seq));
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

  @override
  Future<ChatMessage> send(
    String roomId, {
    required String clientMessageId,
    String? body,
    List<String> attachmentIds = const [],
    String? replyTo,
    List<String> mentions = const [],
  }) async {
    sends.add(clientMessageId);
    final fail = failNextSend;
    if (fail != null) {
      failNextSend = null;
      throw fail;
    }
    final existing = store.where((m) => m.clientMessageId == clientMessageId);
    if (existing.isNotEmpty) return existing.first;
    final seq = store.map((m) => m.seq).fold(0, (a, b) => a > b ? a : b) + 1;
    final m = msg(seq, sender: me, body: body, clientId: clientMessageId);
    store.add(m);
    return m;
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

  @override
  Future<List<ChatPerson>> people({String? q}) async => const [
    ChatPerson(id: lan, name: 'Trần Thị Lan'),
    ChatPerson(id: hung, name: 'Phạm Văn Hùng'),
    ChatPerson(id: 'u-tuan', name: 'Lê Minh Tuấn'),
  ];

  final searches = <(String, int?)>[];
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
    int limit = 30,
  }) async {
    searches.add((q, beforeSeq));
    final hits =
        store
            .where((m) => m.body.toLowerCase().contains(q.toLowerCase()))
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
