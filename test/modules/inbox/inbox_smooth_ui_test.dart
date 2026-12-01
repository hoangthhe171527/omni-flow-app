import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/domain/channel.dart';
import 'package:omni_app/core/storage/preferences_store.dart';
import 'package:omni_app/modules/chat/chat.dart';
import 'package:omni_app/modules/inbox/application/inbox_sounds.dart';
import 'package:omni_app/modules/inbox/application/inbox_typing.dart';
import 'package:omni_app/modules/inbox/domain/conversation.dart';
import 'package:omni_app/modules/inbox/domain/message.dart';
import 'package:omni_app/modules/inbox/presentation/thread_page.dart';
import 'package:omni_app/modules/inbox/presentation/widgets/conversation_row.dart';
import 'package:omni_app/modules/inbox/presentation/widgets/message_bubble.dart';
import 'package:omni_app/modules/inbox/presentation/widgets/message_composer.dart';
import 'package:omni_app/modules/inbox/presentation/widgets/thread_live_parts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Hộp thư mượt — Đợt 1 (bản đề xuất mục 5): mốc giờ, cụm, đang soạn, âm
/// thanh, nháp, bảng emoji, Đã xem HH:mm. Mọi giờ dựng theo giờ VN cố định
/// (UTC+7) nên kết quả không đổi theo múi giờ của máy chạy test.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('mốc giờ > 60 phút, cụm 5 phút (1)', () {
    test('tin đầu luồng có mốc; cách 61 phút có mốc; 60 phút thì không', () {
      expect(threadNeedsStamp(_m('a', _vn(10, 0)), null), isTrue);
      expect(
        threadNeedsStamp(_m('b', _vn(11, 1)), _m('a', _vn(10, 0))),
        isTrue,
      );
      expect(
        threadNeedsStamp(_m('b', _vn(11, 0)), _m('a', _vn(10, 0))),
        isFalse,
      );
    });

    test('qua nửa đêm GIỜ VN (dù chỉ cách 10 phút) → mốc ngày mới', () {
      // 23:55 và 00:05 giờ VN = 16:55 và 17:05 UTC cùng ngày UTC.
      final before = _m('a', DateTime.utc(2026, 12, 1, 16, 55));
      final after = _m('b', DateTime.utc(2026, 12, 1, 17, 5));
      expect(threadNeedsStamp(after, before), isTrue);
    });

    test('cụm: cùng phía và ≤ 5 phút; khác phía hay 6 phút thì tách', () {
      final a = _m('a', _vn(10, 0));
      expect(threadSameCluster(a, _m('b', _vn(10, 5))), isTrue);
      expect(threadSameCluster(a, _m('b', _vn(10, 6))), isFalse);
      expect(
        threadSameCluster(
          a,
          _m('b', _vn(10, 1), author: MessageAuthor.customer),
        ),
        isFalse,
      );
    });
  });

  group('đang trả lời / đang soạn (2)', () {
    test('nhãn: đồng nghiệp trước, khách khi kênh báo', () {
      expect(
        inboxTypingLabel(colleagues: ['Nguyễn Thị Lan']),
        'Lan đang trả lời',
      );
      expect(
        inboxTypingLabel(colleagues: ['Lan', 'Hùng']),
        'Lan và Hùng đang trả lời',
      );
      expect(
        inboxTypingLabel(colleagues: ['Lan', 'Hùng', 'Mai']),
        'Lan và 2 người đang trả lời',
      );
      expect(
        inboxTypingLabel(colleagues: const [], customer: 'Chị Hoa'),
        'Chị Hoa đang soạn',
      );
      expect(inboxTypingLabel(colleagues: const []), '');
    });

    testWidgets(
      'whisper typing của đồng nghiệp hiện, của chính tôi bỏ, hết 4 s ẩn',
      (tester) async {
        final c = InboxTypingController(
          client: null,
          conversationId: 'c1',
          myId: 'me',
          myName: 'Tôi',
        );
        c.receive('typing', {'id': 'me', 'name': 'Tôi'});
        expect(c.state.isEmpty, isTrue);
        c.receive('typing', {'user_id': 'u2', 'name': 'Lan'});
        expect(c.state.names, ['Lan']);
        await tester.pump(const Duration(seconds: 3));
        expect(c.state.names, ['Lan']);
        await tester.pump(const Duration(seconds: 2));
        expect(c.state.isEmpty, isTrue, reason: 'TTL 4 s như web');
        c.receive('typing', {'user_id': 'u2', 'name': 'Lan'});
        c.receive('typing-stop', {'user_id': 'u2'});
        expect(c.state.isEmpty, isTrue);
        // Hình dạng lạ (object thay chuỗi) bị bỏ, không vỡ.
        c.receive('typing', {
          'user_id': const {'x': 1},
          'name': 3,
        });
        expect(c.state.isEmpty, isTrue);
        c.dispose();
      },
    );

    testWidgets('dòng "Lan đang trả lời" vẽ ba chấm + chữ', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ThreadTypingRow(label: 'Lan đang trả lời')),
        ),
      );
      expect(find.text('Lan đang trả lời'), findsOneWidget);
      expect(find.byKey(const Key('inbox-typing')), findsOneWidget);
    });
  });

  group('âm thanh nhận (6)', () {
    test(
      'chỉ hội thoại giao cho tôi / chưa giao; tắt tiếng, đã chặn thì im',
      () {
        expect(inboxSoundsFor(_conv(assignee: 'me'), 'me'), isTrue);
        expect(inboxSoundsFor(_conv(), 'me'), isTrue);
        expect(
          inboxSoundsFor(_conv(assignee: 'u2'), 'me'),
          isFalse,
          reason: 'hội thoại của người khác không kêu',
        );
        expect(inboxSoundsFor(_conv(muted: true), 'me'), isFalse);
        expect(
          inboxSoundsFor(_conv(blockedAt: DateTime.utc(2026)), 'me'),
          isFalse,
        );
      },
    );

    test('danh sách: chưa đọc tăng mới tính; lượt đầu không kêu', () {
      final next = [
        _conv(id: 'a', unread: 2),
        _conv(id: 'b', unread: 1, assignee: 'u2'),
      ];
      expect(inboxInboundArrivals(null, next, 'me'), isEmpty);
      expect(inboxInboundArrivals({'a': 1, 'b': 0}, next, 'me'), ['a']);
      expect(inboxInboundArrivals({'a': 2, 'b': 0}, next, 'me'), isEmpty);
    });

    test('luồng đang mở: chỉ tin KHÁCH sau mốc; tin của mình không kêu', () {
      final list = [
        _m('a', _vn(10, 0)),
        _m('b', _vn(10, 1)),
        _m('c', _vn(10, 2), author: MessageAuthor.customer),
      ];
      expect(inboxThreadInbound(list, 'b'), isTrue);
      expect(inboxThreadInbound(list.take(2).toList(), 'a'), isFalse);
      expect(inboxThreadInbound(list, null), isFalse, reason: 'lượt đầu');
    });

    test('giãn 2 s, công tắc tắt thì im, app ở nền thì im', () {
      var now = DateTime.utc(2026, 12, 2);
      var on = true;
      var fg = true;
      final player = _Player();
      final sounds = InboxSounds(
        player: player,
        enabled: () => on,
        foreground: () => fg,
        clock: () => now,
      );
      expect(sounds.incoming(), isTrue);
      now = now.add(const Duration(milliseconds: 1500));
      expect(sounds.incoming(), isFalse, reason: 'trong 2 s');
      now = now.add(const Duration(seconds: 1));
      expect(sounds.incoming(), isTrue);
      on = false;
      now = now.add(const Duration(seconds: 5));
      expect(sounds.incoming(), isFalse);
      on = true;
      fg = false;
      expect(sounds.incoming(), isFalse);
      expect(player.played, [ChatSound.incoming, ChatSound.incoming]);
    });
  });

  group('nháp theo hội thoại (4)', () {
    testWidgets('dòng danh sách: "Nháp: …" thay tin cuối', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConversationRow(
              conversation: _conv(last: 'Còn hàng không ạ?'),
              onTap: () {},
              draft: 'Dạ em giao\nlúc 15:00',
            ),
          ),
        ),
      );
      expect(find.textContaining('Nháp: '), findsOneWidget);
      expect(find.textContaining('Dạ em giao lúc 15:00'), findsOneWidget);
      expect(find.textContaining('Còn hàng'), findsNothing);
    });

    testWidgets('ô soạn: mở với nháp, báo đổi khi gõ và khi xoá', (
      tester,
    ) async {
      final changes = <String>[];
      var typed = 0;
      var stopped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: MessageComposer(
                initialText: 'Dạ em',
                onChanged: changes.add,
                onTyping: () => typed++,
                onTypingStop: () => stopped++,
                onSend: (_, _, _) async {},
                onPickImages: (_) async => const [],
              ),
            ),
          ),
        ),
      );
      expect(find.text('Dạ em'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Dạ em giao');
      await tester.enterText(find.byType(TextField), '');
      expect(changes, ['Dạ em giao', '']);
      expect(typed, 1);
      expect(stopped, 1);
    });
  });

  group('bảng emoji thay bàn phím (5)', () {
    testWidgets('☺ mở bảng ngay dưới ô (không tấm riêng, không thẻ nhãn dán)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: MessageComposer(
                  onSend: (_, _, _) async {},
                  onPickImages: (_) async => const [],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('inbox-emoji-toggle')));
      await tester.pump();
      expect(find.byKey(const Key('chat-emoji-panel')), findsOneWidget);
      expect(find.text('Nhãn dán'), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      // ☺ thành ⌨: chạm lần nữa đóng bảng.
      await tester.tap(find.byKey(const Key('inbox-emoji-toggle')));
      await tester.pump();
      expect(find.byKey(const Key('chat-emoji-panel')), findsNothing);
    });
  });

  group('trạng thái tin cuối (1, f)', () {
    testWidgets('"Đã xem 10:42" từ read_at (giờ VN), không kèm giờ gửi', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              isLatestOutbound: true,
              isLastInGroup: true,
              message: Message(
                id: 'm1',
                author: MessageAuthor.agent,
                text: 'Dạ em lên đơn',
                sentAt: _vn(10, 40),
                status: DeliveryStatus.read,
                readAt: _vn(10, 42),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Đã xem 10:42'), findsOneWidget);
      expect(find.text('10:40'), findsNothing);
    });

    testWidgets('đang gửi: "Đang gửi…"', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              isLatestOutbound: true,
              isLastInGroup: true,
              message: Message.optimistic(text: 'Chào chị'),
            ),
          ),
        ),
      );
      expect(find.text('Đang gửi…'), findsOneWidget);
    });
  });

  group('viên tin mới + khung xương (3, 7)', () {
    testWidgets('viên "2 tin mới" có nhãn đọc màn hình, chạm gọi về đáy', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ThreadNewMessagesPill(count: 2, onTap: () => taps++),
            ),
          ),
        ),
      );
      expect(find.text('2 tin mới'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('thread-new-messages'))).height,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(find.byKey(const Key('thread-new-messages')));
      expect(taps, 1);
    });

    testWidgets('khung xương: tin đã biết hiện ngay + bong bóng xương', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ThreadSkeleton(preview: 'Chị chốt 1 cây nhé')),
        ),
      );
      expect(find.text('Chị chốt 1 cây nhé'), findsOneWidget);
      expect(find.byKey(const Key('thread-skeleton')), findsOneWidget);
    });
  });
}

/// hh:mm giờ VN ngày 02/12/2026.
DateTime _vn(int hour, int minute) =>
    DateTime.utc(2026, 12, 2, hour - 7, minute);

Message _m(
  String id,
  DateTime at, {
  MessageAuthor author = MessageAuthor.agent,
}) => Message(id: id, author: author, text: id, sentAt: at);

Conversation _conv({
  String id = 'c1',
  String? assignee,
  bool muted = false,
  DateTime? blockedAt,
  int unread = 0,
  String last = '',
}) => Conversation(
  id: id,
  channel: Channel.zalo,
  status: ConversationStatus.open,
  customerName: 'Chị Hoa',
  assigneeId: assignee,
  assigneeName: assignee,
  isMuted: muted,
  blockedAt: blockedAt,
  unread: unread,
  lastMessage: last,
);

class _Player implements ChatSoundPlayer {
  final played = <ChatSound>[];

  @override
  Future<void> play(ChatSound sound) async => played.add(sound);
}
