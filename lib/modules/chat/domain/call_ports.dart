/// Cổng I/O của gọi thoại — mọi thứ đụng plugin (micro, WebRTC, chuông, rung,
/// Cài đặt máy) đi qua các interface này để bài kiểm thay bằng bản giả, không
/// gọi plugin thật. Bản thật: `data/webrtc_call_audio.dart`.
///
/// Đợt 3 (đổ chuông khi app tắt: PushKit/CallKit, FCM ưu tiên cao +
/// full-screen intent) nối vào [CallIncomingBridge]; Đợt 2 không làm.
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

/// Chỗ nối Đợt 3: cuộc gọi đến khi app tắt / khoá màn (CallKit, Android
/// full-screen intent). Đợt 2 dùng [NoCallIncomingBridge].
abstract interface class CallIncomingBridge {
  /// Một cuộc đến đã hiện ở màn trong app: hệ thống tự vẽ thì đóng lại.
  void shownInApp(ChatCall call);

  /// Cuộc đã kết thúc / được nhận ở đâu đó: dọn màn hệ thống (nếu có).
  void dismiss(String callId);
}

class NoCallIncomingBridge implements CallIncomingBridge {
  const NoCallIncomingBridge();

  @override
  void shownInApp(ChatCall call) {}

  @override
  void dismiss(String callId) {}
}
