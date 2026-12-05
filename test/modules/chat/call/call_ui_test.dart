import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:omni_app/modules/chat/application/call/call_providers.dart';
import 'package:omni_app/modules/chat/application/chat_providers.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/data/chat_api.dart';
import 'package:omni_app/modules/chat/data/chat_call_api.dart';
import 'package:omni_app/modules/chat/domain/call_ports.dart';
import 'package:omni_app/modules/chat/domain/chat_call.dart';
import 'package:omni_app/modules/chat/domain/chat_format.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';
import 'package:omni_app/modules/chat/presentation/call/call_host.dart';
import 'package:omni_app/modules/chat/presentation/chat_room_page.dart';
import 'package:omni_app/modules/chat/routes.dart';

import '../chat_fakes.dart' as chat;
import 'call_fakes.dart';

/// Giao diện gọi thoại (thiết kế "Gọi thoại" 1 · 2b · 3): nút ở đầu phòng,
/// màn gọi, thanh xanh khi thu nhỏ, tấm micro, nhật ký trong luồng.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  late FakeCallApi api;
  late FakeAudio audio;
  late FakeSignalHub signal;
  late StreamController<ChatCall> remote;
  final containers = <ProviderContainer>[];

  void uiTest(String name, Future<void> Function(WidgetTester t) body) {
    testWidgets(name, (t) async {
      containers.clear();
      await body(t);
      await t.pumpWidget(const SizedBox());
      for (final c in containers) {
        c.dispose();
      }
      await t.pump(const Duration(seconds: 30));
    });
  }

  ChatMessage callMsg(
    int seq,
    String status, {
    String caller = chat.me,
    int duration = 0,
  }) {
    final json = chat.msgJson(seq, sender: caller, kind: 'call', body: '');
    json['call'] = {
      'id': 'call-$seq',
      'status': status,
      'duration_s': duration,
      'caller_id': caller,
      'end_reason': null,
    };
    return ChatMessage.fromJson(json);
  }

  Future<ProviderContainer> pump(
    WidgetTester t,
    Widget home, {
    chat.FakeChatApi? chatApi,
    bool enabled = true,
  }) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    api = FakeCallApi();
    audio = FakeAudio();
    signal = FakeSignalHub();
    remote = StreamController<ChatCall>.broadcast();
    addTearDown(remote.close);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => home),
        GoRoute(
          path: '/chat',
          name: ChatRoutes.list,
          builder: (_, _) => const Scaffold(body: Text('danh sách')),
        ),
      ],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer(
      overrides: [
        chatApiProvider.overrideWithValue(chatApi ?? chat.FakeChatApi()),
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
        chatCallEnabledProvider.overrideWithValue(enabled),
        chatCallApiProvider.overrideWithValue(api),
        chatCallAudioProvider.overrideWithValue(audio),
        chatCallSignalProvider.overrideWithValue(signal.join),
        chatCallRingerProvider.overrideWithValue(FakeRinger()),
        chatCallDeviceIdProvider.overrideWithValue(myDevice),
        chatCallRemoteProvider.overrideWithValue(remote.stream),
        chatSystemCallUiProvider.overrideWithValue(const NoSystemCallUi()),
      ],
    );
    containers.add(container);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          builder: (_, child) => ChatCallHost(child: child!),
        ),
      ),
    );
    await t.pumpAndSettle();
    return container;
  }

  final callBtn = find.byKey(const Key('chat-room-call'));

  uiTest('nút gọi: có ở phòng 1-1; không ở nhóm; không khi cờ tắt', (t) async {
    final direct = chat.FakeChatApi(room: chat.roomOf(type: 'direct'));
    await pump(t, const ChatRoomPage(roomId: 'r1'), chatApi: direct);
    expect(callBtn, findsOneWidget);

    await pump(t, const ChatRoomPage(roomId: 'r1'));
    expect(callBtn, findsNothing, reason: 'phòng nhóm');

    await pump(
      t,
      const ChatRoomPage(roomId: 'r1'),
      chatApi: chat.FakeChatApi(room: chat.roomOf(type: 'direct')),
      enabled: false,
    );
    expect(callBtn, findsNothing, reason: 'cờ chat_call tắt');
  });

  uiTest(
    'bấm gọi → màn Đang gọi…; ⌄ → thanh xanh trên mọi màn; chạm → mở lại',
    (t) async {
      final direct = chat.FakeChatApi(room: chat.roomOf(type: 'direct'));
      await pump(t, const ChatRoomPage(roomId: 'r1'), chatApi: direct);
      await t.tap(callBtn);
      await t.pump();
      await t.pump();
      expect(api.log, contains('start:r1:$myDevice'));
      expect(find.byKey(const Key('chat-call-screen')), findsOneWidget);
      expect(find.text('Đang gọi…'), findsOneWidget);
      expect(find.text('Trần Thị Lan'), findsWidgets);

      remote.add(callOf(rang: true));
      await t.pump();
      await t.pump();
      expect(find.text('Đổ chuông…'), findsOneWidget);

      remote.add(callOf(status: 'active', rang: true, accepted: 'web-lan'));
      await t.pump();
      await t.pump();
      signal.deliver('answer', {'sdp': 'a', 'from_device': 'web-lan'});
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      // Bên kia đã nhận, chưa có tiếng: "Đang kết nối…" + vòng nhịp, chưa
      // có đồng hồ.
      expect(find.text('Đang kết nối…'), findsOneWidget);
      expect(
        find.byKey(const Key('chat-call-connecting-ring')),
        findsOneWidget,
      );
      expect(find.textContaining(RegExp(r'^\d+:\d\d$')), findsNothing);
      audio.peer.link?.call(PeerLinkState.connected);
      await t.pump(const Duration(seconds: 3));
      expect(find.text('Đang kết nối…'), findsNothing);
      expect(find.byKey(const Key('chat-call-connecting-ring')), findsNothing);
      expect(find.byKey(const Key('chat-call-status')), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'^\d+:\d\d(:\d\d)?$')),
        findsOneWidget,
      );

      await t.tap(find.byKey(const Key('chat-call-minimize')));
      await t.pump();
      expect(find.byKey(const Key('chat-call-screen')), findsNothing);
      expect(find.byKey(const Key('chat-call-bar')), findsOneWidget);
      expect(find.textContaining('Chạm để quay lại'), findsOneWidget);
      // Vẫn nhắn được: màn phòng còn dưới thanh.
      expect(find.byType(ChatRoomPage), findsOneWidget);

      await t.tap(find.byKey(const Key('chat-call-bar')));
      await t.pump();
      expect(find.byKey(const Key('chat-call-screen')), findsOneWidget);

      await t.tap(find.byKey(const Key('chat-call-hangup')));
      await t.pump();
      expect(api.log, contains('end:c1:hangup'));
      expect(find.textContaining('Đã kết thúc'), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
      expect(find.byKey(const Key('chat-call-screen')), findsNothing);
    },
  );

  uiTest('cuộc gọi đến khi app đang mở: Từ chối / Nhận', (t) async {
    await pump(t, const Scaffold(body: Text('màn bất kỳ')));
    remote.add(callOf(caller: peerId, callee: meId));
    await t.pump();
    await t.pump();
    expect(find.text('Cuộc gọi thoại · Viomni'), findsOneWidget);
    expect(find.byKey(const Key('chat-call-minimize')), findsNothing);
    await t.tap(find.byKey(const Key('chat-call-accept')));
    await t.pump();
    await t.pump();
    expect(api.log, contains('accept:c1:$myDevice'));
    // Máy chủ đã nhận nhưng chưa có tiếng: chưa chạy đồng hồ (như web).
    expect(find.text('Đang kết nối…'), findsOneWidget);
    expect(find.text('0:00'), findsNothing);
    expect(find.byKey(const Key('chat-call-connecting-ring')), findsOneWidget);

    remote.add(callOf(id: 'c2', caller: peerId, callee: meId));
    await t.pump();
    // Đang bận cuộc c1: cuộc c2 không chiếm màn.
    expect(find.byKey(const Key('chat-call-accept')), findsNothing);
  });

  uiTest('Từ chối cuộc đến → reject + "Đã từ chối"', (t) async {
    await pump(t, const Scaffold(body: Text('màn bất kỳ')));
    remote.add(callOf(caller: peerId, callee: meId));
    await t.pump();
    await t.pump();
    await t.tap(find.byKey(const Key('chat-call-reject')));
    await t.pump();
    expect(api.log, contains('reject:c1'));
    expect(find.text('Đã từ chối'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
  });

  uiTest('micro bị từ chối → tấm "Cần micro để gọi" + Mở Cài đặt', (t) async {
    final direct = chat.FakeChatApi(room: chat.roomOf(type: 'direct'));
    await pump(t, const ChatRoomPage(roomId: 'r1'), chatApi: direct);
    audio.micAllowed = false;
    await t.tap(callBtn);
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('chat-call-mic-sheet')), findsOneWidget);
    expect(find.text('Cần micro để gọi'), findsOneWidget);
    expect(find.text('Cài đặt › Viomni › Micro'), findsOneWidget);
    expect(api.log.where((l) => l.startsWith('start')), isEmpty);
    await t.tap(find.byKey(const Key('chat-call-mic-settings')));
    await t.pump();
    expect(audio.settingsOpened, 1);
    await t.tap(find.byKey(const Key('chat-call-mic-later')));
    await t.pump();
    expect(find.byKey(const Key('chat-call-mic-sheet')), findsNothing);
  });

  uiTest('nhật ký trong luồng: chữ theo vai, chạm = gọi lại', (t) async {
    final direct = chat.FakeChatApi(
      room: chat.roomOf(type: 'direct', seq: 5, lastRead: 5),
      messages: [
        callMsg(1, 'ended', duration: 222),
        callMsg(2, 'missed', caller: chat.lan),
        callMsg(3, 'missed'),
        callMsg(4, 'rejected', caller: chat.lan),
        callMsg(5, 'busy'),
      ],
    );
    await pump(t, const ChatRoomPage(roomId: 'r1'), chatApi: direct);
    expect(find.text('Cuộc gọi thoại'), findsOneWidget);
    expect(find.text('3:42'), findsOneWidget);
    expect(find.text('Cuộc gọi nhỡ'), findsOneWidget);
    expect(find.text('Không trả lời'), findsOneWidget);
    expect(find.text('Đã từ chối'), findsOneWidget);
    expect(find.text('Máy bận'), findsOneWidget);
    expect(find.text('Gọi lại'), findsNWidgets(5));
    await t.tap(find.text('Cuộc gọi nhỡ'));
    await t.pump();
    await t.pump();
    expect(api.log, contains('start:r1:$myDevice'));
    await t.tap(find.byKey(const Key('chat-call-hangup')));
    await t.pump(const Duration(seconds: 3));
  });

  uiTest('cờ tắt: nhật ký vẫn hiện nhưng không có "Gọi lại"', (t) async {
    final direct = chat.FakeChatApi(
      room: chat.roomOf(type: 'direct', seq: 1, lastRead: 1),
      messages: [callMsg(1, 'ended', duration: 65)],
    );
    await pump(
      t,
      const ChatRoomPage(roomId: 'r1'),
      chatApi: direct,
      enabled: false,
    );
    expect(find.text('Cuộc gọi thoại'), findsOneWidget);
    expect(find.text('Gọi lại'), findsNothing);
  });

  test('xem trước danh sách phòng theo vai (last_message.call)', () {
    ChatRoom room(String caller, String status, {int d = 0}) =>
        ChatRoom.fromJson({
          'id': 'r',
          'type': 'direct',
          'seq': 1,
          'last_read_seq': 0,
          'unread': 1,
          'last_message': {
            'id': 'm',
            'sender_id': caller,
            'sender_name': 'x',
            'kind': 'call',
            'preview': 'Cuộc gọi thoại',
            'recalled': false,
            'call': {
              'id': 'c',
              'status': status,
              'duration_s': d,
              'caller_id': caller,
            },
          },
        });
    expect(
      ChatFormat.preview(room(chat.me, 'ended', d: 222), chat.me),
      'Cuộc gọi thoại · 3:42',
    );
    expect(
      ChatFormat.preview(room(chat.lan, 'missed'), chat.me),
      'Cuộc gọi nhỡ',
    );
    expect(
      ChatFormat.preview(room(chat.me, 'missed'), chat.me),
      'Không trả lời',
    );
  });
}
