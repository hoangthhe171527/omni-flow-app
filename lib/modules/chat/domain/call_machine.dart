/// Máy trạng thái cuộc gọi của MỘT máy (thuần, không I/O) — cùng luật với web
/// `call-machine.ts`. Máy chủ là trọng tài: mọi chuyển trạng thái thật đến từ
/// `chat.call.updated` / phản hồi REST ([CallRemote]); client chỉ thêm các pha
/// cục bộ (đang xin micro, đang dựng âm thanh, đang kết nối lại) và kết cục
/// hiển thị theo VAI của mình.
///
///   idle → dialing (Đang gọi…) → ringing (Đổ chuông…) → connecting → active → ended
///   idle → incoming → connecting → active → ended
///   active ⇄ reconnecting (mất mạng, tối đa 15 s) → ended (network)
///   mọi pha → elsewhere: cuộc của mình đang ở máy khác
library;

import 'chat_call.dart';

enum CallPhase {
  idle,
  dialing,
  ringing,
  incoming,
  connecting,
  active,
  reconnecting,
  micBlocked,
  elsewhere,
  ended,
}

/// Kết cục hiển thị (theo vai của mình) khi pha [CallPhase.ended].
enum CallOutcome {
  ended,
  noAnswer,
  missed,
  rejected,
  cancelled,
  busy,
  selfBusy,
  network,
  failed,
  notDirect,
  featureOff,
  forbidden,
  rateLimited,
  answeredElsewhere,
}

enum CallRole { caller, callee }

enum MicFor { dial, accept }

class CallState {
  const CallState({
    this.phase = CallPhase.idle,
    this.call,
    this.role,
    this.roomId,
    this.peer,
    this.outcome,
    this.answeredAt,
    this.reconnectSince,
    this.durationS = 0,
    this.micFor,
  });

  final CallPhase phase;
  final ChatCall? call;
  final CallRole? role;
  final String? roomId;
  final ChatCallParty? peer;
  final CallOutcome? outcome;

  /// Lúc bắt đầu nói (đồng hồ máy) — đồng hồ mm:ss chạy từ đây.
  final DateTime? answeredAt;

  /// Lúc bắt đầu "Đang kết nối lại…".
  final DateTime? reconnectSince;

  /// Thời lượng chốt khi kết thúc (giây).
  final int durationS;

  /// Micro bị chặn khi đang làm gì: gọi đi (chưa POST) hay nhận cuộc đến.
  final MicFor? micFor;

  static const idle = CallState();

  CallState copyWith({
    CallPhase? phase,
    ChatCall? call,
    CallRole? role,
    String? roomId,
    ChatCallParty? peer,
    CallOutcome? outcome,
    DateTime? answeredAt,
    DateTime? reconnectSince,
    bool clearReconnect = false,
    int? durationS,
    MicFor? micFor,
    bool clearMic = false,
  }) => CallState(
    phase: phase ?? this.phase,
    call: call ?? this.call,
    role: role ?? this.role,
    roomId: roomId ?? this.roomId,
    peer: peer ?? this.peer,
    outcome: outcome ?? this.outcome,
    answeredAt: answeredAt ?? this.answeredAt,
    reconnectSince: clearReconnect
        ? null
        : (reconnectSince ?? this.reconnectSince),
    durationS: durationS ?? this.durationS,
    micFor: clearMic ? null : (micFor ?? this.micFor),
  );
}

class CallCtx {
  const CallCtx({
    required this.meId,
    required this.deviceId,
    required this.now,
    this.mineCallId,
  });

  final String meId;
  final String deviceId;
  final DateTime now;

  /// Cuộc do CHÍNH máy này gọi / nhận trong phiên app này.
  final String? mineCallId;
}

sealed class CallEvent {
  const CallEvent();
}

class CallDial extends CallEvent {
  const CallDial(this.roomId, this.peer);
  final String roomId;
  final ChatCallParty? peer;
}

class CallDialOk extends CallEvent {
  const CallDialOk(this.call);
  final ChatCall call;
}

class CallFail extends CallEvent {
  const CallFail(this.error);
  final ChatCallError error;
}

class CallMicDenied extends CallEvent {
  const CallMicDenied();
}

class CallAccept extends CallEvent {
  const CallAccept();
}

/// Trạng thái từ máy chủ (sự kiện realtime hoặc phản hồi REST).
class CallRemote extends CallEvent {
  const CallRemote(this.call);
  final ChatCall call;
}

