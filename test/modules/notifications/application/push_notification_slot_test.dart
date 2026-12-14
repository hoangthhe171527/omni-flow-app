import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/notifications/application/push_notifications.dart';

/// Duyệt 09/12: mỗi tin một thông báo — mã thông báo theo tin, không theo
/// phòng / việc, nên tin sau không đè tin trước khi app đang mở (Android).
void main() {
  test('hai tin cùng phòng có hai mã khác nhau', () {
    final a = pushNotificationSlot({
      'type': 'chat_message',
      'room_id': 'room-1',
      'collapse_key': 'chat-room-1',
      'message_id': 'm-1',
    }, 'fcm-1');
    final b = pushNotificationSlot({
      'type': 'chat_message',
      'room_id': 'room-1',
      'collapse_key': 'chat-room-1',
      'message_id': 'm-2',
    }, 'fcm-2');

    expect(a, isNot(b));
  });

  test('hai bình luận cùng việc có hai mã khác nhau', () {
    final a = pushNotificationSlot({
      'type': 'task_commented',
      'task_id': 't-1',
      'notification_id': 'n-1',
    }, null);
    final b = pushNotificationSlot({
      'type': 'task_commented',
      'task_id': 't-1',
      'notification_id': 'n-2',
    }, null);

    expect(a, isNot(b));
  });

  test('cùng một tin gửi lại thì cùng mã (không nhân đôi)', () {
    final data = {'type': 'inbox_message', 'message_id': 'm-9'};

    expect(
      pushNotificationSlot(data, 'fcm-a'),
      pushNotificationSlot(data, 'fcm-b'),
    );
  });

  test('không có mã tin thì dùng mã FCM, mã luôn không âm', () {
    final slot = pushNotificationSlot({'type': 'hr_leave'}, 'fcm-x');

    expect(slot, 'fcm-x'.hashCode & 0x7fffffff);
    expect(slot, greaterThanOrEqualTo(0));
  });
  // Duyệt 14/12: mỗi tin vẫn một thông báo, nhưng iOS gộp chồng theo nguồn +
  // hội thoại bằng `thread` API gửi kèm.
  test('hai tin cùng phòng chung chồng, mã thông báo vẫn khác', () {
    final a = {
      'type': 'chat_message',
      'thread': 'chat-abc',
      'message_id': 'm-1',
    };
    final b = {
      'type': 'chat_message',
      'thread': 'chat-abc',
      'message_id': 'm-2',
    };

    expect(pushThreadOf(a), 'chat-abc');
    expect(pushThreadOf(a), pushThreadOf(b));
    expect(pushNotificationSlot(a, null), isNot(pushNotificationSlot(b, null)));
  });

  test(
    'API cũ chưa gửi thread: gộp theo hội thoại, không có thì để iOS xếp',
    () {
      expect(pushThreadOf({'conversation_id': 'c-1'}), 'c-1');
      expect(pushThreadOf({'type': 'task_assigned', 'task_id': 't-1'}), isNull);
    },
  );
}
