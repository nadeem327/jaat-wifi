package com.jaatwifi.exp

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

// Quick-reply native path — Element (im.vector.app) ka exact model.
//
// ⭐ KEY: Yeh FLUTTER PLUGIN hai, MainActivity override NAHI. Isliye yeh
// GeneratedPluginRegistrant ke through HAR FlutterEngine par attach hota hai —
// main engine AUR flutter_foreground_task ka background engine. Bg isolate
// (task handler) usi channel se native notification dikhata hai; MainActivity
// ka configureFlutterEngine sirf main engine tak jata hai, isliye MissingPluginException
// hota tha. Plugin se dono engines par handler milta hai.
//
// Notification ka Reply action -> QuickReplyReceiver (native BroadcastReceiver)
// -> direct Matrix PUT (koi Flutter isolate nahi).
class JaatChatPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var context: Context
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "jaat_chat")
        channel?.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "showReplyNotif" -> {
                val body = call.argument<String>("body") ?: "Naya message"
                val session = call.argument<String>("session") ?: ""
                val requestCode = call.argument<Int>("requestCode") ?: 1001
                val title = call.argument<String>("title") ?: "JAAT WiFi - Admin reply"
                val roomId = call.argument<String>("roomId") ?: ""
                showReplyNotification(body, session, requestCode, title, roomId)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun showReplyNotification(body: String, session: String, requestCode: Int,
                                      title: String, roomId: String) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "jaat_chat"
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel(channelId, "JAAT Chat",
                NotificationManager.IMPORTANCE_HIGH)
            ch.description = "JAAT WiFi - admin reply notifications"
            nm.createNotificationChannel(ch)
        }
        val ri = RemoteInput.Builder("qr_text").setLabel("Reply").build()
        val replyIntent = Intent(context, QuickReplyReceiver::class.java).apply {
            action = "com.jaatwifi.exp.QUICK_REPLY"
            putExtra("session", session)
            putExtra("requestCode", requestCode)
            putExtra("roomId", roomId)
        }
        val replyPi = PendingIntent.getBroadcast(context, requestCode, replyIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE)
        val action = Notification.Action.Builder(
            android.R.drawable.ic_menu_send, "Reply", replyPi)
            .addRemoteInput(ri).build()
        val openIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val openPi = PendingIntent.getActivity(context, requestCode + 100, openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b = if (Build.VERSION.SDK_INT >= 26)
            Notification.Builder(context, channelId) else Notification.Builder(context)
        b.setSmallIcon(R.drawable.ic_stat_admin)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setContentIntent(openPi)
            .addAction(action)
            .setPriority(Notification.PRIORITY_HIGH)
        nm.notify(requestCode, b.build())
    }
}
