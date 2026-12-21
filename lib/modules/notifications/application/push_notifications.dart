import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../design/tokens/omni_colors.dart';
import '../../../security/session/session.dart';
import '../../chat/chat.dart'
    show
        chatCallForegroundPushProvider,
        chatListVisibleProvider,
        chatVoipTokenChangesProvider,
        chatVoipTokenProvider,
        handleChatCallPushInBackground,
        openChatRoomProvider;
import '../../inbox/application/inbox_providers.dart';
import 'notifications_providers.dart';
import '../data/push_api.dart';

part 'push_intent.dart';
part 'push_registration.dart';
part 'push_foreground.dart';

// Android freezes a channel's sound after first creation. v4 intentionally
// creates a fresh channel so installs that received a silent v3 channel get
// the bundled alert sound.
const _androidChannelId = 'inbox_messages_v4';

/// Màu nhuộm icon nhỏ của thông báo; khớp `@color/notification_accent` mà
/// thông báo FCM dùng khi app đóng.
const _androidAccent = OmniColors.primary;
const _tokenRefreshGenerationKey = 'fcm_token_refresh_generation';
// Bump when a release must rebind the installation. This repairs devices that
// kept an FCM token locally while its server-side row was removed/invalidated.
const _tokenRefreshGeneration = 3;
const _androidSound = RawResourceAndroidNotificationSound('omni_message_alert');

// Work gets a channel of its own so it can be muted — or kept — separately
// from customer messages. A worker who silences the shop inbox at night must
// still be reachable about tomorrow's pianos, and someone who mutes work
// notifications should not lose customer messages with them. It also keeps the
// message alert sound off notifications that are not messages.
const _taskChannelId = 'tasks_v1';
const _taskChannelName = 'Công việc';
const _taskChannelDescription =
    'Thông báo khi bạn được giao việc, đến lượt bạn, hoặc việc đã hoàn thành.';

const _taskChannel = AndroidNotificationChannel(
  _taskChannelId,
  _taskChannelName,
  description: _taskChannelDescription,
  importance: Importance.high,
  enableVibration: true,
);

const _androidChannel = AndroidNotificationChannel(
  _androidChannelId,
  'Tin nhắn khách hàng',
  description: 'Thông báo khi khách hàng gửi tin nhắn mới.',
  importance: Importance.max,
  playSound: true,
  sound: _androidSound,
  enableVibration: true,
  audioAttributesUsage: AudioAttributesUsage.notificationEvent,
);

/// Push "Cuộc gọi nhỡ" (gọi thoại Đợt 3, `SendChatPush` thêm `category`):
/// iOS khai `UNNotificationCategory` này (máy chủ gửi `aps.category`) để nhấn
/// giữ có nút "Gọi lại"; Android thêm nút vào thông báo app tự vẽ.
const chatCallMissedCategory = 'CHAT_CALL_MISSED';
const chatCallBackAction = 'CHAT_CALL_BACK';

bool _pushRuntimeInitialized = false;

/// Installs the native FCM background callback before the Flutter widget tree
/// starts. Registering this after authentication is too late for a notification
/// that wakes a terminated Android or iOS process.
///
/// Firebase configuration is deliberately optional for development builds, so
/// callers may catch an initialization error and leave the rest of the app
/// usable.
Future<void> initializePushRuntime() async {
  final platform = _runtimePushPlatform;
  if (_pushRuntimeInitialized || platform == null) return;

  try {
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    _pushRuntimeInitialized = true;
  } catch (error, stackTrace) {
    if (kDebugMode) {
      debugPrint(
        'Push runtime initialization failed [$platform]: '
        '$error\n$stackTrace',
      );
    }
    rethrow;
  }
}

String? get _runtimePushPlatform =>
    kIsWeb ? null : pushPlatformForTarget(defaultTargetPlatform);

@visibleForTesting
String? pushPlatformForTarget(TargetPlatform platform) => switch (platform) {
  TargetPlatform.android => 'android',
  TargetPlatform.iOS => 'ios',
  _ => null,
};

