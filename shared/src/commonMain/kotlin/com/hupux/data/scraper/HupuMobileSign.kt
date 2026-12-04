package com.hupux.data.scraper

import com.hupux.data.nowMillis
import io.ktor.http.encodeURLQueryComponent

/**
 * 虎扑移动端 API（games.mobileapi.hupu.com / bbs.mobileapi.hupu.com）的请求签名工具。
 *
 * 规则：将所有查询参数按 key 字典序升序排列，拼成 `k1=v1&k2=v2...` 后追加盐值做小写 MD5，
 * 结果作为 `sign` 参数附加到 URL。
 */
internal object HupuMobileSign {
    private const val SALT = "HUPU_SALT_AKJfoiwer394Jeiow4u309"

    const val MOBILE_APP_UA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 kanqiu/8.2.10"

    fun buildSignedUrl(
        baseUrl: String,
        clientId: String,
        extraParams: Map<String, String> = emptyMap()
    ): String {
        val params = linkedMapOf(
            "client" to clientId.ifBlank { "865432031234567" },
            "crt" to (nowMillis() / 1000L).toString(),
            "night" to "0",
            "time_zone" to "Asia/Shanghai"
        )
        params.putAll(extraParams)

        val sorted = params.entries.sortedBy { it.key }
        val signSource = sorted.joinToString("&") { "${it.key}=${it.value}" } + SALT
        val sign = md5Hex(signSource.encodeToByteArray())

        val query = buildString {
            sorted.forEach { (k, v) ->
                append(k.encodeURLQueryComponent())
                append('=')
                append(v.encodeURLQueryComponent())
                append('&')
            }
            append("sign=")
            append(sign)
        }
        return "$baseUrl?$query"
    }

    /** 纯 Kotlin 实现的标准 RFC 1321 MD5（全 KMP 平台通用，无额外依赖）。 */
    internal fun md5Hex(input: ByteArray): String {
        val origLen = input.size
        val bitLen = origLen.toLong() * 8L
        val padLen = ((56 - (origLen + 1) % 64) + 64) % 64
        val totalLen = origLen + 1 + padLen + 8
        val msg = ByteArray(totalLen)
        input.copyInto(msg)
        msg[origLen] = 0x80.toByte()
        for (i in 0 until 8) {
            msg[totalLen - 8 + i] = ((bitLen ushr (i * 8)) and 0xFFL).toByte()
        }

        var a0 = 0x67452301
        var b0 = 0xefcdab89.toInt()
        var c0 = 0x98badcfe.toInt()
        var d0 = 0x10325476

        val m = IntArray(16)
        var offset = 0
        while (offset < totalLen) {
            for (i in 0 until 16) {
                val base = offset + i * 4
                m[i] = (msg[base].toInt() and 0xFF) or
                    ((msg[base + 1].toInt() and 0xFF) shl 8) or
                    ((msg[base + 2].toInt() and 0xFF) shl 16) or
                    ((msg[base + 3].toInt() and 0xFF) shl 24)
            }

            var a = a0
            var b = b0
            var c = c0
            var d = d0

            for (i in 0 until 64) {
                val f: Int
                val g: Int
                when {
                    i < 16 -> {
                        f = (b and c) or (b.inv() and d)
                        g = i
                    }
                    i < 32 -> {
                        f = (d and b) or (d.inv() and c)
                        g = (5 * i + 1) and 15
                    }
                    i < 48 -> {
                        f = b xor c xor d
                        g = (3 * i + 5) and 15
                    }
                    else -> {
                        f = c xor (b or d.inv())
                        g = (7 * i) and 15
                    }
                }
                val temp = d
                d = c
                c = b
                val sum = a + f + K[i] + m[g]
                val s = SHIFT[i]
                b += (sum shl s) or (sum ushr (32 - s))
                a = temp
            }

            a0 += a
            b0 += b
            c0 += c
            d0 += d
            offset += 64
        }

        val out = ByteArray(16)
        val state = intArrayOf(a0, b0, c0, d0)
        for (i in 0 until 4) {
            val v = state[i]
            out[i * 4] = (v and 0xFF).toByte()
            out[i * 4 + 1] = ((v ushr 8) and 0xFF).toByte()
            out[i * 4 + 2] = ((v ushr 16) and 0xFF).toByte()
            out[i * 4 + 3] = ((v ushr 24) and 0xFF).toByte()
        }

        val hexChars = "0123456789abcdef"
        val sb = StringBuilder(32)
        for (byte in out) {
            val v = byte.toInt() and 0xFF
            sb.append(hexChars[v ushr 4])
            sb.append(hexChars[v and 0x0F])
        }
        return sb.toString()
    }

    private val SHIFT = intArrayOf(
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
        5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
        4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
        6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21
    )

    private val K = intArrayOf(
        0xd76aa478.toInt(), 0xe8c7b756.toInt(), 0x242070db, 0xc1bdceee.toInt(),
        0xf57c0faf.toInt(), 0x4787c62a, 0xa8304613.toInt(), 0xfd469501.toInt(),
        0x698098d8, 0x8b44f7af.toInt(), 0xffff5bb1.toInt(), 0x895cd7be.toInt(),
        0x6b901122, 0xfd987193.toInt(), 0xa679438e.toInt(), 0x49b40821,
        0xf61e2562.toInt(), 0xc040b340.toInt(), 0x265e5a51, 0xe9b6c7aa.toInt(),
        0xd62f105d.toInt(), 0x02441453, 0xd8a1e681.toInt(), 0xe7d3fbc8.toInt(),
        0x21e1cde6, 0xc33707d6.toInt(), 0xf4d50d87.toInt(), 0x455a14ed,
        0xa9e3e905.toInt(), 0xfcefa3f8.toInt(), 0x676f02d9, 0x8d2a4c8a.toInt(),
        0xfffa3942.toInt(), 0x8771f681.toInt(), 0x6d9d6122, 0xfde5380c.toInt(),
        0xa4beea44.toInt(), 0x4bdecfa9, 0xf6bb4b60.toInt(), 0xbebfbc70.toInt(),
        0x289b7ec6, 0xeaa127fa.toInt(), 0xd4ef3085.toInt(), 0x04881d05,
        0xd9d4d039.toInt(), 0xe6db99e5.toInt(), 0x1fa27cf8, 0xc4ac5665.toInt(),
        0xf4292244.toInt(), 0x432aff97, 0xab9423a7.toInt(), 0xfc93a039.toInt(),
        0x655b59c3, 0x8f0ccc92.toInt(), 0xffeff47d.toInt(), 0x85845dd1.toInt(),
        0x6fa87e4f, 0xfe2ce6e0.toInt(), 0xa3014314.toInt(), 0x4e0811a1,
        0xf7537e82.toInt(), 0xbd3af235.toInt(), 0x2ad7d2bb, 0xeb86d391.toInt()
    )
}
