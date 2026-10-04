package me.whynbnb.monitory.priv

import android.content.Context
import java.io.ByteArrayOutputStream
import java.util.concurrent.TimeUnit

/** shell 执行结果。 */
data class ShellResult(
    val ok: Boolean,
    val stdout: String,
    val stderr: String,
    val code: Int,
) {
    companion object {
        fun fail(msg: String) = ShellResult(false, "", msg, -1)
        fun from(p: Process, timeoutMs: Long): ShellResult {
            return try {
                val out = ByteArrayOutputStream()
                val err = ByteArrayOutputStream()
                val tOut = drain(p.inputStream, out)
                val tErr = drain(p.errorStream, err)
                val finished = p.waitFor(timeoutMs, TimeUnit.MILLISECONDS)
                if (!finished) {
                    p.destroyForcibly()
                    return ShellResult(false, out.toString("UTF-8"), "执行超时", -1)
                }
                tOut.join(500)
                tErr.join(500)
                ShellResult(true, out.toString("UTF-8"), err.toString("UTF-8"), p.exitValue())
            } catch (e: Exception) {
                ShellResult.fail(e.message ?: "未知错误")
            }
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
                } catch (_: Exception) {
                }
            }
            t.isDaemon = true
            t.start()
            return t
        }
    }
}

/**
 * 提权通道抽象。`level` 越大能力越强，用于自动降级选择。
 */
interface ShellProvider {
    val method: String
    val level: Int

    /** 该通道当前是否可用且已被授权。 */
    fun isReady(ctx: Context): Boolean

    /** 执行一条 shell 命令。 */
    fun exec(ctx: Context, command: String, timeoutMs: Long): ShellResult

    /** 仅探测可用性/安装状态，不要求已授权。 */
    fun probe(ctx: Context): ProviderProbe
}

/** 通道探测结果，供 UI 展示与引导。 */
data class ProviderProbe(
    val method: String,
    val level: Int,
    val installed: Boolean,
    val running: Boolean,
    val granted: Boolean,
    val detail: String,
) {
    val available: Boolean get() = running && granted
}
