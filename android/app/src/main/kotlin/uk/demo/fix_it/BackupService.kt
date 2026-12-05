package uk.demo.fix_it

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * v2.38.1: keeps the process in the foreground while a backup is packing, so locking the screen or switching apps
 * doesn't get it stopped. Offline only: it shows an ongoing notification with progress and holds a CPU wake lock
 * (max 2 hours). Started and updated from Dart over the fixit/downloads channel (bgStart / bgStop).
 */
class BackupService : Service() {
    private var wake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val text = intent?.getStringExtra("text") ?: "Backing up…"
        val pct = intent?.getIntExtra("pct", -1) ?: -1
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        val b: Notification.Builder
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Backup progress", NotificationManager.IMPORTANCE_LOW))
            b = Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION") b = Notification.Builder(this)
        }
        b.setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentTitle("Black Book backup")
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        if (pct in 0..100) b.setProgress(100, pct, false) else b.setProgress(0, 0, true)
        packageManager.getLaunchIntentForPackage(packageName)?.let {
            b.setContentIntent(PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }
        val n = b.build()
        if (Build.VERSION.SDK_INT >= 29) startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) else startForeground(ID, n)
        if (wake == null) {
            val pm = getSystemService(POWER_SERVICE) as PowerManager
            wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "blackbook:backup").apply { setReferenceCounted(false); acquire(2 * 60 * 60 * 1000L) }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        try { wake?.let { if (it.isHeld) it.release() } } catch (_: Exception) {}
        wake = null
        super.onDestroy()
    }

    companion object {
        const val CHANNEL = "backup_progress"
        const val ID = 4207
    }
}
