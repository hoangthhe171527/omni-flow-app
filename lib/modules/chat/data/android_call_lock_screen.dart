import 'package:flutter/services.dart';

import '../domain/call_ports.dart';

/// [CallLockScreen] trên Android: `MainActivity.setShowWhenLocked` +
/// `setTurnScreenOn` qua kênh `vn.sunriseieco.viomni/call_lock_screen`.
/// Chỉ Android có trình xử lý kênh; iOS (đã có CallKit) và web ném
/// [MissingPluginException] → bỏ qua, không cần hỏi nền tảng.
class AndroidCallLockScreen implements CallLockScreen {
  const AndroidCallLockScreen();

  static const _channel = MethodChannel(
    'vn.sunriseieco.viomni/call_lock_screen',
  );

  @override
  Future<void> showOverLock(bool on) async {
    try {
      await _channel.invokeMethod<void>('showOverLock', on);
    } on MissingPluginException {
      // iOS / web / bản dựng cũ chưa có kênh.
    } on PlatformException {
      // Máy không cho: màn gọi vẫn chạy, chỉ phải mở khoá mới thấy.
    }
  }
}
