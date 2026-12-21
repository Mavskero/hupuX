package com.hupux.data.scraper

import com.hupux.data.model.UserReply
import kotlinx.serialization.json.JsonObject

/** 同一条被引用的回复，在论坛、个人主页和移动页的字段名不同。 */
internal data class ReplyQuote(val username: String?, val content: String, val pid: String? = null) {
    companion object {
        private val hiddenFlags = listOf("isHidden", "isDelete", "isSelfDelete", "hide", "illegal")

        fun fromReply(reply: JsonObject, fallbackPid: String? = null): ReplyQuote? {
            if (hiddenFlags.any { reply.bool_(it) == true || reply.int_(it) == 1 }) return null
            val text = reply.str("content")?.takeIf { it.isNotBlank() }
                ?: if (!reply.arr("picInfos").isNullOrEmpty()) "[图片]" else return null
            val user = reply.obj("author")?.str("puname") ?: reply.obj("user")?.str("username")
                ?: reply.str("username") ?: reply.str("puname")
            return ReplyQuote(user, text, reply.str("pid") ?: fallbackPid)
        }
    }
}

internal fun JsonObject.replyQuote(fallback: ReplyQuote? = null): ReplyQuote? {
    val quote = obj("quote") ?: obj("quote_info") ?: obj("quoteInfo")
    if (quote != null) return ReplyQuote.fromReply(quote)
    val text = str("replyQuoteContent")?.takeIf { it.isNotBlank() }
    if (text != null) return ReplyQuote(str("replyQuoteUser"), text, str("quoteId"))
    // 有明确的其他引用时不能把楼中楼的首条评论误认为它的原文。
    val pid = str("quoteId") ?: long_("quote")?.toString()
    return fallback?.takeIf { pid == null || it.pid == null || it.pid == pid }
}

internal fun JsonObject.toUserReply(): UserReply {
    val quote = replyQuote()
    val pics = if (quote == null) emptyList() else obj("quoteInfo")?.arr("picInfos").orEmpty()
        .mapNotNull { (it as? JsonObject)?.str("url")?.takeIf(String::isNotBlank) }
    return UserReply(
        pid = long_("pid") ?: 0,
        tid = long_("tid") ?: 0,
        content = str("content").orEmpty(),
        lightCount = int_("lightCount") ?: 0,
        createTime = long_("createTime") ?: 0,
        threadTitle = str("threadTitle") ?: str("title").orEmpty(),
        quoteContent = quote?.content,
        quoteUsername = quote?.username,
        quoteImages = pics
    )
}
