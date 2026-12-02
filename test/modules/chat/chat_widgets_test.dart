import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/realtime/realtime_client.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/design/tokens/tokens.dart';
import 'package:omni_app/modules/chat/application/chat_providers.dart';
import 'package:omni_app/modules/chat/application/chat_realtime.dart';
import 'package:omni_app/modules/chat/data/chat_api.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';
import 'package:omni_app/modules/chat/presentation/chat_list_page.dart';
import 'package:omni_app/modules/chat/presentation/chat_new_sheet.dart';
import 'package:omni_app/modules/chat/presentation/chat_room_page.dart';
import 'package:omni_app/modules/chat/presentation/widgets/chat_composer.dart';

import 'chat_fakes.dart';

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<void> pump(
    WidgetTester t,
    Widget home, {
    required FakeChatApi api,
    ChatPerms perms = const ChatPerms(available: true, canUse: true),
    bool settle = true,
    double textScale = 1,
  }) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          chatApiProvider.overrideWithValue(api),
          chatPermsProvider.overrideWithValue(perms),
          chatMeProvider.overrideWithValue((id: me, name: 'Tôi')),
          chatRealtimeHubProvider.overrideWith((ref) {
            final hub = ChatRealtimeHub();
            ref.onDispose(hub.dispose);
            return hub;
          }),
          realtimeStatusProvider.overrideWith(
            (ref) => Stream.value(RealtimeStatus.disabled),
          ),
        ],
        child: MaterialApp(
          home: home,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
    }
  }

  group('Danh sách Nhắn tin', () {
    testWidgets('đang tải: khung xương, chưa có dòng', (t) async {
      final api = FakeChatApi()..roomsGate = Completer<void>();
      await pump(t, const ChatListPage(), api: api, settle: false);
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byType(OmniSkeletonBox), findsWidgets);
      expect(find.byKey(const Key('chat-list-empty')), findsNothing);
      api.roomsGate!.complete();
    });

    testWidgets('trống: một nút "Nhắn tin mới", ẩn nút +', (t) async {
      await pump(t, const ChatListPage(), api: FakeChatApi());
      expect(find.text('Chưa có cuộc trò chuyện'), findsOneWidget);
      expect(find.text('Nhắn tin mới'), findsOneWidget);
      expect(find.byKey(const Key('chat-new')), findsNothing);
    });

    testWidgets('lỗi tải: câu lỗi + Thử lại tải lại', (t) async {
      final api = FakeChatApi()
        ..roomsError = const NetworkException('Không có kết nối mạng.');
      await pump(t, const ChatListPage(), api: api);
      expect(find.text('Không tải được tin nhắn'), findsOneWidget);
      api
        ..roomsError = null
        ..roomList = [roomOf(id: 'a', name: 'Nhóm Kho')];
      await t.tap(find.text('Thử lại'));
      await t.pumpAndSettle();
      expect(find.text('Nhóm Kho'), findsOneWidget);
    });

    testWidgets(
      'chưa đọc = chấm đỏ không số; ghim ở nhóm riêng; lọc Chưa đọc',
      (t) async {
        final api = FakeChatApi()
          ..roomList = [
            roomOf(
              id: 'p',
              name: 'Xưởng lên dây',
              pinned: true,
              seq: 6,
              lastRead: 5,
            ),
            roomOf(id: 'a', name: 'Giao hàng', seq: 4, lastRead: 4),
          ];
        await pump(t, const ChatListPage(), api: api);
        expect(find.text('ĐÃ GHIM'), findsOneWidget);
        expect(find.text('GẦN ĐÂY'), findsOneWidget);
        expect(find.byType(OmniUnreadDot), findsOneWidget);
        // Không số chưa đọc trên dòng.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('chat-row-p')),
            matching: find.text('1'),
          ),
          findsNothing,
        );
        expect(find.byKey(const Key('chat-new')), findsOneWidget);

        await t.tap(find.text('Chưa đọc'));
        await t.pumpAndSettle();
        expect(find.text('Xưởng lên dây'), findsOneWidget);
        expect(find.text('Giao hàng'), findsNothing);
      },
    );

    group('viên lọc (duyệt 02/12/2026)', () {
      FakeChatApi rooms() => FakeChatApi()
        ..roomList = [
          roomOf(id: 'u', name: 'Xưởng lên dây', seq: 6, lastRead: 5),
          roomOf(id: 'a', name: 'Giao hàng', seq: 4, lastRead: 4),
        ];

      BoxDecoration pillBox(WidgetTester t, String key) =>
          t
                  .widget<AnimatedContainer>(
                    find.descendant(
                      of: find.byKey(Key(key)),
                      matching: find.byType(AnimatedContainer),
                    ),
                  )
                  .decoration!
              as BoxDecoration;

      testWidgets('chọn = nền mực, chưa chọn = nền xám; số chỉ ở Chưa đọc', (
        t,
      ) async {
        await pump(t, const ChatListPage(), api: rooms());
        final scheme = Theme.of(
          t.element(find.byType(ChatListPage)),
        ).colorScheme;
        expect(find.byType(OmniSegmented), findsNothing);
        expect(pillBox(t, 'chat-filter-all').color, scheme.onSurface);
        expect(
          pillBox(t, 'chat-filter-unread').color,
          scheme.surfaceContainerHighest,
        );
        expect(pillBox(t, 'chat-filter-all').borderRadius, OmniRadius.pillAll);
        final counts = find.byKey(const Key('omni-pill-count'));
        expect(counts, findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('chat-filter-unread')),
            matching: counts,
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('chat-filter-groups')),
            matching: find.byType(Text),
          ),
          findsOneWidget,
          reason: 'Nhóm không số',
        );
        expect(
          t.getSize(find.byKey(const Key('chat-filter-all'))).height,
          greaterThanOrEqualTo(44),
        );
        expect(
          t
              .getSize(
                find.descendant(
                  of: find.byKey(const Key('chat-filter-all')),
                  matching: find.byType(AnimatedContainer),
                ),
              )
              .height,
          34,
        );

        await t.tap(find.byKey(const Key('chat-filter-unread')));
        await t.pumpAndSettle();
        expect(pillBox(t, 'chat-filter-unread').color, scheme.onSurface);
        expect(find.text('Giao hàng'), findsNothing);
      });

      testWidgets('lọc ra rỗng: "Xem tất cả" gỡ lọc', (t) async {
        final api = FakeChatApi()
          ..roomList = [
            roomOf(id: 'a', name: 'Giao hàng', seq: 4, lastRead: 4),
          ];
        await pump(t, const ChatListPage(), api: api);
        await t.tap(find.byKey(const Key('chat-filter-unread')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('chat-filter-empty')), findsOneWidget);
        expect(find.text('Không có tin chưa đọc'), findsOneWidget);
        await t.tap(find.text('Xem tất cả'));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('chat-filter-empty')), findsNothing);
        expect(find.text('Giao hàng'), findsOneWidget);
      });

      testWidgets('chữ 1.3×: viên co theo chữ, không tràn, không cắt', (
        t,
      ) async {
        await pump(t, const ChatListPage(), api: rooms(), textScale: 1.3);
        expect(t.takeException(), isNull);
        final text = t.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('chat-filter-unread')),
            matching: find.text('Chưa đọc'),
          ),
        );
        expect(text.overflow, isNot(TextOverflow.ellipsis));
        expect(
          find.descendant(
            of: find.byKey(const Key('chat-list-filter')),
            matching: find.byType(SingleChildScrollView),
          ),
          findsOneWidget,
        );
      });

      testWidgets('tối: viên chọn trắng chữ đen', (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              chatApiProvider.overrideWithValue(rooms()),
              chatPermsProvider.overrideWithValue(
                const ChatPerms(available: true, canUse: true),
              ),
              chatMeProvider.overrideWithValue((id: me, name: 'Tôi')),
              chatRealtimeHubProvider.overrideWith((ref) {
                final hub = ChatRealtimeHub();
                ref.onDispose(hub.dispose);
                return hub;
              }),
              realtimeStatusProvider.overrideWith(
                (ref) => Stream.value(RealtimeStatus.disabled),
              ),
            ],
            child: MaterialApp(
              theme: OmniTheme.dark(TargetPlatform.android),
              home: const ChatListPage(),
            ),
          ),
        );
        await t.pumpAndSettle();
        final scheme = Theme.of(
          t.element(find.byType(ChatListPage)),
        ).colorScheme;
        expect(pillBox(t, 'chat-filter-all').color, scheme.onSurface);
        expect(scheme.onSurface.computeLuminance(), greaterThan(0.8));
        final label = t.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('chat-filter-all')),
            matching: find.text('Tất cả'),
          ),
        );
        expect(label.style!.color, OmniColors.darkBackground);
      });
    });

    testWidgets('cờ tắt / thiếu quyền: "Nhắn tin chưa bật"', (t) async {
      await pump(
        t,
        const ChatListPage(),
        api: FakeChatApi(),
        perms: const ChatPerms(available: false, canUse: false),
      );
      expect(find.text('Nhắn tin chưa bật'), findsOneWidget);
    });
  });

  group('Cuộc trò chuyện', () {
    testWidgets('tải xong: tin + ô soạn', (t) async {
      await pump(t, const ChatRoomPage(roomId: 'r1'), api: FakeChatApi());
      expect(find.text('Tin 3'), findsOneWidget);
      expect(find.byKey(const Key('chat-input')), findsOneWidget);
      expect(find.text('3 người'), findsOneWidget);
    });

    testWidgets('đã rời nhóm: thanh báo thay ô soạn, vẫn đọc tin cũ', (
      t,
    ) async {
      final api = FakeChatApi(room: roomOf(left: true, members: const []));
      await pump(t, const ChatRoomPage(roomId: 'r1'), api: api);
      expect(find.byKey(const Key('chat-left-bar')), findsOneWidget);
      expect(
        find.text('Bạn đã rời nhóm, không gửi tin được nữa'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('chat-input')), findsNothing);
      expect(find.text('Tin 3'), findsOneWidget);
    });

    ChatMessage sys(String action, String actor) => ChatMessage.fromJson({
      ...msgJson(4, sender: actor, body: 'Tin hệ thống'),
      'kind': 'system',
      'system': {
        'action': action,
        'actor_id': actor,
        'user_ids': [me],
      },
    });

    testWidgets(
      'bị quản trị bớt (tải lại phòng): "Bạn đã được mời ra khỏi nhóm"',
      (t) async {
        final api = FakeChatApi(
          room: roomOf(left: true, members: const []),
          messages: [msg(1), msg(2), msg(3), sys('member_removed', lan)],
        );
        await pump(t, const ChatRoomPage(roomId: 'r1'), api: api);
        expect(find.text('Bạn đã được mời ra khỏi nhóm'), findsOneWidget);
        expect(
          find.text('Bạn đã rời nhóm, không gửi tin được nữa'),
          findsNothing,
        );
      },
    );

    ChatRoom leftRoom(String? removedBy) => ChatRoom.fromJson({
      'id': 'r1',
      'type': 'group',
      'name': 'Xưởng lên dây',
      'seq': 3,
      'last_read_seq': 3,
      'unread': 0,
      'left': true,
      'members': <Object>[],
      'me': {
        'left': true,
        'left_at': '2026-11-30T05:20:00Z',
        'removed_by': removedBy,
      },
    });

    testWidgets('mở lại phòng: me.removed_by = quản trị → "được mời ra"', (
      t,
    ) async {
      // Tin hệ thống "bớt" nằm sau con trỏ của người bị bớt (không thấy) —
      // chỉ `me.removed_by` cho biết.
      final api = FakeChatApi(room: leftRoom(lan));
      await pump(t, const ChatRoomPage(roomId: 'r1'), api: api);
      expect(find.text('Bạn đã được mời ra khỏi nhóm'), findsOneWidget);
    });

    testWidgets('mở lại phòng: me.removed_by null (tự rời) → câu cũ', (
      t,
    ) async {
      final api = FakeChatApi(room: leftRoom(null));
      await pump(t, const ChatRoomPage(roomId: 'r1'), api: api);
      expect(
        find.text('Bạn đã rời nhóm, không gửi tin được nữa'),
        findsOneWidget,
      );
    });

    testWidgets('tự rời: giữ "Bạn đã rời nhóm…"', (t) async {
      final api = FakeChatApi(
        room: roomOf(left: true, members: const []),
        messages: [msg(1), msg(2), msg(3), sys('member_left', me)],
      );
      await pump(t, const ChatRoomPage(roomId: 'r1'), api: api);
      expect(
        find.text('Bạn đã rời nhóm, không gửi tin được nữa'),
        findsOneWidget,
      );
      expect(find.text('Bạn đã được mời ra khỏi nhóm'), findsNothing);
    });

    testWidgets('lỗi tải: Thử lại', (t) async {
      final api = FakeChatApi()
        ..roomError = const NetworkException('Không có kết nối mạng.');
      await pump(t, const ChatRoomPage(roomId: 'r1'), api: api);
      expect(find.text('Không tải được tin nhắn'), findsOneWidget);
      api.roomError = null;
      await t.tap(find.text('Thử lại'));
      await t.pumpAndSettle();
      expect(find.text('Tin 3'), findsOneWidget);
    });

    testWidgets('cờ tắt khi mở liên kết: "Nhắn tin chưa bật"', (t) async {
      final api = FakeChatApi()
        ..roomError = const ForbiddenException(
          'Tính năng đã tắt.',
          reason: ChatErrors.featureDisabled,
        );
      await pump(t, const ChatRoomPage(roomId: 'r1'), api: api);
      expect(find.text('Nhắn tin chưa bật'), findsOneWidget);
      expect(find.text('Về Bàn làm việc'), findsOneWidget);
    });

    testWidgets('nhấn giữ tin của tôi: Trả lời · Sao chép · Sửa · Thu hồi', (
      t,
    ) async {
      final api = FakeChatApi(
        messages: [
          msg(1),
          msg(2, sender: me, body: 'Tin của tôi'),
        ],
      );
      await pump(t, const ChatRoomPage(roomId: 'r1'), api: api);
      await t.longPress(find.text('Tin của tôi'));
      await t.pumpAndSettle();
      for (final label in ['Trả lời', 'Sao chép', 'Sửa', 'Thu hồi']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // Sáu cảm xúc của API (không phải bộ cảm xúc nội bộ Hộp thư).
      expect(find.text('😡'), findsOneWidget);
    });

    testWidgets('nhấn giữ tin người khác: không Sửa / Thu hồi', (t) async {
      await pump(t, const ChatRoomPage(roomId: 'r1'), api: FakeChatApi());
      await t.longPress(find.text('Tin 3'));
      await t.pumpAndSettle();
      expect(find.text('Trả lời'), findsOneWidget);
      expect(find.text('Sửa'), findsNothing);
      expect(find.text('Thu hồi'), findsNothing);
    });

    testWidgets('gửi lỗi: Gửi lại · Bỏ, không tự gửi lại', (t) async {
      final api = FakeChatApi()
        ..failNextSend = const NetworkException('Không có kết nối mạng.');
      await pump(t, const ChatRoomPage(roomId: 'r1'), api: api);
      await t.enterText(find.byKey(const Key('chat-input')), 'Phiếu thu');
      await t.pump();
      await t.tap(find.byKey(const Key('chat-send')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('chat-retry')), findsOneWidget);
      expect(api.sends, hasLength(1));
      await t.tap(find.byKey(const Key('chat-retry')));
      await t.pumpAndSettle();
      expect(api.sends, hasLength(2));
      expect(api.sends.toSet(), hasLength(1), reason: 'cùng client_message_id');
      expect(find.byKey(const Key('chat-retry')), findsNothing);
      expect(find.text('Phiếu thu'), findsOneWidget);
    });
  });

  testWidgets('ô soạn: chạm đúp ↑ chỉ gửi một lần; trống thì khoá', (t) async {
    final sent = <ChatCompose>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChatComposer(
              onSend: sent.add,
              onEdit: (_, _) {},
              onPickFiles: (_) async => const [],
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('chat-send')));
    await t.pump();
    expect(sent, isEmpty, reason: 'ô trống: nút khoá');

    await t.enterText(find.byKey(const Key('chat-input')), 'Xin chào');
    await t.pump();
    await t.tap(find.byKey(const Key('chat-send')));
    await t.tap(find.byKey(const Key('chat-send')));
    await t.pump();
    expect(sent, hasLength(1));
    expect(sent.single.body, 'Xin chào');
  });

  testWidgets('ô soạn: gõ @ gợi ý người, chọn → nhắc theo id', (t) async {
    final sent = <ChatCompose>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChatComposer(
              onSend: sent.add,
              onEdit: (_, _) {},
              onPickFiles: (_) async => const [],
              isGroup: true,
              myId: me,
              members: const [
                ChatMember(
                  userId: me,
                  name: 'Tôi',
                  role: 'owner',
                  lastReadSeq: 0,
                ),
                ChatMember(
                  userId: hung,
                  name: 'Phạm Văn Hùng',
                  role: 'member',
                  lastReadSeq: 0,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.enterText(find.byKey(const Key('chat-input')), 'Nhờ @Hù');
    await t.pump();
    expect(find.byKey(const ValueKey('chat-mention-$hung')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('chat-mention-$hung')));
    await t.pump();
    // Chạm gợi ý xong vẫn gõ tiếp được (tiêu điểm trở lại ô soạn).
    expect(
      t
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const Key('chat-input')),
              matching: find.byType(EditableText),
            ),
          )
          .focusNode
          .hasFocus,
      isTrue,
    );
    await t.tap(find.byKey(const Key('chat-send')));
    await t.pump();
    expect(sent.single.body, 'Nhờ @Hùng');
    expect(sent.single.mentions, [hung]);
  });

  testWidgets('Nhóm mới: nút "Tạo nhóm" khoá khi chọn dưới 2 người', (t) async {
    final api = FakeChatApi();
    await pump(
      t,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showChatNewSheet(context, group: true),
              child: const Text('mở'),
            ),
          ),
        ),
      ),
      api: api,
    );
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();

    FilledButton button() =>
        t.widget<FilledButton>(find.byKey(const Key('chat-picker-submit')));
    expect(button().onPressed, isNull);
    expect(find.text('Tạo nhóm · 1 người'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('chat-person-$lan')));
    await t.pumpAndSettle();
    expect(button().onPressed, isNull, reason: 'một người: chưa đủ');

    await t.tap(find.byKey(const ValueKey('chat-person-$hung')));
    await t.pumpAndSettle();
    expect(button().onPressed, isNotNull);
    expect(find.text('Tạo nhóm · 3 người'), findsOneWidget);
  });

  testWidgets('chữ 1.3×: danh sách + cuộc trò chuyện không tràn', (t) async {
    final api = FakeChatApi()
      ..roomList = [
        roomOf(
          id: 'p',
          name: 'Xưởng lên dây',
          pinned: true,
          seq: 6,
          lastRead: 5,
        ),
        roomOf(id: 'a', name: 'Giao hàng Thủ Đức', muted: true),
      ];
    await pump(t, const ChatListPage(), api: api, textScale: 1.3);
    expect(t.takeException(), isNull);
    await pump(t, const ChatRoomPage(roomId: 'r1'), api: api, textScale: 1.3);
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('chat-input')), findsOneWidget);
  });
}
