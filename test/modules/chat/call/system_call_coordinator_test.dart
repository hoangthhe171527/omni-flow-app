import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/chat/application/call/call_controller.dart';
import 'package:omni_app/modules/chat/application/call/system_call_coordinator.dart';
import 'package:omni_app/modules/chat/domain/call_log.dart';
import 'package:omni_app/modules/chat/domain/call_machine.dart';
import 'package:omni_app/modules/chat/domain/call_ports.dart';
import 'package:omni_app/modules/chat/domain/chat_call.dart';
import 'package:omni_app/modules/chat/domain/chat_call_push.dart';

import 'call_fakes.dart';

/// Màn gọi hệ thống (CallKit / Android) ↔ controller Đợt 2 — gọi thoại Đợt 3.
/// Plugin thay bằng [FakeSystemCallUi]; controller thật với API giả.
void main() {
  late FakeCallApi api;
  late FakeRinger ringer;
  late FakeAudio audio;
  late FakeSystemCallUi ui;
  late StreamController<ChatCall> remote;
  late SystemCallCoordinator co;
  ChatCallController? controller;
  var foreground = false;
  var ready = true;

  /// Cuộc đến của người kia (tôi là người nhận).
  ChatCall incoming({String status = 'ringing', String? accepted}) => callOf(
    status: status,
    caller: peerId,
    callee: meId,
    rang: true,
    accepted: accepted,
  );

  ChatCallController build() {
    api = FakeCallApi();
    ringer = FakeRinger();
    audio = FakeAudio();
    ui = FakeSystemCallUi();
    remote = StreamController<ChatCall>.broadcast();
    foreground = false;
    ready = true;
    co = SystemCallCoordinator(
      ui: ui,
      controller: () => ready ? controller : null,
      inForeground: () => foreground,
    );
    final c = ChatCallController(
      api: api,
      audio: audio,
      meId: meId,
      deviceId: myDevice,
      remote: remote.stream,
      joinSignal: FakeSignalHub().join,
      ringer: ringer,
      bridge: co,
    );
    controller = c;
    co.start();
    return c;
  }

  void callTest(String name, Future<void> Function(WidgetTester t) body) {
    testWidgets(name, (t) async {
      await body(t);
      final c = controller;
      if (c != null && c.mounted) c.dispose();
      co.dispose();
      await remote.close();
      await t.pump(const Duration(seconds: 30));
    });
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pump();
    }
  }

  callTest('khoá màn: CallKit hiện → hỏi /active ngay; còn đổ chuông thì giữ, '
      'không "ting" trong app', (t) async {
    final c = build();
    await settle(t);
    api.activeCall = incoming();
    api.log.clear();
    ui.emit(const SystemCallShown('c1'));
    await settle(t);
    expect(api.log, contains('active'));
    expect(c.call.phase, CallPhase.incoming);
    expect(ui.ended, isEmpty);
    expect(ringer.log, isNot(contains('start:incoming')));
  });

  callTest('CallKit hiện nhưng /active không còn đổ chuông (người gọi đã huỷ / '
      'máy khác đã nhận) → đóng ngay', (t) async {
    build();
    await settle(t);
    api.activeCall = null;
    ui.emit(const SystemCallShown('c1'));
    await settle(t);
    expect(ui.ended, ['c1']);

    api.activeCall = incoming(status: 'active', accepted: 'web-lan');
    ui.emit(const SystemCallShown('c1'));
    await settle(t);
    expect(ui.ended, ['c1', 'c1']);
  });

  callTest('lỗi mạng khi hỏi /active → không tắt oan (chuông tự hết giờ)', (
    t,
  ) async {
    build();
    await settle(t);
    api.activeError = StateError('offline');
    ui.emit(const SystemCallShown('c1'));
    await settle(t);
    expect(ui.ended, isEmpty);
  });

  callTest('Nhận ở màn hệ thống → POST accept rồi màn gọi + WebRTC Đợt 2', (
    t,
  ) async {
    final c = build();
    await settle(t);
    api.activeCall = incoming();
    ui.emit(const SystemCallShown('c1'));
    await settle(t);
    ui.emit(const SystemCallAccepted('c1'));
    await settle(t);
    expect(api.log, contains('accept:c1:$myDevice'));
    expect(c.call.phase, CallPhase.connecting);
    expect(
      ui.ended,
      isEmpty,
      reason: 'cuộc đã nhận qua CallKit giữ tới khi kết thúc',
    );

    // Bên kia cúp máy → đóng CallKit; plugin bắn lại "kết thúc" → bỏ qua.
    remote.add(incoming(status: 'ended', accepted: myDevice));
    await settle(t);
    expect(ui.ended, ['c1']);
    api.log.clear();
    ui.emit(const SystemCallEnded('c1'));
    await settle(t);
    expect(api.log, isNot(contains('end:c1:hangup')));
  });

  callTest('Nhận ở CallKit → không tự đặt loa (setActive giành phiên âm thanh '
      'với CallKit làm câm cả hai chiều)', (t) async {
    build();
    await settle(t);
    api.activeCall = incoming();
    ui.emit(const SystemCallShown('c1'));
    await settle(t);
    ui.emit(const SystemCallAccepted('c1'));
    await settle(t);
    expect(audio.peers, isNotEmpty, reason: 'WebRTC đã dựng');
    expect(audio.speaker, isEmpty);
  });

  callTest('Nhận trong app (không qua CallKit) → vẫn đặt loa trong như cũ', (
    t,
  ) async {
    final c = build();
    await settle(t);
    foreground = true;
    remote.add(incoming());
    await settle(t);
    await c.accept();
    await settle(t);
    expect(audio.peers, isNotEmpty);
    expect(audio.speaker, [false]);
  });

  callTest('Nhận khi máy khác đã nhận (409 answered_elsewhere) → đóng CallKit '
      '+ "Đang nói ở máy khác"', (t) async {
    final c = build();
    await settle(t);
    api.activeCall = incoming();
    api.acceptError = conflict('answered_elsewhere');
    ui.emit(const SystemCallAccepted('c1'));
    await settle(t);
    expect(api.log, contains('accept:c1:$myDevice'));
    expect(c.call.phase, CallPhase.ended);
    expect(c.call.outcome, CallOutcome.answeredElsewhere);
    expect(
      callOutcomeText(CallOutcome.answeredElsewhere),
      'Đang nói ở máy khác',
    );
    expect(ui.ended, ['c1']);
  });

  callTest(
    'Nhận nhưng cuộc đã hết (/active rỗng) → đóng CallKit, không accept',
    (t) async {
      build();
      await settle(t);
      api.activeCall = null;
      ui.emit(const SystemCallAccepted('c1'));
      await settle(t);
      expect(api.log, isNot(contains('accept:c1:$myDevice')));
      expect(ui.ended, ['c1']);
    },
  );

  callTest('Từ chối ở màn hệ thống → POST reject', (t) async {
    final c = build();
    await settle(t);
    api.activeCall = incoming();
    ui.emit(const SystemCallShown('c1'));
    await settle(t);
    ui.emit(const SystemCallDeclined('c1'));
    await settle(t);
    expect(api.log, contains('reject:c1'));
    expect(c.call.phase, CallPhase.ended);
    expect(
      ui.ended,
      isEmpty,
      reason: 'màn hệ thống tự đóng — không đóng lại lần nữa',
    );
  });

  callTest('Từ chối khi controller chưa biết cuộc → vẫn reject', (t) async {
    build();
    await settle(t);
    ui.emit(const SystemCallDeclined('c9'));
    await settle(t);
    expect(api.log, contains('reject:c9'));
  });

  callTest('app ĐANG MỞ: CallKit (push VoIP) đóng lặng, màn trong app đổ '
      'chuông — không hai màn, không reject', (t) async {
    final c = build();
    await settle(t);
    foreground = true;
    api.activeCall = incoming();
    ui.emit(const SystemCallShown('c1'));
    await settle(t);
    expect(ui.ended, ['c1']);
    expect(c.call.phase, CallPhase.incoming);
    expect(ringer.log, contains('start:incoming'));
    // Plugin bắn "Từ chối" cho chính lệnh đóng → bỏ qua.
    ui.emit(const SystemCallDeclined('c1'));
    await settle(t);
    expect(api.log, isNot(contains('reject:c1')));
    expect(c.call.phase, CallPhase.incoming);
  });

  callTest('socket đưa cuộc tới khi app ở nền rồi CallKit hiện → tắt "ting"; '
      'Nhận trong app → đóng CallKit lặng', (t) async {
    final c = build();
    await settle(t);
    remote.add(incoming());
    await settle(t);
    expect(ringer.log, contains('start:incoming'));
    api.activeCall = incoming();
    ringer.log.clear();
    ui.emit(const SystemCallShown('c1'));
    await settle(t);
    expect(ringer.log, contains('stop'));

    await c.accept();
    await settle(t);
    expect(ui.ended, ['c1']);
    ui.emit(const SystemCallDeclined('c1'));
    await settle(t);
    expect(api.log, isNot(contains('reject:c1')));
  });

  callTest('mở app từ trạng thái tắt: đã bấm Nhận trước khi Flutter sẵn sàng '
      '→ đọc activeCalls() rồi khôi phục đúng cuộc', (t) async {
    final c = build();
    ready = false;
    await settle(t);
    ui.active = [const SystemActiveCall('c1', accepted: true)];
    api.activeCall = incoming();
    // Sự kiện tới khi chưa đăng nhập xong: xếp hàng.
    ui.emit(const SystemCallMuted('c1', true));
    await settle(t);
    expect(api.log, isNot(contains('accept:c1:$myDevice')));
    ready = true;
    await co.ready();
    await settle(t);
    expect(api.log.where((l) => l == 'accept:c1:$myDevice'), hasLength(1));
    expect(c.call.phase, CallPhase.connecting);
    expect(ui.ended, isEmpty);
  });

  callTest('mở app: cuộc CallKit còn đổ chuông nhưng máy chủ đã huỷ → đóng', (
    t,
  ) async {
    build();
    ready = false;
    await settle(t);
    ui.active = [const SystemActiveCall('c1')];
    api.activeCall = null;
    ready = true;
    await co.ready();
    await settle(t);
    expect(ui.ended, ['c1']);
  });

  callTest('Từ chối trước khi đăng nhập xong → gửi sau khi sẵn sàng', (
    t,
  ) async {
    build();
    ready = false;
    await settle(t);
    ui.emit(const SystemCallDeclined('c2'));
    await settle(t);
    expect(api.log, isNot(contains('reject:c2')));
    ready = true;
    await co.ready();
    await settle(t);
    expect(api.log, contains('reject:c2'));
  });

  callTest('kết thúc / tắt tiếng từ màn CallKit khi đang nói', (t) async {
    final c = build();
    await settle(t);
    api.activeCall = incoming();
    ui.emit(const SystemCallAccepted('c1'));
    await settle(t);
    ui.emit(const SystemCallMuted('c1', true));
    await settle(t);
    expect(c.state.muted, isTrue);
    ui.emit(const SystemCallEnded('c1'));
    await settle(t);
    expect(api.log, contains('end:c1:hangup'));
  });

  callTest('push FCM ở tiền cảnh: đến → hỏi lại /active; hết chuông → đóng màn '
      'hệ thống nếu có', (t) async {
    build();
    await settle(t);
    api.log.clear();
    co.onForegroundPush(
      const IncomingCallPush(
        callId: 'c1',
        tenantId: 't1',
        roomId: 'r1',
        callerId: peerId,
        callerName: 'Lan',
      ),
    );
    await settle(t);
    expect(api.log, ['active']);
    expect(ui.ended, isEmpty);
  });

  test('token VoIP đổi → báo đăng ký lại push', () async {
    final fake = FakeSystemCallUi();
    final c = SystemCallCoordinator(
      ui: fake,
      controller: () => null,
      inForeground: () => false,
    )..start();
    final got = c.voipTokenChanges.first;
    fake.emit(const SystemVoipTokenChanged());
    await got.timeout(const Duration(seconds: 2));
    c.dispose();
  });
}
