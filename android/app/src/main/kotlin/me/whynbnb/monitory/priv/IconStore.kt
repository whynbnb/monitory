package me.whynbnb.monitory.priv

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.util.Base64
import android.util.LruCache
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * 应用图标的提取与缓存。
 *
 * - 内存缓存：LruCache，避免重复解码。
 * - 磁盘缓存：`<cacheDir>/icons/<uid>.png`，跨启动复用。
 * - 输出 `data:image/png;base64,...`，便于通过 MethodChannel 传给 Flutter。
 */
object IconStore {
    private const val DIR = "icons"
    private const val SIZE_PX = 96
    private const val MAX_CACHE_BYTES = 8L * 1024 * 1024 // 磁盘缓存上限 8MB

    private val memory = object : LruCache<String, String>(256) {}

    fun get(context: Context, packageName: String): String? {
        memory.get(packageName)?.let { return it }

        val uid = runCatching {
            context.packageManager.getApplicationInfo(packageName, 0).uid
        }.getOrDefault(packageName.hashCode())

        val file = File(cacheDir(context), "$uid.png")
        if (file.exists()) {
            val bytes = runCatching { file.readBytes() }.getOrNull()
            if (bytes != null && bytes.isNotEmpty()) {
                val data = "data:image/png;base64," +
                    Base64.encodeToString(bytes, Base64.NO_WRAP)
                memory.put(packageName, data)
                return data
            }
        }

        val bytes = loadIconPng(context, packageName) ?: return null
        runCatching { file.writeBytes(bytes) }
        prune(context)
        val data = "data:image/png;base64," + Base64.encodeToString(bytes, Base64.NO_WRAP)
        memory.put(packageName, data)
        return data
    }

    private fun cacheDir(context: Context): File {
        val dir = File(context.cacheDir, DIR)
        if (!dir.exists()) dir.mkdirs()
        return dir
    }

    private fun loadIconPng(context: Context, packageName: String): ByteArray? {
        return try {
            val pm = context.packageManager
            val drawable: Drawable = pm.getApplicationIcon(packageName)
            val w = drawable.intrinsicWidth.takeIf { it > 0 } ?: SIZE_PX
            val h = drawable.intrinsicHeight.takeIf { it > 0 } ?: SIZE_PX
            val bitmap = if (drawable is BitmapDrawable && drawable.bitmap != null) {
                drawable.bitmap
            } else {
                Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also {
                    val canvas = Canvas(it)
                    drawable.setBounds(0, 0, canvas.width, canvas.height)
                    drawable.draw(canvas)
                }
            }
            val scaled = Bitmap.createScaledBitmap(bitmap, SIZE_PX, SIZE_PX, true)
            ByteArrayOutputStream().use { out ->
                scaled.compress(Bitmap.CompressFormat.PNG, 100, out)
                out.toByteArray()
            }
        } catch (_: Throwable) {
            null
        }
    }

    /** 磁盘缓存超限时按修改时间删除最旧文件。 */
    private fun prune(context: Context) {
        try {
            val dir = cacheDir(context)
            val files = dir.listFiles() ?: return
            var total = files.sumOf { it.length() }
            if (total <= MAX_CACHE_BYTES) return
            for (f in files.sortedBy { it.lastModified() }) {
                if (total <= MAX_CACHE_BYTES) break
                total -= f.length()
                f.delete()
            }
        } catch (_: Throwable) {
        }
    }
}