@visibleForTesting
Future<String> waitForApnsToken({
  required Future<String?> Function() readToken,
  Future<void> Function(Duration)? delay,
  int maxAttempts = 20,
  Duration retryDelay = const Duration(milliseconds: 500),
}) async {
  if (maxAttempts < 1) {
    throw ArgumentError.value(maxAttempts, 'maxAttempts', 'must be positive');
  }

  for (var attempt = 1; attempt <= maxAttempts; attempt++) {
    final token = await readToken();
    if (token != null && token.isNotEmpty) return token;
    if (attempt < maxAttempts) {
      await (delay?.call(retryDelay) ?? Future<void>.delayed(retryDelay));
    }
  }

  throw StateError('APNs token was unavailable after $maxAttempts attempts.');
}

/// Mã thông báo trên máy: MỖI TIN MỘT MÃ (duyệt 09/12). Trước đây một mã cho
/// mỗi phòng / việc nên tin sau đè tin trước và người dùng chỉ còn thấy tin
/// cuối. Thứ tự: mã tin, mã dòng chuông, mã FCM, rồi thời điểm.
@visibleForTesting
int pushNotificationSlot(Map<String, dynamic> data, String? fcmMessageId) {
  for (final key in [
    data['message_id'],
    data['notification_id'],
    fcmMessageId,
  ]) {
    final value = key?.toString().trim() ?? '';
    if (value.isNotEmpty) return value.hashCode & 0x7fffffff;
  }
  return DateTime.now().microsecondsSinceEpoch & 0x7fffffff;
}

/// Nhóm hiển thị (iOS threadIdentifier): theo nguồn + hội thoại (duyệt 14/12),
/// lấy `thread` API gửi kèm để chồng lúc mở app trùng chồng lúc app đóng. API
/// cũ chưa gửi thì gộp theo hội thoại đa kênh, không có thì để iOS tự xếp.
String? pushThreadOf(Map<String, dynamic> data) {
  for (final key in [data['thread'], data['conversation_id']]) {
    final value = key?.toString().trim() ?? '';
    if (value.isNotEmpty) return value;
  }
  return null;
}

@visibleForTesting
bool shouldShowLocalForegroundNotification({
  required String platform,
  required bool hasRemoteNotification,
}) => platform == 'android' || !hasRemoteNotification;

/// Required by FCM for background delivery. Do not do navigation or network
/// work here: the platform gives this isolate only a short execution window.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  // Gọi thoại Đợt 3 (Android, FCM data-only ưu tiên cao): đổ chuông toàn màn
  // hình / tắt chuông. Chỉ vẽ màn hệ thống, không gọi mạng.
  try {
    await handleChatCallPushInBackground(message.data);
  } catch (error) {
    if (kDebugMode) debugPrint('Call push ignored: $error');
  }
}

class PushNotifications {
  PushNotifications(this._ref);

  final Ref _ref;
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  StreamSubscription<String>? _tokenRefresh;
  StreamSubscription<RemoteMessage>? _foregroundMessages;
  StreamSubscription<RemoteMessage>? _openedMessages;
  StreamSubscription<void>? _voipChanges;
  Timer? _startupRetry;
  Timer? _registrationRetry;

  /// Lần POST đăng ký thành công gần nhất. Thay cho heartbeat 15 phút: token
  /// đổi đã có `onTokenRefresh`, còn "hàng server bị mất" thì `ensureRegistered`
  /// (resume sau > 60s ở nền) sửa, nhưng không quá một lần mỗi 12 giờ.
  String? _lastRegisteredToken;
  DateTime? _lastRegisteredAt;
  static const _registrationFreshness = Duration(hours: 12);
  bool _started = false;
  bool _firebaseReady = false;
  bool _registering = false;
  int _registrationAttempts = 0;
  int _lifecycleGeneration = 0;
  String? _token;

