package me.whynbnb.monitory.priv

import android.content.Context
import android.util.Base64
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.math.BigInteger
import java.net.InetSocketAddress
import java.net.Socket
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.KeyFactory
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.Signature
import java.security.interfaces.RSAPublicKey
import java.security.spec.PKCS8EncodedKeySpec

/**
 * adb 通道。
 *
 * 连接本机（或通过端口转发暴露的）adbd 的 TCP 端口，实现最小 adb 协议子集：
 * CNXN / AUTH(RSA) / OPEN(shell:) / WRTE / CLSE，从而以 shell(2000) 身份执行命令。
 *
 * 首次使用会生成一枚 RSA 密钥，用户可通过 `adb_key` 获取其公钥并预授权：
 *   adb push adbkey.pub /data/misc/adb/adb_keys   （或写入 ~/.android/adb_keys）
 */
class AdbProvider : ShellProvider {
    override val method = "adb"
    override val level = 2

    companion object {
        const val DEFAULT_HOST = "127.0.0.1"
        const val DEFAULT_PORT = 5555
    }

    private val keyPair: KeyPair by lazy { loadOrCreateKey() }

    override fun probe(ctx: Context): ProviderProbe {
        val installed = true // adb 协议无需安装额外应用
        val reachable = isReachable(DEFAULT_HOST, DEFAULT_PORT)
        val detail = if (reachable) {
            "检测到本机 adb 端口 ${DEFAULT_HOST}:${DEFAULT_PORT}，可直接使用"
        } else {
            "未检测到 adb 端口。可在开发者选项中开启“无线调试”，或由电脑执行 adb tcpip 5555 后连接"
        }
        return ProviderProbe(method, level, installed, reachable, reachable, detail)
    }

    override fun isReady(ctx: Context): Boolean = isReachable(DEFAULT_HOST, DEFAULT_PORT)

    override fun exec(ctx: Context, command: String, timeoutMs: Long): ShellResult {
        return try {
            AdbClient(keyPair).shell(DEFAULT_HOST, DEFAULT_PORT, command, timeoutMs)
        } catch (e: Throwable) {
            ShellResult.fail("adb 执行失败：${e.message}")
        }
    }

    /** 生成用于 adb_keys 授权的公钥字符串。 */
    fun authorizedKey(): String = encodeAdbPublicKey(keyPair)

    private fun isReachable(host: String, port: Int): Boolean = try {
        Socket().use { it.connect(InetSocketAddress(host, port), 1200) }
        true
    } catch (_: Throwable) {
        false
    }

    private fun keyFile(ctx: Context?) = File(System.getProperty("java.io.tmpdir") ?: "/data/local/tmp", "monitory_adbkey.pk8")

    private fun loadOrCreateKey(): KeyPair {
        val f = keyFile(null)
        try {
            if (f.exists()) {
                val bytes = f.readBytes()
                val spec = PKCS8EncodedKeySpec(bytes)
                val kf = KeyFactory.getInstance("RSA")
                val priv = kf.generatePrivate(spec)
                // 重新推导公钥
                val kp = KeyPair(derivePublic(priv as java.security.interfaces.RSAPrivateCrtKey), priv)
                return kp
            }
        } catch (_: Throwable) {
        }
        val gen = KeyPairGenerator.getInstance("RSA")
        gen.initialize(2048)
        val kp = gen.generateKeyPair()
        try {
            f.writeBytes(kp.private.encoded)
        } catch (_: Throwable) {
        }
        return kp
    }

    private fun derivePublic(priv: java.security.interfaces.RSAPrivateCrtKey): RSAPublicKey {
        val spec = java.security.spec.RSAPublicKeySpec(priv.modulus, priv.publicExponent)
        return KeyFactory.getInstance("RSA").generatePublic(spec) as RSAPublicKey
    }

    /** adb_keys 用的公钥格式：base64( [len LE]modulus [len LE]exponent ) " user@host" */
    private fun encodeAdbPublicKey(kp: KeyPair): String {
        val pub = kp.public as RSAPublicKey
        val mod = stripLeadingZeros(pub.modulus.toByteArray())
        val exp = stripLeadingZeros(pub.publicExponent.toByteArray())
        val buf = ByteBuffer.allocate(4 + mod.size + 4 + exp.size).order(ByteOrder.LITTLE_ENDIAN)
        buf.putInt(mod.size); buf.put(mod)
        buf.putInt(exp.size); buf.put(exp)
        val b64 = Base64.encodeToString(buf.array(), Base64.NO_WRAP)
        return "$b64 monitory@android"
    }

    private fun stripLeadingZeros(b: ByteArray): ByteArray =
        if (b.isNotEmpty() && b[0] == 0.toByte()) b.copyOfRange(1, b.size) else b
}

/**
 * 最小 adb 协议客户端。
 */
internal class AdbClient(private val keyPair: KeyPair) {

