import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Color;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

// Android freezes a channel's sound after first creation. v4 intentionally
// creates a fresh channel so installs that received a silent v3 channel get
// the bundled alert sound.
const _androidChannelId = 'inbox_messages_v4';

/// Màu nhuộm icon nhỏ của thông báo; khớp `@color/notification_accent` mà
/// thông báo FCM dùng khi app đóng.
const _androidAccent = Color(0xFF0159DB);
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

@visibleForTesting
bool shouldShowLocalForegroundNotification({
  required String platform,
  required bool hasRemoteNotification,
}) => platform == 'android' || !hasRemoteNotification;

/// The kind of screen a push wants opened.
enum PushTarget {
  conversation,
  task,
  // Nhắn tin nội bộ (omni-flow-docs/api/chat-noi-bo CN-4): [PushIntent.id] là phòng,
  // [PushIntent.messageId] là tin được nhắc (cuộn tới).
  chatRoom,
  // Góp ý và báo lỗi (08-GOP-Y §2.6): `{type: feedback, ticket_id, …}`.
  // [PushIntent.id] là góp ý. Đứng TRƯỚC `hrClock` — [isHr] so chỉ số.
  feedback,
  // Nhân sự (nhan-su-kpi/00 §9). [PushIntent.id] là ngày (`hrDay`), mã đơn
  // (`hrRequest`), kỳ lương (`hrPayslip`); các loại khác không cần id.
  hrClock,
  hrDay,
  hrRequest,
  // Đơn CỦA TÔI vừa được duyệt / từ chối (chỉ phân biệt được trong chuông,
  // nhờ `notification_type`; push `hr_request` không phân biệt).
  hrMyRequest,
  hrWorkshopToday,
  hrPayslip,
  hrKpi,
  // Thưởng / phạt KPI ghi cho mình (`KPI_ADJUSTMENT`, API #161): mở "KPI của
  // tôi" đúng kỳ. [PushIntent.id] là kỳ `YYYY-MM` (trống → tháng này). Đứng
  // sau `hrClock` nên đi kênh "Công việc", không bắt buộc id như Nhân sự.
  kpiPlan;

  /// Đích thuộc Nhân sự: không bắt buộc id, đi kênh "Công việc".
  bool get isHr => index >= PushTarget.hrClock.index;

  /// Đi kênh "Công việc" và làm mới chuông trong app (việc, góp ý, Nhân sự).
  bool get worksChannel =>
      this == PushTarget.task || this == PushTarget.feedback || isHr;
}

/// A deliberately small, routing-only payload. Notification text is for the
/// lock screen; navigation always uses an id and reloads the data.
///
/// This is a trust boundary: the payload is written by the server and handed
/// over by the OS, sometimes to a process that is still starting. Anything
/// unrecognised, or recognised but incomplete, resolves to null — a tap that
/// does nothing is the correct outcome, and far better than a crash on launch
/// or a route to a screen that does not exist.
class PushIntent {
  const PushIntent({
    required this.target,
    required this.id,
    this.messageId,
    this.seq,
    this.chat,
    this.callBack = false,
  });

  final PushTarget target;

  /// Bấm "Gọi lại" trên push "Cuộc gọi nhỡ": mở phòng VÀ gọi lại.
  final bool callBack;

  /// Tin cần cuộn tới (dòng chuông `CHAT_MENTION`), kèm [seq] để nạp tin cũ.
  final String? messageId;
  final int? seq;

  /// Dữ liệu đủ của push Nhắn tin (`type = chat_message`).
  final ChatPush? chat;

  /// Id of the thing to open — a conversation or a task, per [target].
  final String id;

