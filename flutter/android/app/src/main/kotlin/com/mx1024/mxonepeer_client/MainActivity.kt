package com.mx1024.mxonepeer_client

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "com.mx1024.mxonepeer/host").setMethodCallHandler { call, result ->
            when (call.method) {
                "paths" -> {
                    val engine = File(applicationInfo.nativeLibraryDir, "libmxonepeer.so")
                    engine.setExecutable(true)
                    result.success(
                        mapOf(
                            "stateDir" to filesDir.absolutePath,
                            "nativeLibraryDir" to applicationInfo.nativeLibraryDir,
                            "hostname" to deviceHostname(),
                        ),
                    )
                }
                "keepAlive" -> {
                    ContextCompat.startForegroundService(this, Intent(this, EngineService::class.java))
                    result.success(null)
                }
                "stop" -> {
                    stopService(Intent(this, EngineService::class.java))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "com.mx1024.mxonepeer/browser").setMethodCallHandler { call, result ->
            val url = call.argument<String>("url").orEmpty()
            if (!BrowserActivity.canOpen(url)) {
                result.error("open", "打不开窗口", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "open" -> {
                    val intent = Intent(this, BrowserActivity::class.java)
                    intent.putExtra(BrowserActivity.extraUrl, url)
                    startActivity(intent)
                    result.success(null)
                }
                "openSystem" -> {
                    val view = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                    if (view.resolveActivity(packageManager) == null) {
                        result.error("open", "打不开窗口", null)
                    } else {
                        startActivity(view)
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun deviceHostname(): String {
        val raw = Settings.Global.getString(contentResolver, "device_name")
            ?: Settings.Secure.getString(contentResolver, "bluetooth_name")
            ?: Build.MODEL
        val cleaned = raw.lowercase()
            .replace(Regex("[^a-z0-9]+"), "-")
            .trim('-')
            .take(63)
            .trim('-')
        return if (cleaned.isEmpty()) "mxonepeer-android" else cleaned
    }
}