    companion object {
        const val A_VERSION = 0x01000001
        const val A_MAXDATA = 256 * 1024
        const val CMD_CNXN = 0x4e584e43
        const val CMD_AUTH = 0x48545541
        const val CMD_OPEN = 0x4e45504f
        const val CMD_OKAY = 0x59414b4f
        const val CMD_CLSE = 0x45534c43
        const val CMD_WRTE = 0x45545257
        const val AUTH_TOKEN = 1
        const val AUTH_SIGNATURE = 2
    }

    private var sock: Socket? = null
    private var input: DataInputStream? = null
    private var output: DataOutputStream? = null

    fun shell(host: String, port: Int, command: String, timeoutMs: Long): ShellResult {
        return try {
            connect(host, port)
            val localId = 1
            val remoteId = sendOpen("shell:$command")
            val sb = StringBuilder()
            val deadline = System.currentTimeMillis() + timeoutMs
            readLoop(localId, remoteId, sb, deadline)
            ShellResult(true, sb.toString(), "", 0)
        } catch (e: Exception) {
            ShellResult.fail(e.message ?: "adb 通信失败")
        } finally {
            close()
        }
    }

    private fun connect(host: String, port: Int) {
        val s = Socket()
        s.connect(InetSocketAddress(host, port), 3000)
        s.tcpNoDelay = true
        sock = s
        input = DataInputStream(s.getInputStream())
        output = DataOutputStream(s.getOutputStream())

        send(CMD_CNXN, A_VERSION, A_MAXDATA, "host::feature=shell_v2,cmd\u0000".toByteArray())
        val h = readHeader()
        when (h.cmd) {
            CMD_CNXN -> return
            CMD_AUTH -> authenticate(h)
            else -> throw IllegalStateException("adb 连接被拒绝 (cmd=${h.cmd})")
        }
    }

    private fun authenticate(first: Header) {
        var h = first
        repeat(3) {
            val token = if (h.arg0 == AUTH_TOKEN) readBody(h.len) else ByteArray(0)
            val sig = sign(token)
            send(CMD_AUTH, AUTH_SIGNATURE, 0, sig)
            h = readHeader()
            if (h.cmd == CMD_CNXN) return else if (h.cmd != CMD_AUTH) throw IllegalStateException("adb 鉴权失败")
        }
        throw IllegalStateException("adb 鉴权失败：请先在设备上信任本应用公钥")
    }

    private fun sign(token: ByteArray): ByteArray {
        return try {
            val sig = Signature.getInstance("SHA1withRSA")
            sig.initSign(keyPair.private)
            sig.update(token)
            sig.sign()
        } catch (_: Throwable) {
            ByteArray(0)
        }
    }

    private fun sendOpen(dest: String): Int {
        send(CMD_OPEN, 1, 0, (dest + "\u0000").toByteArray())
        val h = readHeader()
        if (h.cmd != CMD_OKAY) throw IllegalStateException("打开 shell 失败 (cmd=${h.cmd})")
        return h.arg0
    }

    private fun readLoop(localId: Int, remoteId: Int, sb: StringBuilder, deadline: Long) {
        var local = remoteId
        while (System.currentTimeMillis() < deadline) {
            val h = readHeader()
            when (h.cmd) {
                CMD_WRTE -> {
                    val body = readBody(h.len)
                    sb.append(String(body, Charsets.UTF_8))
                    send(CMD_OKAY, local, h.arg0, ByteArray(0))
                    local = h.arg0
                }
                CMD_OKAY -> local = h.arg0
                CMD_CLSE -> return
                else -> return
            }
        }
    }

    private data class Header(val cmd: Int, val arg0: Int, val arg1: Int, val len: Int)

    private fun readHeader(): Header {
        val b = ByteArray(24)
        input!!.readFully(b)
        val bb = ByteBuffer.wrap(b).order(ByteOrder.LITTLE_ENDIAN)
        val cmd = bb.int
        val arg0 = bb.int
        val arg1 = bb.int
        val len = bb.int
        bb.int // checksum
        bb.int // magic
        return Header(cmd, arg0, arg1, len)
    }

    private fun readBody(len: Int): ByteArray {
        val b = ByteArray(len)
        input!!.readFully(b)
        return b
    }

    private fun send(cmd: Int, arg0: Int, arg1: Int, payload: ByteArray) {
        val magic = cmd xor -0x1 // ~cmd
        val bb = ByteBuffer.allocate(24 + payload.size).order(ByteOrder.LITTLE_ENDIAN)
        bb.putInt(cmd)
        bb.putInt(arg0)
        bb.putInt(arg1)
        bb.putInt(payload.size)
        bb.putInt(checksum(payload))
        bb.putInt(magic)
        bb.put(payload)
        output!!.write(bb.array())
        output!!.flush()
    }

    private fun checksum(payload: ByteArray): Int {
        var sum = 0
        for (b in payload) sum += b.toInt() and 0xff
        return sum
    }

    private fun close() {
        try { sock?.close() } catch (_: Throwable) {}
        sock = null
        input = null
        output = null
    }
}
