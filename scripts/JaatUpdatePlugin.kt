package com.jaatwifi.exp

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class JaatUpdatePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var appContext: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "com.jaat.wifi/update")
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "getAbi") {
            val abis = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                Build.SUPPORTED_ABIS
            } else {
                arrayOf(Build.CPU_ABI)
            }
            result.success(abis.firstOrNull { it == "arm64-v8a" || it == "armeabi-v7a" }
                ?: abis.firstOrNull())
            return
        }
        if (call.method == "getVersionCode") {
            try {
                val pi = appContext.packageManager.getPackageInfo(appContext.packageName, 0)
                result.success(PackageInfoCompat.getLongVersionCode(pi))
            } catch (e: Exception) {
                result.success(0L)
            }
            return
        }
        if (call.method != "openApk") {
            result.notImplemented()
            return
        }
        val path = call.argument<String>("path")
        if (path.isNullOrEmpty()) {
            result.error("NO_PATH", "APK path missing", null)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !appContext.packageManager.canRequestPackageInstalls()) {
            Log.d("JaatUpdate", "unknown-app source not allowed — opening Settings")
            val settingsIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${appContext.packageName}")
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            appContext.startActivity(settingsIntent)
            result.success(false)
            return
        }
        try {
            Log.d("JaatUpdate", "openApk path=$path")
            val file = java.io.File(path)
            val uri = FileProvider.getUriForFile(
                appContext,
                appContext.packageName + ".fileprovider",
                file
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            Log.d("JaatUpdate", "openApk uri=$uri")
            appContext.startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            Log.e("JaatUpdate", "openApk failed: ${e.message}", e)
            result.error("OPEN_FAILED", e.message, null)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }
}
