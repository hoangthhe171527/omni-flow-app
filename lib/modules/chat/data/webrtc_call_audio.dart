import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:record/record.dart';

import '../domain/call_ports.dart';
import '../domain/chat_call.dart';

/// Bản thật của [CallAudio] trên `flutter_webrtc` (âm thanh P2P / TURN).
///
/// - Quyền micro: hỏi bằng gói `record` đã có (Android `RECORD_AUDIO`, iOS
///   `NSMicrophoneUsageDescription`) — trả `true/false` rõ ràng, khác lỗi
///   chung của `getUserMedia`.
/// - Mở Cài đặt của app: `Geolocator.openAppSettings` (gói đã có cho Chấm
///   công; mở đúng trang quyền của app trên cả hai hệ).
/// - Âm thanh bên kia phát thẳng trên máy (không cần renderer cho thoại).
class WebRtcCallAudio implements CallAudio {
  const WebRtcCallAudio();

  @override
  Future<bool> requestMicPermission() async {
    final recorder = AudioRecorder();
    try {
      return await recorder.hasPermission();
    } finally {
      unawaited(recorder.dispose());
    }
  }

  @override
  Future<CallMic> openMic() async {
    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    return _WebRtcMic(stream);
  }

  @override
  CallPeer createPeer(List<ChatIceServer> iceServers) => _WebRtcPeer(
    createPeerConnection({
      'iceServers': [for (final s in iceServers) s.toMap()],
      'sdpSemantics': 'unified-plan',
    }),
  );

  @override
  Future<void> setSpeaker(bool on) => on
      ? Helper.setSpeakerphoneOn(true)
      // Loa trong; tai nghe Bluetooth được ưu tiên khi đang nối.
      : Helper.setSpeakerphoneOnButPreferBluetooth();

  @override
  Future<void> openSettings() => Geolocator.openAppSettings();
}

class _WebRtcMic implements CallMic {
  _WebRtcMic(this.stream);

  final MediaStream stream;

  @override
  void setEnabled(bool enabled) {
    for (final t in stream.getAudioTracks()) {
      t.enabled = enabled;
    }
  }

  @override
  Future<void> dispose() async {
    for (final t in stream.getTracks()) {
      await t.stop();
    }
    await stream.dispose();
  }
}

class _WebRtcPeer implements CallPeer {
  _WebRtcPeer(Future<RTCPeerConnection> pc) : _pc = pc {
    unawaited(
      pc.then((p) {
        p.onIceCandidate = (c) {
          if (c.candidate == null || c.candidate!.isEmpty) return;
          _onIce?.call({
            'candidate': c.candidate,
            'sdpMid': c.sdpMid,
            'sdpMLineIndex': c.sdpMLineIndex,
          });
        };
        p.onIceConnectionState = (s) {
          final mapped = switch (s) {
            RTCIceConnectionState.RTCIceConnectionStateConnected ||
            RTCIceConnectionState.RTCIceConnectionStateCompleted =>
              PeerLinkState.connected,
            RTCIceConnectionState.RTCIceConnectionStateDisconnected =>
              PeerLinkState.disconnected,
            RTCIceConnectionState.RTCIceConnectionStateFailed =>
              PeerLinkState.failed,
            _ => null,
          };
          if (mapped != null) _onLink?.call(mapped);
        };
      }),
    );
  }

  final Future<RTCPeerConnection> _pc;
  void Function(Map<String, dynamic>)? _onIce;
  void Function(PeerLinkState)? _onLink;
  bool _hasRemote = false;

  @override
  set onIceCandidate(void Function(Map<String, dynamic> candidate)? cb) =>
      _onIce = cb;

  @override
  set onLinkState(void Function(PeerLinkState state)? cb) => _onLink = cb;

  @override
  Future<void> addMic(CallMic mic) async {
    final pc = await _pc;
    final stream = (mic as _WebRtcMic).stream;
    for (final t in stream.getAudioTracks()) {
      await pc.addTrack(t, stream);
    }
  }

  @override
  Future<String> createOffer({bool iceRestart = false}) async {
    final pc = await _pc;
    if (iceRestart) await pc.restartIce();
    final desc = await pc.createOffer({});
    await pc.setLocalDescription(desc);
    return desc.sdp ?? '';
  }

  @override
  Future<String> createAnswer() async {
    final pc = await _pc;
    final desc = await pc.createAnswer({});
    await pc.setLocalDescription(desc);
    return desc.sdp ?? '';
  }

  @override
  Future<void> setRemote(String type, String sdp) async {
    final pc = await _pc;
    await pc.setRemoteDescription(RTCSessionDescription(sdp, type));
    _hasRemote = true;
  }

  @override
  bool get hasRemote => _hasRemote;

  @override
  Future<void> addIceCandidate(Map<String, dynamic> c) async {
    final pc = await _pc;
    final index = c['sdpMLineIndex'];
    await pc.addCandidate(
      RTCIceCandidate(
        c['candidate'] as String?,
        c['sdpMid'] as String?,
        index is num ? index.toInt() : null,
      ),
    );
  }

  @override
  Future<void> close() async {
    final pc = await _pc;
    await pc.close();
    await pc.dispose();
  }
}
