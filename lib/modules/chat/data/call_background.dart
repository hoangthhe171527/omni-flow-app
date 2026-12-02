import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/storage/token_store.dart';
import '../domain/call_ports.dart';
import '../domain/chat_call_push.dart';
import 'callkit_system_call_ui.dart';

/// Push gọi thoại tới khi app ở NỀN / đã tắt (Android, isolate nền của FCM —
/// `firebaseMessagingBackgroundHandler`). Không gọi mạng ở đây: chỉ vẽ / đóng
/// màn hệ thống. Nhận → plugin mở app, app gọi `accept` bằng phiên đầy đủ.
@pragma('vm:entry-point')
Future<void> handleChatCallPushInBackground(Map<String, dynamic> data) =>
    handleCallPush(
      data,
      ui: const CallKitSystemCallUi(),
      // Từ chối lúc app đã tắt: không có isolate giao diện nghe sự kiện →
      // plugin chuyển cho isolate nền này (đăng ký ngay trước khi đổ chuông).
      registerDeclineHandler: () => FlutterCallkitIncoming.onBackgroundMessage(
        chatCallKitBackgroundHandler,
      ),
    );

@visibleForTesting
Future<void> handleCallPush(
  Map<String, dynamic> data, {
  required SystemCallUi ui,
  Future<void> Function()? registerDeclineHandler,
  DateTime? now,
}) async {
  switch (ChatCallPush.tryParse(data)) {
    case final IncomingCallPush push:
      final ring = push.ringFor(now ?? DateTime.now());
      if (ring == null) return; // push tới muộn: cuộc đã hết đổ chuông
      try {
        await registerDeclineHandler?.call();
      } on Object {
        // Không đăng ký được: vẫn đổ chuông; Từ chối lúc app tắt thì người
        // gọi chờ tới hết 45 s ("Không trả lời").
      }
      await ui.showIncoming(push.toSystem(ring));
    case final EndedCallPush push:
      final id = push.callId.toLowerCase();
      final List<SystemActiveCall> calls;
      try {
        calls = await ui.activeCalls();
      } on Object {
        await ui.end(id);
        return;
      }
      // Đã Nhận ở màn hệ thống của CHÍNH máy này: `ended` (status `active`)
      // chỉ nghĩa là "hết đổ chuông" — đóng lúc này là cúp máy giữa cuộc.
      if (calls.any((c) => c.callId == id && c.accepted)) return;
      await ui.end(id);
    case null:
      return;
  }
}

/// Sự kiện màn hệ thống khi KHÔNG có isolate giao diện (Android, app đã tắt):
/// chỉ Từ chối cần tới máy chủ. Nhận → plugin mở app, app tự xử lý (đọc
/// `activeCalls()` lúc khởi động); hết giờ → máy chủ tự chuyển `missed`.
@pragma('vm:entry-point')
Future<void> chatCallKitBackgroundHandler(CallEvent event) async {
  if (event is! CallEventActionCallDecline) return;
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await dotenv.load(fileName: '.env');
  } on Object {
    // `.env` tuỳ chọn — bản phát hành dùng --dart-define.
  }
  final params = event.callKitParams;
  final tenant = params.extra?['tenant_id'];
  final container = ProviderContainer();
  try {
    await rejectInBackground(
      callId: callIdOf(params),
      tenantId: tenant is String ? tenant : '',
      readToken: container.read(tokenStoreProvider).readAccessToken,
      post: _post,
    );
  } finally {
    container.dispose();
  }
}

Future<void> _post(String path, Map<String, String> headers) async {
  final dio = Dio(
    BaseOptions(
      baseUrl: AppConfig.apiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
    ),
  );
  try {
    await dio.post<Object?>(path, options: Options(headers: headers));
  } finally {
    dio.close();
  }
}

enum BackgroundRejectResult { sent, noSession, failed }

/// `POST /chat/calls/{id}/reject` từ isolate nền, bằng access token trong kho
/// an toàn của app (iOS Keychain `first_unlock`, Android
/// EncryptedSharedPreferences — đọc được khi khoá màn). KHÔNG xoay token khi
/// 401: xoay từ isolate nền đua với isolate giao diện và có thể làm mất phiên;
/// hỏng thì người gọi chờ tới hết 45 s ("Không trả lời").
@visibleForTesting
Future<BackgroundRejectResult> rejectInBackground({
  required String callId,
  required String tenantId,
  required Future<String?> Function() readToken,
  required Future<void> Function(String path, Map<String, String> headers) post,
}) async {
  if (callId.isEmpty) return BackgroundRejectResult.failed;
  final String? token;
  try {
    token = await readToken();
  } on Object {
    return BackgroundRejectResult.noSession;
  }
  if (token == null || token.isEmpty || tenantId.isEmpty) {
    return BackgroundRejectResult.noSession;
  }
  try {
    await post(
      '${AppConfig.apiPrefix}/chat/calls/${Uri.encodeComponent(callId)}/reject',
      {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
        'X-Tenant-Id': tenantId,
      },
    );
    return BackgroundRejectResult.sent;
  } on Object {
    return BackgroundRejectResult.failed;
  }
}
