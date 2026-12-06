package com.hupux.data.repository

import com.hupux.data.model.HomeRecommendBatch
import com.hupux.data.model.HotItem
import com.hupux.data.model.Post
import com.hupux.data.model.TopicThreadPage
import com.hupux.data.ioDispatcher
import com.hupux.data.scraper.HupuScraper
import kotlinx.coroutines.withContext

class HomeRepository(private val scraper: HupuScraper) {
    @Throws(Exception::class)
    suspend fun getPosts(): List<Post> = withContext(ioDispatcher) {
        scraper.fetchHome()
    }

    @Throws(Exception::class)
    suspend fun getMobileRecommend(
        clientId: String,
        cookie: String = "",
        batches: Int = 2,
        allowFallback: Boolean = true
    ): HomeRecommendBatch = withContext(ioDispatcher) {
        scraper.fetchMobileRecommend(
            clientId = clientId,
            cookie = cookie,
            batches = batches,
            allowFallback = allowFallback
        )
    }

    @Throws(Exception::class)
    suspend fun getHotItems(): List<HotItem> = withContext(ioDispatcher) {
        scraper.fetchHot()
    }

    @Throws(Exception::class)
    suspend fun getTopicThreads(tagId: Long, page: Int = 1): TopicThreadPage =
        withContext(ioDispatcher) {
            scraper.fetchTopicThreads(tagId, page)
        }
}