/// `GET /chat/calls/active` khi mở app / về tiền cảnh / socket nối lại.
class CallRestore extends CallEvent {
  const CallRestore(this.call);
  final ChatCall call;
}

enum RtcLink { connected, disconnected, failed }

class CallRtc extends CallEvent {
  const CallRtc(this.link);
  final RtcLink link;
}

/// Quá hạn chờ âm thanh: kết nối lại quá 15 s, hoặc "Đang kết nối" quá 30 s
/// mà WebRTC chưa thông (báo hiệu thất lạc) → kết thúc "Mất kết nối".
class CallNetworkTimeout extends CallEvent {
  const CallNetworkTimeout();
}

class CallHangup extends CallEvent {
  const CallHangup();
}

class CallClose extends CallEvent {
  const CallClose();
}

const _inCall = {
  CallPhase.dialing,
  CallPhase.ringing,
  CallPhase.incoming,
  CallPhase.connecting,
  CallPhase.active,
  CallPhase.reconnecting,
  CallPhase.micBlocked,
};

/// Đang bận một cuộc trên máy này (nút gọi tắt). `elsewhere` cũng tính bận.
bool callBusy(CallState s) =>
    _inCall.contains(s.phase) || s.phase == CallPhase.elsewhere;

/// Pha cần đường âm thanh (peer + micro).
bool callNeedsMedia(CallPhase p) =>
    p == CallPhase.connecting ||
    p == CallPhase.active ||
    p == CallPhase.reconnecting;

CallRole? callRoleOf(ChatCall call, String meId) => call.callerId == meId
    ? CallRole.caller
    : call.calleeId == meId
    ? CallRole.callee
    : null;

ChatCallParty _peerOf(ChatCall call, CallRole role) =>
    (role == CallRole.caller ? call.callee : call.caller) ??
    ChatCallParty(
      id: role == CallRole.caller ? call.calleeId : call.callerId,
      name: '',
    );

/// Kết cục theo vai từ trạng thái cuối của máy chủ (bảng "Chữ trên dòng nhật
/// ký" của thiết kế đã duyệt).
CallOutcome callOutcomeOf(String status, String? endReason, CallRole role) {
  final caller = role == CallRole.caller;
  return switch (status) {
    ChatCallStatus.ended =>
      endReason == 'network' || endReason == 'failed'
          ? CallOutcome.network
          : CallOutcome.ended,
    ChatCallStatus.missed => caller ? CallOutcome.noAnswer : CallOutcome.missed,
    ChatCallStatus.cancelled =>
      caller ? CallOutcome.cancelled : CallOutcome.missed,
    ChatCallStatus.busy => caller ? CallOutcome.busy : CallOutcome.missed,
    ChatCallStatus.rejected => CallOutcome.rejected,
    ChatCallStatus.failed => CallOutcome.network,
    _ => CallOutcome.ended,
  };
}

int _durationOf(CallState s, ChatCall? call, DateTime now) {
  if (call != null && call.durationS > 0) return call.durationS;
  final at = s.answeredAt;
  if (at == null) return 0;
  final d = (now.difference(at).inMilliseconds / 1000).round();
  return d < 0 ? 0 : d;
}

CallState _ended(
  CallState s,
  CallOutcome outcome,
  DateTime now, [
  ChatCall? call,
]) {
  final c = call ?? s.call;
  return CallState(
    phase: CallPhase.ended,
    call: c,
    role: s.role,
    roomId: s.roomId,
    peer: s.peer,
    outcome: outcome,
    answeredAt: s.answeredAt,
    durationS: _durationOf(s, c, now),
  );
}

CallState _adopt(ChatCall call, CallPhase phase, CallCtx ctx) {
  final role = callRoleOf(call, ctx.meId)!;
  final media =
      phase == CallPhase.connecting || phase == CallPhase.reconnecting;
  return CallState(
    phase: phase,
    call: call,
    role: role,
    roomId: call.roomId,
    peer: _peerOf(call, role),
    answeredAt: media ? (call.answeredAt ?? ctx.now) : null,
    reconnectSince: phase == CallPhase.reconnecting ? ctx.now : null,
  );
}

