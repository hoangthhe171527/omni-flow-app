import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/chat/domain/chat_format.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';

import 'chat_fakes.dart';

ChatRoom _room({bool left = false, String? removedBy}) => ChatRoom.fromJson({
  'id': 'r1',
  'type': 'group',
  'seq': 3,
  'last_read_seq': 3,
  'unread': 0,
  'member_count': 4,
  'me': {'left': left, 'removed_by': removedBy},
});

void main() {
  group('roomSubtitle — phòng đã rời', () {
    test('còn trong nhóm: số người', () {
      expect(ChatFormat.roomSubtitle(_room()), '4 người');
    });

    test('tự rời: "Đã rời nhóm"', () {
      expect(ChatFormat.roomSubtitle(_room(left: true)), 'Đã rời nhóm');
    });

    test('bị bớt ra (API me.removed_by): "Được mời ra khỏi nhóm"', () {
      expect(
        ChatFormat.roomSubtitle(_room(left: true, removedBy: 'u-owner')),
        'Được mời ra khỏi nhóm',
      );
    });

    test('bị bớt ra (sự kiện realtime, API chưa có removed_by)', () {
      expect(
        ChatFormat.roomSubtitle(_room(left: true), removed: true),
        'Được mời ra khỏi nhóm',
      );
    });
  });
  group('statusMessage — chỉ tin gần nhất của cả luồng, khi là của tôi', () {
    ChatMessage pending(String cid, {bool failed = false}) => ChatMessage(
      id: '',
      roomId: 'r1',
      seq: 0,
      senderId: me,
      senderName: 'Tôi',
      kind: 'text',
      body: 'Đang gửi',
      clientMessageId: cid,
      sendState: failed ? ChatSendState.failed : ChatSendState.sending,
    );

    test('tin gần nhất là của tôi → tin đó', () {
      final list = [msg(1), msg(2, sender: me), msg(3, sender: me)];
      expect(ChatFormat.statusMessage(list, me)?.id, 'm3');
    });

    test('người khác trả lời sau tin của tôi → không trạng thái nào', () {
      final list = [msg(1, sender: me), msg(2, sender: me), msg(3)];
      expect(ChatFormat.statusMessage(list, me), isNull);
      // Phía người kia: tin cuối là của họ → họ có "Đã xem" khi tôi đọc.
      expect(ChatFormat.statusMessage(list, lan)?.id, 'm3');
    });

    test('đang gửi: chỉ bong bóng chờ cuối cùng; tin lỗi không tính', () {
      final a = pending('c1'), b = pending('c2');
      expect(ChatFormat.statusMessage([msg(1, sender: me), a, b], me), b);
      final failed = pending('c3', failed: true);
      expect(
        ChatFormat.statusMessage([msg(1, sender: me), failed], me)?.id,
        'm1',
      );
      expect(ChatFormat.statusMessage([msg(1), failed], me), isNull);
    });

    test('tin hệ thống / thu hồi sau tin của tôi không làm mất trạng thái', () {
      final list = [
        msg(1, sender: me),
        ChatMessage.fromJson(msgJson(2, kind: 'system')),
        ChatMessage.fromJson(msgJson(3, recalled: true)),
      ];
      expect(ChatFormat.statusMessage(list, me)?.id, 'm1');
      expect(ChatFormat.statusMessage(const [], me), isNull);
    });
  });
}
