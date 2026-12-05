import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/call_ports.dart';
import '../../domain/chat_call.dart';
import '../../domain/chat_call_push.dart';
import 'call_controller.dart';

/// Nối màn gọi HỆ THỐNG (CallKit iOS, màn toàn màn hình Android — gọi thoại
/// Đợt 3) với [ChatCallController] của Đợt 2. Luật một màn đổ chuông:
///
///  - App ĐANG MỞ (tiền cảnh): màn đến trong app (socket Reverb) là màn duy
///    nhất. iOS vẫn nhận push VoIP (máy chủ luôn gửi) và PHẢI báo CallKit —
///    nên báo rồi đóng ngay (lặng, không từ chối). Android: push FCM của cuộc
///    gọi ở tiền cảnh không vẽ gì, chỉ nhắc controller hỏi lại `/active`.
///  - App ở NỀN / khoá màn / đã tắt: màn hệ thống đổ chuông (chuông hệ thống,
///    tôn trọng Im lặng). Controller có nhận cuộc qua socket cũng không "ting".
///
/// Bấm Nhận / Từ chối / Kết thúc ở màn hệ thống → đúng lệnh REST qua
/// controller (cùng máy trạng thái, cùng màn gọi, cùng WebRTC của Đợt 2).
class SystemCallCoordinator implements CallIncomingBridge {
  SystemCallCoordinator({
    required SystemCallUi ui,
    required ChatCallController? Function() controller,
    required bool Function() inForeground,
  }) : _ui = ui,
       _controller = controller,
       _inForeground = inForeground;

  final SystemCallUi _ui;
  final ChatCallController? Function() _controller;
  final bool Function() _inForeground;
  final _voip = StreamController<void>.broadcast();

  /// iOS: token PushKit VoIP đổi → module Thông báo đăng ký lại push.
  Stream<void> get voipTokenChanges => _voip.stream;

  /// Màn hệ thống đang đổ chuông (chưa nhận).
  final _ringing = <String>{};

  /// Đã Nhận từ màn hệ thống: CallKit giữ phiên âm thanh tới khi kết thúc.
  final _accepted = <String>{};

  /// Tự đóng: plugin bắn lại Từ chối / Kết thúc cho chính lệnh của mình —
  /// bỏ qua, không gửi `reject` oan cho cuộc người dùng đang nhìn trong app.
  final _selfEnded = <String>{};

  /// Sự kiện tới khi chưa có controller (chưa đăng nhập xong / cờ chưa đọc).
  final _pending = <SystemCallEvent>[];

  StreamSubscription<SystemCallEvent>? _sub;
  bool _synced = false;

  void start() {
    _sub ??= _ui.events.listen(
      (e) => unawaited(_onEvent(e)),
      onError: (Object _) {},
    );
  }

  /// Controller sẵn sàng (đăng nhập + cờ `chat_call`): xả sự kiện chờ, rồi
  /// đọc các cuộc màn hệ thống đang giữ — bấm Nhận trước khi Flutter kịp nghe
  /// (mở app từ trạng thái tắt) chỉ còn thấy được ở đây.
  Future<void> ready() async {
    if (_controller() == null) return;
    final pending = List.of(_pending);
    _pending.clear();
    for (final e in pending) {
      await _onEvent(e);
    }
    if (_synced) return;
    _synced = true;
    await syncWithSystem();
  }

  Future<void> syncWithSystem() async {
    final List<SystemActiveCall> calls;
    try {
      calls = await _ui.activeCalls();
    } on Object {
      return;
    }
    for (final c in calls) {
      if (c.callId.isEmpty) continue;
      if (c.accepted) {
        if (_accepted.contains(c.callId)) continue;
        await _accept(c.callId);
      } else if (!_ringing.contains(c.callId)) {
        await _shown(c.callId);
      }
    }
  }

  /// Push FCM của cuộc gọi tới lúc app ở tiền cảnh (Android): không vẽ gì.
  void onForegroundPush(ChatCallPush push) {
    switch (push) {
      case IncomingCallPush():
        // Socket có thể chậm / đứt: hỏi lại để màn trong app hiện.
        unawaited(_controller()?.restore());
      case EndedCallPush():
        dismiss(push.callId);
    }
  }

