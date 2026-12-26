package me.whynbnb.monitory

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.DisplayMetrics
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import me.whynbnb.monitory.priv.PrivilegeManager
import org.json.JSONObject
import rikka.shizuku.Shizuku

class MainActivity : FlutterActivity() {

    private lateinit var privileges: PrivilegeManager
    private var shizukuPermissionResult: MethodChannel.Result? = null

    private val shizukuPermissionListener =
        Shizuku.OnRequestPermissionResultListener { requestCode, grantResult ->
            if (requestCode == SHIZUKU_REQUEST_CODE) {
                val granted = grantResult == PackageManager.PERMISSION_GRANTED
                shizukuPermissionResult?.success(granted)
                shizukuPermissionResult = null
            }
        }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        privileges = PrivilegeManager(applicationContext)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PrivilegeManager.CHANNEL)
            .setMethodCallHandler { call, result -> privileges.handle(call, result) }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SYS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "display" -> result.success(displayJson())
                    "appInfo" -> result.success(appInfoJson())
                    "openUrl" -> result.success(openUrl(call.argument<String>("url")))
                    else -> result.notImplemented()
                }
            }

        try {
            Shizuku.addRequestPermissionResultListener(shizukuPermissionListener)
        } catch (_: Throwable) {
        }
    }

    override fun onDestroy() {
        try {
            Shizuku.removeRequestPermissionResultListener(shizukuPermissionListener)
        } catch (_: Throwable) {
        }
        super.onDestroy()
    }

    private fun appInfoJson(): String {
        val pm = packageManager
        val pkg = packageName
        val versionName = try {
            pm.getPackageInfo(pkg, 0).versionName ?: ""
        } catch (_: Throwable) {
            ""
        }
        val versionCode = try {
            val pi = pm.getPackageInfo(pkg, 0)
            if (Build.VERSION.SDK_INT >= 28) {
                pi.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pi.versionCode.toLong()
            }
        } catch (_: Throwable) {
            0L
        }
        val label = try {
            pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
        } catch (_: Throwable) {
            ""
        }
        return JSONObject().apply {
            put("packageName", pkg)
            put("versionName", versionName)
            put("versionCode", versionCode)
            put("label", label)
        }.toString()
    }

    private fun openUrl(url: String?): Boolean {
        if (url.isNullOrBlank()) return false
        if (!url.startsWith("https://") && !url.startsWith("http://")) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun displayJson(): String {
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        val metrics = DisplayMetrics()
        @Suppress("DEPRECATION")
        wm.defaultDisplay.getRealMetrics(metrics)
        val refresh = try {
            @Suppress("DEPRECATION")
            wm.defaultDisplay.refreshRate
        } catch (_: Throwable) {
            0f
        }
        return JSONObject().apply {
            put("width", metrics.widthPixels)
            put("height", metrics.heightPixels)
            put("density", metrics.density)
            put("refreshRate", refresh)
            put("name", "${metrics.widthPixels}x${metrics.heightPixels}")
        }.toString()
    }

    companion object {
        private const val SYS_CHANNEL = "me.whynbnb.monitory/sys"
        private const val SHIZUKU_REQUEST_CODE = 1001
    }
}
