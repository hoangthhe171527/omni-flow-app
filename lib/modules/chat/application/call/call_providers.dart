import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/device/installation_id.dart';
import '../../../../security/session/session_controller.dart';
import '../../data/chat_call_api.dart';
import '../../data/webrtc_call_audio.dart';
import '../../domain/call_machine.dart';
import '../../domain/call_ports.dart';
import '../../domain/chat_call.dart';
import '../chat_providers.dart';
import '../chat_realtime.dart';
import '../chat_sounds.dart';
import 'call_controller.dart';

/// Cờ công ty `chat_call` (mặc định tắt, Cài đặt → Ứng dụng và tính năng) +
/// dùng được Nhắn tin (`chat.use`). Tắt → không có nút gọi, không nghe cuộc
/// đến.
final chatCallEnabledProvider = Provider<bool>((ref) {
  if (!ref.watch(chatPermsProvider).canUse) return false;
  return ref.watch(sessionProvider.select((s) => s.features['chat_call'])) ==
      true;
});

/// `device_id` của máy này cho gọi thoại: `app-<mã lượt cài đặt>` — cùng mã
/// với đăng ký push, ổn định qua các lần mở app (khôi phục cuộc đang nói sau
/// khi app bị tắt giữa chừng).
final chatCallDeviceIdProvider = Provider<String>(
  (ref) => 'app-${ref.watch(installationIdProvider).value}',
);

/// Micro + WebRTC + loa. Bài kiểm / bản demo ghi đè bằng bản giả.
final chatCallAudioProvider = Provider<CallAudio>(
  (ref) => const WebRtcCallAudio(),
);

/// Chuông + rung khi app đang mở. Bài kiểm ghi đè.
final chatCallRingerProvider = Provider<CallRinger>((ref) {
  final ringer = SoundCallRinger(ref.watch(chatSoundPlayerProvider));
  ref.onDispose(ringer.stop);
  return ringer;
});

/// Chỗ nối Đợt 3 (CallKit / full-screen intent). Đợt 2: không làm gì.
final chatCallIncomingBridgeProvider = Provider<CallIncomingBridge>(
  (ref) => const NoCallIncomingBridge(),
);

/// Kênh báo hiệu của một cuộc. Mặc định: whisper trên socket Reverb.
final chatCallSignalProvider = Provider<CallSignalJoin>(
  (ref) => ref.watch(chatRealtimeHubProvider).joinCall,
);

/// Trạng thái cuộc gọi từ máy chủ (`chat.call.updated`). Bản demo (không
/// socket) ghi đè bằng luồng giả.
final chatCallRemoteProvider = Provider<Stream<ChatCall>>(
  (ref) => ref.watch(chatRealtimeHubProvider).calls,
);

final chatCallProvider = StateNotifierProvider<ChatCallController, CallView>((
  ref,
) {
  final enabled = ref.watch(chatCallEnabledProvider);
  final me = ref.watch(chatMeProvider).id;
  final hub = ref.watch(chatRealtimeHubProvider);
  return ChatCallController(
    api: ref.watch(chatCallApiProvider),
    audio: ref.watch(chatCallAudioProvider),
    meId: me ?? '',
    deviceId: ref.watch(chatCallDeviceIdProvider),
    remote: ref.watch(chatCallRemoteProvider),
    resync: hub.reconnects,
    joinSignal: ref.watch(chatCallSignalProvider),
    ringer: ref.watch(chatCallRingerProvider),
    bridge: ref.watch(chatCallIncomingBridgeProvider),
    enabled: enabled && me != null,
  );
});

/// Đang có cuộc gọi trên máy này (đang gọi / đổ chuông / đang nói): vỏ app
/// giữ socket sống khi ở nền (không tạm ngắt sau 60 s).
final chatCallInProgressProvider = Provider<bool>((ref) {
  final phase = ref.watch(chatCallProvider.select((v) => v.phase));
  return phase != CallPhase.idle &&
      phase != CallPhase.ended &&
      phase != CallPhase.elsewhere;
});

/// Chuông cuộc đến: tiếng "ting" sẵn có của Nhắn tin lặp mỗi 2 s + rung (không
/// thêm tệp âm thanh). Gọi đi: không kêu (màn "Đổ chuông…" đã đủ).
class SoundCallRinger implements CallRinger {
  SoundCallRinger(this._player);

  static const every = Duration(seconds: 2);

  final ChatSoundPlayer _player;
  Timer? _timer;

  @override
  void start(CallRing kind) {
    stop();
    if (kind != CallRing.incoming) return;
    void ring() {
      unawaited(_player.play(ChatSound.incoming));
      unawaited(HapticFeedback.vibrate());
    }

    ring();
    _timer = Timer.periodic(every, (_) => ring());
  }

  @override
  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
