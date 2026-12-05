import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:omni_app/modules/chat/application/call/call_providers.dart';
import 'package:omni_app/modules/chat/application/chat_providers.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/data/chat_api.dart';
import 'package:omni_app/modules/chat/data/chat_call_api.dart';
import 'package:omni_app/modules/chat/domain/call_ports.dart';
import 'package:omni_app/modules/chat/domain/chat_call.dart';
import 'package:omni_app/modules/chat/presentation/call/call_host.dart';

import '../chat_fakes.dart' as chat;
import 'call_fakes.dart';

/// Android: màn gọi hiện trên màn khoá CHỈ khi đang mở to (bấm Nhận trên màn
/// khoá thì thấy ngay màn gọi); thu nhỏ / hết cuộc thì tắt — app không lộ
/// ra khi máy đang khoá.
void main() {
  testWidgets('bật khi màn gọi mở to; tắt khi thu nhỏ, mở lại, hết cuộc', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final lock = FakeCallLockScreen();
    final api = FakeCallApi();
    final remote = StreamController<ChatCall>.broadcast();
    addTearDown(remote.close);
    final container = ProviderContainer(
      overrides: [
        chatApiProvider.overrideWithValue(chat.FakeChatApi()),
        chatPermsProvider.overrideWithValue(
          const ChatPerms(available: true, canUse: true),
        ),
        chatMeProvider.overrideWithValue((id: chat.me, name: 'Tôi')),
        chatRealtimeHubProvider.overrideWith((ref) {
          final hub = ChatRealtimeHub();
          ref.onDispose(hub.dispose);
          return hub;
        }),
        realtimeStatusProvider.overrideWith(
          (ref) => Stream.value(RealtimeStatus.disabled),
        ),
        chatCallEnabledProvider.overrideWithValue(true),
        chatCallApiProvider.overrideWithValue(api),
        chatCallAudioProvider.overrideWithValue(FakeAudio()),
        chatCallSignalProvider.overrideWithValue(FakeSignalHub().join),
        chatCallRingerProvider.overrideWithValue(FakeRinger()),
        chatCallDeviceIdProvider.overrideWithValue(myDevice),
        chatCallRemoteProvider.overrideWithValue(remote.stream),
        chatSystemCallUiProvider.overrideWithValue(const NoSystemCallUi()),
        chatCallLockScreenProvider.overrideWithValue(lock),
      ],
    );
    addTearDown(container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: ChatCallHost(child: Scaffold(body: Text('màn bất kỳ'))),
        ),
      ),
    );
    await t.pump();
    expect(lock.log, isEmpty, reason: 'không có cuộc: không đụng cờ');

    // Cuộc đến → màn gọi mở to.
    remote.add(callOf(caller: peerId, callee: meId));
    await t.pump();
    await t.pump();
    expect(lock.log, [true]);

    await t.tap(find.byKey(const Key('chat-call-accept')));
    await t.pump();
    await t.pump();
    expect(lock.log, [true], reason: 'vẫn mở to: không gọi lặp');

    // Thu nhỏ → app hiện ra → tắt.
    await t.tap(find.byKey(const Key('chat-call-minimize')));
    await t.pump();
    expect(lock.log, [true, false]);

    await t.tap(find.byKey(const Key('chat-call-bar')));
    await t.pump();
    expect(lock.log, [true, false, true]);

    // Kết thúc → màn "Đã kết thúc" 2 s rồi đóng → tắt.
    await t.tap(find.byKey(const Key('chat-call-hangup')));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    expect(lock.log.last, isFalse);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });
}
