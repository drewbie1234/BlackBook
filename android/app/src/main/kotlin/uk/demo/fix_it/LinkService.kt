package uk.demo.fix_it

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * v2.38.2: while a Team Link connection is open, keep Black Book in the foreground (ongoing notification), the CPU
 * awake and the Wi-Fi radio at full power. Team Link dropped about a minute after linking on both phones; the
 * Wi-Fi radio sleeping and Samsung "sleeping apps" are the suspects, and both leave foreground services alone.
 * Started when the first link opens and stopped when the last one closes (Dart: fixit/teamlink "hold").
 * Offline only: it holds locks, nothing else. The locks time out after 2 hours as a safety net.
 */
class LinkService : Service() {
    private var wake: PowerManager.WakeLock? = null
    private var wifi: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val who = intent?.getStringExtra("who") ?: ""
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        val b: Notification.Builder
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Team Link", NotificationManager.IMPORTANCE_LOW))
            b = Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION") b = Notification.Builder(this)
        }
        b.setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setContentTitle("Team Link")
            .setContentText(if (who.isEmpty()) "Linked with a teammate" else "Linked with $who")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        packageManager.getLaunchIntentForPackage(packageName)?.let {
            b.setContentIntent(PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }
        val n = b.build()
        if (Build.VERSION.SDK_INT >= 29) startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE) else startForeground(ID, n)
        if (wake == null) {
            val pm = getSystemService(POWER_SERVICE) as PowerManager
            wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "blackbook:teamlink").apply { setReferenceCounted(false); acquire(2 * 60 * 60 * 1000L) }
        }
        if (wifi == null) {
            try {
                val wm = applicationContext.getSystemService(WIFI_SERVICE) as WifiManager
                val mode = if (Build.VERSION.SDK_INT >= 29) WifiManager.WIFI_MODE_FULL_LOW_LATENCY else @Suppress("DEPRECATION") WifiManager.WIFI_MODE_FULL_HIGH_PERF
                wifi = wm.createWifiLock(mode, "blackbook:teamlink").apply { setReferenceCounted(false); acquire() }
            } catch (_: Exception) {}
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        try { wake?.let { if (it.isHeld) it.release() } } catch (_: Exception) {}
        try { wifi?.let { if (it.isHeld) it.release() } } catch (_: Exception) {}
        wake = null; wifi = null
        super.onDestroy()
    }

    companion object {
        const val CHANNEL = "teamlink_link"
        const val ID = 4208
    }
}
