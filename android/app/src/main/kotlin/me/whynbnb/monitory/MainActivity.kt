package me.whynbnb.monitory

import android.content.pm.PackageManager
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
