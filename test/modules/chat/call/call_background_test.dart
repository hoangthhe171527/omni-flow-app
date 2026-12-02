import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/chat/data/call_background.dart';
import 'package:omni_app/modules/chat/data/callkit_system_call_ui.dart';
import 'package:omni_app/modules/chat/domain/call_ports.dart';
import 'package:omni_app/modules/chat/domain/chat_call_push.dart';

import 'call_fakes.dart' show FakeSystemCallUi;

/// Push đổ chuông Android (FCM data-only, hợp đồng API #192) trong isolate
/// nền + Từ chối lúc app đã tắt + ánh xạ plugin CallKit.
void main() {
  final now = DateTime.utc(2026, 12, 2, 3);
  int unix(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

  Map<String, dynamic> incomingData({DateTime? expires}) => {
    'type': 'chat.call.incoming',
    'tenant_id': 't1',
    'call_id': '0193a1b2-0000-7000-8000-00000000c001',
    'room_id': 'r1',
    'caller_id': 'u-lan',
    'caller_name': 'Trần Thị Lan',
    'caller_avatar': '',
    'created_at': '2026-12-02T03:00:00+00:00',
    'expires_at': '${unix(expires ?? now.add(const Duration(seconds: 40)))}',
  };

  group('FCM nền', () {
    test('chat.call.incoming → màn đổ chuông với đúng extra, hết giờ theo '
        'expires_at', () async {
      final ui = FakeSystemCallUi();
      var registered = 0;
      await handleCallPush(
        incomingData(),
        ui: ui,
        now: now,
        registerDeclineHandler: () async => registered++,
      );
      expect(registered, 1, reason: 'Từ chối lúc app tắt phải có nơi nhận');
      final c = ui.shown.single;
      expect(c.id, '0193a1b2-0000-7000-8000-00000000c001');
      expect(c.callerName, 'Trần Thị Lan');
      expect(c.callerAvatar, isNull);
      expect(c.ringFor, const Duration(seconds: 40));
      final params = callKitParamsOf(c);
      expect(params.id, c.id);
      expect(params.duration, 40000);
      expect(params.extra, {
        'type': 'chat.call.incoming',
        'call_id': c.id,
        'room_id': 'r1',
        'caller_id': 'u-lan',
        'tenant_id': 't1',
      });
      expect(params.missedCallNotification?.showNotification, isFalse);
      expect(params.android?.ringtonePath, 'system_ringtone_default');
      expect(params.ios?.supportsVideo, isFalse);
    });

    test('push tới muộn (quá expires_at) → không đổ chuông', () async {
      final ui = FakeSystemCallUi();
      await handleCallPush(
        incomingData(expires: now.subtract(const Duration(seconds: 1))),
        ui: ui,
        now: now,
      );
      expect(ui.shown, isEmpty);
    });

    test('chat.call.ended → tắt màn đổ chuông', () async {
      final ui = FakeSystemCallUi();
      await handleCallPush(
        {
          'type': 'chat.call.ended',
          'call_id': 'c1',
          'status': 'cancelled',
          'end_reason': '',
          'accepted_device_id': '',
        },
        ui: ui,
        now: now,
      );
      expect(ui.ended, ['c1']);
    });

    test(
      'ended (status active) cho cuộc CHÍNH máy này đã Nhận → không cúp',
      () async {
        final ui = FakeSystemCallUi()
          ..active = [const SystemActiveCall('c1', accepted: true)];
        await handleCallPush(
          {
            'type': 'chat.call.ended',
            'call_id': 'c1',
            'status': 'active',
            'accepted_device_id': 'app-me-1',
          },
          ui: ui,
          now: now,
        );
        expect(ui.ended, isEmpty);
      },
    );

    test('push không phải gọi thoại → bỏ qua', () async {
      final ui = FakeSystemCallUi();
      await handleCallPush(
        {'type': 'chat_message', 'room_id': 'r1'},
        ui: ui,
        now: now,
      );
      expect(ui.shown, isEmpty);
      expect(ui.ended, isEmpty);
      expect(ChatCallPush.isCallType({'type': 'chat.call.ended'}), isTrue);
      expect(ChatCallPush.isCallType({'type': 'chat_message'}), isFalse);
    });
  });

  group('Từ chối lúc app đã tắt (isolate nền)', () {
    test('có phiên → POST reject kèm Bearer + X-Tenant-Id của cuộc', () async {
      final sent = <(String, Map<String, String>)>[];
      final r = await rejectInBackground(
        callId: 'c1',
        tenantId: 't1',
        readToken: () async => 'jwt-1',
        post: (path, headers) async => sent.add((path, headers)),
      );
      expect(r, BackgroundRejectResult.sent);
      expect(sent.single.$1, '/api/v1/chat/calls/c1/reject');
      expect(sent.single.$2['Authorization'], 'Bearer jwt-1');
      expect(sent.single.$2['X-Tenant-Id'], 't1');
    });

    test('thiếu JWT (đã đăng xuất / kho khoá) → không gửi; người gọi chờ hết '
        '45 s', () async {
      var posts = 0;
      final r = await rejectInBackground(
        callId: 'c1',
        tenantId: 't1',
        readToken: () async => null,
        post: (_, _) async => posts++,
      );
      expect(r, BackgroundRejectResult.noSession);
      expect(posts, 0);

      final r2 = await rejectInBackground(
        callId: 'c1',
        tenantId: 't1',
        readToken: () async => throw StateError('keychain locked'),
        post: (_, _) async => posts++,
      );
      expect(r2, BackgroundRejectResult.noSession);
      expect(posts, 0);
    });

    test('lỗi mạng / 401 → failed, không ném', () async {
      final r = await rejectInBackground(
        callId: 'c1',
        tenantId: 't1',
        readToken: () async => 'jwt-1',
        post: (_, _) async => throw StateError('401'),
      );
      expect(r, BackgroundRejectResult.failed);
    });
  });

  group('ánh xạ sự kiện plugin', () {
    const params = CallKitParams(
      id: 'C1',
      extra: {'call_id': 'c1'},
      isAccepted: true,
    );

    test('Nhận / Từ chối / Kết thúc / hết giờ / tắt tiếng / token VoIP', () {
      expect(
        systemCallEventOf(const CallEventActionCallAccept(params)),
        isA<SystemCallAccepted>().having((e) => e.callId, 'id', 'c1'),
      );
      expect(
        systemCallEventOf(const CallEventActionCallDecline(params)),
        isA<SystemCallDeclined>(),
      );
      expect(
        systemCallEventOf(const CallEventActionCallEnded(params)),
        isA<SystemCallEnded>(),
      );
      expect(
        systemCallEventOf(const CallEventActionCallIncoming(params)),
        isA<SystemCallShown>(),
      );
      expect(
        systemCallEventOf(const CallEventActionCallTimeout('C1')),
        isA<SystemCallTimedOut>().having((e) => e.callId, 'id', 'c1'),
      );
      expect(
        systemCallEventOf(const CallEventActionCallToggleMute('c1', true)),
        isA<SystemCallMuted>().having((e) => e.muted, 'muted', isTrue),
      );
      expect(
        systemCallEventOf(const CallEventActionDidUpdateDevicePushTokenVoip()),
        isA<SystemVoipTokenChanged>(),
      );
      expect(systemCallEventOf(null), isNull);
    });
  });
}
