package com.jaatwifi.exp

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

// Element (im.vector.app) ka exact model: quick-reply NATIVE BroadcastReceiver
// se jata hai (app process, session in-memory). Flutter background isolate
// unreliable hai — isliye session notification extras mein bhejte hain aur
// yeh receiver seedha Matrix PUT karta hai. No isolate, no plugin, no Flutter engine.
class QuickReplyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val text = RemoteInput.getResultsFromIntent(intent)
            ?.getCharSequence("qr_text")?.toString()?.trim() ?: return
        if (text.isEmpty()) return
        val session = intent.getStringExtra("session") ?: ""
        val requestCode = intent.getIntExtra("requestCode", 1001)
        val roomId = intent.getStringExtra("roomId") ?: ""
        // HTTP main thread par nahi — goAsync() + worker thread.
        val pending = goAsync()
        Thread {
            var result: String
            try {
                val code = sendMatrix(session, text, roomId)
                result = if (code in 200..299) "✓ Sent" else "✗ HTTP $code"
            } catch (e: Exception) {
                result = "✗ ${e.message ?: "error"}"
            }
            showResult(context, requestCode, result)
            pending.finish()
        }.start()
    }

    private fun sendMatrix(session: String, text: String, overrideRoomId: String = ""): Int {
        val j = JSONObject(session)
        var hs = j.optString("homeserver", j.optString("hs", ""))
        if (hs.endsWith("/")) hs = hs.dropLast(1)
        val token = j.optString("access_token", j.optString("token", ""))
        var roomId = overrideRoomId.ifEmpty {
            j.optString("room_id", j.optString("roomId", ""))
        }
        if (hs.isEmpty() || token.isEmpty() || roomId.isEmpty())
            throw IllegalStateException("session incomplete")
        val encRoom = roomId.replace("!", "%21").replace(":", "%3A")
        val txn = "qr${System.currentTimeMillis()}"
        val url = URL("$hs/_matrix/client/v3/rooms/$encRoom/send/m.room.message/$txn")
        val conn = url.openConnection() as HttpURLConnection
        conn.requestMethod = "PUT"
        conn.setRequestProperty("Authorization", "Bearer $token")
        conn.setRequestProperty("Content-Type", "application/json")
        conn.doOutput = true
        conn.connectTimeout = 20000
        conn.readTimeout = 20000
        val body = JSONObject().put("msgtype", "m.text").put("body", text).toString()
        conn.outputStream.use { it.write(body.toByteArray()) }
        val code = conn.responseCode
        val stream = if (code in 200..299) conn.inputStream else conn.errorStream
        stream?.bufferedReader()?.use { it.readText() }
        conn.disconnect()
        return code
    }

    private fun showResult(context: Context, requestCode: Int, result: String) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "jaat_chat_result"
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel(channelId, "JAAT Chat",
                NotificationManager.IMPORTANCE_LOW)
            ch.description = "Quick-reply result"
            nm.createNotificationChannel(ch)
        }
        val openIntent = context.packageManager
            .getLaunchIntentForPackage(context.packageName)
        val pi = PendingIntent.getActivity(context, requestCode, openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b = if (Build.VERSION.SDK_INT >= 26)
            Notification.Builder(context, channelId) else Notification.Builder(context)
        b.setSmallIcon(R.drawable.ic_stat_admin)
            .setContentTitle("Quick reply")
            .setContentText(result)
            .setAutoCancel(true)
            .setContentIntent(pi)
        nm.notify(requestCode + 1000, b.build())
    }
}
