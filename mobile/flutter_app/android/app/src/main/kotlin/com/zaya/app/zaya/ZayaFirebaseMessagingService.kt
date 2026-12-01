package com.zaya.app.zaya

import android.app.Notification
import android.app.NotificationManager
import android.app.Person
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService

class ZayaFirebaseMessagingService : FlutterFirebaseMessagingService() {
    override fun onNewToken(token: String) {
        super.onNewToken(token)
    }

    override fun onMessageReceived(message: RemoteMessage) {
        val data = message.data
        val kind = data["kind"] ?: return
        val manager = getSystemService(NotificationManager::class.java)
        ZayaNotificationChannels.createAll(this)
        val sourceName = data["source_name"]
        val title = when (kind) {
            "call" -> sourceName?.let { "Appel de $it" } ?: "Appel ZAYA"
            "message" -> sourceName?.let { "Nouveau message de $it" } ?: "Nouveau message"
            "match" -> sourceName?.let { "Nouveau match avec $it" } ?: "Nouveau match"
            "like" -> "Nouvel intérêt"
            "verification" -> "Profil vérifié"
            else -> "Notification ZAYA"
        }
        val body = when (kind) {
            "call" -> "Touchez pour rejoindre l’appel."
            "message" -> "Touchez pour ouvrir la conversation et répondre."
            "match" -> "Une nouvelle rencontre vous attend."
            "like" -> "Quelqu’un s’intéresse à votre profil."
            "verification" -> "Votre profil a été vérifié et validé. Il peut maintenant apparaître aux membres compatibles."
            else -> "Vous avez une nouvelle notification."
        }
        val displayTitle = if (kind == "flower") sourceName?.let { "Compliment reçu de $it" } ?: "Compliment reçu" else title
        val displayBody = if (kind == "flower") "Une personne vous a envoyé un compliment. Touchez pour le découvrir." else body
        val matchId = data["match_id"]
        val notificationItemId = data["notification_id"]
        val notificationId = notificationItemId?.hashCode() ?: matchId?.hashCode() ?: kind.hashCode()
        val contentIntent = openIntent(kind, matchId, notificationItemId, false)
        val builder = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, ZayaNotificationChannels.idForKind(kind))
        } else {
            Notification.Builder(this)
        })
            .setSmallIcon(R.drawable.ic_stat_notification)
            .setContentTitle(displayTitle)
            .setContentText(displayBody)
            .setCategory(when (kind) {
                "call" -> Notification.CATEGORY_CALL
                "message" -> Notification.CATEGORY_MESSAGE
                else -> Notification.CATEGORY_SOCIAL
            })
            .setPriority(Notification.PRIORITY_HIGH)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
            .setNumber(data["unread_notification_count"]?.toIntOrNull() ?: data["unread_count"]?.toIntOrNull() ?: 1)
            .setContentIntent(contentIntent)
            .setDeleteIntent(dismissIntent(notificationId, "zaya-$kind-${matchId ?: ""}"))

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            builder.setDefaults(Notification.DEFAULT_ALL)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && kind == "message") {
            val person = Person.Builder().setName(sourceName ?: "Nouveau message").build()
            builder.setStyle(Notification.MessagingStyle(Person.Builder().setName("Vous").build())
                .addMessage("Nouveau message", System.currentTimeMillis(), person))
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && kind == "message" && !matchId.isNullOrBlank()) {
            val shortcutId = "zaya-chat-$matchId"
            val icon = Icon.createWithResource(this, R.mipmap.ic_launcher)
            val shortcutBuilder = ShortcutInfo.Builder(this, shortcutId)
                .setShortLabel(data["source_name"] ?: "Conversation ZAYA")
                .setLongLabel("Conversation avec ${data["source_name"] ?: "un match"}")
                .setIcon(icon)
                .setIntent(openActivityIntent(kind, matchId, notificationItemId, true))
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) shortcutBuilder.setLongLived(true)
            val shortcut = shortcutBuilder.build()
            try {
                getSystemService(ShortcutManager::class.java)?.addDynamicShortcuts(listOf(shortcut))
            } catch (_: Exception) {
                // Si Android a atteint sa limite de raccourcis, l'alerte classique reste disponible.
            }
            builder.setShortcutId(shortcutId)
            val tag = "zaya-$kind-$matchId"
            builder.setDeleteIntent(dismissIntent(notificationId, tag))
            builder.setBubbleMetadata(
                Notification.BubbleMetadata.Builder(openIntent(kind, matchId, notificationItemId, true), icon)
                    .setDesiredHeight(720)
                    .build(),
            )
            builder.addAction(Notification.Action.Builder(icon, "Fermer la bulle", dismissIntent(notificationId, tag)).build())
        }

        manager.notify("zaya-$kind-${matchId ?: ""}", notificationId, builder.build())
    }

    private fun openActivityIntent(kind: String, matchId: String?, notificationItemId: String?, inBubble: Boolean): Intent =
        Intent(this, MainActivity::class.java).apply {
            action = "com.zaya.app.zaya.OPEN_NOTIFICATION_${kind}_${matchId ?: ""}"
            putExtra(MainActivity.EXTRA_NOTIFICATION_KIND, kind)
            matchId?.let { putExtra(MainActivity.EXTRA_MATCH_ID, it) }
            notificationItemId?.let { putExtra(MainActivity.EXTRA_NOTIFICATION_ID, it) }
            putExtra("zaya_from_bubble", inBubble)
            if (inBubble) {
                addFlags(Intent.FLAG_ACTIVITY_NEW_DOCUMENT or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)
            } else {
                addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
        }

    private fun openIntent(kind: String, matchId: String?, notificationItemId: String?, inBubble: Boolean): PendingIntent =
        PendingIntent.getActivity(
            this,
            (kind.hashCode() * 31 + (matchId?.hashCode() ?: 0) + (notificationItemId?.hashCode() ?: 0)) + if (inBubble) 17 else 3,
            openActivityIntent(kind, matchId, notificationItemId, inBubble),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    private fun dismissIntent(id: Int, tag: String): PendingIntent =
        PendingIntent.getBroadcast(
            this,
            id,
            Intent(this, BubbleDismissReceiver::class.java).putExtra("notification_id", id)
                .putExtra("notification_tag", tag),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
}

class BubbleDismissReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(context: android.content.Context, intent: Intent) {
        val id = intent.getIntExtra("notification_id", 0)
        val tag = intent.getStringExtra("notification_tag")
        context.getSystemService(NotificationManager::class.java).cancel(tag, id)
    }
}
