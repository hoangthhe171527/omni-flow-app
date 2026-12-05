/// Cổng I/O của gọi thoại — mọi thứ đụng plugin (micro, WebRTC, chuông, rung,
/// Cài đặt máy) đi qua các interface này để bài kiểm thay bằng bản giả, không
/// gọi plugin thật. Bản thật: `data/webrtc_call_audio.dart`.
///
/// Đợt 3 (đổ chuông khi app tắt: PushKit/CallKit, FCM ưu tiên cao +
/// full-screen intent): [SystemCallUi] + [CallIncomingBridge].
library;

import 'chat_call.dart';

/// Micro đã mở (một track âm thanh cục bộ).
abstract interface class CallMic {
  /// Tắt / bật tiếng (giữ track, chỉ thôi gửi âm).
  void setEnabled(bool enabled);

  Future<void> dispose();
}

/// Trạng thái ICE gom về ba mức máy trạng thái cần.
enum PeerLinkState { connected, disconnected, failed }

/// Tập con của `RTCPeerConnection` mà phiên dùng.
abstract interface class CallPeer {
  set onIceCandidate(void Function(Map<String, dynamic> candidate)? cb);
  set onLinkState(void Function(PeerLinkState state)? cb);

  Future<void> addMic(CallMic mic);

  /// Tạo offer + đặt làm mô tả cục bộ; trả SDP.
  Future<String> createOffer({bool iceRestart = false});

  /// Tạo answer + đặt làm mô tả cục bộ; trả SDP.
  Future<String> createAnswer();

  /// [type]: `offer` | `answer`.
  Future<void> setRemote(String type, String sdp);

  bool get hasRemote;

  Future<void> addIceCandidate(Map<String, dynamic> candidate);

  Future<void> close();
}

/// Micro + WebRTC + đường âm thanh của máy.
abstract interface class CallAudio {
  /// Hỏi quyền micro (lần đầu hệ thống hiện hộp thoại). `false` = bị từ chối.
  Future<bool> requestMicPermission();

  /// Mở micro. Ném khi không mở được (đã bị chặn, máy khác đang giữ…).
  Future<CallMic> openMic();

  CallPeer createPeer(List<ChatIceServer> iceServers);

  /// Loa ngoài / loa trong (tai nghe Bluetooth được ưu tiên khi có).
  Future<void> setSpeaker(bool on);

  /// Mở trang Cài đặt của app (bật lại quyền micro).
  Future<void> openSettings();
}

/// Kênh báo hiệu một cuộc (`private-chat.call.{id}`, whisper).
abstract interface class CallSignal {
  /// [name]: `offer` | `answer` | `ice` | `restart`.
  void send(String name, Map<String, dynamic> data);

  void leave();
}

typedef CallSignalJoin =
    CallSignal Function(
      String callId,
      void Function(String name, Map<String, dynamic> data) onSignal,
    );

enum CallRing { incoming, outgoing }

/// Chuông + rung khi app đang mở.
abstract interface class CallRinger {
  void start(CallRing kind);
  void stop();
}

/// Màn hệ thống (CallKit iOS / màn toàn màn hình Android) cho cuộc đến khi app
/// ở nền, khoá màn hoặc đã tắt — gọi thoại Đợt 3. Bộ điều phối
/// (`SystemCallCoordinator`) cài interface này; [ChatCallController] chỉ báo
/// cho nó biết cuộc đang ở đâu.
abstract interface class CallIncomingBridge {
  /// Cuộc đến vừa hiện ở màn trong app. `true` = màn hệ thống đang đổ chuông
  /// đúng cuộc này (chuông hệ thống, tôn trọng Im lặng / Không làm phiền) →
  /// controller KHÔNG phát "ting" trong app — một cuộc, một tiếng chuông.
  bool shownInApp(ChatCall call);

  /// Cuộc rời pha đổ chuông trên máy này (nhận / từ chối trong app, máy khác
  /// đã nhận): tắt màn đổ chuông hệ thống nếu còn. Cuộc đã Nhận TỪ màn hệ
  /// thống thì giữ (CallKit giữ phiên âm thanh) tới [ended].
  void dismiss(String callId);

  /// Âm thanh đã thông (WebRTC `connected`): CallKit bắt đầu đếm giờ.
  void connected(String callId);

  /// Cuộc kết thúc (mọi kết cục): đóng mọi thứ hệ thống còn giữ.
  void ended(String callId);

