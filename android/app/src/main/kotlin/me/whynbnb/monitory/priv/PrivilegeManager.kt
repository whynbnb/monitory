package me.whynbnb.monitory.priv

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * 统一提权入口：自动探测可用通道，按能力从高到低选择，并对外暴露
 * 一个稳定的 MethodChannel，供 Dart 侧调用。
 */
class PrivilegeManager(private val context: Context) {

    companion object {
        const val CHANNEL = "me.whynbnb.monitory/priv"
    }

    private val root = RootProvider()
    private val dhizuku = DhizukuProvider()
    private val shizuku = ShizukuProvider()
    private val adb = AdbProvider()

    /** 用户偏好的通道优先级（方法名），默认按能力降序。 */
    private val providers: List<ShellProvider> = listOf(root, dhizuku, shizuku, adb)

    private val main = Handler(Looper.getMainLooper())

    /** 按优先级返回首个 ready 的通道。 */
    private fun activeProvider(): ShellProvider? =
        providers.sortedByDescending { it.level }.firstOrNull { it.isReady(context) }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(statusJson())
            "exec" -> exec(call, result)
            "requestPermission" -> requestPermission(call, result)
            "processTable" -> processTable(result)
            "kill" -> kill(call, result)
            "adbPublicKey" -> result.success(adb.authorizedKey())
            "apps" -> appsJson(result)
            "icon" -> icon(call, result)
            "appOps" -> appOps(result)
            else -> result.notImplemented()
        }
    }

    /**
     * 已安装应用列表（包名 + uid + 标签 + 是否系统应用），用于进程归属展示。
     * PackageManager 查询可能较慢，放到后台线程执行。
     */
    private fun appsJson(result: MethodChannel.Result) {
        Thread {
            val arr = JSONArray()
            try {
                val pm = context.packageManager
                @Suppress("DEPRECATION")
                val packages = pm.getInstalledPackages(0)
                for (pi in packages) {
                    val app = pi.applicationInfo ?: continue
                    arr.put(JSONObject().apply {
                        put("packageName", pi.packageName)
                        put("uid", app.uid)
                        put("label", pm.getApplicationLabel(app).toString())
                        put("system", (app.flags and android.content.pm.ApplicationInfo.FLAG_SYSTEM) != 0)
                        put("versionName", pi.versionName ?: "")
                        put("enabled", app.enabled)
                    })
                }
            } catch (_: Throwable) {
            }
            main.post { result.success(arr.toString()) }
        }.start()
    }

    /**
     * 获取应用图标，返回 `data:image/png;base64,...`。
     * 优先读磁盘缓存，未命中则解码并写入缓存。缓存为空时做一次批量清理。
     */
    private fun icon(call: MethodCall, result: MethodChannel.Result) {
        val pkg = call.argument<String>("packageName") ?: run {
            result.success(null); return
        }
        Thread {
            val data = IconStore.get(context, pkg)
            main.post { result.success(data) }
        }.start()
    }

    /** 应用启用状态（uid -> enabled），用于提示被冻结/停用的应用。 */
    private fun appOps(result: MethodChannel.Result) {
        Thread {
            val obj = JSONObject()
            try {
                val pm = context.packageManager
                @Suppress("DEPRECATION")
                for (pi in pm.getInstalledPackages(0)) {
                    val app = pi.applicationInfo ?: continue
                    obj.put(app.uid.toString(), app.enabled)
                }
            } catch (_: Throwable) {
            }
            main.post { result.success(obj.toString()) }
        }.start()
    }

    private fun providerOf(method: String?): ShellProvider? =
        providers.firstOrNull { it.method == method }

    private fun statusJson(): String {
        val arr = JSONArray()
        for (p in providers) {
            val probe = try {
                p.probe(context)
            } catch (e: Throwable) {
                ProviderProbe(p.method, p.level, false, false, false, "探测失败：${e.message}")
            }
            arr.put(JSONObject().apply {
                put("method", probe.method)
                put("level", probe.level)
                put("installed", probe.installed)
                put("running", probe.running)
                put("granted", probe.granted)
                put("available", probe.available)
                put("detail", probe.detail)
            })
        }
        val active = activeProvider()
        return JSONObject().apply {
            put("providers", arr)
            put("activeMethod", active?.method ?: "normal")
            put("activeLevel", active?.level ?: 0)
            put("elevated", active != null)
        }.toString()
    }

    private fun exec(call: MethodCall, result: MethodChannel.Result) {
        val cmd = call.argument<String>("command") ?: ""
        val timeout = (call.argument<Number>("timeoutMs")?.toLong()) ?: 8000L
        val provider = activeProvider()
        if (provider == null) {
            result.success(errJson("当前无提权通道，仅可使用普通权限"))
            return
        }
        Thread {
            val r = provider.exec(context, cmd, timeout)
            main.post { result.success(shellJson(r)) }
        }.start()
    }

    private fun requestPermission(call: MethodCall, result: MethodChannel.Result) {
        val method = call.argument<String>("method")
        when (method) {
            "shizuku" -> {
                val ok = shizuku.requestPermission(1001)
                result.success(ok)
            }
            "dhizuku" -> dhizuku.requestPermission(context) { granted ->
                main.post { result.success(granted) }
            }
            "adb" -> result.success(adb.probe(context).available)
            else -> result.success(false)
        }
    }

    /**
     * 返回提权通道的进程表文本（交给 Rust 解析）；无提权时返回 null，
     * 由 Rust 走本地 /proc。
     */
    private fun processTable(result: MethodChannel.Result) {
        val provider = activeProvider()
        if (provider == null) {
            result.success(null)
            return
        }
        Thread {
            // 注意：不同版本 toybox 支持的列名不同。
            // Android toybox 的线程数列名为 TCNT（不是 THREADS/THR）；
            // 列名不被识别时 toybox 会打印帮助文本，因此下面还会校验输出确实是进程表。
            // 请求 TCNT 会让 toybox 为每个线程输出一行，由 Rust 侧按 PID 合并去重。
            val columns = listOf(
                "PID,USER,UID,PPID,STAT,VSZ,RSS,NI,TCNT,%CPU,NAME,ARGS",
                "PID,USER,UID,PPID,STAT,VSZ,RSS,NI,TCNT,%CPU,NAME",
                "PID,USER,UID,PPID,STAT,VSZ,RSS,NI,TCNT,NAME,ARGS",
                "PID,PPID,STAT,VSZ,RSS,NI,TCNT,NAME",
                "PID,USER,STAT,VSZ,RSS,NAME",
                "PID,USER,PPID,VSIZE,RSS,S,NAME",
            )
            val candidates = buildList {
                for (c in columns) add("ps -A -o $c")
                add("ps -A")
            }
            var text: String? = null
            for (cmd in candidates) {
                val r = provider.exec(context, cmd, 8000)
                if (r.ok && looksLikeProcessTable(r.stdout)) {
                    text = r.stdout
                    break
                }
            }
            main.post { result.success(text) }
        }.start()
    }

    private fun kill(call: MethodCall, result: MethodChannel.Result) {
        val pid = call.argument<Number>("pid")?.toInt() ?: -1
        val signal = call.argument<Number>("signal")?.toInt() ?: 9
        val pkg = call.argument<String>("packageName")
        val provider = activeProvider()
        if (provider == null) {
            result.success(errJson("需要提权才能结束其它应用进程"))
            return
        }
        Thread {
            val cmd = when {
                !pkg.isNullOrBlank() -> "am force-stop $pkg"
                pid > 1 -> "kill -$signal $pid"
                else -> ""
            }
            if (cmd.isEmpty()) {
                main.post { result.success(errJson("参数无效")) }
                return@Thread
            }
            val r = provider.exec(context, cmd, 8000)
            main.post {
                result.success(okJson(r.ok && r.code == 0, if (r.ok) "已执行：$cmd" else r.stderr))
            }
        }.start()
    }

    /**
     * 判断输出是否像 `ps` 的进程表，而不是帮助文本。
     * toybox 在列名不被识别时会打印帮助（其中也含 "PID" 字样），需要排除。
     */
    private fun looksLikeProcessTable(text: String): Boolean {
        val lines = text.lineSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .toList()
        if (lines.size < 2) return false
        if (lines.any { it.startsWith("usage:", ignoreCase = true) }) return false
        if (lines.any { it.contains("field types", ignoreCase = true) }) return false
        val headerIdx = lines.indexOfFirst { l ->
            val t = l.split(Regex("\\s+"))
            t.contains("PID") && t.any { it == "NAME" || it == "ARGS" || it == "CMD" }
        }
        if (headerIdx < 0) return false
        val colCount = lines[headerIdx].split(Regex("\\s+")).size
        return lines.drop(headerIdx + 1).any { l ->
            val t = l.split(Regex("\\s+"))
            t.size >= colCount && t.any { it.toIntOrNull() != null }
        }
    }

    private fun shellJson(r: ShellResult): String = JSONObject().apply {
        put("ok", r.ok && r.code == 0)
        put("stdout", r.stdout)
        put("stderr", r.stderr)
        put("code", r.code)
    }.toString()

    private fun okJson(ok: Boolean, msg: String): String = JSONObject().apply {
        put("ok", ok)
        put("stdout", "")
        put("stderr", msg)
        put("code", if (ok) 0 else -1)
    }.toString()

    private fun errJson(msg: String): String = JSONObject().apply {
        put("ok", false)
        put("stdout", "")
        put("stderr", msg)
        put("code", -1)
    }.toString()
}
