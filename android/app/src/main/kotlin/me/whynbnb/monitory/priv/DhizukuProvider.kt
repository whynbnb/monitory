package me.whynbnb.monitory.priv

import android.content.Context
import android.content.pm.PackageManager
import com.rosan.dhizuku.api.Dhizuku
import com.rosan.dhizuku.api.DhizukuRequestPermissionListener

/**
 * Dhizuku 通道（Device Owner）。
 *
 * 与 Shizuku 类似地以更高权限执行命令；不同点在于其授予的是 Device Owner
 * 级能力（设备策略管理），可在 Shizuku 不可用时作为替代。
 */
class DhizukuProvider : ShellProvider {
    override val method = "dhizuku"
    override val level = 5

    override fun probe(ctx: Context): ProviderProbe {
        val installed = isInstalled(ctx, "com.rosan.dhizuku")
        var inited = false
        var granted = false
        if (installed) {
            try {
                inited = Dhizuku.init(ctx)
                granted = inited && Dhizuku.isPermissionGranted()
            } catch (_: Throwable) {
            }
        }
        val detail = when {
            !installed -> "未安装 Dhizuku"
            !inited -> "Dhizuku 已安装但未激活（需设为 Device Owner）"
            !granted -> "Dhizuku 已就绪，等待在本应用内授权"
            else -> "Dhizuku 已授权（Device Owner）"
        }
        return ProviderProbe(method, level, installed, inited, granted, detail)
    }

    override fun isReady(ctx: Context): Boolean {
        return try {
            Dhizuku.init(ctx) && Dhizuku.isPermissionGranted()
        } catch (_: Throwable) {
            false
        }
    }

    /** 触发 Dhizuku 授权请求。 */
    fun requestPermission(ctx: Context, onResult: (Boolean) -> Unit) {
        try {
            if (Dhizuku.isPermissionGranted()) {
                onResult(true)
                return
            }
            Dhizuku.requestPermission(object : DhizukuRequestPermissionListener() {
                override fun onRequestPermission(grantResult: Int) {
                    onResult(grantResult == PackageManager.PERMISSION_GRANTED)
                }
            })
        } catch (e: Throwable) {
            onResult(false)
        }
    }

    /** 用 Dhizuku 的远程进程执行命令。 */
    override fun exec(ctx: Context, command: String, timeoutMs: Long): ShellResult {
        if (!isReady(ctx)) return ShellResult.fail("Dhizuku 未授权")
        return try {
            val proc = Dhizuku.newProcess(arrayOf("sh", "-c", command), null, null)
            ShellResult.from(proc, timeoutMs)
        } catch (e: Throwable) {
            ShellResult.fail("Dhizuku 执行失败：${e.message}")
        }
    }

    private fun isInstalled(ctx: Context, pkg: String): Boolean = try {
        ctx.packageManager.getPackageInfo(pkg, 0)
        true
    } catch (_: Throwable) {
        false
    }
}
