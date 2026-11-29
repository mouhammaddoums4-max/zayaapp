package com.zaya.app.zaya

import android.content.pm.ApplicationInfo
import android.content.Intent
import android.os.Bundle
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity : exigée par le verrouillage par empreinte ou visage (local_auth).
class MainActivity : FlutterFragmentActivity() {
    private var pendingMatchId: String? = null
    private var pendingNotification: Map<String, String>? = null
    private var bubbleChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        if (intent?.getBooleanExtra(EXTRA_FROM_BUBBLE, false) == true) {
            pendingMatchId = intent?.getStringExtra(EXTRA_MATCH_ID)
        }
        pendingNotification = notificationPayload(intent)
        super.onCreate(savedInstanceState)
        createMessageChannel()
        // Protection anti-capture (CDC V6.4 §7 et V2.3 §1.2) : profils, photos et conversations sont présents sur
        // presque tous les écrans, elle couvre donc toute l'application. Captures et enregistrements d'écran donnent
        // une image noire, et l'aperçu des applications récentes est masqué. Elle ne peut pas empêcher un autre
        // téléphone de photographier l'écran. Les versions de développement restent capturables pour les tests.
        val debuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (!debuggable) {
            window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bubbleChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "getPendingChat") {
                    val id = pendingMatchId
                    pendingMatchId = null
                    result.success(id?.let { mapOf("match_id" to it) })
                } else if (call.method == "getPendingNotification") {
                    val notification = pendingNotification
                    pendingNotification = null
                    result.success(notification)
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val payload = notificationPayload(intent) ?: return
        if (intent.getBooleanExtra(EXTRA_FROM_BUBBLE, false)) {
            val id = payload["match_id"] ?: return
            pendingMatchId = id
        }
        pendingNotification = payload
        bubbleChannel?.invokeMethod("openNotification", payload)
    }

    private fun notificationPayload(intent: Intent?): Map<String, String>? {
        val kind = intent?.getStringExtra(EXTRA_NOTIFICATION_KIND) ?: return null
        return buildMap {
            put("kind", kind)
            intent.getStringExtra(EXTRA_MATCH_ID)?.let { put("match_id", it) }
            intent.getStringExtra(EXTRA_NOTIFICATION_ID)?.let { put("notification_id", it) }
        }
    }

    private fun createMessageChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(CHANNEL_ID, "Messages ZAYA", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Messages et conversations ZAYA"
            setShowBadge(true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) setAllowBubbles(true)
        }
        manager.createNotificationChannel(channel)
    }

    companion object {
        const val CHANNEL = "com.zaya.app.zaya/chat_bubbles"
        const val CHANNEL_ID = "zaya_chat_bubbles_v1"
        const val EXTRA_MATCH_ID = "zaya_match_id"
        const val EXTRA_NOTIFICATION_ID = "zaya_notification_id"
        const val EXTRA_NOTIFICATION_KIND = "zaya_notification_kind"
        const val EXTRA_FROM_BUBBLE = "zaya_from_bubble"
    }
}