  /// [action]: nút đã bấm trên thông báo (`actionIdentifier` iOS /
  /// `actionId` Android); null = chạm vào thân thông báo.
  static PushIntent? fromData(Map<String, dynamic> data, {String? action}) {
    final target = switch (data['type']) {
      'inbox_message' => PushTarget.conversation,
      // Nhắn tin nội bộ (01-api §6.1): push gộp theo phòng, mở đúng phòng
      // (tin mới nhất ở đáy — không cần cuộn).
      'chat_message' => PushTarget.chatRoom,
      // Every task push opens the task itself. A stage is not a screen of its
      // own, and the worker needs the surrounding work to act on it anyway.
      'task_assigned' ||
      // Việc mới trong kế hoạch, và thợ báo vấn đề (bug sheet 12/11/2026):
      // thiếu ở đây thì push vẫn hiện, chạm vào không đi đâu.
      'task_created' ||
      'task_issue' ||
      'task_stage_open' ||
      'task_completed' ||
      'task_overdue' ||
      'task_due_soon' ||
      // Thiếu hai dòng này thì push bình luận/nhắc tên vẫn hiện trên màn hình
      // khoá nhưng chạm vào không mở được cây đàn, chuông trong app không tự
      // cập nhật, và ở tiền cảnh nó rơi nhầm sang kênh tin nhắn khách hàng.
      'task_commented' ||
      // Thiếu dòng này thì push tiến độ hiện trên màn khoá mà chạm vào không
      // mở được cây đàn — đúng lỗi đã xảy ra hai lần ngay trên, với
      // `task_commented` và `task_mentioned`. Danh sách này là HỢP ĐỒNG với
      // `NotificationType` bên API; thêm loại ở đó mà quên ở đây thì thông báo
      // vẫn hiện, chỉ là chạm vào không đi đâu cả.
      'task_progress' ||
      // Nhắc việc theo giờ tự chọn (`SendTaskRemindersCommand`).
      'task_reminder' ||
      'task_mentioned' => PushTarget.task,
      // Nhân sự (nhan-su-kpi/00 §9): nhắc chấm, thiếu chấm, đơn, tăng ca chưa
      // đăng ký, phiếu lương, chốt KPI đội.
      'hr_clock' => PushTarget.hrClock,
      'hr_day' => PushTarget.hrDay,
      'hr_request' => PushTarget.hrRequest,
      'hr_workshop_today' => PushTarget.hrWorkshopToday,
      'hr_payslip' => PushTarget.hrPayslip,
      'hr_kpi' => PushTarget.hrKpi,
      // KPI dùng chung: `{type: kpi_plan, plan_id, period, adjustment_id,
      // kind}` (`KpiPlanService::notifyAdjustment`).
      'kpi_plan' => PushTarget.kpiPlan,
      // Góp ý: đổi trạng thái / trả lời mới mở chi tiết góp ý.
      'feedback' => PushTarget.feedback,
      _ => null,
    };
    if (target == null) return null;

    final key = switch (target) {
      PushTarget.conversation => 'conversation_id',
      PushTarget.chatRoom => 'room_id',
      PushTarget.task => 'task_id',
      PushTarget.feedback => 'ticket_id',
      PushTarget.hrDay => 'date',
      PushTarget.hrRequest => 'request_id',
      PushTarget.hrPayslip => 'period',
      PushTarget.kpiPlan => 'period',
      _ => null,
    };
    var id = key == null ? '' : data[key]?.toString().trim() ?? '';
    // Kỳ sai dạng → mở tháng này thay vì một kỳ không tồn tại.
    if (target == PushTarget.kpiPlan && !_isPeriod(id)) id = '';

    // Màn Nhân sự mở được cả khi thiếu id (mở danh sách thay vì chi tiết).
    if (target.isHr) return PushIntent(target: target, id: id);
    if (target == PushTarget.chatRoom) {
      final chat = ChatPush.fromData(data);
      return chat == null
          ? null
          : PushIntent(
              target: target,
              id: chat.roomId,
              chat: chat,
              callBack: action == chatCallBackAction && chat.missedCall,
            );
    }
    return id.isEmpty ? null : PushIntent(target: target, id: id);
  }

  /// Dòng chuông Nhắn tin (01-api §6.2): `notification_type = CHAT_MENTION`
  /// và `metadata = {type: chat_mention, room_id, message_id, seq}`. Thiếu /
  /// sai một phần → null (không điều hướng tới phòng rỗng).
  static PushIntent? chatFromInApp({
    String? wireType,
    String? entityType,
    String? entityId,
    Map<String, dynamic> metadata = const {},
  }) {
    if (wireType != 'CHAT_MENTION') return null;
    if (metadata['type'] != 'chat_mention') return null;
    final room = _str(metadata['room_id']);
    if (room == null) return null;
    return PushIntent(
      target: PushTarget.chatRoom,
      id: room,
      messageId:
          _str(metadata['message_id']) ??
          (entityType == 'chat_message' ? _str(entityId) : null),
      seq: _int(metadata['seq']),
    );
  }

  /// Dòng chuông Góp ý (08-GOP-Y §2.6): `FEEDBACK_STATUS` /
  /// `FEEDBACK_REPLY`, `metadata = {type: feedback, ticket_id, …}`; thiếu
  /// `ticket_id` thì lấy `related_entity_id`. Không phải góp ý → null.
  static PushIntent? feedbackFromInApp({
    String? wireType,
    String? entityType,
    String? entityId,
    Map<String, dynamic> metadata = const {},
  }) {
    final isFeedback =
        wireType == 'FEEDBACK_STATUS' ||
        wireType == 'FEEDBACK_REPLY' ||
        metadata['type'] == 'feedback' ||
        entityType == 'feedback';
    if (!isFeedback) return null;
    final id =
        _str(metadata['ticket_id']) ??
        (entityType == null || entityType == 'feedback'
            ? _str(entityId)
            : null);
    return id == null ? null : PushIntent(target: PushTarget.feedback, id: id);
  }

