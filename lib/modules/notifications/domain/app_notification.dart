import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';

/// What a notification is about, and therefore where tapping it should go.
///
/// The API stores one of these per row. The app deliberately does not switch on
/// the free-form `metadata.type` string: an unknown value has to be a normal,
/// readable row rather than a crash or a blank line, and an enum with an
/// explicit fallback is the only shape that guarantees it.
enum NotificationKind {
  taskAssigned('TASK_ASSIGNED'),

  /// Quản lý thêm việc mới vào kế hoạch (`NotifyTaskCreated` bên API).
  taskCreated('TASK_CREATED'),
  taskStageOpen('TASK_STAGE_OPEN'),
  taskProgress('TASK_PROGRESS'),
  taskCompleted('TASK_COMPLETED'),
  taskCommented('TASK_COMMENTED'),
  taskMentioned('TASK_MENTIONED'),
  taskDueSoon('TASK_DUE_SOON'),
  taskOverdue('TASK_OVERDUE'),

  /// Lời nhắc theo giờ tự chọn (Việc mới, `NotificationType::TaskReminder`).
  taskReminder('TASK_REMINDER'),

  /// Thợ báo vấn đề ở việc xưởng (`NotifyTaskIssue`). Thiếu dòng này thì
  /// dòng chuông rơi vào [other] và chạm vào không mở được việc.
  taskIssue('TASK_ISSUE'),
  inboxMessage('INBOX_MESSAGE'),

  /// Anything the server knows about and this build does not.
  ///
  /// A phone that has not been updated for two releases still shows the title
  /// and body the server wrote — it just cannot deep-link. Silently dropping
  /// the row would be worse: the worker would never learn the notification
  /// existed.
  other('');

  const NotificationKind(this.wire);

  final String wire;

  static NotificationKind parse(String? value) {
    for (final kind in values) {
      if (kind != other && kind.wire == value) return kind;
    }

    return other;
  }

  bool get isTask =>
      this != inboxMessage && this != other && wire.startsWith('TASK_');
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.readAt,
    this.entityType,
    this.entityId,
    this.wireType,
    this.metadata = const {},
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) =>
      AppNotification(
        id: json.strOr('id', ''),
        kind: NotificationKind.parse(json.str('notification_type')),
        title: json.strOr('title', ''),
        body: json.strOr('content', ''),
        createdAt: DateUtilsX.parse(json['created_at']),
        readAt: DateUtilsX.parse(json['read_at']),
        entityType: json.str('related_entity_type'),
        entityId: json.str('related_entity_id'),
        wireType: json.str('notification_type'),
        metadata: switch (json['metadata'] ?? json['data']) {
          final Map<dynamic, dynamic> m => m.cast<String, dynamic>(),
          _ => const {},
        },
      );

  final String id;
  final NotificationKind kind;
  final String title;
  final String body;
  final DateTime? createdAt;
  final DateTime? readAt;
  final String? entityType;
  final String? entityId;

  /// `notification_type` nguyên văn của API — loại app chưa có trong
  /// [NotificationKind] (Nhân sự) vẫn định tuyến được.
  final String? wireType;

  /// `metadata` của dòng (Nhắn tin: `room_id`, `message_id`).
  final Map<String, dynamic> metadata;

  bool get isUnread => readAt == null;

  /// Chuông thông báo chỉ báo các phần không liên quan đến tin nhắn
  /// (giao việc, hoàn thành, nhắc lịch...); tin nhắn có push noti riêng.
  bool get isBellNotification =>
      kind != NotificationKind.inboxMessage && entityType != 'conversation';

  /// The task this notification is about, or null when it points elsewhere.
  ///
  /// Both halves have to agree. A row whose entity type says `task` but carries
  /// no id would otherwise navigate to `/tasks/` and land on a broken screen.
  String? get taskId =>
      (kind.isTask && entityType == 'task' && (entityId ?? '').isNotEmpty)
      ? entityId
      : null;

  /// Hội thoại mà tin nhắn này báo về. Server ghi `INBOX_MESSAGE` với
  /// `related_entity_type = 'conversation'` (CreateInboundNotification.php).
  /// Thiếu một nửa thì null — không điều hướng tới `/inbox/` rỗng.
  String? get conversationId =>
      (kind == NotificationKind.inboxMessage &&
          entityType == 'conversation' &&
          (entityId ?? '').isNotEmpty)
      ? entityId
      : null;

  AppNotification markedRead() => AppNotification(
    id: id,
    kind: kind,
    title: title,
    body: body,
    createdAt: createdAt,
    readAt: readAt ?? DateTime.now(),
    entityType: entityType,
    entityId: entityId,
    // Giữ loại nguyên văn: mất nó thì dòng Nhân sự đã đọc mất màu theo loại
    // và không còn mở đúng màn (duyệt 26/11/2026).
    wireType: wireType,
    metadata: metadata,
  );
}
