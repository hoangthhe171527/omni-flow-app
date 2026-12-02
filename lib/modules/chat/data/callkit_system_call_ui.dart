import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';

import '../domain/call_ports.dart';

/// [SystemCallUi] thật trên `flutter_callkit_incoming` (CallKit iOS, màn toàn
/// màn hình + ConnectionService Android). Web: không có màn hệ thống.
///
/// id CallKit = id cuộc (UUID v7 của máy chủ) — iOS: AppDelegate dựng CallKit
/// từ payload PushKit với cùng `id`, nên sự kiện của cả hai đường trùng khoá.
class CallKitSystemCallUi implements SystemCallUi {
  const CallKitSystemCallUi();

  @override
  Stream<SystemCallEvent> get events => kIsWeb
      ? const Stream.empty()
      : FlutterCallkitIncoming.onEvent
            .map(systemCallEventOf)
            .where((e) => e != null)
            .cast<SystemCallEvent>();

  @override
  Future<void> showIncoming(SystemIncomingCall call) =>
      FlutterCallkitIncoming.showCallkitIncoming(callKitParamsOf(call));

  @override
  Future<void> end(String callId) => FlutterCallkitIncoming.endCall(callId);

  @override
  Future<void> connected(String callId) =>
      FlutterCallkitIncoming.setCallConnected(callId);

  @override
  Future<List<SystemActiveCall>> activeCalls() async {
    if (kIsWeb) return const [];
    final calls = await FlutterCallkitIncoming.activeCalls();
    return [
      for (final c in calls)
        SystemActiveCall(callIdOf(c), accepted: c.isAccepted),
    ];
  }

  @override
  Future<String?> voipToken() async {
    if (kIsWeb) return null;
    final token = await FlutterCallkitIncoming.getDevicePushTokenVoIP();
    return token is String && token.isNotEmpty ? token : null;
  }
}

/// Id cuộc của một màn hệ thống: `extra.call_id` (iOS PushKit, Android FCM)
/// rồi tới id CallKit (cùng giá trị).
String callIdOf(CallKitParams p) {
  final extra = p.extra?['call_id'];
  final id = extra is String && extra.isNotEmpty ? extra : p.id;
  return id.toLowerCase();
}

/// Sự kiện plugin → sự kiện màn hệ thống. Loại không dùng → null.
@visibleForTesting
SystemCallEvent? systemCallEventOf(CallEvent? e) => switch (e) {
  CallEventActionCallIncoming(:final callKitParams) => SystemCallShown(
    callIdOf(callKitParams),
  ),
  CallEventActionCallAccept(:final callKitParams) => SystemCallAccepted(
    callIdOf(callKitParams),
  ),
  CallEventActionCallDecline(:final callKitParams) => SystemCallDeclined(
    callIdOf(callKitParams),
  ),
  CallEventActionCallEnded(:final callKitParams) => SystemCallEnded(
    callIdOf(callKitParams),
  ),
  CallEventActionCallTimeout(:final id) => SystemCallTimedOut(id.toLowerCase()),
  CallEventActionCallToggleMute(:final id, :final isMuted) => SystemCallMuted(
    id.toLowerCase(),
    isMuted,
  ),
  CallEventActionDidUpdateDevicePushTokenVoip() =>
    const SystemVoipTokenChanged(),
  _ => null,
};

/// Thông số màn đổ chuông. Không hiện thông báo "cuộc gọi nhỡ" của plugin:
/// máy chủ gửi push "Cuộc gọi nhỡ" riêng (có Gọi lại) — hai cái là trùng.
@visibleForTesting
CallKitParams callKitParamsOf(SystemIncomingCall c) => CallKitParams(
  id: c.id,
  nameCaller: c.callerName,
  appName: 'Viomni',
  avatar: c.callerAvatar,
  handle: c.callerName,
  type: 0,
  duration: c.ringFor.inMilliseconds,
  missedCallNotification: const NotificationParams(
    showNotification: false,
    isShowCallback: false,
  ),
  callingNotification: const NotificationParams(
    showNotification: true,
    isShowCallback: true,
    subtitle: 'Đang gọi thoại…',
    callbackText: 'Kết thúc',
  ),
  extra: <String, dynamic>{
    'type': 'chat.call.incoming',
    'call_id': c.id,
    'room_id': c.roomId,
    'caller_id': c.callerId,
    'tenant_id': c.tenantId,
  },
  android: const AndroidParams(
    isCustomNotification: true,
    isShowLogo: false,
    // Chuông hệ thống (tôn trọng chế độ Im lặng / Không làm phiền của máy).
    ringtonePath: 'system_ringtone_default',
    backgroundColor: '#0B1426',
    actionColor: '#1D5FD1',
    textColor: '#FFFFFF',
    incomingCallNotificationChannelName: 'Cuộc gọi đến',
    missedCallNotificationChannelName: 'Cuộc gọi nhỡ',
    isShowCallID: false,
    isShowFullLockedScreen: true,
    isImportant: true,
    textAccept: 'Nhận',
    textDecline: 'Từ chối',
  ),
  ios: const IOSParams(
    handleType: 'generic',
    supportsVideo: false,
    maximumCallGroups: 1,
    maximumCallsPerCallGroup: 1,
    audioSessionMode: 'voiceChat',
    audioSessionActive: true,
    supportsDTMF: false,
    supportsHolding: false,
    supportsGrouping: false,
    supportsUngrouping: false,
    includesCallsInRecents: false,
    ringtonePath: 'system_ringtone_default',
  ),
);
