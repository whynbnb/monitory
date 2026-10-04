package me.whynbnb.monitory.priv

import android.content.Context

/** Root（su）通道。无 root 设备上不可用，作为最高能力兜底。 */
class RootProvider : ShellProvider {
    override val method = "root"
    override val level = 4

    override fun probe(ctx: Context): ProviderProbe {
        val su = findSu()
        val granted = su != null && testSu(su)
        return ProviderProbe(
            method = method,
            level = level,
            installed = su != null,
            running = granted,
            granted = granted,
            detail = when {
                su == null -> "未检测到 su 可执行文件"
                granted -> "Root 可用：$su"
                else -> "检测到 su（$su），但未授权"
            },
        )
    }

    override fun isReady(ctx: Context): Boolean {
        val su = findSu() ?: return false
        return testSu(su)
    }

    override fun exec(ctx: Context, command: String, timeoutMs: Long): ShellResult {
        val su = findSu() ?: return ShellResult.fail("未找到 su")
        return try {
            val p = ProcessBuilder(su, "-c", command).redirectErrorStream(false).start()
            ShellResult.from(p, timeoutMs)
        } catch (e: Exception) {
            ShellResult.fail(e.message ?: "su 执行失败")
        }
    }

    private fun findSu(): String? {
        val candidates = listOf(
            "/system/bin/su", "/system/xbin/su", "/sbin/su",
            "/su/bin/su", "/magisk/.core/bin/su", "/debug_ramdisk/su",
        )
        return candidates.firstOrNull { java.io.File(it).exists() }
    }

    private fun testSu(su: String): Boolean {
        return try {
            val p = ProcessBuilder(su, "-c", "id").start()
            val done = p.waitFor(2500, java.util.concurrent.TimeUnit.MILLISECONDS)
            done && p.exitValue() == 0 && p.inputStream.bufferedReader().readText().contains("uid=0")
        } catch (_: Exception) {
            false
        }
    }
}