  void dispose() {
    unawaited(_sub?.cancel());
    _sub = null;
    unawaited(_voip.close());
  }

  // ---------- CallIncomingBridge (controller gọi) ----------

  @override
  bool shownInApp(ChatCall call) {
    if (!_ringing.contains(call.id)) return false;
    if (_inForeground()) {
      // Đang nhìn app: màn trong app thay màn hệ thống.
      _endQuiet(call.id);
      return false;
    }
    return true;
  }

  @override
  void dismiss(String callId) {
    if (_accepted.contains(callId)) return;
    if (_ringing.contains(callId)) _endQuiet(callId);
  }

  @override
  void connected(String callId) {
    if (_accepted.contains(callId)) {
      unawaited(_ui.connected(callId).catchError((Object _) {}));
    }
  }

  @override
  bool systemOwnsAudio(String callId) => _accepted.contains(callId);

  @override
  void ended(String callId) {
    if (_accepted.contains(callId) || _ringing.contains(callId)) {
      _endQuiet(callId);
    }
  }

  // ---------- sự kiện màn hệ thống ----------

  Future<void> _onEvent(SystemCallEvent e) async {
    if (e is SystemVoipTokenChanged) {
      _voip.add(null);
      return;
    }
    final id = e.callId;
    if (id.isEmpty) return;
    if (e is! SystemCallMuted) {
      debugPrint('[call] màn hệ thống: ${e.runtimeType} $id');
    }
    switch (e) {
      case SystemCallDeclined() || SystemCallEnded():
        if (_selfEnded.remove(id)) return;
      case _:
    }
    final controller = _controller();
    if (controller == null) {
      debugPrint('[call] chưa có controller (chưa đăng nhập xong): giữ lại');
      // Chưa đăng nhập xong: Nhận / Từ chối vẫn phải tới máy chủ.
      if (e is! SystemCallMuted) _pending.add(e);
      return;
    }
    switch (e) {
      case SystemCallShown():
        await _shown(id);
      case SystemCallAccepted():
        await _accept(id);
      case SystemCallDeclined():
        _ringing.remove(id);
        controller.rejectFromSystem(id);
      case SystemCallEnded():
        _ringing.remove(id);
        _accepted.remove(id);
        controller.hangupFromSystem(id);
      case SystemCallTimedOut():
        // Máy chủ tự chuyển `missed` sau 45 s và gửi push "Cuộc gọi nhỡ".
        _ringing.remove(id);
      case SystemCallMuted(:final muted):
        controller.setMutedFromSystem(id, muted);
      case SystemVoipTokenChanged():
        break;
    }
  }

  /// CallKit vừa hiện (iOS: push VoIP KHÔNG tới khi người gọi huỷ / máy khác
  /// nhận) → hỏi `/active` ngay; cuộc không còn đổ chuông thì đóng.
  Future<void> _shown(String id) async {
    final controller = _controller();
    if (controller == null) return;
    _ringing.add(id);
    if (_inForeground()) {
      _endQuiet(id);
      unawaited(controller.restore());
      return;
    }
    controller.silenceRingerFor(id);
    final ChatCall? active;
    try {
      active = await controller.checkActive();
    } on Object {
      return; // lỗi mạng: chuông hệ thống tự hết giờ
    }
    if (!_ringing.contains(id)) return;
    if (active == null ||
        active.id != id ||
        active.status != ChatCallStatus.ringing) {
      _endQuiet(id);
    }
  }

  Future<void> _accept(String id) async {
    final controller = _controller();
    if (controller == null) return;
    _ringing.remove(id);
    _accepted.add(id);
    final ok = await controller.acceptFromSystem(id);
    debugPrint('[call] nhận $id từ màn hệ thống: ok=$ok');
    if (!ok && _accepted.contains(id)) _endQuiet(id);
  }

  void _endQuiet(String id) {
    _ringing.remove(id);
    _accepted.remove(id);
    if (_selfEnded.length > 32) _selfEnded.clear();
    _selfEnded.add(id);
    unawaited(_ui.end(id).catchError((Object _) {}));
  }
}