/// Cuộc `active` thuộc máy này: người nhận so `accepted_device_id`; người gọi
/// so `caller_device_id` (Bổ sung 2) hoặc cuộc vừa gọi trong phiên này.
bool _activeHere(ChatCall call, CallCtx ctx, CallRole role) {
  if (role == CallRole.callee) return call.acceptedDeviceId == ctx.deviceId;
  return ctx.mineCallId == call.id || call.callerDeviceId == ctx.deviceId;
}

bool _incomingLike(CallState s) =>
    s.phase == CallPhase.incoming ||
    (s.phase == CallPhase.micBlocked && s.micFor == MicFor.accept);

/// Áp trạng thái máy chủ cho cuộc ĐANG theo dõi (cùng id).
CallState _reconcile(CallState s, ChatCall call, CallCtx ctx) {
  final role = s.role ?? callRoleOf(call, ctx.meId);
  if (role == null) return s;
  final peer = (s.peer?.name.isNotEmpty ?? false)
      ? s.peer
      : _peerOf(call, role);
  final next = s.copyWith(call: call, role: role, peer: peer);

  if (s.phase == CallPhase.elsewhere) {
    return call.isFinal ? CallState.idle : next;
  }
  if (s.phase == CallPhase.ended) return s;
  if (call.isFinal) {
    return _ended(
      next,
      callOutcomeOf(call.status, call.endReason, role),
      ctx.now,
      call,
    );
  }

  if (call.status == ChatCallStatus.ringing) {
    if (s.phase == CallPhase.dialing || s.phase == CallPhase.ringing) {
      return next.copyWith(
        phase: call.ringingAt != null ? CallPhase.ringing : CallPhase.dialing,
      );
    }
    return next;
  }

  // active
  final answeredAt = s.answeredAt ?? call.answeredAt ?? ctx.now;
  if (role == CallRole.callee) {
    final other = call.acceptedDeviceId;
    if (other != null && other != ctx.deviceId) {
      // Máy khác của mình đã nhận: tắt chuông, báo ngắn rồi đóng.
      return _incomingLike(s) || s.phase == CallPhase.connecting
          ? _ended(next, CallOutcome.answeredElsewhere, ctx.now)
          : next.copyWith(phase: CallPhase.elsewhere);
    }
    if (_incomingLike(s) || s.phase == CallPhase.connecting) {
      return next.copyWith(
        phase: CallPhase.connecting,
        answeredAt: answeredAt,
        clearMic: true,
      );
    }
    return next.copyWith(answeredAt: answeredAt);
  }
  if (s.phase == CallPhase.dialing || s.phase == CallPhase.ringing) {
    return next.copyWith(phase: CallPhase.connecting, answeredAt: answeredAt);
  }
  return next.copyWith(answeredAt: answeredAt);
}

const _failOutcome = <ChatCallError, CallOutcome>{
  ChatCallError.busy: CallOutcome.busy,
  ChatCallError.selfBusy: CallOutcome.selfBusy,
  ChatCallError.notDirect: CallOutcome.notDirect,
  ChatCallError.featureOff: CallOutcome.featureOff,
  ChatCallError.forbidden: CallOutcome.forbidden,
  ChatCallError.notMember: CallOutcome.forbidden,
  ChatCallError.rateLimited: CallOutcome.rateLimited,
  ChatCallError.answeredElsewhere: CallOutcome.answeredElsewhere,
  ChatCallError.notRinging: CallOutcome.missed,
};

