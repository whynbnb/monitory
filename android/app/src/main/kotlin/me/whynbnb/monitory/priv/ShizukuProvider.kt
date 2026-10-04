package me.whynbnb.monitory.priv

import android.content.Context
import android.content.pm.PackageManager
import android.os.ParcelFileDescriptor
import java.io.ByteArrayOutputStream
import java.util.concurrent.TimeUnit
import moe.shizuku.server.IRemoteProcess
import moe.shizuku.server.IShizukuService
import rikka.shizuku.Shizuku

/** Shizuku 通道：以 shell(2000) 身份执行命令，可读取/结束其它 uid 进程。 */
class ShizukuProvider : ShellProvider {
    override val method = "shizuku"
    override val level = 2

    override fun probe(ctx: Context): ProviderProbe {
        val installed = isInstalled(ctx, "moe.shizuku.privileged.api")
        val running = try {
            Shizuku.pingBinder()
        } catch (_: Throwable) {
            false
        }
        val granted = try {
            running && (Shizuku.isPreV11() || Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED)
        } catch (_: Throwable) {
            false
        }
        val detail = when {
            !installed -> "未安装 Shizuku"
            !running -> "Shizuku 已安装但未运行（请先启动服务）"
            !granted -> "已连接 Shizuku，等待在本应用内授权"
            else -> "Shizuku 已授权，可读取全部进程"
        }
        return ProviderProbe(method, level, installed, running, granted, detail)
    }

    override fun isReady(ctx: Context): Boolean {
        return try {
            Shizuku.pingBinder() &&
                (Shizuku.isPreV11() || Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED)
        } catch (_: Throwable) {
            false
        }
    }

    /** 触发 Shizuku 授权弹窗，由 Activity 调用并回传 requestCode。 */
    fun requestPermission(requestCode: Int): Boolean {
        return try {
            if (Shizuku.isPreV11()) return false
            if (Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED) return true
            if (Shizuku.shouldShowRequestPermissionRationale()) {
                // 用户曾拒绝，需引导到 Shizuku 应用内重新授权
                return false
            }
            Shizuku.requestPermission(requestCode)
            true
        } catch (_: Throwable) {
            false
        }
    }

    override fun exec(ctx: Context, command: String, timeoutMs: Long): ShellResult {
        return try {
            val binder = Shizuku.getBinder()
                ?: return ShellResult.fail("Shizuku 服务未连接")
            val service = IShizukuService.Stub.asInterface(binder)
            val rp: IRemoteProcess = service.newProcess(
                arrayOf("sh", "-c", command), null, null
            )
            runRemote(rp, timeoutMs)
        } catch (e: Throwable) {
            ShellResult.fail("Shizuku 执行失败：${e.message}")
        }
    }

    private fun runRemote(rp: IRemoteProcess, timeoutMs: Long): ShellResult {
        // 关闭子进程 stdin
        try {
            ParcelFileDescriptor.AutoCloseOutputStream(rp.outputStream).close()
        } catch (_: Throwable) {
        }
        val out = ByteArrayOutputStream()
        val err = ByteArrayOutputStream()
        val tOut = drain(ParcelFileDescriptor.AutoCloseInputStream(rp.inputStream), out)
        val tErr = drain(ParcelFileDescriptor.AutoCloseInputStream(rp.errorStream), err)
        val finished = try {
            rp.waitForTimeout(timeoutMs, TimeUnit.MILLISECONDS.toString())
        } catch (_: Throwable) {
            true
        }
        if (!finished) {
            try { rp.destroy() } catch (_: Throwable) {}
            return ShellResult(false, out.toString("UTF-8"), "执行超时", -1)
        }
        tOut.join(500)
        tErr.join(500)
        val code = try { rp.exitValue() } catch (_: Throwable) { 0 }
        return ShellResult(true, out.toString("UTF-8"), err.toString("UTF-8"), code)
    }

    private fun drain(src: java.io.InputStream, sink: ByteArrayOutputStream): Thread {
        val t = Thread {
            try {
                val buf = ByteArray(16 * 1024)
                while (true) {
                    val n = src.read(buf)
                    if (n < 0) break
                    synchronized(sink) { sink.write(buf, 0, n) }
                }
            } catch (_: Throwable) {
            } finally {
                try { src.close() } catch (_: Throwable) {}
            }
        }
        t.isDaemon = true
        t.start()
        return t
    }

    private fun isInstalled(ctx: Context, pkg: String): Boolean = try {
        ctx.packageManager.getPackageInfo(pkg, 0)
        true
    } catch (_: Throwable) {
        false
    }
}