  /// Cuộc đã Nhận TỪ màn hệ thống: CallKit giữ phiên âm thanh → app không tự
  /// bật / cấu hình lại phiên lúc bắt đầu nói (giành phiên với CallKit làm
  /// WebRTC câm cả hai chiều).
  bool systemOwnsAudio(String callId);
}

/// Android: cho màn gọi hiện trên màn khoá. Chỉ bật khi màn gọi đang mở to
/// (che hết app) — thu nhỏ / hết cuộc thì tắt, app không lộ khi máy khoá.
abstract interface class CallLockScreen {
  Future<void> showOverLock(bool on);
}

class NoCallLockScreen implements CallLockScreen {
  const NoCallLockScreen();

  @override
  Future<void> showOverLock(bool on) async {}
}

class NoCallIncomingBridge implements CallIncomingBridge {
  const NoCallIncomingBridge();

  @override
  bool systemOwnsAudio(String callId) => false;

  @override
  bool shownInApp(ChatCall call) => false;

  @override
  void dismiss(String callId) {}

  @override
  void connected(String callId) {}

  @override
  void ended(String callId) {}
}

/// Cuộc đến để màn hệ thống vẽ. [id] = id cuộc (UUID v7 — CallKit đòi UUID).
class SystemIncomingCall {
  const SystemIncomingCall({
    required this.id,
    required this.callerName,
    required this.ringFor,
    this.roomId = '',
    this.callerId = '',
    this.callerAvatar,
    this.tenantId = '',
  });

  final String id;
  final String callerName;
  final String? callerAvatar;
  final String roomId;
  final String callerId;
  final String tenantId;

  /// Còn đổ chuông bao lâu (tới `expires_at` của máy chủ).
  final Duration ringFor;
}

/// Sự kiện từ màn hệ thống. [callId] = id cuộc.
sealed class SystemCallEvent {
  const SystemCallEvent(this.callId);
  final String callId;
}

/// Màn hệ thống vừa hiện cuộc đến (iOS: ngay khi PushKit báo CallKit).
class SystemCallShown extends SystemCallEvent {
  const SystemCallShown(super.callId);
}

class SystemCallAccepted extends SystemCallEvent {
  const SystemCallAccepted(super.callId);
}

class SystemCallDeclined extends SystemCallEvent {
  const SystemCallDeclined(super.callId);
}

/// Bấm kết thúc trên màn hệ thống (cuộc đang nói).
class SystemCallEnded extends SystemCallEvent {
  const SystemCallEnded(super.callId);
}

class SystemCallTimedOut extends SystemCallEvent {
  const SystemCallTimedOut(super.callId);
}

class SystemCallMuted extends SystemCallEvent {
  const SystemCallMuted(super.callId, this.muted);
  final bool muted;
}

/// iOS: token PushKit VoIP đổi → đăng ký lại push.
class SystemVoipTokenChanged extends SystemCallEvent {
  const SystemVoipTokenChanged() : super('');
}

/// Một cuộc màn hệ thống đang giữ (đọc lúc mở app — bấm Nhận có thể xảy ra
/// TRƯỚC khi Flutter sẵn sàng nghe sự kiện).
class SystemActiveCall {
  const SystemActiveCall(this.callId, {this.accepted = false});
  final String callId;
  final bool accepted;
}

/// Bọc plugin màn gọi hệ thống (`flutter_callkit_incoming`). Bản thật:
/// `data/callkit_system_call_ui.dart`; bài kiểm dùng bản giả.
abstract interface class SystemCallUi {
  Stream<SystemCallEvent> get events;

  Future<void> showIncoming(SystemIncomingCall call);

  /// Đóng màn / kết thúc cuộc ở phía hệ thống. Plugin có thể bắn lại
  /// [SystemCallDeclined] / [SystemCallEnded] cho chính lệnh này.
  Future<void> end(String callId);

  Future<void> connected(String callId);

  Future<List<SystemActiveCall>> activeCalls();

  /// iOS: token PushKit VoIP (hex). Android / chưa có: null hoặc rỗng.
  Future<String?> voipToken();
}

/// Không có màn hệ thống (web, bản demo, bài kiểm).
class NoSystemCallUi implements SystemCallUi {
  const NoSystemCallUi();

  @override
  Stream<SystemCallEvent> get events => const Stream.empty();

  @override
  Future<void> showIncoming(SystemIncomingCall call) async {}

  @override
  Future<void> end(String callId) async {}

  @override
  Future<void> connected(String callId) async {}

  @override
  Future<List<SystemActiveCall>> activeCalls() async => const [];

  @override
  Future<String?> voipToken() async => null;
}
