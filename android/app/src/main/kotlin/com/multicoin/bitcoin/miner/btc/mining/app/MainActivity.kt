package com.multicoin.bitcoin.miner.btc.mining.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.googlemobileads.GoogleMobileAdsPlugin

class MainActivity : FlutterActivity() {
    companion object {
        private const val NOTIF_CHANNEL_ID = "mining_channel"
        private const val LOCAL_NOTIF_METHOD_CHANNEL = "com.multicoin.notifications/local"
    }

    private var notifMethodChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ensureMiningNotificationChannel()
    }

    private fun ensureMiningNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java) ?: return
            val channel = NotificationChannel(
                NOTIF_CHANNEL_ID,
                "MultiCoin Mining Alerts",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Cycle completion, 2X boost rewards, and announcements."
                enableVibration(true)
                enableLights(true)
                lightColor = Color.parseColor("#6C3BFF")
                setShowBadge(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun showLocalHeadsUpNotification(title: String, body: String): Boolean {
        ensureMiningNotificationChannel()
        val manager = getSystemService(NotificationManager::class.java) ?: return false
        if (!NotificationManagerCompat.from(this).areNotificationsEnabled()) {
            return false
        }
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, pendingFlags)

        val notification = NotificationCompat.Builder(this, NOTIF_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(Color.parseColor("#6C3BFF"))
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setDefaults(Notification.DEFAULT_ALL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()

        val id = (System.currentTimeMillis() and 0x7FFFFFFF).toInt()
        manager.notify(id, notification)
        return true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        notifMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOCAL_NOTIF_METHOD_CHANNEL).also { ch ->
            ch.setMethodCallHandler { call, result ->
                if (call.method == "showForegroundNotification") {
                    val title = call.argument<String>("title") ?: "MultiCoin Alert"
                    val body = call.argument<String>("body") ?: ""
                    val shown = showLocalHeadsUpNotification(title, body)
                    if (shown) {
                        result.success(true)
                    } else {
                        result.error("NOTIF_DISABLED", "System notifications are disabled for MultiCoin.", null)
                    }
                } else {
                    result.notImplemented()
                }
            }
        }

        GoogleMobileAdsPlugin.registerNativeAdFactory(
            flutterEngine, "mcCompactNative",
            CompactNativeAdRenderer(applicationContext)
        )
        GoogleMobileAdsPlugin.registerNativeAdFactory(
            flutterEngine, "mcFeaturedNative",
            FeaturedNativeAdRenderer(applicationContext)
        )
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        super.cleanUpFlutterEngine(flutterEngine)
        notifMethodChannel?.setMethodCallHandler(null)
        notifMethodChannel = null
        GoogleMobileAdsPlugin.unregisterNativeAdFactory(flutterEngine, "mcCompactNative")
        GoogleMobileAdsPlugin.unregisterNativeAdFactory(flutterEngine, "mcFeaturedNative")
    }
}