  Future<void> start() async {
    final platform = _runtimePushPlatform;
    if (_started || platform == null) return;
    _started = true;
    final generation = ++_lifecycleGeneration;
    _startupRetry?.cancel();
    _startupRetry = null;
    try {
      final forgetting = _forgetting;
      if (forgetting != null) await forgetting;
      await initializePushRuntime();
      if (!_isActive(generation)) return;
      _firebaseReady = true;
      // Keep Firebase's registration sync enabled explicitly. This repairs
      // installations restored or upgraded across Firebase SDK generations,
      // where a cached token can still be accepted by FCM but receive nothing.
      await FirebaseMessaging.instance.setAutoInitEnabled(true);
      await _initializeLocalNotifications();
      if (!_isActive(generation)) return;

      // Install the listener before any registration network request. A slow
      // Viomni API must never leave a running app deaf to an FCM event.
      _tokenRefresh = FirebaseMessaging.instance.onTokenRefresh.listen(
        _register,
      );
      _foregroundMessages = FirebaseMessaging.onMessage.listen(_showForeground);
      // This stream fires only after the user taps an OS notification. Receiving
      // a push by itself must never navigate or bring a conversation forward.
      _openedMessages = FirebaseMessaging.onMessageOpenedApp.listen(
        _openFromNotificationTap,
      );
      // iOS: token PushKit VoIP tới / đổi sau lần đăng ký đầu → gửi lại.
      _voipChanges = _ref.read(chatVoipTokenChangesProvider).listen((_) {
        final token = _token;
        if (_started && token != null) unawaited(_register(token));
      });

      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      if (!_isActive(generation)) return;
      if (kDebugMode) {
        debugPrint(
          'Push authorization [$platform]: ${settings.authorizationStatus}',
        );
      }
      if (platform == 'ios') {
        await FirebaseMessaging.instance
            .setForegroundNotificationPresentationOptions(
              alert: true,
              badge: true,
              sound: true,
            );
      }
      _token = await _refreshStaleTokenOnce(platform);
      if (!_isActive(generation)) return;
      if (_token != null) await _register(_token!);
      if (!_isActive(generation)) return;
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _openFromNotificationTap(initial);
    } catch (error, stackTrace) {
      if (!_isActive(generation)) return;
      // The inbox remains usable if Firebase or the network is temporarily down,
      // but push must heal in the SAME login session instead of waiting for the
      // user to kill and reopen the app.
      _firebaseReady = false;
      _started = false;
      await _cancelListeners();
      if (kDebugMode) {
        debugPrint('Push startup failed [$platform]: $error\n$stackTrace');
      }
      _startupRetry?.cancel();
      _startupRetry = Timer(const Duration(seconds: 30), start);
    }
  }

  Future<void> stop() async {
    final generation = ++_lifecycleGeneration;
    _started = false;
    _firebaseReady = false;
    _startupRetry?.cancel();
    _registrationRetry?.cancel();
    _startupRetry = null;
    _registrationRetry = null;
    _lastRegisteredToken = null;
    _lastRegisteredAt = null;
    final token = _token;
    _token = null;
    _registrationAttempts = 0;
    await _cancelListeners();
    if (token != null && !_started && generation == _lifecycleGeneration) {
      await _unregisterSafely(token, reason: 'stop');
    }
  }

  /// Phiên đổi trạng thái (gốc app gọi). Đã đăng nhập → bật push; đổi không
  /// gian làm việc → chỉ dừng (vẫn là người đó); phiên KẾT THÚC → dừng, rồi
  /// huỷ FCM token và gỡ thông báo đang hiện.
  Future<void> onSessionChanged(Session? previous, Session next) async {
    if (next.isAuthenticated) {
      await start();
      return;
    }
    await stop();
    if (sessionEnded(previous, next)) {
      final forgetting = _forgetDevice();
      _forgetting = forgetting;
      await forgetting;
    }
  }

  /// Lượt huỷ token đang chạy: đăng nhập lại ngay sau đăng xuất thì [start]
  /// chờ nó xong, kẻo token mới vừa đăng ký lại bị lượt huỷ cũ xoá mất.
  Future<void>? _forgetting;

  /// Phiên kết thúc: hết hạn (kể cả ngay lúc mở app), hoặc đăng xuất/xoá tài
  /// khoản từ một phiên đang có. Mở app khi chưa đăng nhập hay đăng nhập hỏng
  /// thì không — chưa có gì để gỡ.
  @visibleForTesting
  static bool sessionEnded(Session? previous, Session next) =>
      next.status == SessionStatus.expired ||
      (next.status == SessionStatus.unauthenticated &&
          (previous?.hasCredentials ?? false));

