import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/notifications/application/push_notifications.dart';
import 'package:omni_app/modules/notifications/domain/app_notification.dart';

/// Thông báo Nhắn tin (CN-4, 01-api §6): push `chat_message` gộp theo phòng
/// và dòng chuông `CHAT_MENTION` mở đúng cuộc trò chuyện; push của phòng
/// đang mở không hiện ở tiền cảnh.
void main() {
  // Đúng hình `data` của `SendChatPush` (mọi giá trị là chuỗi).
  const data = <String, dynamic>{
    'type': 'chat_message',
    'tenant_id': 't1',
    'room_id': 'r1',
    'seq': '13',
    'message_id': 'm13',
    'count': '3',
    'mention': '1',
    'is_group': '1',
    'collapse_key': 'chat-abc',
  };

  test('push chat_message: đọc đủ trường', () {
    final i = PushIntent.fromData(data);
    expect(i?.target, PushTarget.chatRoom);
    expect(i?.id, 'r1');
    expect(i?.target.isHr, isFalse);
    final c = i!.chat!;
    expect(c.seq, 13);
    expect(c.messageId, 'm13');
    expect(c.count, 3);
    expect(c.mention, isTrue);
    expect(c.isGroup, isTrue);
    expect(c.collapseKey, 'chat-abc');
    // Push mở phòng ở tin mới nhất (đáy), không cuộn.
    expect(i.messageId, isNull);
  });

  group('push "Cuộc gọi nhỡ" (gọi thoại Đợt 3)', () {
    const missed = <String, dynamic>{
      'type': 'chat_message',
      'room_id': 'r1',
      'seq': '20',
      'message_id': 'm20',
      'category': 'CHAT_CALL_MISSED',
      'call_id': 'c1',
      'caller_id': 'u-lan',
    };

    test('chạm thân thông báo → mở phòng, không gọi', () {
      final i = PushIntent.fromData(missed)!;
      expect(i.target, PushTarget.chatRoom);
      expect(i.id, 'r1');
      expect(i.chat!.missedCall, isTrue);
      expect(i.chat!.callId, 'c1');
      expect(i.chat!.callerId, 'u-lan');
      expect(i.callBack, isFalse);
    });

    test('nút "Gọi lại" → mở phòng VÀ gọi lại', () {
      final i = PushIntent.fromData(missed, action: chatCallBackAction)!;
      expect(i.callBack, isTrue);
      expect(i.id, 'r1');
    });

    test('nút "Gọi lại" trên push tin thường → không gọi', () {
      final i = PushIntent.fromData(data, action: chatCallBackAction)!;
      expect(i.callBack, isFalse);
    });

    test('push đổ chuông (data-only) không thành "Tin nhắn mới"', () {
      expect(
        PushIntent.fromData({'type': 'chat.call.incoming', 'call_id': 'c1'}),
        isNull,
      );
    });
  });

  test('push 1-1 một tin, không nhắc: giá trị mặc định', () {
    final c = ChatPush.fromData({
      'type': 'chat_message',
      'room_id': 'r2',
      'seq': '4',
      'count': 'x',
      'mention': '0',
      'is_group': '0',
    })!;
    expect(c.count, 1);
    expect(c.mention, isFalse);
    expect(c.isGroup, isFalse);
    expect(c.collapseKey, isNull);
  });

  test('push sai: thiếu room_id / loại lạ → không đi đâu', () {
    expect(PushIntent.fromData({...data, 'room_id': ''}), isNull);
    expect(PushIntent.fromData({...data, 'type': 'chat_mention'}), isNull);
    expect(ChatPush.fromData({...data, 'type': 'inbox_message'}), isNull);
  });

  test('chuông CHAT_MENTION: phòng + tin + seq từ metadata', () {
    final n = AppNotification.fromJson({
      'id': 'n1',
      'notification_type': 'CHAT_MENTION',
      'title': 'Lan nhắc bạn trong Nhóm Xưởng',
      'content': 'Cây U3H lên dây xong',
      'related_entity_type': 'chat_message',
      'related_entity_id': 'm9',
      'metadata': {
        'type': 'chat_mention',
        'room_id': 'r1',
        'message_id': 'm9',
        'seq': 13,
      },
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
    expect(i?.seq, 13);
    expect(n.isBellNotification, isTrue);
    // Đánh dấu đã đọc không làm mất metadata (vẫn mở được).
    expect(n.markedRead().metadata['room_id'], 'r1');
  });

  test('chuông: thiếu message_id trong metadata → lấy related_entity_id', () {
    final i = PushIntent.chatFromInApp(
      wireType: 'CHAT_MENTION',
      entityType: 'chat_message',
      entityId: 'm7',
      metadata: const {'type': 'chat_mention', 'room_id': 'r1', 'seq': '7'},
    );
    expect(i?.messageId, 'm7');
    expect(i?.seq, 7);
  });

  test('chuông sai: loại khác / metadata sai / thiếu phòng → null', () {
    expect(
      PushIntent.chatFromInApp(wireType: 'TASK_ASSIGNED', entityId: 't1'),
      isNull,
    );
    expect(
      PushIntent.chatFromInApp(
        wireType: 'CHAT_MENTION',
        metadata: const {'type': 'other', 'room_id': 'r1'},
      ),
      isNull,
    );
    expect(
      PushIntent.chatFromInApp(
        wireType: 'CHAT_MENTION',
        metadata: const {'type': 'chat_mention'},
      ),
      isNull,
    );
  });

  test('tiền cảnh: push của phòng đang mở không hiện; phòng khác vẫn hiện', () {
    final i = PushIntent.fromData(data);
    expect(shouldSuppressForegroundPush(i, 'r1'), isTrue);
    expect(shouldSuppressForegroundPush(i, 'r2'), isFalse);
    expect(shouldSuppressForegroundPush(i, null), isFalse);
    final inbox = PushIntent.fromData({
      'type': 'inbox_message',
      'conversation_id': 'r1',
    });
    expect(shouldSuppressForegroundPush(inbox, 'r1'), isFalse);
  });

  test('tiền cảnh theo màn: danh sách Nhắn tin chặn push Nhắn tin, '
      'không chặn loại khác', () {
    final chat = PushIntent.fromData(data);
    // Đang ở danh sách Nhắn tin: tin phòng nào cũng không banner (chỉ ting).
    expect(shouldSuppressForegroundPush(chat, null, inChatList: true), isTrue);
    expect(shouldSuppressForegroundPush(chat, 'r2', inChatList: true), isTrue);
    // Màn khác trong app: có banner.
    expect(shouldSuppressForegroundPush(chat, null), isFalse);
    // Push không phải Nhắn tin giữ hành vi cũ ở mọi màn.
    final inbox = PushIntent.fromData({
      'type': 'inbox_message',
      'conversation_id': 'c1',
    });
    expect(
      shouldSuppressForegroundPush(inbox, 'r1', inChatList: true),
      isFalse,
    );
    expect(shouldSuppressForegroundPush(null, 'r1', inChatList: true), isFalse);
  });
}
