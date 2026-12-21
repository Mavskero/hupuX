package com.hupux.data.scraper

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFails
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class SearchParserTest {
    @Test fun mobilePosts() {
        val result = SearchParser.mobileResult(parseJsonObject("""
            {"status":"200","data":{"result":{"hasNextPage":1,"data":[
                {"id":644807675,"title":"<font color='var(--primary_button)'>湖人</font> &amp; 勇士",
                 "content":"今日<font color='red'>湖人</font>赛程","replies":25,"picture":"https://example.org/p.png"},
                {"id":"644807675","title":"重复"},null,{"id":0}
            ]}}}
        """))
        val page = SearchParser.posts(result)
        assertTrue(page.hasMore)
        val hit = page.hits.single()
        assertEquals("644807675", hit.post.tid)
        assertEquals("湖人 & 勇士", hit.post.title)
        assertEquals("今日湖人赛程", hit.excerpt)
        assertEquals(25, hit.post.replies)
        assertEquals("https://example.org/p.png", hit.post.images.single())
    }

    @Test fun sortedPostsWithStringFields() {
        val page = SearchParser.posts(parseJsonObject("""
            {"hasNextPage":"0","data":[{"id":"123","title":"赛后","fid":"42","replies":"73","picture":""}]}
        """))
        assertFalse(page.hasMore)
        val post = page.hits.single().post
        assertEquals(42, post.topicId)
        assertEquals(73, post.replies)
        assertTrue(post.images.isEmpty())
    }

    @Test fun nicknameUsesUserId() {
        val page = SearchParser.users(parseJsonObject("""
            {"hasNextPage":1,"data":[{"id":95662922,"puid":null,"username":"<font color='#c01e2f'>独行侠</font>球迷"}]}
        """))
        assertTrue(page.hasMore)
        assertEquals("95662922", page.users.single().uid)
        assertEquals("独行侠球迷", page.users.single().nickname)
    }

    @Test fun emptySearches() {
        val result = SearchParser.mobileResult(parseJsonObject("""{"status":200,"data":{"result":null}}"""))
        assertTrue(SearchParser.posts(result).hits.isEmpty())
        assertFalse(SearchParser.users(parseJsonObject("""{"data":[],"hasNextPage":0}""")).hasMore)
    }

    @Test fun failuresAreNotEmptyPages() {
        assertFails { SearchParser.mobileResult(parseJsonObject("""{"code":400,"data":""}""")) }
        assertFails { SearchParser.mobileResult(parseJsonObject("""{"status":200,"data":{}}""")) }
        assertFails { SearchParser.posts(parseJsonObject("""{"data":[{"unsupported":1}]}""")) }
        assertFails { SearchParser.users(parseJsonObject("""{"count":4}""")) }
    }
}
