import 'dart:async';

import '../../domain/chat_call.dart';
import '../../domain/call_ports.dart';

/// Đường âm thanh WebRTC của một cuộc gọi — cùng giao thức whisper với web
/// `rtc.ts`: chỉ người GỌI tạo offer (không va SDP); ICE gom ~100 ms rồi gửi
/// một gói; offer gửi lại mỗi 2 s tới khi có answer (whisper tới trước khi
/// bên kia ký kênh thì mất); mọi whisper mang `from_device`, của máy khác
/// máy đang nói chuyện thì bỏ.
class RtcSession {
  RtcSession({
    required this.caller,
    required this.deviceId,
    required this.iceServers,
    required this.mic,
    required this.audio,
    required this.send,
    required this.onState,
    String? peerDevice,
  }) : _peerDevice = peerDevice {
    _pc = _build();
  }

  static const iceBatch = Duration(milliseconds: 100);
  static const offerRetry = Duration(seconds: 2);

  /// ~20 s: máy nhận từ CallKit có thể mất tới ~10 s mới ký được kênh
  /// (socket tạm ngắt / chết lặng phải nối lại).
  static const offerRetryMax = 10;

  /// Người gọi (tạo offer) hay người nhận (trả answer).
  final bool caller;
  final String deviceId;
  final List<ChatIceServer> iceServers;
  final CallMic mic;
  final CallAudio audio;
  final void Function(String name, Map<String, dynamic> data) send;
  final void Function(PeerLinkState state) onState;

  late CallPeer _pc;
  Future<void>? _micAdded;
  final _pendingIce = <Map<String, dynamic>>[];

  /// Mọi ICE cục bộ của kết nối hiện tại. Whisper chỉ tới người ĐANG ở kênh:
  /// bên kia ký kênh muộn (nhận từ CallKit) thì mất gói ICE đầu → người gọi
  /// gửi lại cả danh sách khi có answer (lúc đó chắc chắn bên kia đã ở kênh).
  final _localIce = <Map<String, dynamic>>[];
  final _remoteQueue = <Map<String, dynamic>>[];
  Timer? _iceTimer;
  Timer? _offerTimer;
  int _offerTries = 0;
  bool _answered = false;
  String? _lastOfferSdp;
  String? _peerDevice;
  bool _closed = false;

  bool get _caller => caller;

  CallPeer _build() {
    final pc = audio.createPeer(iceServers);
    _localIce.clear();
    _micAdded = pc.addMic(mic);
    pc.onIceCandidate = (c) {
      if (_closed || !identical(pc, _pc)) return;
      _localIce.add(c);
      _pendingIce.add(c);
      _iceTimer ??= Timer(iceBatch, _flushIce);
    };
    pc.onLinkState = (s) {
      if (_closed || !identical(pc, _pc)) return;
      onState(s);
    };
    return pc;
  }

  void _flushIce() {
    _iceTimer = null;
    if (_closed || _pendingIce.isEmpty) return;
    final candidates = List<Map<String, dynamic>>.of(_pendingIce);
    _pendingIce.clear();
    send('ice', {'candidates': candidates, 'from_device': deviceId});
  }

  /// Người gọi: tạo offer (lặp lại tới khi có answer).
  Future<void> offer({bool iceRestart = false}) async {
    if (!_caller || _closed) return;
    await _micAdded;
    // ICE restart đổi ufrag: ứng viên cũ vô dụng, chỉ gửi lại bộ mới.
    if (iceRestart) _localIce.clear();
    final sdp = await _pc.createOffer(iceRestart: iceRestart);
    if (_closed) return;
    _answered = false;
    _offerTries = 0;
    final name = iceRestart ? 'restart' : 'offer';
    void sendOnce() {
      if (_closed || _answered) return;
      send(name, {'sdp': sdp, 'from_device': deviceId});
      _offerTries++;
      if (_offerTries < offerRetryMax) {
        _offerTimer = Timer(offerRetry, sendOnce);
      }
    }

    _offerTimer?.cancel();
    sendOnce();
  }

  Future<void> restart() => offer(iceRestart: true);

  /// Whisper tới. Bỏ qua: của chính mình, của máy không phải máy đang nói.
  Future<void> handle(String name, Map<String, dynamic> data) async {
    if (_closed) return;
    final from = data['from_device'];
    if (from is! String || from.isEmpty || from == deviceId) return;
    if (!_caller && (name == 'offer' || name == 'restart')) {
      // Người nhận khoá theo máy gọi đầu tiên gửi offer.
      if (_peerDevice != null && from != _peerDevice) return;
      _peerDevice = from;
    } else if (_peerDevice != null && from != _peerDevice) {
      return;
    }

    switch (name) {
      case 'offer':
      case 'restart':
        final sdp = data['sdp'];
        if (_caller || sdp is! String) return;
        if (sdp == _lastOfferSdp) return; // offer gửi lặp
        _lastOfferSdp = sdp;
        await _micAdded;
        try {
          await _pc.setRemote('offer', sdp);
        } on Object {
          // Bên gọi dựng lại kết nối (mở lại app): chứng chỉ DTLS đổi → cần
          // kết nối mới.
          unawaited(_pc.close());
          _pc = _build();
          await _micAdded;
          await _pc.setRemote('offer', sdp);
        }
        await _drainRemoteIce();
        final answer = await _pc.createAnswer();
        if (_closed) return;
        send('answer', {'sdp': answer, 'from_device': deviceId});
      case 'answer':
        final sdp = data['sdp'];
        if (!_caller || sdp is! String || _answered) return;
        _answered = true;
        _offerTimer?.cancel();
        _offerTimer = null;
        _peerDevice ??= from;
        await _pc.setRemote('answer', sdp);
        await _drainRemoteIce();
        _resendLocalIce();
      case 'ice':
        final list = data['candidates'];
        if (list is! List) return;
        for (final c in list) {
          if (c is! Map) continue;
          final cand = c.cast<String, dynamic>();
          if (!_pc.hasRemote) {
            _remoteQueue.add(cand);
          } else {
            await _pc.addIceCandidate(cand).catchError((_) {});
          }
        }
    }
  }

  /// Gửi lại mọi ICE đã gom (gói đang chờ gom cũng nằm trong đó). Bên kia
  /// thêm trùng ứng viên là vô hại.
  void _resendLocalIce() {
    if (_closed || _localIce.isEmpty) return;
    _iceTimer?.cancel();
    _iceTimer = null;
    _pendingIce.clear();
    send('ice', {
      'candidates': List<Map<String, dynamic>>.of(_localIce),
      'from_device': deviceId,
    });
  }

  Future<void> _drainRemoteIce() async {
    final queued = List<Map<String, dynamic>>.of(_remoteQueue);
    _remoteQueue.clear();
    for (final c in queued) {
      await _pc.addIceCandidate(c).catchError((_) {});
    }
  }

  void setMuted(bool muted) => mic.setEnabled(!muted);

  void close() {
    if (_closed) return;
    _closed = true;
    _iceTimer?.cancel();
    _offerTimer?.cancel();
    unawaited(_pc.close().catchError((_) {}));
  }
}
