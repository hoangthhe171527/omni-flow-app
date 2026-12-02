/// Push đổ chuông gọi thoại (Đợt 3, hợp đồng API #192) — Android FCM
/// data-only, mọi giá trị là chuỗi:
///
///  - `chat.call.incoming`: `tenant_id, call_id, room_id, caller_id,
///    caller_name, caller_avatar, created_at, expires_at` (giây Unix).
///  - `chat.call.ended`: `tenant_id, call_id, room_id, status, end_reason,
///    accepted_device_id`.
///
/// Thuần Dart (chạy cả trong isolate nền của FCM).
library;

import 'call_ports.dart';

sealed class ChatCallPush {
  const ChatCallPush({required this.callId, required this.tenantId});

  static const incomingType = 'chat.call.incoming';
  static const endedType = 'chat.call.ended';

  final String callId;
  final String tenantId;

  /// `true` khi [data] là push gọi thoại (kể cả sai dạng) — nơi hiện thông
  /// báo tin nhắn bỏ qua nó, không vẽ "Tin nhắn mới" cho một gói dữ liệu.
  static bool isCallType(Map<String, dynamic> data) {
    final t = data['type'];
    return t == incomingType || t == endedType;
  }

  /// Thiếu `call_id` hoặc sai `type` → null.
  static ChatCallPush? tryParse(Map<String, dynamic> data) {
    String str(String k) => data[k]?.toString().trim() ?? '';
    final id = str('call_id');
    if (id.isEmpty) return null;
    switch (data['type']) {
      case incomingType:
        final expires = int.tryParse(str('expires_at'));
        final avatar = str('caller_avatar');
        return IncomingCallPush(
          callId: id,
          tenantId: str('tenant_id'),
          roomId: str('room_id'),
          callerId: str('caller_id'),
          callerName: str('caller_name').isEmpty
              ? 'Viomni'
              : str('caller_name'),
          callerAvatar: avatar.isEmpty ? null : avatar,
          expiresAt: expires == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(expires * 1000),
        );
      case endedType:
        final accepted = str('accepted_device_id');
        return EndedCallPush(
          callId: id,
          tenantId: str('tenant_id'),
          status: str('status'),
          acceptedDeviceId: accepted.isEmpty ? null : accepted,
        );
    }
    return null;
  }
}

class IncomingCallPush extends ChatCallPush {
  const IncomingCallPush({
    required super.callId,
    required super.tenantId,
    required this.roomId,
    required this.callerId,
    required this.callerName,
    this.callerAvatar,
    this.expiresAt,
  });

  /// Đổ chuông tối đa 45 s (hợp đồng gọi thoại Đợt 1).
  static const maxRing = Duration(seconds: 45);

  final String roomId;
  final String callerId;
  final String callerName;
  final String? callerAvatar;

  /// Lúc hết đổ chuông theo máy chủ; null → [maxRing] kể từ lúc nhận.
  final DateTime? expiresAt;

  /// Còn đổ chuông bao lâu; `null` = đã quá hạn (push tới muộn) → không hiện.
  Duration? ringFor(DateTime now) {
    final end = expiresAt;
    if (end == null) return maxRing;
    final left = end.difference(now);
    if (left < const Duration(seconds: 1)) return null;
    return left > maxRing ? maxRing : left;
  }

  SystemIncomingCall toSystem(Duration ringFor) => SystemIncomingCall(
    id: callId,
    callerName: callerName,
    callerAvatar: callerAvatar,
    roomId: roomId,
    callerId: callerId,
    tenantId: tenantId,
    ringFor: ringFor,
  );
}

class EndedCallPush extends ChatCallPush {
  const EndedCallPush({
    required super.callId,
    required super.tenantId,
    required this.status,
    this.acceptedDeviceId,
  });

  /// `active` (đã có máy nhận) | `rejected` | `cancelled` | `missed`.
  final String status;
  final String? acceptedDeviceId;
}
