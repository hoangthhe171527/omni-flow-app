import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/notifications/application/push_notifications.dart';
import 'package:omni_app/modules/notifications/domain/app_notification.dart';

/// Thông báo đẩy / chuông của Nhắn tin mở đúng cuộc trò chuyện (CN-4 hợp
/// đồng: push `chat_message {room_id, seq}`, `chat_mention {room_id,
/// message_id}`; chuông `CHAT_MENTION`).
void main() {
  test('push chat_message → phòng', () {
    final i = PushIntent.fromData({
      'type': 'chat_message',
      'room_id': 'r1',
      'seq': '4',
    });
    expect(i?.target, PushTarget.chatRoom);
    expect(i?.id, 'r1');
    expect(i?.messageId, isNull);
    expect(i?.target.isHr, isFalse);
  });

  test('push chat_mention → phòng + tin để cuộn tới', () {
    final i = PushIntent.fromData({
      'type': 'chat_mention',
      'room_id': 'r1',
      'message_id': 'm9',
    });
    expect(i?.target, PushTarget.chatRoom);
    expect(i?.messageId, 'm9');
  });

  test('push thiếu room_id → không đi đâu', () {
    expect(PushIntent.fromData({'type': 'chat_message'}), isNull);
  });

  test('dòng chuông CHAT_MENTION đọc room_id / message_id từ metadata', () {
    final n = AppNotification.fromJson({
      'id': 'n1',
      'notification_type': 'CHAT_MENTION',
      'title': 'Hùng nhắc bạn',
      'content': 'Cây U3H lên dây xong',
      'metadata': {'room_id': 'r1', 'message_id': 'm9'},
    });
    final i = PushIntent.chatFromInApp(
      wireType: n.wireType,
      entityType: n.entityType,
      entityId: n.entityId,
      metadata: n.metadata,
    );
    expect(i?.target, PushTarget.chatRoom);
    expect(i?.id, 'r1');
    expect(i?.messageId, 'm9');
    // Đánh dấu đã đọc không làm mất metadata (vẫn mở được).
    expect(n.markedRead().metadata['room_id'], 'r1');
  });

  test('dòng chuông loại khác không phải Nhắn tin', () {
    expect(
      PushIntent.chatFromInApp(wireType: 'TASK_ASSIGNED', entityId: 't1'),
      isNull,
    );
  });
}
