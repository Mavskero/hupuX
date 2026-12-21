package com.hupux.data.scraper

import com.fleeksoft.ksoup.Ksoup
import com.hupux.data.model.Post
import com.hupux.data.model.PostSearchHit
import com.hupux.data.model.PostSearchPage
import com.hupux.data.model.UserProfile
import com.hupux.data.model.UserSearchPage
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject

internal object SearchParser {
    fun mobileResult(root: JsonObject): JsonObject {
        check(root.int_("status") == 200) { "搜索请求失败" }
        val data = root.obj("data") ?: error("搜索数据缺失")
        // 无匹配时帖子返回 result: null，用户返回含空 data 数组的对象。
        if (data["result"] == JsonNull) return JsonObject(mapOf("data" to EmptyJsonArray))
        return data.obj("result") ?: error("搜索结果缺失")
    }

    fun posts(result: JsonObject): PostSearchPage {
        val hits = result.rows { row ->
            val tid = row.id() ?: return@rows null
            val title = row.text("title")
            val excerpt = row.text("content")
            if (title.isEmpty() && excerpt.isEmpty()) return@rows null
            val post = Post(
                tid = tid,
                title = title.ifEmpty { excerpt },
                url = "https://m.hupu.com/bbs/$tid.html",
                label = row.str("forum_name").orEmpty(),
                lights = row.int_("lights") ?: 0,
                replies = row.int_("replies") ?: 0,
                images = listOfNotNull(row.str("picture")?.takeIf { it.isNotBlank() }),
                isNews = row.int_("isNews") == 1,
                username = row.text("username"),
                recommendNum = row.int_("recNum") ?: 0,
                time = row.str("addTimeDisplay") ?: formatRelativeTime(row.long_("addtime") ?: 0),
                isVideo = row.int_("isMovie") == 1,
                topicId = row.int_("fid") ?: 0
            )
            PostSearchHit(post, if (excerpt == post.title) "" else excerpt)
        }
        return PostSearchPage(hits.distinctBy { it.post.tid }, hits.isNotEmpty() && result.hasMore())
    }

    fun users(result: JsonObject): UserSearchPage {
        val users = result.rows { row ->
            val uid = row.id() ?: return@rows null
            val name = row.text("username").ifEmpty { return@rows null }
            UserProfile(uid = uid, nickname = name, avatar = row.str("header").orEmpty())
        }
        return UserSearchPage(users.distinctBy { it.uid }, users.isNotEmpty() && result.hasMore())
    }

    private fun <T : Any> JsonObject.rows(parse: (JsonObject) -> T?): List<T> {
        val rows = arr("data") ?: error("搜索列表缺失")
        val parsed = rows.mapNotNull { (it as? JsonObject)?.let(parse) }
        check(rows.isEmpty() || parsed.isNotEmpty()) { "搜索列表格式异常" }
        return parsed
    }

    private fun JsonObject.hasMore() = int_("hasNextPage") == 1 || bool_("hasNextPage") == true

    private fun JsonObject.id() = long_("id")?.takeIf { it > 0 }?.toString()

    // 两个接口都在命中词外包了带不同颜色的 font 标签。
    private fun JsonObject.text(field: String): String {
        val raw = str(field)?.trim().orEmpty()
        return if ('<' in raw || '&' in raw) Ksoup.parseBodyFragment(raw).text() else raw
    }
}