CallState reduceCall(CallState s, CallEvent e, CallCtx ctx) {
  switch (e) {
    case CallDial(:final roomId, :final peer):
      if (callBusy(s)) return s;
      return CallState(
        phase: CallPhase.dialing,
        role: CallRole.caller,
        roomId: roomId,
        peer: peer,
      );

    case CallDialOk(:final call):
      if (s.phase != CallPhase.dialing && s.phase != CallPhase.ringing) {
        return s;
      }
      final role = callRoleOf(call, ctx.meId);
      if (role == null) return s;
      // Gọi cùng lúc hai chiều: máy chủ trả cuộc của người kia, đã `active`,
      // máy nhận = mình.
      final base = s.copyWith(
        call: call,
        role: role,
        roomId: call.roomId,
        peer: (s.peer?.name.isNotEmpty ?? false) ? s.peer : _peerOf(call, role),
      );
      return _reconcile(
        role == CallRole.callee
            ? base.copyWith(phase: CallPhase.incoming)
            : base,
        call,
        ctx,
      );

    case CallFail(:final error):
      if (s.phase == CallPhase.idle ||
          s.phase == CallPhase.ended ||
          s.phase == CallPhase.elsewhere) {
        return s;
      }
      return _ended(s, _failOutcome[error] ?? CallOutcome.failed, ctx.now);

    case CallMicDenied():
      if (s.phase == CallPhase.dialing && s.call == null) {
        return s.copyWith(phase: CallPhase.micBlocked, micFor: MicFor.dial);
      }
      if (s.phase == CallPhase.incoming || s.phase == CallPhase.connecting) {
        return s.copyWith(phase: CallPhase.micBlocked, micFor: MicFor.accept);
      }
      return s;

    case CallAccept():
      if (!_incomingLike(s)) return s;
      return s.copyWith(phase: CallPhase.connecting, clearMic: true);

    case CallRemote(:final call):
      final role = callRoleOf(call, ctx.meId);
      if (role == null) return s;
      if (s.call?.id == call.id) return _reconcile(s, call, ctx);
      // Máy này vừa bấm gọi, POST chưa về: sự kiện của cuộc mình tới trước.
      if (s.phase == CallPhase.dialing &&
          s.call == null &&
          role == CallRole.caller &&
          call.roomId == s.roomId &&
          !call.isFinal) {
        return _reconcile(s.copyWith(call: call), call, ctx);
      }
      if (s.phase != CallPhase.idle && s.phase != CallPhase.ended) {
        return s; // đang bận cuộc khác
      }
      if (call.isFinal) return s;
      if (call.status == ChatCallStatus.ringing) {
        if (role == CallRole.callee) {
          return _adopt(call, CallPhase.incoming, ctx);
        }
        return _adopt(
          call,
          _activeHere(call, ctx, role) ? _dialPhase(call) : CallPhase.elsewhere,
          ctx,
        );
      }
      return _adopt(
        call,
        _activeHere(call, ctx, role)
            ? CallPhase.reconnecting
            : CallPhase.elsewhere,
        ctx,
      );

    case CallRestore(:final call):
      if (s.call?.id == call.id) return _reconcile(s, call, ctx);
      if (s.phase != CallPhase.idle) return s;
      final role = callRoleOf(call, ctx.meId);
      if (role == null || call.isFinal) return s;
      if (call.status == ChatCallStatus.ringing) {
        if (role == CallRole.callee) {
          return _adopt(call, CallPhase.incoming, ctx);
        }
        return _adopt(
          call,
          _activeHere(call, ctx, role) ? _dialPhase(call) : CallPhase.elsewhere,
          ctx,
        );
      }
      return _adopt(
        call,
        _activeHere(call, ctx, role)
            ? CallPhase.reconnecting
            : CallPhase.elsewhere,
        ctx,
      );

    case CallRtc(:final link):
      if (link == RtcLink.connected) {
        if (s.phase == CallPhase.connecting ||
            s.phase == CallPhase.reconnecting) {
          return s.copyWith(
            phase: CallPhase.active,
            clearReconnect: true,
            answeredAt: s.answeredAt ?? ctx.now,
          );
        }
        return s;
      }
      if (s.phase == CallPhase.active || s.phase == CallPhase.connecting) {
        return s.copyWith(
          phase: CallPhase.reconnecting,
          reconnectSince: ctx.now,
        );
      }
      return s;

    case CallNetworkTimeout():
      return s.phase == CallPhase.reconnecting ||
              s.phase == CallPhase.connecting
          ? _ended(s, CallOutcome.network, ctx.now)
          : s;

    case CallHangup():
      return switch (s.phase) {
        CallPhase.dialing ||
        CallPhase.ringing => _ended(s, CallOutcome.cancelled, ctx.now),
        CallPhase.incoming => _ended(s, CallOutcome.rejected, ctx.now),
        CallPhase.connecting ||
        CallPhase.active ||
        CallPhase.reconnecting => _ended(s, CallOutcome.ended, ctx.now),
        CallPhase.micBlocked =>
          s.micFor == MicFor.accept
              ? _ended(s, CallOutcome.rejected, ctx.now)
              : CallState.idle,
        _ => s,
      };

    case CallClose():
      return s.phase == CallPhase.ended || s.phase == CallPhase.elsewhere
          ? CallState.idle
          : s;
  }
}

CallPhase _dialPhase(ChatCall call) =>
    call.ringingAt != null ? CallPhase.ringing : CallPhase.dialing;
