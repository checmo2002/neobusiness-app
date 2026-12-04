package vn.beso.neobusiness

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/** Android 10+ bắt buộc có dịch vụ chạy nền loại mediaProjection trong lúc chia sẻ màn hình. */
class ScreenShareService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel("screen_share", "Chia sẻ màn hình", NotificationManager.IMPORTANCE_LOW)
            getSystemService(NotificationManager::class.java).createNotificationChannel(ch)
            Notification.Builder(this, "screen_share")
        } else {
            @Suppress("DEPRECATION") Notification.Builder(this)
        }
        val n = builder.setContentTitle("NeoBusiness đang chia sẻ màn hình").setSmallIcon(applicationInfo.icon).setOngoing(true).build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(7, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(7, n)
        }
        return START_NOT_STICKY
    }
}
