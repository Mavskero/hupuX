package com.hupux.data.scraper

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class ReplyQuoteTest {
    private val parent = ReplyQuote("甲", "<p>原回复</p>", "12")

    @Test fun desktopAndMobileFields() {
        val desktop = parseJsonObject("""{"quote":{"pid":"12","author":{"puname":"甲"},"content":"<p>原回复</p>"}}""")
        val mobile = parseJsonObject("""{"quote_info":{"pid":12,"username":"甲","content":"<p>原回复</p>"}}""")
        assertEquals(parent, desktop.replyQuote())
        assertEquals(parent, mobile.replyQuote())
    }

    @Test fun mobileChildUsesParentUnlessItQuotesAnotherReply() {
        val post = parseJsonObject("""{"user":{"username":"甲"},"content":"<p>原回复</p>","pid":null}""")
        val fallback = ReplyQuote.fromReply(post, "12")
        assertEquals(parent, parseJsonObject("""{"quote":null}""").replyQuote(fallback))
        val child = parseJsonObject("""{"quote":{"pid":13,"content":"另一个回复","user":{"username":"乙"}}}""")
        assertEquals(ReplyQuote("乙", "另一个回复", "13"), child.replyQuote(fallback))
        assertNull(parseJsonObject("""{"quote":13}""").replyQuote(fallback))
    }

    @Test fun hiddenQuotesStayHidden() {
        for (flag in listOf("isHidden", "isDelete", "isSelfDelete", "hide", "illegal")) {
            val reply = parseJsonObject("""{"quote":{"$flag":true,"content":"不可见"}}""")
            assertNull(reply.replyQuote(parent))
        }
        val profile = parseJsonObject("""{"quoteInfo":{"isDelete":1,"content":"已删除","picInfos":[{"url":"private"}]}}""").toUserReply()
        assertNull(profile.quoteContent)
        assertEquals(emptyList(), profile.quoteImages)
    }

    @Test fun profileSeparatesThreadReplyAndQuote() {
        val userReply = parseJsonObject("""{"quote":12,"title":"主帖标题","content":"我的回复",
          "quoteInfo":{"pid":12,"username":"甲","content":"原回复","picInfos":[{"url":"https://example.org/p.png"}]}}""").toUserReply()
        assertEquals("主帖标题", userReply.threadTitle)
        assertEquals("我的回复", userReply.content)
        assertEquals("甲", userReply.quoteUsername)
        assertEquals("原回复", userReply.quoteContent)
        assertEquals("https://example.org/p.png", userReply.quoteImages.single())
        assertNull(parseJsonObject("""{"quote":0,"content":"普通回复"}""").toUserReply().quoteContent)
    }

    @Test fun legacyAndImageOnlyQuotes() {
        assertEquals(parent, parseJsonObject("""{"replyQuoteUser":"甲","replyQuoteContent":"<p>原回复</p>","quoteId":12}""").replyQuote())
        val image = parseJsonObject("""{"quoteInfo":{"content":"","picInfos":[{"url":"a.png"}]}}""").toUserReply()
        assertEquals("[图片]", image.quoteContent)
        assertEquals(listOf("a.png"), image.quoteImages)
    }
}