  static String? _str(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  static int? _int(Object? v) =>
      v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');

  static bool _isPeriod(String v) =>
      RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(v);

  /// Dòng Nhân sự trong chuông / trang Thông báo → màn cần mở. Đọc
  /// `notification_type` (API `NotificationType`), `related_entity_id` và —
  /// với thưởng / phạt KPI — `metadata.period`.
  static PushIntent? hrFromInApp({
    String? wireType,
    String? entityId,
    Map<String, dynamic> metadata = const {},
  }) {
    if (wireType == 'KPI_ADJUSTMENT') {
      final period = _str(metadata['period']) ?? '';
      return PushIntent(
        target: PushTarget.kpiPlan,
        id: _isPeriod(period) ? period : '',
      );
    }
    final target = switch (wireType) {
      'ATTENDANCE_REMIND_IN' || 'ATTENDANCE_REMIND_OUT' => PushTarget.hrClock,
      'ATTENDANCE_MISSING' => PushTarget.hrDay,
      'REQUEST_SUBMITTED' => PushTarget.hrRequest,
      'REQUEST_DECIDED' => PushTarget.hrMyRequest,
      'OT_UNREGISTERED' => PushTarget.hrWorkshopToday,
      'PAYSLIP_PUBLISHED' => PushTarget.hrPayslip,
      'KPI_CLOSED' => PushTarget.hrKpi,
      _ => null,
    };
    if (target == null) return null;
    final withId = const {
      PushTarget.hrDay,
      PushTarget.hrRequest,
      PushTarget.hrPayslip,
    };
    return PushIntent(
      target: target,
      id: withId.contains(target) ? (entityId ?? '') : '',
    );
  }
}

final pushIntentProvider = StateProvider<PushIntent?>((ref) => null);

/// `data` của push Nhắn tin (01-api §6.1) — mọi giá trị là chuỗi:
/// `{type: chat_message, tenant_id, room_id, seq, message_id, count, mention,
/// is_group, collapse_key}`. Thiếu `room_id` hoặc sai `type` → null.
class ChatPush {
  const ChatPush({
    required this.roomId,
    this.seq,
    this.messageId,
    this.count = 1,
    this.mention = false,
    this.isGroup = false,
    this.collapseKey,
    this.category,
    this.callId,
    this.callerId,
  });

  static ChatPush? fromData(Map<String, dynamic> data) {
    if (data['type'] != 'chat_message') return null;
    final room = data['room_id']?.toString().trim() ?? '';
    if (room.isEmpty) return null;
    String? str(String k) {
      final v = data[k]?.toString().trim() ?? '';
      return v.isEmpty ? null : v;
    }

    final count = int.tryParse(str('count') ?? '') ?? 1;
    return ChatPush(
      roomId: room,
      seq: int.tryParse(str('seq') ?? ''),
      messageId: str('message_id'),
      count: count < 1 ? 1 : count,
      mention: str('mention') == '1',
      isGroup: str('is_group') == '1',
      collapseKey: str('collapse_key'),
      category: str('category'),
      callId: str('call_id'),
      callerId: str('caller_id'),
    );
  }

  final String roomId;

  /// Seq tin mới nhất được báo.
  final int? seq;
  final String? messageId;

  /// Số tin gộp trong push ("3 tin mới").
  final int count;

  /// Trong các tin có @nhắc mình.
  final bool mention;
  final bool isGroup;

  /// Khoá gộp theo phòng (`chat-<sha1(room_id)>`): push sau thay push trước.
  final String? collapseKey;

  /// `CHAT_CALL_MISSED` cho push "Cuộc gọi nhỡ" (kèm [callId], [callerId]).
  final String? category;
  final String? callId;
  final String? callerId;

  bool get missedCall => category == chatCallMissedCategory;
}

/// Push Nhắn tin tới khi app ở tiền cảnh mà người dùng đang mở đúng phòng đó
/// → không hiện gì (họ đang đọc chính các tin này). Đang nhìn danh sách Nhắn
/// tin ([inChatList]) → cũng không: dòng phòng đã nhảy lên đầu + chấm đỏ +
/// tiếng "ting" (thiết kế "Tương tác Nhắn tin", bảng Âm thanh · push).
bool shouldSuppressForegroundPush(
  PushIntent? intent,
  String? openChatRoom, {
  bool inChatList = false,
}) =>
    intent?.target == PushTarget.chatRoom &&
    (inChatList || (openChatRoom != null && intent!.id == openChatRoom));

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

