package com.hupux.ios

import com.hupux.data.CookieStorage
import io.ktor.http.decodeURLQueryComponent
import kotlin.random.Random
import platform.Foundation.NSUserDefaults

/**
 * iOS 版 Cookie 存储，用 NSUserDefaults 持久化。
 * 语义对齐 DesktopCookieStorage：cookie/signature 可读写，extractUid 从 cookie 的 u= 段解析。
 * 供 Swift 登录流程写入 cookie。
 */
class IosCookieStorage : CookieStorage {
    private val defaults = NSUserDefaults.standardUserDefaults

    var cookie: String
        get() = defaults.stringForKey(KEY_COOKIE) ?: ""
        set(value) { defaults.setObject(value, forKey = KEY_COOKIE) }

    override var replySignature: String
        get() = defaults.stringForKey(KEY_SIGNATURE) ?: DEFAULT_SIGNATURE
        set(value) { defaults.setObject(value, forKey = KEY_SIGNATURE) }

    /**
     * 虎扑移动端推荐流用的设备 ID（15 位纯数字，持久化在 UserDefaults）。
     * 服务端按该 ID 维护推荐游标，确保刷新/翻页不重复且跨启动延续阅读进度。
     */
    val mobileClientId: String
        get() {
            val existing = defaults.stringForKey(KEY_MOBILE_CLIENT_ID)
            if (!existing.isNullOrBlank()) return existing
            val generated = buildString(15) {
                append('8')
                append('6')
                repeat(13) { append(Random.nextInt(10)) }
            }
            defaults.setObject(generated, forKey = KEY_MOBILE_CLIENT_ID)
            return generated
        }

    override val effectiveCookie: String get() = cookie
    override val isLoggedIn: Boolean get() = cookie.isNotEmpty()

    override fun extractUid(): String? {
        val raw = cookie.split(";").map { it.trim() }
            .firstOrNull { it.startsWith("u=") }
            ?.substringAfter("u=") ?: return null
        return try {
            raw.decodeURLQueryComponent(plusIsSpace = true)
                .split("|").firstOrNull()?.takeIf { it.isNotBlank() }
        } catch (_: Exception) { null }
    }

    companion object {
        private const val KEY_COOKIE = "cookie"
        private const val KEY_SIGNATURE = "signature"
        private const val KEY_MOBILE_CLIENT_ID = "mobile_client_id"
        private const val DEFAULT_SIGNATURE = "------\n发自我的超级无敌hupuX客户端"
    }
}
