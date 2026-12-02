import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../domain/chat_call.dart';

final chatCallApiProvider = Provider<ChatCallApi>(
  (ref) => ChatCallApi(ref.watch(apiClientProvider)),
);

/// Client `/chat/calls/*` — bám đúng hợp đồng gọi thoại Đợt 1 (bảng "Lệnh").
/// Lỗi giữ nguyên [AppException]; nơi gọi đọc mã bằng [chatCallErrorOf].
class ChatCallApi {
  ChatCallApi(this._api);

  final ApiClient _api;

  static String _e(String id) => Uri.encodeComponent(id);

  ApiClient get _c => _api;

  static ChatCall _call(ApiEnvelope res) {
    final call = ChatCall.tryParse(res.data);
    if (call == null) {
      throw const ServerException('Phản hồi cuộc gọi không hợp lệ.');
    }
    return call;
  }

  Future<List<ChatIceServer>> ice() async {
    final res = await _c.get('/chat/calls/ice');
    final data = res.data;
    final list = data is Map ? data['ice_servers'] : null;
    final servers = [
      if (list is List)
        for (final s in list) ?ChatIceServer.fromJson(s),
    ];
    return servers.isEmpty ? fallbackIceServers : servers;
  }

  /// Cuộc `ringing`/`active` mà tôi là một bên, null khi không có.
  Future<ChatCall?> active() async {
    final res = await _c.get('/chat/calls/active');
    return ChatCall.tryParse(res.data);
  }

  Future<ChatCall> start(String roomId, String deviceId) async => _call(
    await _c.post(
      '/chat/calls',
      body: {'room_id': roomId, 'device_id': deviceId},
    ),
  );

  Future<ChatCall> ringing(String id, String deviceId) async => _call(
    await _c.post(
      '/chat/calls/${_e(id)}/ringing',
      body: {'device_id': deviceId},
    ),
  );

  Future<ChatCall> accept(String id, String deviceId) async => _call(
    await _c.post(
      '/chat/calls/${_e(id)}/accept',
      body: {'device_id': deviceId},
    ),
  );

  Future<ChatCall> reject(String id) async =>
      _call(await _c.post('/chat/calls/${_e(id)}/reject'));

  Future<ChatCall> cancel(String id) async =>
      _call(await _c.post('/chat/calls/${_e(id)}/cancel'));

  /// [reason]: `hangup` | `network` | `failed`.
  Future<ChatCall> end(String id, {String reason = 'hangup'}) async => _call(
    await _c.post('/chat/calls/${_e(id)}/end', body: {'reason': reason}),
  );

  Future<void> heartbeat(String id, String deviceId) async {
    await _c.post(
      '/chat/calls/${_e(id)}/heartbeat',
      body: {'device_id': deviceId},
    );
  }
}

/// Mã lỗi theo hợp đồng (`{message, code}`), quy về tập client phân biệt.
/// 403: `feature_off` (cờ `chat_call` tắt) khác `forbidden` (thiếu quyền /
/// không phải thành viên) — Bổ sung 4.
ChatCallError chatCallErrorOf(Object error) {
  if (error is RateLimitedException) return ChatCallError.rateLimited;
  final reason = switch (error) {
    RequestRejectedException(:final reason) => reason,
    ForbiddenException(:final reason) => reason,
    ValidationException(:final reason) => reason,
    _ => null,
  };
  switch (reason) {
    case 'busy':
      return ChatCallError.busy;
    case 'self_busy':
      return ChatCallError.selfBusy;
    case 'not_direct':
      return ChatCallError.notDirect;
    case 'feature_off':
      return ChatCallError.featureOff;
    case 'forbidden':
      return ChatCallError.forbidden;
    case 'answered_elsewhere':
      return ChatCallError.answeredElsewhere;
    case 'not_ringing':
      return ChatCallError.notRinging;
  }
  return switch (error) {
    ForbiddenException() => ChatCallError.forbidden,
    NotFoundException() => ChatCallError.notMember,
    ValidationException() => ChatCallError.notDirect,
    _ => ChatCallError.failed,
  };
}
