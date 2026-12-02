/// Gọi thoại 1-1 (Nhắn tin) — kiểu dữ liệu đúng hợp đồng API gọi thoại Đợt 1
/// (§Đối tượng Call + Bổ sung 2: `caller_device_id`). Đọc thẳng tên khoá của
/// máy chủ; không phụ thuộc Flutter (máy trạng thái thuần dùng chung).
library;

/// Trạng thái của máy chủ (`status`).
abstract final class ChatCallStatus {
  static const ringing = 'ringing';
  static const active = 'active';
  static const ended = 'ended';
  static const missed = 'missed';
  static const rejected = 'rejected';
  static const cancelled = 'cancelled';
  static const busy = 'busy';
  static const failed = 'failed';

  static const finals = {ended, missed, rejected, cancelled, busy, failed};
  static const known = {ringing, active, ...finals};

  static bool isFinal(String s) => finals.contains(s);
}

/// Một bên của cuộc gọi (`caller` / `callee`).
class ChatCallParty {
  const ChatCallParty({required this.id, required this.name, this.avatar});

  static ChatCallParty? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    if (id == null) return null;
    final avatar = json['avatar'];
    return ChatCallParty(
      id: '$id',
      name: '${json['name'] ?? ''}',
      avatar: avatar is String && avatar.isNotEmpty ? avatar : null,
    );
  }

  final String id;
  final String name;
  final String? avatar;
}

class ChatCall {
  const ChatCall({
    required this.id,
    required this.roomId,
    required this.callerId,
    required this.calleeId,
    required this.status,
    this.caller,
    this.callee,
    this.ringingAt,
    this.answeredAt,
    this.endedAt,
    this.durationS = 0,
    this.endReason,
    this.acceptedDeviceId,
    this.callerDeviceId,
    this.createdAt,
  });

  /// Null khi thiếu `id` / `status` (payload lệch hợp đồng): bỏ qua, không
  /// ném — sự kiện realtime hỏng không được làm sập màn đang mở.
  static ChatCall? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final status = json['status'];
    if (id == null || status is! String || status.isEmpty) return null;
    String? s(String k) {
      final v = json[k];
      return v == null || '$v'.isEmpty ? null : '$v';
    }

    final dur = json['duration_s'];
    return ChatCall(
      id: '$id',
      roomId: s('room_id') ?? '',
      callerId: s('caller_id') ?? '',
      calleeId: s('callee_id') ?? '',
      status: status,
      caller: ChatCallParty.fromJson(json['caller']),
      callee: ChatCallParty.fromJson(json['callee']),
      ringingAt: _date(json['ringing_at']),
      answeredAt: _date(json['answered_at']),
      endedAt: _date(json['ended_at']),
      durationS: dur is num ? dur.round() : 0,
      endReason: s('end_reason'),
      acceptedDeviceId: s('accepted_device_id'),
      callerDeviceId: s('caller_device_id'),
      createdAt: _date(json['created_at']),
    );
  }

  final String id;
  final String roomId;
  final String callerId;
  final String calleeId;
  final ChatCallParty? caller;
  final ChatCallParty? callee;
  final String status;
  final DateTime? ringingAt;
  final DateTime? answeredAt;
  final DateTime? endedAt;
  final int durationS;
  final String? endReason;
  final String? acceptedDeviceId;
  final String? callerDeviceId;
  final DateTime? createdAt;

  bool get isFinal => ChatCallStatus.isFinal(status);
}

DateTime? _date(Object? v) =>
    v is String && v.isNotEmpty ? DateTime.tryParse(v) : null;

/// `call` của tin `kind=call` và của `last_message` (§Nhật ký, Bổ sung 1).
class ChatCallLog {
  const ChatCallLog({
    required this.id,
    required this.status,
    required this.callerId,
    this.durationS = 0,
    this.endReason,
  });

  static ChatCallLog? fromJson(Object? json) {
    if (json is! Map) return null;
    final dur = json['duration_s'];
    final reason = json['end_reason'];
    return ChatCallLog(
      id: '${json['id'] ?? ''}',
      status: '${json['status'] ?? ''}',
      callerId: '${json['caller_id'] ?? ''}',
      durationS: dur is num ? dur.round() : 0,
      endReason: reason == null || '$reason'.isEmpty ? null : '$reason',
    );
  }

  final String id;
  final String status;
  final String callerId;
  final int durationS;
  final String? endReason;
}

/// Một máy chủ ICE (`GET /chat/calls/ice`).
class ChatIceServer {
  const ChatIceServer({required this.urls, this.username, this.credential});

  static ChatIceServer? fromJson(Object? json) {
    if (json is! Map) return null;
    final raw = json['urls'];
    final urls = raw is List
        ? [for (final u in raw) '$u']
        : raw is String
        ? [raw]
        : const <String>[];
    if (urls.isEmpty) return null;
    final user = json['username'];
    final cred = json['credential'];
    return ChatIceServer(
      urls: urls,
      username: user is String ? user : null,
      credential: cred is String ? cred : null,
    );
  }

  final List<String> urls;
  final String? username;
  final String? credential;

  /// Dạng `RTCConfiguration.iceServers[]`.
  Map<String, dynamic> toMap() => {
    'urls': urls,
    'username': ?username,
    'credential': ?credential,
  };
}

/// STUN công khai khi `/ice` lỗi (hợp đồng: chưa cấu hình TURN → chỉ STUN).
const fallbackIceServers = [
  ChatIceServer(urls: ['stun:stun.cloudflare.com:3478']),
];

/// Mã lỗi API (`{message, code}`) client phân biệt khi gọi / nhận.
enum ChatCallError {
  busy,
  selfBusy,
  notDirect,
  featureOff,
  forbidden,
  rateLimited,
  answeredElsewhere,
  notRinging,
  notMember,
  failed,
}
