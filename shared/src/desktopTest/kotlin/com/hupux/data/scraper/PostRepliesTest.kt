package com.hupux.data.scraper

import com.hupux.data.CookieStorage
import io.ktor.client.HttpClient
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals

class PostRepliesTest {
    private val guest = object : CookieStorage {
        override val isLoggedIn = false
        override val effectiveCookie = ""
        override val replySignature = ""
        override fun extractUid(): String? = null
    }

    @Test fun lightsAndTimelineHaveIndependentIdsAndPagination() = runBlocking {
        fun html(page: Int) = """
            <script id="__NEXT_DATA__" type="application/json">
            {"props":{"pageProps":{"detail":{
              "lights":[{"pid":"4","count":15},{"pid":"2","count":10,"allLightCount":11},
                        {"pid":"2","count":10},{"pid":"3","isSelfDelete":true,"count":100}],
              "replies":{"current":$page,"total":2,"list":[
                {"pid":"1","count":4},{"pid":"2","count":10,"allLightCount":11},
                {"pid":"3","isHidden":true},{"pid":"2","count":10}]}
            }}}}
            </script>
        """.trimIndent()
        HttpClient().use { client ->
            val scraper = HupuDesktopScraper(client, guest)
            val first = scraper.parseDesktopReplies(html(1), 1)
            assertEquals(listOf("4", "2"), first.lightReplies.map { it.pid })
            assertEquals(listOf("1", "2"), first.comments.map { it.pid })
            assertEquals(listOf(15, 11), first.lightReplies.map { it.lights })
            assertEquals(11, first.comments.last().lights)
            val next = scraper.parseDesktopReplies(html(2), 2)
            assertEquals(2, next.currentPage)
            assertEquals(emptyList(), next.lightReplies)
        }
    }
}
