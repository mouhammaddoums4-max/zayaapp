package com.zaya.app.zaya

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build

/** Canaux d'alertes ZAYA : priorité haute et son de notification choisi dans les réglages du téléphone. */
object ZayaNotificationChannels {
    const val DEFAULT_ID = "zaya_default_v2"
    /** Canal des appels entrants : sonnerie du téléphone (et non le petit son de notification), vibration longue. */
    const val CALL_ID = "zaya_call_v3"

    private data class Channel(
        val id: String,
        val name: String,
        val description: String,
        val bubbles: Boolean = false,
        val ringtone: Boolean = false,
    )

    private fun channels() = listOf(
        Channel(CALL_ID, "Appels entrants", "Sonnerie des appels audio et vidéo ZAYA", ringtone = true),
        Channel("zaya_like_v2", "Likes et compliments", "Nouveaux likes et compliments reçus"),
        Channel("zaya_match_v2", "Nouveaux matchs", "Nouveaux matchs ZAYA"),
        Channel("zaya_message_v2", "Messages", "Nouveaux messages et conversations", bubbles = true),
        Channel("zaya_visit_v2", "Visites de profil", "Nouvelles visites de profil"),
        Channel(DEFAULT_ID, "Autres notifications ZAYA", "Autres informations de ZAYA"),
    )

    fun idForKind(kind: String): String = when (kind) {
        "call" -> CALL_ID
        "like", "flower" -> "zaya_like_v2"
        "match" -> "zaya_match_v2"
        "message" -> "zaya_message_v2"
        "visit" -> "zaya_visit_v2"
        else -> DEFAULT_ID
    }

    fun createAll(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        listOf(
            "zaya_call_v1", "zaya_like_v1", "zaya_match_v1", "zaya_message_v1", "zaya_visit_v1", "zaya_default_v1",
            "zaya_call_v2",
        )
            .forEach(manager::deleteNotificationChannel)
        val audioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val defaultSound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val ringtoneAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val ringtone = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE) ?: defaultSound

        channels().forEach { config ->
            if (manager.getNotificationChannel(config.id) != null) return@forEach
            val channel = NotificationChannel(config.id, config.name, NotificationManager.IMPORTANCE_HIGH).apply {
                description = config.description
                setShowBadge(true)
                enableVibration(true)
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
                if (config.ringtone) {
                    setSound(ringtone, ringtoneAttributes)
                    vibrationPattern = longArrayOf(0, 900, 700, 900, 700, 900)
                } else {
                    setSound(defaultSound, audioAttributes)
                }
                if (config.bubbles && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) setAllowBubbles(true)
            }
            manager.createNotificationChannel(channel)
        }
    }
}
