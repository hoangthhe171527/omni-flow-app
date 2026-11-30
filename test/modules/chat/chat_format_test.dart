import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/chat/domain/chat_format.dart';
import 'package:omni_app/modules/chat/domain/chat_models.dart';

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
}
