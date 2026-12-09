part of 'push_notifications.dart';

extension _PushForeground on PushNotifications {
  Future<void> _showForeground(RemoteMessage message) async {
    final platform = _runtimePushPlatform;
    if (platform == null) return;
    // Gọi thoại (FCM data-only): màn đến trong app lo; không "Tin nhắn mới".
    if (_ref.read(chatCallForegroundPushProvider)(message.data)) return;
    final intent = PushIntent.fromData(message.data);
    if (shouldSuppressForegroundPush(
      intent,
      _ref.read(openChatRoomProvider),
      inChatList: _ref.read(chatListVisibleProvider),
    )) {
      return;
    }
    // Only an inbox push refreshes the inbox. A task assignment arriving while
    // the app is open would otherwise fire a pointless inbox refetch.
    if (intent?.target == PushTarget.conversation) {
      final signal = _ref.read(inboxRealtimeSignalProvider.notifier);
      signal.state = signal.state + 1;
    }
    // Việc và Nhân sự cùng làm mới chuông trong app và đi kênh "Công việc".
    if (intent?.target.worksChannel ?? false) {
      final signal = _ref.read(notificationSignalProvider.notifier);
      signal.state = signal.state + 1;
    }
    final notification = message.notification;
    if (!shouldShowLocalForegroundNotification(
      platform: platform,
      hasRemoteNotification: notification != null,
    )) {
      // Firebase presents iOS notification messages using the foreground
      // options configured in start(). Showing another local alert duplicates
      // the same customer message. Data-only messages still need a local alert.
      return;
    }
    final isTask = intent?.target.worksChannel ?? false;
    final isFeedback = intent?.target == PushTarget.feedback;
    final isMcp = intent?.target.isMcp ?? false;
    final title =
        notification?.title ??
        (isMcp
            ? 'Kết nối Claude'
            : isFeedback
            ? 'Góp ý'
            : isTask
            ? 'Công việc'
            : 'Tin nhắn mới');
    final body =
        notification?.body ??
        (isMcp
            ? 'Claude có đề xuất cần bạn xem.'
            : isFeedback
            ? 'Có cập nhật về góp ý của bạn.'
            : isTask
            ? 'Có cập nhật về công việc.'
            : intent?.target == PushTarget.chatRoom
            ? 'Bạn có tin nhắn mới.'
            : 'Khách hàng vừa gửi tin nhắn.');
    final senderName = message.data['sender_name']?.toString().trim() ?? '';
    final sourceLabel = message.data['source_label']?.toString().trim() ?? '';
    final conversationId =
        message.data['conversation_id']?.toString().trim() ?? '';
    final isGroup = message.data['is_group']?.toString() == '1';
    final messagingStyle = senderName.isEmpty
        ? null
        : MessagingStyleInformation(
            const Person(name: 'Viomni', key: 'viomni'),
            conversationTitle: sourceLabel.isNotEmpty ? sourceLabel : title,
            groupConversation: isGroup,
            messages: [
              Message(
                body,
                message.sentTime ?? DateTime.now(),
                Person(
                  name: senderName,
                  key: 'customer-${senderName.hashCode}',
                  important: true,
                ),
              ),
            ],
          );
    await _local.show(
      _notificationId(intent, message),
      title,
      body,
      NotificationDetails(
        android: platform == 'android'
            ? (isTask
                  ? const AndroidNotificationDetails(
                      _taskChannelId,
                      _taskChannelName,
                      channelDescription: _taskChannelDescription,
                      importance: Importance.high,
                      priority: Priority.high,
                      enableVibration: true,
                      color: _androidAccent,
                      category: AndroidNotificationCategory.reminder,
                    )
                  : AndroidNotificationDetails(
                      _androidChannelId,
                      'Tin nhắn khách hàng',
                      channelDescription:
                          'Thông báo khi khách hàng gửi tin nhắn mới.',
                      importance: Importance.max,
                      priority: Priority.max,
                      playSound: true,
                      sound: _androidSound,
                      enableVibration: true,
                      color: _androidAccent,
                      audioAttributesUsage:
                          AudioAttributesUsage.notificationEvent,
                      category: AndroidNotificationCategory.message,
                      fullScreenIntent: false,
                      styleInformation: messagingStyle,
                      actions: (intent?.chat?.missedCall ?? false)
                          ? const [
                              AndroidNotificationAction(
                                chatCallBackAction,
                                'Gọi lại',
                                showsUserInterface: true,
                                cancelNotification: true,
                              ),
                            ]
                          : null,
                    ))
            : null,
        iOS: platform == 'ios'
            ? DarwinNotificationDetails(
                presentAlert: true,
                presentBadge: true,
                presentSound: true,
                presentBanner: true,
                presentList: true,
                threadIdentifier: conversationId.isEmpty
                    ? null
                    : conversationId,
              )
            : null,
      ),
      payload: jsonEncode(message.data),
    );
  }

  /// One slot per thing, so a second update about the same task replaces the
  /// first instead of stacking. Six rows about one piano is how a worker learns
  /// to swipe the whole shade away without reading it.
  int _notificationId(PushIntent? intent, RemoteMessage message) {
    if (intent != null && intent.target.isHr) {
      return '${intent.target.name}:${intent.id}'.hashCode & 0x7fffffff;
    }
    // Nhắn tin: một chỗ mỗi phòng (khoá gộp của server), push sau thay trước.
    final collapse = intent?.chat?.collapseKey;
    if (collapse != null) return collapse.hashCode & 0x7fffffff;
    if (intent != null) return intent.id.hashCode & 0x7fffffff;

    return message.messageId?.hashCode ?? DateTime.now().microsecondsSinceEpoch;
  }

  void _openFromLocalNotificationPayload(String? payload, {String? action}) {
    if (payload == null) return;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map) return;
      final intent = PushIntent.fromData(
        decoded.cast<String, dynamic>(),
        action: action,
      );
      if (intent != null) {
        _ref.read(pushIntentProvider.notifier).state = intent;
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Push local notification payload ignored: $error');
      }
    }
  }

  void _openFromNotificationTap(RemoteMessage message) {
    // iOS: nút "Gọi lại" của category CHAT_CALL_MISSED tới đây kèm
    // `actionIdentifier` (Firebase chuyển nguyên phản hồi thông báo).
    final intent = PushIntent.fromData(
      message.data,
      action: message.actionIdentifier,
    );
    if (intent != null) _ref.read(pushIntentProvider.notifier).state = intent;
  }
}