  Future<void> _initializeLocalNotifications() async {
    // Icon nhỏ một màu (drawable/ic_stat_viomni), cùng icon với thông báo FCM
    // khai trong AndroidManifest. Icon app nhiều màu ở đây sẽ thành ô vuông trắng.
    const android = AndroidInitializationSettings('ic_stat_viomni');
    final ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      // Push "Cuộc gọi nhỡ": máy chủ gửi `aps.category`; nhấn giữ có
      // "Gọi lại" (mở app — cần micro + màn gọi).
      notificationCategories: [
        DarwinNotificationCategory(
          chatCallMissedCategory,
          actions: [
            DarwinNotificationAction.plain(
              chatCallBackAction,
              'Gọi lại',
              options: {DarwinNotificationActionOption.foreground},
            ),
          ],
        ),
      ],
    );
    await _local.initialize(
      InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: (response) =>
          _openFromLocalNotificationPayload(
            response.payload,
            action: response.actionId,
          ),
    );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_androidChannel);
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_taskChannel);
    final launchDetails = await _local.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp ?? false) {
      _openFromLocalNotificationPayload(
        launchDetails?.notificationResponse?.payload,
        action: launchDetails?.notificationResponse?.actionId,
      );
    }
  }

  Future<void> _register(String token) async {
    final platform = _runtimePushPlatform;
    if (!_started || platform == null) return;
    _token = token;
    if (_registering) return;
    _registering = true;
    final generation = _lifecycleGeneration;
    final registeringToken = token;
    try {
      // iOS: token PushKit VoIP đi cùng lần đăng ký (gọi thoại Đợt 3). Chưa
      // có token → không gửi khoá (máy chủ giữ nguyên), không gửi rỗng (rỗng
      // = tắt VoIP máy này). Android: không gửi.
      final voipToken = platform == 'ios'
          ? await _ref.read(chatVoipTokenProvider)()
          : null;
      await _ref
          .read(pushApiProvider)
          .register(registeringToken, platform, voipToken: voipToken);
      if (!_isActive(generation)) {
        await _unregisterSafely(
          registeringToken,
          reason: 'registration completed after stop',
        );
        return;
      }
      _registrationAttempts = 0;
      _registrationRetry?.cancel();
      _registrationRetry = null;
      _lastRegisteredToken = registeringToken;
      _lastRegisteredAt = DateTime.now();
      if (kDebugMode) {
        debugPrint('Push token registered with Viomni [$platform].');
      }
    } catch (error, stackTrace) {
      // Token refresh must never break the authenticated session. Retry with a
      // capped backoff: this covers an API deploy/restart and flaky mobile data.
      if (kDebugMode) {
        debugPrint(
          'Push token registration failed [$platform]: $error\n$stackTrace',
        );
      }
      if (_isActive(generation)) _scheduleRegistrationRetry();
    } finally {
      _registering = false;
      final latestToken = _token;
      final lifecycleChanged = generation != _lifecycleGeneration;
      if (_started &&
          latestToken != null &&
          (lifecycleChanged || latestToken != registeringToken)) {
        unawaited(_register(latestToken));
      }
    }
  }

  /// Repairs registrations created before background push was enabled.
  ///
  /// FCM may keep accepting an obsolete token for a short period after an app
  /// update even though that installation no longer receives messages. Rotate
  /// it once for this migration, unregister the old value, then let the normal
  /// refresh listener maintain it from that point forward.
  Future<String?> _refreshStaleTokenOnce(String platform) async {
    final preferences = await SharedPreferences.getInstance();
    if ((preferences.getInt(_tokenRefreshGenerationKey) ?? 0) >=
        _tokenRefreshGeneration) {
      return _getFcmToken(platform);
    }

    final previous = await _getFcmToken(platform);
    if (previous != null && previous.isNotEmpty) {
      await _unregisterSafely(previous, reason: 'stale token rotation');
    }

    await FirebaseMessaging.instance.deleteToken();
    final replacement = await _getFcmToken(platform);
    if (replacement == null || replacement.isEmpty) {
      throw StateError('FCM did not issue a replacement token.');
    }
    await preferences.setInt(
      _tokenRefreshGenerationKey,
      _tokenRefreshGeneration,
    );
    return replacement;
  }

  Future<String?> _getFcmToken(String platform) async {
    if (platform == 'ios') {
      await waitForApnsToken(
        readToken: FirebaseMessaging.instance.getAPNSToken,
      );
    }
    return FirebaseMessaging.instance.getToken();
  }

  void _scheduleRegistrationRetry() {
    _registrationRetry?.cancel();
    final seconds = switch (_registrationAttempts++) {
      0 => 15,
      1 => 60,
      _ => 300,
    };
    _registrationRetry = Timer(Duration(seconds: seconds), () {
      final token = _token;
      if (_started && token != null) unawaited(_register(token));
    });
  }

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
    final title =
        notification?.title ??
        (isFeedback
            ? 'Góp ý'
            : isTask
            ? 'Công việc'
            : 'Tin nhắn mới');
    final body =
        notification?.body ??
        (isFeedback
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
