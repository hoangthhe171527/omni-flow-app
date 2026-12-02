import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/modules/chat/data/chat_call_api.dart';
import 'package:omni_app/modules/chat/domain/call_log.dart';
import 'package:omni_app/modules/chat/domain/call_machine.dart';
import 'package:omni_app/modules/chat/domain/chat_call.dart';

import 'call_fakes.dart';

/// Máy trạng thái thuần (cùng luật web `call-machine.ts`) + chữ nhật ký.
void main() {
  final t0 = DateTime.utc(2026, 12, 2, 3);
  CallCtx ctx({int s = 0, String? mine}) => CallCtx(
    meId: meId,
    deviceId: myDevice,
    now: t0.add(Duration(seconds: s)),
    mineCallId: mine,
  );
  CallState run(List<CallEvent> events, {String? mine}) {
    var st = CallState.idle;
    var i = 0;
    for (final e in events) {
      st = reduceCall(st, e, ctx(s: i++, mine: mine));
    }
    return st;
  }

  const dial = CallDial('r1', ChatCallParty(id: peerId, name: 'Lan'));

  test('gọi đi: Đang gọi → Đổ chuông → kết nối → Đang nói → kết thúc', () {
    var s = run([dial]);
    expect(s.phase, CallPhase.dialing);
    s = reduceCall(s, CallDialOk(callOf()), ctx());
    expect(s.phase, CallPhase.dialing, reason: 'chưa máy nào báo đổ chuông');
    s = reduceCall(s, CallRemote(callOf(rang: true)), ctx());
    expect(s.phase, CallPhase.ringing);
    s = reduceCall(
      s,
      CallRemote(callOf(status: 'active', rang: true, accepted: 'web-x')),
      ctx(s: 5),
    );
    expect(s.phase, CallPhase.connecting);
    s = reduceCall(s, const CallRtc(RtcLink.connected), ctx(s: 6));
    expect(s.phase, CallPhase.active);
    expect(s.answeredAt, isNotNull);
    s = reduceCall(s, const CallHangup(), ctx(s: 70));
    expect(s.phase, CallPhase.ended);
    expect(s.outcome, CallOutcome.ended);
    expect(s.durationS, greaterThan(0));
    expect(reduceCall(s, const CallClose(), ctx()).phase, CallPhase.idle);
  });

  test('cuộc đến: Từ chối → rejected; nhận → connecting', () {
    final incoming = callOf(caller: peerId, callee: meId);
    var s = reduceCall(CallState.idle, CallRemote(incoming), ctx());
    expect(s.phase, CallPhase.incoming);
    expect(s.peer?.name, 'Trần Thị Lan');
    expect(
      reduceCall(s, const CallHangup(), ctx()).outcome,
      CallOutcome.rejected,
    );
    s = reduceCall(s, const CallAccept(), ctx());
    expect(s.phase, CallPhase.connecting);
  });

  test('huỷ khi đang đổ chuông → cancelled; nhỡ qua sự kiện theo vai', () {
    var s = run([dial, CallDialOk(callOf(rang: true))]);
    expect(
      reduceCall(s, const CallHangup(), ctx()).outcome,
      CallOutcome.cancelled,
    );
    s = reduceCall(
      s,
      CallRemote(callOf(status: 'missed', reason: 'timeout')),
      ctx(),
    );
    expect(s.outcome, CallOutcome.noAnswer, reason: 'người gọi: Không trả lời');

    final incoming = reduceCall(
      CallState.idle,
      CallRemote(callOf(caller: peerId, callee: meId)),
      ctx(),
    );
    final missed = reduceCall(
      incoming,
      CallRemote(callOf(caller: peerId, callee: meId, status: 'missed')),
      ctx(),
    );
    expect(missed.outcome, CallOutcome.missed);
    final cancelled = reduceCall(
      incoming,
      CallRemote(callOf(caller: peerId, callee: meId, status: 'cancelled')),
      ctx(),
    );
    expect(cancelled.outcome, CallOutcome.missed, reason: 'người nhận: nhỡ');
  });

  test('busy / self_busy / not_direct / feature_off / forbidden / 429', () {
    for (final (err, out) in [
      (ChatCallError.busy, CallOutcome.busy),
      (ChatCallError.selfBusy, CallOutcome.selfBusy),
      (ChatCallError.notDirect, CallOutcome.notDirect),
      (ChatCallError.featureOff, CallOutcome.featureOff),
      (ChatCallError.forbidden, CallOutcome.forbidden),
      (ChatCallError.rateLimited, CallOutcome.rateLimited),
    ]) {
      final s = run([dial, CallFail(err)]);
      expect(s.phase, CallPhase.ended);
      expect(s.outcome, out);
    }
    expect(callOutcomeText(CallOutcome.busy), 'Máy bận');
    expect(callOutcomeText(CallOutcome.featureOff), 'Gọi thoại chưa bật');
  });

  test('mã lỗi API → ChatCallError (403 tách feature_off / forbidden)', () {
    expect(chatCallErrorOf(conflict('busy')), ChatCallError.busy);
    expect(chatCallErrorOf(conflict('self_busy')), ChatCallError.selfBusy);
    expect(
      chatCallErrorOf(conflict('answered_elsewhere')),
      ChatCallError.answeredElsewhere,
    );
    expect(
      chatCallErrorOf(const ForbiddenException('x', reason: 'feature_off')),
      ChatCallError.featureOff,
    );
    expect(
      chatCallErrorOf(const ForbiddenException('x', reason: 'forbidden')),
      ChatCallError.forbidden,
    );
    expect(
      chatCallErrorOf(const ForbiddenException('x')),
      ChatCallError.forbidden,
    );
    expect(
      chatCallErrorOf(const ValidationException('x', reason: 'not_direct')),
      ChatCallError.notDirect,
    );
    expect(
      chatCallErrorOf(const RateLimitedException('x')),
      ChatCallError.rateLimited,
    );
    expect(
      chatCallErrorOf(const NotFoundException('x')),
      ChatCallError.notMember,
    );
    expect(chatCallErrorOf(StateError('?')), ChatCallError.failed);
  });

  test('nhận ở máy khác: đang đổ chuông → "Đang nói ở máy khác"', () {
    final s = reduceCall(
      CallState.idle,
      CallRemote(callOf(caller: peerId, callee: meId)),
      ctx(),
    );
    final other = reduceCall(
      s,
      CallRemote(
        callOf(
          caller: peerId,
          callee: meId,
          status: 'active',
          accepted: 'web-1',
        ),
      ),
      ctx(),
    );
    expect(other.phase, CallPhase.ended);
    expect(other.outcome, CallOutcome.answeredElsewhere);
    expect(callOutcomeText(other.outcome!), 'Đang nói ở máy khác');
  });

  test('gọi chéo: POST trả cuộc của người kia đã active, máy nhận = mình', () {
    final cross = callOf(
      caller: peerId,
      callee: meId,
      status: 'active',
      accepted: myDevice,
    );
    final s = run([dial, CallDialOk(cross)]);
    expect(s.phase, CallPhase.connecting);
    expect(s.role, CallRole.callee);
  });

  test('mất mạng → reconnecting; quá 15 s → ended network', () {
    var s = run([
      dial,
      CallDialOk(callOf(status: 'active', accepted: 'web-x')),
      const CallRtc(RtcLink.connected),
    ]);
    expect(s.phase, CallPhase.active);
    s = reduceCall(s, const CallRtc(RtcLink.disconnected), ctx(s: 30));
    expect(s.phase, CallPhase.reconnecting);
    expect(s.reconnectSince, isNotNull);
    expect(
      reduceCall(s, const CallRtc(RtcLink.connected), ctx()).phase,
      CallPhase.active,
    );
    s = reduceCall(s, const CallNetworkTimeout(), ctx(s: 45));
    expect(s.outcome, CallOutcome.network);
  });

  test(
    'khôi phục /active: người gọi cùng máy → reconnecting; máy khác → elsewhere',
    () {
      final mine = callOf(
        status: 'active',
        accepted: 'web-x',
        callerDevice: myDevice,
      );
      expect(
        reduceCall(CallState.idle, CallRestore(mine), ctx()).phase,
        CallPhase.reconnecting,
      );
      final other = callOf(
        status: 'active',
        accepted: 'web-x',
        callerDevice: 'web-9',
      );
      expect(
        reduceCall(CallState.idle, CallRestore(other), ctx()).phase,
        CallPhase.elsewhere,
      );
      final ringingIn = callOf(caller: peerId, callee: meId);
      expect(
        reduceCall(CallState.idle, CallRestore(ringingIn), ctx()).phase,
        CallPhase.incoming,
      );
      final mineRinging = callOf(rang: true, callerDevice: myDevice);
      expect(
        reduceCall(CallState.idle, CallRestore(mineRinging), ctx()).phase,
        CallPhase.ringing,
      );
    },
  );

  test('micro bị chặn: gọi đi → micBlocked(dial), Để sau → idle', () {
    var s = run([dial, const CallMicDenied()]);
    expect(s.phase, CallPhase.micBlocked);
    expect(s.micFor, MicFor.dial);
    s = reduceCall(s, const CallHangup(), ctx());
    expect(s.phase, CallPhase.idle);
  });

  test('cuộc đến khi đang bận cuộc khác bị bỏ qua', () {
    final s = run([dial, CallDialOk(callOf(rang: true))]);
    final other = reduceCall(
      s,
      CallRemote(callOf(id: 'c2', caller: 'u-x', callee: meId)),
      ctx(),
    );
    expect(identical(other, s), isTrue);
  });

  group('chữ nhật ký theo vai', () {
    ChatCallLog log(
      String status, {
      String caller = meId,
      int d = 0,
      String? r,
    }) => ChatCallLog(
      id: 'c',
      status: status,
      callerId: caller,
      durationS: d,
      endReason: r,
    );

    test('mỗi trạng thái', () {
      expect(
        callLogView(log('ended', d: 222), meId).preview,
        'Cuộc gọi thoại · 3:42',
      );
      expect(callLogView(log('missed'), meId).label, 'Không trả lời');
      final missedIn = callLogView(log('missed', caller: peerId), meId);
      expect(missedIn.label, 'Cuộc gọi nhỡ');
      expect(missedIn.danger, isTrue);
      expect(callLogView(log('cancelled'), meId).label, 'Đã huỷ');
      expect(
        callLogView(log('cancelled', caller: peerId), meId).label,
        'Cuộc gọi nhỡ',
      );
      expect(
        callLogView(log('rejected', caller: peerId), meId).label,
        'Đã từ chối',
      );
      expect(callLogView(log('busy'), meId).label, 'Máy bận');
      expect(
        callLogView(log('busy', caller: peerId), meId).label,
        'Cuộc gọi nhỡ',
      );
      expect(
        callLogView(log('ended', d: 65, r: 'network'), meId).preview,
        'Mất kết nối · 1:05',
      );
      expect(callLogView(log('failed'), meId).label, 'Mất kết nối');
      expect(callLogView(null, meId).label, 'Cuộc gọi thoại');
    });

    test('đồng hồ', () {
      expect(formatCallClock(222), '03:42');
      expect(formatCallClock(3725), '1:02:05');
      expect(formatCallDuration(3725), '1:02:05');
    });
  });
}
