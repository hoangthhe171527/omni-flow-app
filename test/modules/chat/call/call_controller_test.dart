import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/modules/chat/application/call/call_controller.dart';
import 'package:omni_app/modules/chat/application/call/rtc_session.dart';
import 'package:omni_app/modules/chat/domain/call_machine.dart';
import 'package:omni_app/modules/chat/domain/call_ports.dart';
import 'package:omni_app/modules/chat/domain/chat_call.dart';

import 'call_fakes.dart';

/// Điều phối cuộc gọi với cổng giả (không plugin, không socket). Chạy trong
/// `testWidgets` để có đồng hồ giả (`pump(Duration)` = thời gian trôi).
void main() {
  late FakeCallApi api;
  late FakeAudio audio;
  late FakeSignalHub signal;
  late FakeRinger ringer;
  late StreamController<ChatCall> remote;
  late StreamController<void> resync;
  final built = <ChatCallController>[];

  ChatCallController build({bool enabled = true}) {
    api = FakeCallApi();
    audio = FakeAudio();
    signal = FakeSignalHub();
    ringer = FakeRinger();
    remote = StreamController<ChatCall>.broadcast();
    resync = StreamController<void>.broadcast();
    final c = ChatCallController(
      api: api,
      audio: audio,
      meId: meId,
      deviceId: myDevice,
      remote: remote.stream,
      resync: resync.stream,
      joinSignal: signal.join,
      ringer: ringer,
      enabled: enabled,
    );
    built.add(c);
    return c;
  }

  /// testWidgets có đồng hồ giả + kiểm "không còn hẹn giờ" TRƯỚC tearDown:
  /// dọn controller ngay trong thân bài.
  void callTest(String name, Future<void> Function(WidgetTester t) body) {
    testWidgets(name, (t) async {
      built.clear();
      await body(t);
      for (final c in built) {
        if (c.mounted) c.dispose();
      }
      await remote.close();
      await resync.close();
      await t.pump(const Duration(seconds: 30));
    });
  }

  const peer = ChatCallParty(id: peerId, name: 'Trần Thị Lan');

  Future<void> settle(WidgetTester t, [Duration d = Duration.zero]) async {
    await t.pump(d);
    await t.pump();
  }

  /// Gọi đi tới lúc người kia nhận + whisper answer → Đang nói.
  Future<ChatCallController> talking(WidgetTester t) async {
    final c = build();
    await settle(t);
    await c.dial('r1', peer);
    await settle(t);
    remote.add(callOf(rang: true));
    await settle(t);
    remote.add(callOf(status: 'active', rang: true, accepted: 'web-lan'));
    await settle(t);
    signal.deliver('answer', {'sdp': 'a1', 'from_device': 'web-lan'});
    await settle(t);
    audio.peer.link?.call(PeerLinkState.connected);
    await settle(t);
    return c;
  }

  callTest('cờ tắt: không nghe, không gọi /active', (t) async {
    build(enabled: false);
    await settle(t);
    expect(api.log, isEmpty);
  });

  callTest('mở app: khôi phục /active; socket nối lại đọc lại', (t) async {
    final c = build();
    await settle(t);
    expect(api.log, ['active']);
    api.activeCall = callOf(caller: peerId, callee: meId);
    resync.add(null);
    await settle(t);
    expect(c.call.phase, CallPhase.incoming);
    expect(api.log, contains('ringing:c1'), reason: 'báo máy chủ đã đổ chuông');
    expect(ringer.log, contains('start:incoming'));
  });

  callTest('gọi → đổ chuông → nói: offer, answer, nhịp 10 s, kết thúc', (
    t,
  ) async {
    final c = await talking(t);
    expect(api.log, contains('start:r1:$myDevice'));
    expect(signal.joined, ['c1']);
    expect(signal.names.first, 'offer');
    expect(signal.sent.first.$2['from_device'], myDevice);
    expect(audio.peer.calls, contains('remote:answer:a1'));
    expect(c.call.phase, CallPhase.active);
    expect(audio.speaker, [false], reason: 'mặc định loa trong');

    api.log.clear();
    await settle(t, const Duration(seconds: 10));
    expect(api.log, ['heartbeat:c1']);
    await settle(t, const Duration(seconds: 10));
    expect(api.log.where((l) => l == 'heartbeat:c1'), hasLength(2));

    c.toggleMute();
    expect(c.state.muted, isTrue);
    expect(audio.mics.last.enabled, isFalse);
    c.toggleSpeaker();
    expect(audio.speaker.last, isTrue);

    c.hangup();
    await settle(t);
    expect(api.log, contains('end:c1:hangup'));
    expect(c.call.phase, CallPhase.ended);
    expect(signal.left, ['c1']);
    expect(audio.peer.calls, contains('close'));
    await settle(t, const Duration(seconds: 2));
    expect(c.call.phase, CallPhase.idle);
    expect(c.state.muted, isFalse);
  });

  callTest('bên kia ký kênh muộn: có answer thì người gọi gửi lại MỌI ICE', (
    t,
  ) async {
    final c = build();
    await settle(t);
    await c.dial('r1', peer);
    await settle(t);
    remote.add(callOf(status: 'active', accepted: 'web-lan'));
    await settle(t);
    final p = audio.peer;
    p.ice?.call({'candidate': 'a', 'sdpMid': '0', 'sdpMLineIndex': 0});
    await settle(t, const Duration(milliseconds: 150));
    p.ice?.call({'candidate': 'b', 'sdpMid': '0', 'sdpMLineIndex': 0});
    await settle(t, const Duration(milliseconds: 150));
    expect(signal.names.where((n) => n == 'ice'), hasLength(2));
    signal.sent.clear();

    signal.deliver('answer', {'sdp': 'a1', 'from_device': 'web-lan'});
    await settle(t);
    expect(signal.names, ['ice']);
    final all = signal.sent.single.$2['candidates'] as List;
    expect([for (final x in all) (x as Map)['candidate']], ['a', 'b']);
    expect(signal.sent.single.$2['from_device'], myDevice);

    // answer lặp không gửi lại lần nữa.
    signal.deliver('answer', {'sdp': 'a1', 'from_device': 'web-lan'});
    await settle(t);
    expect(signal.names, ['ice']);
  });

  callTest(
    'offer lặp tới 10 lần (~20 s) cho máy nhận từ CallKit ký kênh muộn',
    (t) async {
      final c = build();
      await settle(t);
      await c.dial('r1', peer);
      await settle(t);
      remote.add(callOf(status: 'active', accepted: 'web-lan'));
      await settle(t);
      for (var i = 0; i < 12; i++) {
        await settle(t, RtcSession.offerRetry);
      }
      expect(signal.names.where((n) => n == 'offer'), hasLength(10));
    },
  );

  callTest('"Đang kết nối" quá 30 s mà WebRTC chưa thông → end network', (
    t,
  ) async {
    final c = build();
    await settle(t);
    await c.dial('r1', peer);
    await settle(t);
    remote.add(callOf(status: 'active', accepted: 'web-lan'));
    await settle(t);
    expect(c.call.phase, CallPhase.connecting);
    await settle(t, const Duration(seconds: 29));
    expect(c.call.phase, CallPhase.connecting);
    await settle(t, const Duration(seconds: 2));
    expect(c.call.phase, CallPhase.ended);
    expect(c.call.outcome, CallOutcome.network);
    expect(api.log, contains('end:c1:network'));
  });

  callTest('thông trước 30 s → Đang nói, không kết thúc', (t) async {
    final c = await talking(t);
    await settle(t, const Duration(seconds: 40));
    expect(c.call.phase, CallPhase.active);
    expect(api.log, isNot(contains('end:c1:network')));
  });

  callTest('offer gửi lại mỗi 2 s tới khi có answer', (t) async {
    final c = build();
    await settle(t);
    await c.dial('r1', peer);
    await settle(t);
    remote.add(callOf(status: 'active', accepted: 'web-lan'));
    await settle(t);
    expect(signal.names.where((n) => n == 'offer'), hasLength(1));
    await settle(t, RtcSession.offerRetry);
    expect(signal.names.where((n) => n == 'offer'), hasLength(2));
    signal.deliver('answer', {'sdp': 'a', 'from_device': 'web-lan'});
    await settle(t, const Duration(seconds: 10));
    expect(signal.names.where((n) => n == 'offer'), hasLength(2));
  });

  callTest('ICE gom 100 ms thành một gói; whisper của máy khác bị bỏ', (
    t,
  ) async {
    await talking(t);
    final p = audio.peer;
    signal.sent.clear();
    p.ice?.call({'candidate': 'a', 'sdpMid': '0', 'sdpMLineIndex': 0});
    p.ice?.call({'candidate': 'b', 'sdpMid': '0', 'sdpMLineIndex': 0});
    await settle(t, const Duration(milliseconds: 50));
    expect(signal.sent, isEmpty);
    await settle(t, const Duration(milliseconds: 60));
    expect(signal.names, ['ice']);
    expect(signal.sent.single.$2['candidates'], hasLength(2));

    signal.deliver('ice', {
      'candidates': [
        {'candidate': 'x'},
      ],
      'from_device': 'web-khac',
    });
    signal.deliver('ice', {
      'candidates': [
        {'candidate': 'y'},
      ],
      'from_device': 'web-lan',
    });
    signal.deliver('ice', {
      'candidates': [
        {'candidate': 'z'},
      ],
      'from_device': myDevice,
    });
    await settle(t);
    expect(p.calls, isNot(contains('ice:x')));
    expect(p.calls, isNot(contains('ice:z')));
    expect(p.calls, contains('ice:y'));
  });

  callTest('mất mạng: người gọi restart ICE; quá 15 s → end network', (
    t,
  ) async {
    final c = await talking(t);
    signal.sent.clear();
    audio.peer.link?.call(PeerLinkState.disconnected);
    await settle(t);
    expect(c.call.phase, CallPhase.reconnecting);
    expect(signal.names, contains('restart'));
    expect(audio.peer.calls, contains('offer:restart'));
    await settle(t, const Duration(seconds: 14));
    expect(c.call.phase, CallPhase.reconnecting);
    await settle(t, const Duration(seconds: 2));
    expect(c.call.phase, CallPhase.ended);
    expect(c.call.outcome, CallOutcome.network);
    expect(api.log, contains('end:c1:network'));
  });

  callTest('nối lại kịp trong 15 s → về Đang nói, không kết thúc', (t) async {
    final c = await talking(t);
    audio.peer.link?.call(PeerLinkState.disconnected);
    await settle(t, const Duration(seconds: 5));
    audio.peer.link?.call(PeerLinkState.connected);
    await settle(t, const Duration(seconds: 20));
    expect(c.call.phase, CallPhase.active);
    expect(api.log, isNot(contains('end:c1:network')));
  });

  callTest('cuộc đến: nhận → offer của bên kia → answer có from_device', (
    t,
  ) async {
    final c = build();
    await settle(t);
    remote.add(callOf(caller: peerId, callee: meId));
    await settle(t);
    expect(c.call.phase, CallPhase.incoming);
    await c.accept();
    await settle(t);
    expect(api.log, contains('accept:c1:$myDevice'));
    expect(ringer.log.last, 'stop');
    expect(c.call.phase, CallPhase.connecting);
    // Offer tới trước khi phiên dựng xong cũng không mất.
    signal.deliver('offer', {'sdp': 'o1', 'from_device': 'web-lan'});
    await settle(t);
    signal.deliver('offer', {'sdp': 'o1', 'from_device': 'web-lan'});
    await settle(t);
    expect(signal.names.where((n) => n == 'answer'), hasLength(1));
    expect(signal.sent.last.$2['from_device'], myDevice);
    // Máy gọi khác (đã khoá theo web-lan) bị bỏ.
    signal.deliver('offer', {'sdp': 'o2', 'from_device': 'web-khac'});
    await settle(t);
    expect(signal.names.where((n) => n == 'answer'), hasLength(1));
  });

  callTest('nhận ở máy khác (sự kiện) → tắt chuông, "Đang nói ở máy khác"', (
    t,
  ) async {
    final c = build();
    await settle(t);
    remote.add(callOf(caller: peerId, callee: meId));
    await settle(t);
    remote.add(
      callOf(caller: peerId, callee: meId, status: 'active', accepted: 'web-1'),
    );
    await settle(t);
    expect(c.call.outcome, CallOutcome.answeredElsewhere);
    expect(ringer.log.last, 'stop');
    expect(signal.joined, isEmpty, reason: 'không dựng âm thanh');
  });

  callTest('accept 409 answered_elsewhere → báo ngắn', (t) async {
    final c = build();
    await settle(t);
    api.acceptError = conflict('answered_elsewhere');
    remote.add(callOf(caller: peerId, callee: meId));
    await settle(t);
    await c.accept();
    await settle(t);
    expect(c.call.outcome, CallOutcome.answeredElsewhere);
  });

  callTest('từ chối / huỷ gọi đúng lệnh; nhỡ qua sự kiện', (t) async {
    final c = build();
    await settle(t);
    remote.add(callOf(caller: peerId, callee: meId));
    await settle(t);
    c.hangup();
    await settle(t);
    expect(api.log, contains('reject:c1'));
    expect(c.call.outcome, CallOutcome.rejected);
    await settle(t, const Duration(seconds: 2));

    await c.dial('r1', peer);
    await settle(t);
    c.hangup();
    await settle(t);
    expect(api.log, contains('cancel:c1'));
    expect(c.call.outcome, CallOutcome.cancelled);
    await settle(t, const Duration(seconds: 2));

    await c.dial('r1', peer);
    await settle(t);
    remote.add(callOf(status: 'missed', reason: 'timeout'));
    await settle(t);
    expect(c.call.outcome, CallOutcome.noAnswer);
  });

  callTest('lỗi khi gọi: busy, self_busy, feature_off, forbidden, 429', (
    t,
  ) async {
    final c = build();
    await settle(t);
    for (final (err, out) in <(Object, CallOutcome)>[
      (conflict('busy'), CallOutcome.busy),
      (conflict('self_busy'), CallOutcome.selfBusy),
      (
        const ForbiddenException('x', reason: 'feature_off'),
        CallOutcome.featureOff,
      ),
      (
        const ForbiddenException('x', reason: 'forbidden'),
        CallOutcome.forbidden,
      ),
      (const RateLimitedException('x'), CallOutcome.rateLimited),
      (
        const ValidationException('x', reason: 'not_direct'),
        CallOutcome.notDirect,
      ),
    ]) {
      api.startError = err;
      await c.dial('r1', peer);
      await settle(t);
      expect(c.call.phase, CallPhase.ended, reason: '$err');
      expect(c.call.outcome, out);
      expect(audio.mics.last.disposed, isTrue, reason: 'nhả micro');
      await settle(t, const Duration(seconds: 2));
      expect(c.call.phase, CallPhase.idle);
    }
  });

  callTest('gọi chéo: POST trả cuộc người kia đã active → vào thẳng nói', (
    t,
  ) async {
    final c = build();
    await settle(t);
    api.onStart = (_) => callOf(
      id: 'c9',
      caller: peerId,
      callee: meId,
      status: 'active',
      accepted: myDevice,
    );
    await c.dial('r1', peer);
    await settle(t);
    expect(c.call.phase, CallPhase.connecting);
    expect(c.call.role, CallRole.callee);
    expect(signal.joined, ['c9']);
    expect(
      signal.names,
      isNot(contains('offer')),
      reason: 'người nhận không offer',
    );
  });

  callTest('micro bị từ chối: không gọi API, tấm micro; Mở Cài đặt', (t) async {
    final c = build();
    await settle(t);
    audio.micAllowed = false;
    await c.dial('r1', peer);
    await settle(t);
    expect(c.call.phase, CallPhase.micBlocked);
    expect(api.log.where((l) => l.startsWith('start')), isEmpty);
    await c.openSettings();
    expect(audio.settingsOpened, 1);
    audio.micAllowed = true;
    c.retryMic();
    await settle(t);
    expect(api.log.where((l) => l.startsWith('start')), hasLength(1));
    expect(c.call.phase, isNot(CallPhase.micBlocked));
  });

  callTest('thu nhỏ → minimized; cuộc mới / cuộc đến mở to lại', (t) async {
    final c = await talking(t);
    c.minimize();
    expect(c.state.minimized, isTrue);
    c.expand();
    expect(c.state.minimized, isFalse);
    c.minimize();
    c.hangup();
    await settle(t, const Duration(seconds: 3));
    expect(c.state.minimized, isFalse);
  });

  callTest('đăng xuất giữa cuộc: dispose kết thúc cuộc', (t) async {
    final c = await talking(t);
    c.dispose();
    await settle(t);
    expect(api.log, contains('end:c1:hangup'));
  });
}
