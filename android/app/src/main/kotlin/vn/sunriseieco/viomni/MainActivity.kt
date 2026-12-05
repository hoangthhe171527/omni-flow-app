package vn.sunriseieco.viomni

import android.os.Build
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Gọi thoại: bấm Nhận trên màn khoá → plugin CallKit mở app, nhưng màn
        // chính không được hiện trên màn khoá nên người dùng rơi lại màn khoá.
        // Dart bật cờ CHỈ khi màn gọi đang mở to (che hết app) và tắt ngay khi
        // thu nhỏ / hết cuộc — không để cả app lộ ra khi máy đang khoá.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "showOverLock" -> {
                        showOverLock(call.arguments as? Boolean ?: false)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun showOverLock(on: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(on)
            setTurnScreenOn(on)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (on) window.addFlags(flags) else window.clearFlags(flags)
        }
    }

    private companion object {
        const val CHANNEL = "vn.sunriseieco.viomni/call_lock_screen"
    }
}
