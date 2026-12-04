package vn.beso.bexbusiness

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Phòng thoại: bật / tắt dịch vụ chạy nền khi chia sẻ màn hình (lib/voice.dart, kênh "neobusiness/screen").
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "neobusiness/screen").setMethodCallHandler { call, result ->
            val i = Intent(this, ScreenShareService::class.java)
            when (call.method) {
                "start" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
                    result.success(null)
                }
                "stop" -> {
                    stopService(i)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
