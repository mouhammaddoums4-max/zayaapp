package com.zaya.app.zaya

import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity : exigée par le verrouillage par empreinte ou visage (local_auth).
class MainActivity : FlutterFragmentActivity() {
    private var pendingMatchId: String? = null
    private var pendingNotification: Map<String, String>? = null
    private var pendingCall: Map<String, String>? = null
    private var bubbleChannel: MethodChannel? = null
    private var callsChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        if (intent?.getBooleanExtra(EXTRA_FROM_BUBBLE, false) == true) {
            pendingMatchId = intent?.getStringExtra(EXTRA_MATCH_ID)
        }
        pendingCall = callPayload(intent)
        if (pendingCall == null) pendingNotification = notificationPayload(intent)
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
        callsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CALLS_CHANNEL).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPendingCall" -> {
                        val payload = pendingCall
                        pendingCall = null
                        result.success(payload)
                    }
                    "takePendingDeclines" -> result.success(takePendingDeclines(this))
                    "cancelCallNotification" -> {
                        (call.argument<String>("call_id"))?.let { ZayaCallNotifications.cancel(this, it) }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
            liveCallsChannel = channel
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val call = callPayload(intent)
        if (call != null) {
            pendingCall = call
            callsChannel?.invokeMethod("openCall", call)
            return
        }
        val payload = notificationPayload(intent) ?: return
        if (intent.getBooleanExtra(EXTRA_FROM_BUBBLE, false)) {
            val id = payload["match_id"] ?: return
            pendingMatchId = id
        }
        pendingNotification = payload
        bubbleChannel?.invokeMethod("openNotification", payload)
    }

    override fun onDestroy() {
        if (liveCallsChannel === callsChannel) liveCallsChannel = null
        super.onDestroy()
    }

    private fun notificationPayload(intent: Intent?): Map<String, String>? {
        val kind = intent?.getStringExtra(EXTRA_NOTIFICATION_KIND) ?: return null
        return buildMap {
            put("kind", kind)
            intent.getStringExtra(EXTRA_MATCH_ID)?.let { put("match_id", it) }
            intent.getStringExtra(EXTRA_NOTIFICATION_ID)?.let { put("notification_id", it) }
        }
    }

    /** Appel entrant ouvert depuis l'alerte : « Répondre » arrête aussitôt la sonnerie. */
    private fun callPayload(intent: Intent?): Map<String, String>? {
        if (intent?.getStringExtra(EXTRA_NOTIFICATION_KIND) != "call") return null
        val callId = intent.getStringExtra(EXTRA_CALL_ID) ?: return null
        val action = intent.getStringExtra(EXTRA_CALL_ACTION)
        if (action == CALL_ACTION_ACCEPT) ZayaCallNotifications.cancel(this, callId)
        return buildMap {
            put("call_id", callId)
            intent.getStringExtra(EXTRA_MATCH_ID)?.let { put("match_id", it) }
            intent.getStringExtra(EXTRA_CALL_TYPE)?.let { put("call_type", it) }
            intent.getStringExtra(EXTRA_SOURCE_NAME)?.let { put("source_name", it) }
            action?.let { put("action", it) }
        }
    }

    private fun createMessageChannel() {
        ZayaNotificationChannels.createAll(this)
    }

    companion object {
        const val CHANNEL = "com.zaya.app.zaya/chat_bubbles"
        const val CALLS_CHANNEL = "com.zaya.app.zaya/calls"
        const val CHANNEL_ID = ZayaNotificationChannels.DEFAULT_ID
        const val EXTRA_MATCH_ID = "zaya_match_id"
        const val EXTRA_NOTIFICATION_ID = "zaya_notification_id"
        const val EXTRA_NOTIFICATION_KIND = "zaya_notification_kind"
        const val EXTRA_FROM_BUBBLE = "zaya_from_bubble"
        const val EXTRA_CALL_ID = "zaya_call_id"
        const val EXTRA_CALL_TYPE = "zaya_call_type"
        const val EXTRA_CALL_ACTION = "zaya_call_action"
        const val EXTRA_SOURCE_NAME = "zaya_source_name"
        const val CALL_ACTION_ACCEPT = "accept"
        private const val CALL_PREFS = "zaya_calls"
        private const val PENDING_DECLINES = "pending_declines"

        /** Canal de l'application ouverte, pour lui transmettre un refus fait depuis l'alerte. */
        @Volatile
        private var liveCallsChannel: MethodChannel? = null

        fun callIntent(context: Context, data: Map<String, String>, action: String?): Intent =
            Intent(context, MainActivity::class.java).apply {
                this.action = "com.zaya.app.zaya.OPEN_CALL_${data["call_id"]}_${action ?: "screen"}"
                putExtra(EXTRA_NOTIFICATION_KIND, "call")
                putExtra(EXTRA_CALL_ID, data["call_id"])
                putExtra(EXTRA_MATCH_ID, data["match_id"])
                putExtra(EXTRA_CALL_TYPE, data["call_type"])
                data["source_name"]?.let { putExtra(EXTRA_SOURCE_NAME, it) }
                action?.let { putExtra(EXTRA_CALL_ACTION, it) }
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }

        /**
         * Transmet un refus : directement à l'application si elle tourne, sinon il est gardé et envoyé au serveur
         * à sa prochaine ouverture (l'appelant voit alors l'appel comme manqué à la fin de la sonnerie).
         */
        fun deliverCallDecline(context: Context, callId: String) {
            val channel = liveCallsChannel
            if (channel != null) {
                Handler(Looper.getMainLooper()).post { channel.invokeMethod("declineCall", mapOf("call_id" to callId)) }
                return
            }
            val prefs = context.getSharedPreferences(CALL_PREFS, Context.MODE_PRIVATE)
            val pending = prefs.getStringSet(PENDING_DECLINES, emptySet()).orEmpty().toMutableSet()
            pending.add(callId)
            prefs.edit().putStringSet(PENDING_DECLINES, pending.toList().takeLast(20).toSet()).apply()
        }

        private fun takePendingDeclines(context: Context): List<String> {
            val prefs = context.getSharedPreferences(CALL_PREFS, Context.MODE_PRIVATE)
            val pending = prefs.getStringSet(PENDING_DECLINES, emptySet()).orEmpty().toList()
            prefs.edit().remove(PENDING_DECLINES).apply()
            return pending
        }
    }
}
