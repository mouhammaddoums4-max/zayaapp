package com.zaya.app.zaya

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.os.Build

/**
 * Appel entrant : alerte plein écran qui sonne avec la sonnerie du téléphone jusqu'à la réponse, au refus,
 * à l'annonce de fin envoyée par le serveur ou à la fin du délai de sonnerie.
 */
object ZayaCallNotifications {
    private const val TAG_PREFIX = "zaya-call-"
    private const val BRAND = 0xFFF23B78.toInt()

    fun notificationId(callId: String): Int = callId.hashCode()

    fun cancel(context: Context, callId: String) {
        context.getSystemService(NotificationManager::class.java)?.cancel(TAG_PREFIX + callId, notificationId(callId))
    }

    fun showIncoming(context: Context, data: Map<String, String>, photo: Bitmap?) {
        val callId = data["call_id"] ?: return
        if (data["match_id"].isNullOrBlank()) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val video = data["call_type"] == "video"
        val name = data["source_name"]
        val ringSeconds = data["ring_seconds"]?.toLongOrNull()?.coerceIn(5L, 120L) ?: 45L
        val title = when {
            video && name != null -> "Appel vidéo de $name"
            video -> "Appel vidéo ZAYA"
            name != null -> "Appel audio de $name"
            else -> "Appel audio ZAYA"
        }
        val openScreen = PendingIntent.getActivity(
            context,
            requestCode(callId, 1),
            MainActivity.callIntent(context, data, null),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val answer = PendingIntent.getActivity(
            context,
            requestCode(callId, 2),
            MainActivity.callIntent(context, data, MainActivity.CALL_ACTION_ACCEPT),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val decline = PendingIntent.getBroadcast(
            context,
            requestCode(callId, 3),
            Intent(context, CallActionReceiver::class.java).putExtra(MainActivity.EXTRA_CALL_ID, callId),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val avatar = photo ?: ZayaNotificationImages.typeBadge(context, "call")

        fun build(withCallStyle: Boolean): Notification {
            val builder = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, ZayaNotificationChannels.CALL_ID).setTimeoutAfter(ringSeconds * 1000)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context).setDefaults(Notification.DEFAULT_ALL)
            })
                .setSmallIcon(R.drawable.ic_stat_notification)
                .setColor(BRAND)
                .setContentTitle(title)
                .setContentText("Appel entrant sur ZAYA")
                .setCategory(Notification.CATEGORY_CALL)
                .setPriority(Notification.PRIORITY_MAX)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setOngoing(true)
                .setAutoCancel(false)
                .setContentIntent(openScreen)
                .setFullScreenIntent(openScreen, true)
                .setDeleteIntent(decline)
            avatar?.let { builder.setLargeIcon(Icon.createWithBitmap(it)) }
            if (withCallStyle && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val caller = Person.Builder().setName(name ?: "ZAYA").setImportant(true)
                avatar?.let { caller.setIcon(Icon.createWithBitmap(it)) }
                builder.setStyle(Notification.CallStyle.forIncomingCall(caller.build(), decline, answer).setIsVideo(video))
            } else {
                builder.addAction(
                    Notification.Action.Builder(Icon.createWithResource(context, R.drawable.ic_notif_call_end), "Refuser", decline)
                        .build(),
                )
                builder.addAction(
                    Notification.Action.Builder(
                        Icon.createWithResource(context, if (video) R.drawable.ic_notif_videocam else R.drawable.ic_notif_call),
                        "Répondre",
                        answer,
                    ).build(),
                )
            }
            return builder.build().apply {
                // Sonne en boucle comme un vrai appel ; s'arrête avec la fin du délai (Android 8 et plus).
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) flags = flags or Notification.FLAG_INSISTENT
            }
        }

        try {
            manager.notify(TAG_PREFIX + callId, notificationId(callId), build(withCallStyle = true))
        } catch (_: Exception) {
            // Certains fabricants refusent le style d'appel système : l'alerte classique avec deux boutons reste.
            manager.notify(TAG_PREFIX + callId, notificationId(callId), build(withCallStyle = false))
        }
    }

    private fun requestCode(callId: String, action: Int): Int = callId.hashCode() * 31 + action
}

/** Bouton « Refuser » : arrête la sonnerie tout de suite et transmet le refus à l'application. */
class CallActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val callId = intent.getStringExtra(MainActivity.EXTRA_CALL_ID) ?: return
        ZayaCallNotifications.cancel(context, callId)
        MainActivity.deliverCallDecline(context, callId)
    }
}
