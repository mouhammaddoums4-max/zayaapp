package com.zaya.app.zaya

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Shader
import java.net.HttpURLConnection
import java.net.URL

/**
 * Images rondes des alertes ZAYA : photo de la personne (message, match, compliment, appel) ou pictogramme du type
 * de notification sur un rond rose. La photo vient d'un lien signé de courte durée fourni par le serveur.
 */
object ZayaNotificationImages {
    private const val SIZE = 192
    private const val BRAND_START = 0xFFF23B78.toInt()
    private const val BRAND_END = 0xFFD72B63.toInt()

    /** Télécharge la photo (4 s au plus) ; `null` si le lien manque, n'est pas sécurisé ou si le réseau échoue. */
    fun downloadPhoto(url: String?): Bitmap? {
        if (url.isNullOrBlank() || !url.startsWith("https://")) return null
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 4000
                readTimeout = 4000
                instanceFollowRedirects = false
            }
            if (connection.responseCode != HttpURLConnection.HTTP_OK) return null
            val bytes = connection.inputStream.use { it.readBytes() }
            if (bytes.size > 8 * 1024 * 1024) return null
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= SIZE * 2 && bounds.outHeight / (sample * 2) >= SIZE * 2) sample *= 2
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
        } catch (_: Exception) {
            null
        } finally {
            connection?.disconnect()
        }
    }

    /** Recadre la photo au centre dans un disque. */
    fun circle(source: Bitmap): Bitmap {
        val output = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        val scale = maxOf(SIZE.toFloat() / source.width, SIZE.toFloat() / source.height)
        val matrix = Matrix().apply {
            setScale(scale, scale)
            postTranslate((SIZE - source.width * scale) / 2f, (SIZE - source.height * scale) / 2f)
        }
        val shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply { setLocalMatrix(matrix) }
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply { this.shader = shader }
        Canvas(output).drawCircle(SIZE / 2f, SIZE / 2f, SIZE / 2f, paint)
        return output
    }

    /** Carré plein (raccourcis de conversation : Android y applique lui-même son masque rond). */
    fun square(source: Bitmap): Bitmap {
        val side = minOf(source.width, source.height)
        val cropped = Bitmap.createBitmap(source, (source.width - side) / 2, (source.height - side) / 2, side, side)
        return Bitmap.createScaledBitmap(cropped, 216, 216, true)
    }

    /** Pictogramme blanc du type de notification sur un rond au dégradé rose ZAYA. */
    fun typeBadge(context: Context, kind: String): Bitmap? {
        val drawable = context.getDrawable(iconForKind(kind))?.mutate() ?: return null
        val output = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(0f, 0f, SIZE.toFloat(), SIZE.toFloat(), BRAND_START, BRAND_END, Shader.TileMode.CLAMP)
        }
        canvas.drawCircle(SIZE / 2f, SIZE / 2f, SIZE / 2f, paint)
        val inset = (SIZE * 0.27f).toInt()
        drawable.setTint(0xFFFFFFFF.toInt())
        drawable.setBounds(inset, inset, SIZE - inset, SIZE - inset)
        drawable.draw(canvas)
        return output
    }

    fun iconForKind(kind: String): Int = when (kind) {
        "like", "flower", "match" -> R.drawable.ic_notif_heart
        "visit" -> R.drawable.ic_notif_eye
        "verification" -> R.drawable.ic_notif_verified
        "premium" -> R.drawable.ic_notif_star
        "message" -> R.drawable.ic_notif_chat
        "call" -> R.drawable.ic_notif_call
        else -> R.drawable.ic_stat_notification
    }
}