  /// `DELETE /devices/push-tokens` (trong [stop] hay bước trước đăng xuất) cần
  /// phiên còn sống; hết hạn/mất mạng thì nó hỏng lặng và máy chủ vẫn đẩy tin
  /// của người cũ tới máy này. Huỷ token ở Firebase là đường không cần phiên:
  /// lần gửi sau máy chủ nhận "unregistered" và tự dọn hàng. Lần đăng nhập sau
  /// [start] lấy token mới và đăng ký cho người mới.
  Future<void> _forgetDevice() async {
    _ref.read(pushIntentProvider.notifier).state = null;
    final reset = _ref.read(pushDeviceResetProvider);
    try {
      await reset.deleteFcmToken();
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Push token delete failed: $error\n$stackTrace');
      }
    }
    try {
      await reset.clearShownNotifications();
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Clearing notifications failed: $error\n$stackTrace');
      }
    }
  }

  /// Rebind the current installation whenever the mobile app comes back.
  /// This repairs a missing server row without requiring logout/reinstall.
  Future<void> ensureRegistered() async {
    final platform = _runtimePushPlatform;
    if (platform == null) return;
    if (!_started) {
      await start();
      return;
    }
    if (!_firebaseReady) return;

    final lastAt = _lastRegisteredAt;
    if (_token != null &&
        _token == _lastRegisteredToken &&
        lastAt != null &&
        DateTime.now().difference(lastAt) < _registrationFreshness) {
      return;
    }

    try {
      final token = await _getFcmToken(platform);
      if (token != null && token.isNotEmpty) await _register(token);
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
          'Push registration refresh failed [$platform]: '
          '$error\n$stackTrace',
        );
      }
      if (_started) _scheduleRegistrationRetry();
    }
  }

  bool _isActive(int generation) =>
      _started && generation == _lifecycleGeneration;

  Future<void> _cancelListeners() async {
    final tokenRefresh = _tokenRefresh;
    final foregroundMessages = _foregroundMessages;
    final openedMessages = _openedMessages;
    final voipChanges = _voipChanges;
    _voipChanges = null;
    _tokenRefresh = null;
    _foregroundMessages = null;
    _openedMessages = null;
    await _cancelSubscription(tokenRefresh, 'token refresh');
    await _cancelSubscription(foregroundMessages, 'foreground messages');
    await _cancelSubscription(openedMessages, 'notification taps');
    await _cancelSubscription(voipChanges, 'voip token');
  }

  Future<void> _cancelSubscription(
    StreamSubscription<dynamic>? subscription,
    String label,
  ) async {
    try {
      await subscription?.cancel();
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
          'Push listener cancellation failed [$label]: $error\n$stackTrace',
        );
      }
    }
  }

  Future<void> _unregisterSafely(String token, {required String reason}) async {
    try {
      await _ref.read(pushApiProvider).unregister(token);
    } catch (error, stackTrace) {
      // Local logout wins. A still-valid token is NOT harmless (the server
      // keeps pushing the previous user's messages to this device), so when
      // the session ends `_forgetDevice` revokes it at Firebase instead.
      if (kDebugMode) {
        debugPrint(
          'Push token unregister failed [$reason]: $error\n$stackTrace',
        );
      }
    }
  }
}

/// Những việc chạm thẳng vào máy khi một phiên KẾT THÚC: thu hồi FCM token của
/// bản cài này và gỡ thông báo đang nằm trên khay. Tách ra provider để test
/// thay được (Firebase không chạy trong `flutter test`).
class PushDeviceReset {
  const PushDeviceReset();

  /// FCM token bị huỷ ở phía Firebase: máy chủ gửi tới token cũ sẽ nhận lỗi
  /// "unregistered" và tự dọn hàng — cách DUY NHẤT gỡ máy khỏi người cũ khi
  /// không còn phiên để gọi `DELETE /devices/push-tokens` (401, mất mạng).
  Future<void> deleteFcmToken() async {
    if (!_pushRuntimeInitialized) return;
    await FirebaseMessaging.instance.deleteToken();
  }

  /// Gỡ thông báo đang hiện (tên khách, trích tin) của người vừa rời phiên.
  Future<void> clearShownNotifications() async {
    if (_runtimePushPlatform == null) return;
    await FlutterLocalNotificationsPlugin().cancelAll();
  }
}

final pushDeviceResetProvider = Provider<PushDeviceReset>(
  (ref) => const PushDeviceReset(),
);

final pushNotificationsProvider = Provider<PushNotifications>((ref) {
  final notifications = PushNotifications(ref);
  ref.onDispose(notifications.stop);
  return notifications;
});
