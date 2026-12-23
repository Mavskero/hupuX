package com.hupux.data.scraper

import com.fleeksoft.ksoup.Ksoup
import com.hupux.data.model.*
import com.hupux.data.ioDispatcher
import com.hupux.data.nowMillis
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.statement.bodyAsText
import io.ktor.http.encodeURLParameter
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject

private const val BASE_URL = "https://m.hupu.com"
private const val BBS_URL = "https://bbs.hupu.com"
private const val MOBILE_RECOMMEND_API = "https://games.mobileapi.hupu.com/1/8.2.10/buffer/hotList"
private const val DESKTOP_UA =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
private val DESKTOP_DATA_REGEX = Regex("""window\.\${'$'}\${'$'}data=(\{.*?\})</script>""", RegexOption.DOT_MATCHES_ALL)

/**
 * m.hupu.com/zone 漏了整个「英雄联盟」分类（桌面版 all-lol：主区 85 + 一堆冷清的战队专区），
 * 只把主区补到游戏分类最前面（/zone/85 本身正常）
 */
private const val GAME_CATEGORY_ID = 7
private val LOL_ZONE = Zone(
    topicId = 85,
    topicName = "英雄联盟",
    topicLogo = "https://i1.hoopchina.com.cn/marketing-activity/25318-tby5pw.png",
    count = "32.2万",
    cateId = GAME_CATEGORY_ID
)

// 比赛战报（帖子正文是 iframe-match 卡片时用它取真正的内容），匿名可用
private const val BATTLE_REPORT_API =
    "https://games.mobileapi.hupu.com/1/7.5.36/basketballapi/news/battleReport"
private val NEXT_DATA_REGEX = Regex(
    """<script id="__NEXT_DATA__" type="application/json">(.*?)</script>""",
    RegexOption.DOT_MATCHES_ALL
)

internal fun formatRelativeTime(epochSeconds: Long): String {
    if (epochSeconds <= 0L) return ""
    val diff = (nowMillis() / 1000L) - epochSeconds
    return when {
        diff < 60L -> "刚刚"
        diff < 3600L -> "${diff / 60L}分钟前"
        diff < 86400L -> "${diff / 3600L}小时前"
        diff < 86400L * 30L -> "${diff / 86400L}天前"
        else -> ""
    }
}

class HupuScraper(private val client: HttpClient) {

    private suspend fun fetch(
        url: String,
        userAgent: String = "Mozilla/5.0 (Linux; Android 12; Pixel 6) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/112.0.0.0 Mobile Safari/537.36"
    ): String =
        client.get(url) {
            header("User-Agent", userAgent)
            header("Accept-Language", "zh-CN,zh;q=0.9")
        }.bodyAsText()

    private fun parseNextData(html: String): JsonObject {
        val json = NEXT_DATA_REGEX.find(html)?.groupValues?.get(1)
            ?: error("__NEXT_DATA__ not found")
        return parseJsonObject(json)
            .obj("props")?.obj("pageProps")
            ?: error("props.pageProps not found")
    }

    @Throws(Exception::class)
    suspend fun fetchHome(): List<Post> {
        val html = fetch(BASE_URL)
        val pp = parseNextData(html)
        val arr = pp.arr("res") ?: return emptyList()
        return arr.mapNotNull { el ->
            val o = el.obj
            val tid = o.str("tid") ?: return@mapNotNull null
            val images = mutableListOf<String>()
            o.arr("source")?.forEach { it.asStr?.let(images::add) }
            Post(
                tid = tid,
                title = o.str("title") ?: "",
                url = o.str("url") ?: "https://m.hupu.com/bbs/$tid.html",
                label = o.str("label") ?: "",
                lights = o.str("lights")?.toIntOrNull() ?: 0,
                replies = o.str("replies")?.toIntOrNull() ?: 0,
                type = o.str("type") ?: "",
                images = images,
                isNews = o.bool_("isNews") ?: false
            )
        }
    }

    /**
     * 虎扑官方移动端首页推荐流（`games.mobileapi.hupu.com/1/8.2.10/buffer/hotList`）。
     *
     * 服务端按 `client`（+ 登录 Cookie）维护推荐游标，每次调用返回一批不重复的新推荐帖，
     * 支持下拉刷新「为你推荐 N 条新内容」以及上拉无限加载更多。
     * @param clientId 设备级持久化数字 ID，用于维持推荐去重游标
     * @param cookie   可选登录态 Cookie，登录后可叠加账号个性化推荐
     * @param batches  连续拉取的批次数（每批约 7 条；首次加载建议 3 批，翻页/刷新建议 2 批）
     */
    @Throws(Exception::class)
    suspend fun fetchMobileRecommend(
        clientId: String,
        cookie: String = "",
        batches: Int = 2,
        allowFallback: Boolean = true
    ): HomeRecommendBatch {
        val count = batches.coerceIn(1, 5)
        val seen = LinkedHashSet<String>()
        val collected = mutableListOf<Post>()
        var lastNotice = ""
        var anySucceeded = false

        for (i in 0 until count) {
            val url = HupuMobileSign.buildSignedUrl(
                baseUrl = MOBILE_RECOMMEND_API,
                clientId = clientId,
                extraParams = mapOf(
                    "isHome" to "1",
                    "direc" to "next"
                )
            )
            val body = try {
                client.get(url) {
                    header("User-Agent", HupuMobileSign.MOBILE_APP_UA)
                    header("Accept-Language", "zh-CN,zh;q=0.9")
                    if (cookie.isNotEmpty()) header("Cookie", cookie)
                }.bodyAsText()
            } catch (_: Exception) {
                break
            }
            val result = try {
                parseJsonObject(body).obj("result")
            } catch (_: Exception) {
                null
            } ?: break

            anySucceeded = true
            result.str("notice")?.takeIf { it.isNotBlank() }?.let { lastNotice = it }
            val arr = result.arr("data") ?: EmptyJsonArray
            val before = collected.size
            arr.forEach { el ->
                if (!el.isObj) return@forEach
                val post = parseMobileRecommendItem(el.obj) ?: return@forEach
                if (seen.add(post.tid)) collected.add(post)
            }
            if (collected.size == before) break
        }

        if (collected.isNotEmpty()) {
            val notice = if (collected.size > 0 && count > 1) {
                "为你推荐 ${collected.size} 条新内容"
            } else {
                lastNotice.ifBlank { "为你推荐 ${collected.size} 条新内容" }
            }
            return HomeRecommendBatch(
                posts = collected,
                notice = notice,
                hasMore = true,
                source = "mobile"
            )
        }

        if (allowFallback) {
            val fallback = fetchHome()
            return HomeRecommendBatch(
                posts = fallback,
                notice = if (fallback.isNotEmpty()) "已切换网页精选推荐" else "",
                hasMore = false,
                source = "fallback"
            )
        }

        return HomeRecommendBatch(
            posts = emptyList(),
            notice = if (anySucceeded) "暂时没有更多新推荐" else "",
            hasMore = false,
            source = "mobile"
        )
    }

    private fun parseMobileRecommendItem(wrapper: JsonObject): Post? {
        val dd = wrapper.obj("data") ?: return null
        val tid = dd.str("tid")?.takeIf { it.isNotBlank() }
            ?: dd.long_("tid")?.toString()
            ?: return null
        val title = dd.str("title")?.trim()?.takeIf { it.isNotEmpty() } ?: return null

        val images = mutableListOf<String>()
        (dd.arr("pics") ?: EmptyJsonArray).forEach { picEl ->
            val url = if (picEl.isObj) picEl.obj.str("url") else picEl.asStr
            val normalized = normalizeUrl(url)
            if (normalized.isNotEmpty()) images.add(normalized)
        }

        val videoObj = dd.obj("video")
        val isVideo = videoObj != null || wrapper.str("type") == "vt" || dd.str("type") == "vt"
        val videoDuration = videoObj?.str("duration") ?: ""
        if (images.isEmpty()) {
            val cover = normalizeUrl(videoObj?.str("img"))
            if (cover.isNotEmpty()) images.add(cover)
        }

        val hotReply = (dd.arr("light_replies") ?: EmptyJsonArray)
            .firstOrNull { it.isObj && !it.obj.str("content").isNullOrBlank() }
            ?.obj
        val hotAuthor = hotReply?.str("nickname")?.trim() ?: ""
        val hotContent = hotReply?.str("content")
            ?.replace(Regex("<[^>]+>"), "")
            ?.replace(Regex("\\s+"), " ")
            ?.trim()
            ?: ""
        val hotLights = hotReply?.int_("light_count")
            ?: hotReply?.int_("allLightCount")
            ?: 0

        val label = dd.str("topic_name")?.takeIf { it.isNotBlank() }
            ?: dd.str("forum_name")?.takeIf { it.isNotBlank() }
            ?: dd.obj("forum")?.str("name")
            ?: ""
        val lights = dd.int_("lights")
            ?: dd.int_("lightReply")
            ?: dd.int_("recommend_num")
            ?: 0
        val recommendNum = dd.int_("recommend_num") ?: 0
        val replies = dd.int_("replies") ?: 0
        val createSec = dd.str("create_time")?.toLongOrNull() ?: dd.long_("create_time") ?: 0L

        return Post(
            tid = tid,
            title = title,
            url = "$BASE_URL/bbs/$tid.html",
            label = label,
            lights = lights,
            replies = replies,
            type = wrapper.str("type") ?: dd.str("type") ?: "",
            images = images,
            isNews = title.startsWith("[流言板]"),
            username = dd.str("nickname") ?: "",
            recommendNum = recommendNum,
            time = formatRelativeTime(createSec),
            isVideo = isVideo,
            topicId = dd.int_("topic_id") ?: 0,
            visits = dd.int_("visits") ?: 0,
            hotReplyAuthor = hotAuthor,
            hotReplyContent = hotContent,
            hotReplyLights = hotLights,
            videoDuration = videoDuration
        )
    }

    private fun normalizeUrl(raw: String?): String {
        val s = raw?.trim().orEmpty()
        return when {
            s.startsWith("https://") || s.startsWith("http://") -> s
            s.startsWith("//") -> "https:$s"
            else -> ""
        }
    }

    @Throws(Exception::class)
    suspend fun fetchZoneList(): List<ZoneCategory> {
        val html = fetch("$BASE_URL/zone")
        val pp = parseNextData(html)
        val arr = pp.arr("data") ?: return emptyList()
        return arr.map { el ->
            val o = el.obj
            val topics = o.arr("topicList")?.map { t ->
                val to = t.obj
                Zone(
                    topicId = to.int_("topicId") ?: 0,
                    topicName = to.str("topicName") ?: "",
                    topicLogo = to.str("topicLogo") ?: "",
                    count = to.str("count") ?: "",
                    cateId = to.int_("cateId") ?: 0
                )
            } ?: emptyList()
            val categoryId = o.int_("categoryId") ?: 0
            ZoneCategory(
                categoryId = categoryId,
                name = o.str("name") ?: "",
                zones = if (categoryId == GAME_CATEGORY_ID && topics.none { it.topicId == LOL_ZONE.topicId })
                    listOf(LOL_ZONE) + topics else topics
            )
        }
    }

    @Throws(Exception::class)
    suspend fun fetchZone(topicId: Int, cursor: String? = null): ZonePage {
        // cursor format: null = initial load; "page|rawCursor" for subsequent pages
        if (cursor != null) {
            val pipe = cursor.indexOf('|')
            val page = cursor.substring(0, pipe).toIntOrNull() ?: 2
            val rawCursor = cursor.substring(pipe + 1)
            val url = "$BASE_URL/api/v2/bbs/topicThreads?topicId=$topicId&page=$page&cursor=$rawCursor"
            val data = parseJsonObject(fetch(url)).obj("data")
                ?: return ZonePage(ZoneDetail(topicId, "", "", "", "", "", "#EA0E20"), emptyList(), null)
            val threads = data.arr("topicThreads") ?: return ZonePage(ZoneDetail(topicId, "", "", "", "", "", "#EA0E20"), emptyList(), null)
            val rawNext = data.str("nextCursor")
            val nextCursor = rawNext?.takeIf { it.isNotEmpty() }?.let { "${page + 1}|$it" }
            val posts = parseZoneThreads(threads, topicId)
            return ZonePage(ZoneDetail(topicId, "", "", "", "", "", "#EA0E20"), posts, nextCursor)
        }

        // Initial load: SSR HTML for zoneDetail + first batch
        val html = fetch("$BASE_URL/zone/$topicId")
        val pp = parseNextData(html)
        val zd = pp.obj("zoneData") ?: error("zoneData not found")
        val zoneDetail = ZoneDetail(
            topicId = zd.int_("topicId") ?: topicId,
            name = zd.str("name") ?: "",
            logo = zd.str("logo") ?: "",
            desc = zd.str("desc") ?: "",
            followedUserNum = zd.str("followedUserNum") ?: "",
            allThreadNum = zd.str("allThreadNum") ?: "",
            bgColor = zd.str("bgColor") ?: "#EA0E20"
        )
        val pl = pp.obj("postList") ?: return ZonePage(zoneDetail, emptyList(), null)
        val threads = pl.arr("topicThreads") ?: return ZonePage(zoneDetail, emptyList(), null)
        val rawCursor = pl.str("nextCursor")
        val nextCursor = rawCursor?.takeIf { it.isNotEmpty() }?.let { "2|$it" }
        val posts = parseZoneThreads(threads, topicId)
        return ZonePage(zoneDetail, posts, nextCursor)
    }

    /**
     * 专区帖子按发布时间倒序。移动版没有这个排序，走桌面版页面（移动 UA 会 404）。
     * 页码从 1 开始；nextCursor 为下一页页码，没有更多时为 null。
     * 桌面版没有推荐数，只有亮数（lights），所以 recommendNum 留 0、lights 填亮数。
     */
    @Throws(Exception::class)
    suspend fun fetchZoneByPostTime(topicId: Int, page: Int = 1): ZonePage {
        val emptyDetail = ZoneDetail(topicId, "", "", "", "", "", "#EA0E20")
        val suffix = if (page > 1) "-$page" else ""
        val html = fetch("$BBS_URL/$topicId-postdate$suffix", userAgent = DESKTOP_UA)
        val json = DESKTOP_DATA_REGEX.find(html)?.groupValues?.get(1) ?: error("帖子列表解析失败")
        val threads = parseJsonObject(json).obj("topic")?.obj("threads")
            ?: return ZonePage(emptyDetail, emptyList(), null)
        val posts = (threads.arr("list") ?: EmptyJsonArray).mapNotNull { el ->
            val o = el.obj
            val tid = o.str("tid") ?: return@mapNotNull null
            Post(
                tid      = tid,
                title    = o.str("title") ?: "",
                url      = "$BASE_URL/bbs/$tid.html",
                lights   = o.int_("lights") ?: 0,
                replies  = o.int_("replies") ?: 0,
                username = o.obj("author")?.str("puname") ?: "",
                time     = o.str("createdAtFormat") ?: "",
                isVideo  = o.bool_("hasVideo") ?: false
            )
        }
        val current = threads.int_("current") ?: page
        val total = threads.int_("total") ?: current
        val next = if (current < total && posts.isNotEmpty()) (current + 1).toString() else null
        return ZonePage(emptyDetail, posts, next)
    }

    private fun parseZoneThreads(threads: JsonArray, topicId: Int): List<Post> =
        threads.mapNotNull { el ->
            val o = el.obj
            val tid = o.int_("tid")?.toString() ?: return@mapNotNull null
            Post(
                tid = tid,
                title = o.str("title") ?: "",
                url = o.str("url") ?: "https://m.hupu.com/bbs/$tid.html",
                replies = o.int_("replies") ?: 0,
                username = o.str("username") ?: "",
                recommendNum = o.int_("recommendNum") ?: 0,
                time = o.str("time") ?: "",
                isVideo = o.bool_("isVideo") ?: false,
                isVote = o.bool_("isVote") ?: false
            )
        }

    @Throws(Exception::class)
    suspend fun fetchPost(tid: String): PostDetail {
        val html = fetch("$BASE_URL/bbs/$tid.html")
        val pp = parseNextData(html)

        val threadData = pp.obj("threadData")?.obj("data")
            ?: error("threadData.data not found")

        val modules = threadData.obj("moduleConfigList")

        val title = modules?.obj("title")?.obj("moduleContent")?.str("title") ?: ""
        val rawText = modules?.obj("content")?.obj("moduleContent")?.str("content") ?: ""
        // 正文偶尔不是 HTML，而是一段描述嵌入卡片的 JSON（比赛战报），要另外取数据渲染
        val expanded = expandEmbed(rawText) ?: rawText
        // 先把 JSON 正文里的懒加载属性 data-src/data-original 修复为 src
        val textContent = fixLazyImages(expanded)
        // 若 JSON 正文已含图片，直接用（精确）；否则才从整页 HTML 提取（兜底，可能有杂图）
        val content = if (textContent.contains("<img", ignoreCase = true))
            textContent
        else
            textContent + extractMediaHtml(html)

        val userMod = modules?.obj("user")?.obj("moduleContent")
        val author = userMod?.str("name") ?: ""
        val authorAvatar = userMod?.str("header") ?: ""
        val authorOrnament = userMod?.str("ornament") ?: ""
        val time = userMod?.str("time") ?: ""
        val views = userMod?.int_("view") ?: 0

        val replies = threadData.int_("replies") ?: 0
        val topicName = threadData.obj("basicInfo")?.str("topicName") ?: ""
        val location = threadData.str("location") ?: ""

        val repliesData = pp.obj("initialRepliesData")
        val lightReplies = repliesData?.arr("lightReplies").orEmpty().mapNotNull { parseComment(it.obj) }
        val initialReplies = repliesData?.arr("initialReplies").orEmpty().mapNotNull { parseComment(it.obj) }
        val hasMore = repliesData?.bool_("initialHasMore") ?: false

        return PostDetail(
            tid = tid.toLongOrNull() ?: 0L,
            title = title,
            content = content,
            author = author,
            authorAvatar = authorAvatar,
            authorOrnament = authorOrnament,
            time = time,
            views = views,
            replies = replies,
            topicName = topicName,
            location = location,
            comments = lightReplies + initialReplies,
            initialReplies = initialReplies,
            hasMoreComments = hasMore
        )
    }

    // ── 嵌入卡片正文 ─────────────────────────────────────────────────────────

    /**
     * 有些帖子的正文压根不是 HTML，而是一段描述嵌入卡片的 JSON，例如比赛战报：
     *
     * ```json
     * {"team":"football","type":"iframe-match",
     *  "url":"…/football_recap?matchId=3861182-HALF_BATTLE_REPORT",
     *  "matchId":"3861182-HALF_BATTLE_REPORT"}
     * ```
     *
     * 原样丢给 WebView 就会把这段 JSON 直接显示给用户。虎扑自家移动端也是拿这里的
     * `matchId` 去调战报接口、再自己渲染的（`url` 里那个 H5 页单独打开是空的，
     * 它依赖 App 环境），所以这里照做：取回数据拼成 HTML，交给原有的正文渲染。
     *
     * 展开失败就返回 null，调用方退回原文，不至于因此整个帖子打不开。
     */
    private suspend fun expandEmbed(raw: String): String? {
        val t = raw.trim()
        if (!t.startsWith("{") || !t.contains("\"iframe-match\"")) return null
        return try {
            // matchId 形如 "3861182-HALF_BATTLE_REPORT"，前半是 relationId，后半是 relationType
            val matchId      = parseJsonObject(t).str("matchId") ?: return null
            val relationId   = matchId.substringBefore('-')
            val relationType = matchId.substringAfter('-', "")
            if (relationId.isEmpty() || relationType.isEmpty()) return null
            val body = fetch(
                "$BATTLE_REPORT_API?relationId=$relationId&relationType=$relationType"
            )
            buildBattleReportHtml(parseJsonObject(body).obj("result") ?: return null)
        } catch (_: Exception) {
            null
        }
    }

    private fun buildBattleReportHtml(r: JsonObject): String? {
        val sb = StringBuilder()
        r.str("beginContent")?.takeIf { it.isNotBlank() }
            ?.let { sb.append("<p>").append(escapeHtml(it)).append("</p>") }
        appendEvents(sb, "关键事件", r.arr("keyEvent"))
        appendEvents(sb, "常规事件", r.arr("normalEvent"))
        r.str("teamLineup")?.takeIf { it.isNotBlank() }?.let {
            sb.append("<p><b>出场阵容</b></p><p>")
                .append(escapeHtml(it).replace("\n", "<br>"))
                .append("</p>")
        }
        return sb.toString().ifEmpty { null }
    }

    /** 事件条目：`31' 连场进球，格罗斯世界波破门！布莱顿1-0阿森纳` + 若干 GIF */
    private fun appendEvents(sb: StringBuilder, heading: String, list: JsonArray?) {
        val items = (list ?: return).mapNotNull { it as? JsonObject }
            .filter { !it.str("title").isNullOrBlank() }
        if (items.isEmpty()) return
        sb.append("<p><b>").append(heading).append("</b></p>")
        items.forEach { e ->
            val time = e.str("eventTimeStr").orEmpty()
            // title 里已经带了比分（「布莱顿1-0阿森纳」），不再重复拼 score 字段
            val text = escapeHtml(e.str("title").orEmpty())
            sb.append("<p>")
            if (time.isNotEmpty()) sb.append(escapeHtml(time)).append(' ')
            sb.append(text).append("</p>")
            (e.arr("gifImgs") ?: EmptyJsonArray).mapNotNull { it.asStr }
                .filter { it.isNotBlank() }
                .forEach { sb.append("<img src=\"").append(escapeHtml(it)).append("\">") }
        }
    }

    private fun escapeHtml(s: String): String = s
        .replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace("\"", "&quot;")

    /** 移动端评论列表翻页，返回 (评论列表, 是否还有更多) */
    @Throws(Exception::class)
    suspend fun fetchReplyList(tid: String, page: Int): Pair<List<Comment>, Boolean> {
        val url = "$BASE_URL/api/v2/reply/list/$tid?page=$page"
        val data = parseJsonObject(fetch(url)).obj("data")
            ?: return Pair(emptyList(), false)
        val list = data.arr("list") ?: return Pair(emptyList(), false)
        val current = data.int_("current") ?: page
        val total   = data.int_("total") ?: 1
        return Pair(list.mapNotNull { parseComment(it.obj) }, current < total)
    }

    /** 获取指定评论的子回复列表 */
    @Throws(Exception::class)
    suspend fun fetchSubReplies(tid: String, parentPid: String): List<Comment> {
        // 旧的 /api/v2/reply/sub_list 已失效（返回 400）。移动网页现在用 bbs-reply-detail：
        // 每页 20 条，nextPage=1 时用本页最后一条的 pid 作 maxpid 取下一页。
        val out = mutableListOf<Comment>()
        var maxPid: String? = null
        repeat(15) {
            val url = "$BASE_URL/api/v2/bbs-reply-detail/$tid-$parentPid" + (maxPid?.let { "?maxpid=$it" } ?: "")
            val body = client.get(url) {
                header("User-Agent", "Mozilla/5.0 (Linux; Android 12; Pixel 6) AppleWebKit/537.36")
            }.bodyAsText()
            val data = parseJsonObject(body).obj("data") ?: return out
            val replies = data.arr("replies") ?: return out
            // 此接口的直接子回复通常只有 quote: null，父回复单独放在 data.post 中。
            val parent = data.obj("post")?.let { ReplyQuote.fromReply(it, parentPid) }
            val page = replies.map { parseReplyDetail(it.obj, parent) }
            out += page
            val last = page.lastOrNull()?.pid
            if ((data.int_("nextPage") ?: 0) == 0 || last.isNullOrEmpty() || last == maxPid) return out
            maxPid = last
        }
        return out
    }

    /** bbs-reply-detail 里的一条回复（字段和 reply/list 不同：数字型 pid/lights/replies、lz、user.createDt）。 */
    private fun parseReplyDetail(o: JsonObject, parent: ReplyQuote?): Comment {
        val user = o.obj("user")
        val quote = o.replyQuote(parent)
        return Comment(
            pid = o.str("pid") ?: "",
            username = user?.str("username") ?: "",
            avatar = user?.str("header") ?: "",
            content = o.str("content") ?: "",
            lights = o.int_("lights") ?: o.int_("allLightCount") ?: 0,
            replyCount = o.int_("replies") ?: 0,
            time = user?.str("createDt") ?: o.str("createDt") ?: "",
            location = o.str("location") ?: "",
            isAuthor = o.bool_("lz") ?: false,
            authorPuid = user?.str("puid") ?: "",
            quoteUsername = quote?.username,
            quoteContent = quote?.content,
            quotePid = quote?.pid
        )
    }

    @Throws(Exception::class)
    suspend fun fetchHot(): List<HotItem> {
        val html = fetch("$BASE_URL/hot")
        val pp = parseNextData(html)
        val arr = pp.arr("res") ?: return emptyList()
        return arr.mapNotNull { el ->
            val o = el.obj
            HotItem(
                rank = o.int_("rank") ?: return@mapNotNull null,
                tagId = o.long_("tagId") ?: return@mapNotNull null,
                tagName = o.str("tagName") ?: "",
                heat = o.long_("heat") ?: 0L,
                competitionType = o.str("competitionType") ?: "",
                icon = o.str("icon") ?: ""
            )
        }
    }

    /**
     * 热榜话题下的帖子列表。
     * page=1 走 SSR（/tag/{tagId}，含话题头部信息）；page2+ 走 REST API（只有帖子列表）。
     */
    @Throws(Exception::class)
    suspend fun fetchTopicThreads(tagId: Long, page: Int = 1): TopicThreadPage {
        if (page <= 1) {
            val html = fetch("$BASE_URL/tag/$tagId")
            val pp = parseNextData(html)
            val top = pp.obj("topicTopInfo")
            val info = TopicInfo(
                tagId     = top?.long_("tagId") ?: tagId,
                name      = top?.str("name") ?: "",
                banner    = top?.str("banner") ?: "",
                bannerRgb = top?.str("bannerRgb") ?: "",
                threadNum = top?.int_("tNum") ?: 0,
                followNum = top?.int_("followNum") ?: 0,
                pv        = top?.long_("pv") ?: 0
            )
            val ttl = pp.obj("topicThreadList")
            val threads = ttl?.arr("threadList") ?: EmptyJsonArray
            val hasNext = ttl?.bool_("nextPage") ?: false
            return TopicThreadPage(info, parseTopicThreads(threads), if (hasNext) 2 else null)
        }
        val url = "$BASE_URL/api/v2/bbs/tagThreads?tagId=$tagId&page=$page"
        val data = parseJsonObject(fetch(url)).obj("data")
            ?: return TopicThreadPage(TopicInfo(tagId, ""), emptyList(), null)
        val threads = data.arr("threadList") ?: EmptyJsonArray
        val hasNext = data.bool_("nextPage") ?: false
        return TopicThreadPage(TopicInfo(tagId, ""), parseTopicThreads(threads), if (hasNext) page + 1 else null)
    }

    private fun parseTopicThreads(threads: JsonArray): List<Post> =
        threads.mapNotNull { el ->
            val o = el.obj
            val tid = o.long_("tid")?.toString() ?: return@mapNotNull null
            val images = o.arr("picList")?.mapNotNull { it.obj.str("url") } ?: emptyList()
            Post(
                tid          = tid,
                title        = o.str("title") ?: "",
                url          = "$BASE_URL/bbs/$tid.html",
                replies      = o.int_("replies") ?: 0,
                recommendNum = o.int_("recommendCount") ?: 0,
                username     = o.str("userName") ?: "",
                time         = o.str("time") ?: "",
                images       = images,
                isVideo      = o.has("video")
            )
        }

    @Throws(Exception::class)
    suspend fun fetchSearch(query: String): List<Post> =
        searchPosts(query, 1, SearchSort.GENERAL).hits.map { it.post }

    // 移动搜索页首屏只含热搜，结果由页面另行请求 search2。
    @Throws(Exception::class)
    suspend fun fetchHotSearches(): List<String> = withContext(ioDispatcher) {
        val page = parseNextData(fetch("$BASE_URL/search"))
        page.obj("hotInfo")?.arr("list").orEmpty().mapNotNull {
            (it as? JsonObject)?.str("name")?.trim()?.takeIf(String::isNotEmpty)
        }.distinct()
    }

    private suspend fun mobileSearch(query: String, type: String, page: Int): JsonObject {
        val url = "$BASE_URL/api/v2/search2?keyword=${query.encodeURLParameter()}&puid=0&type=$type&topicId=0&page=$page"
        return SearchParser.mobileResult(parseJsonObject(fetch(url)))
    }

    @Throws(Exception::class)
    suspend fun searchUsers(query: String, page: Int): UserSearchPage = withContext(ioDispatcher) {
        SearchParser.users(mobileSearch(query, "users", page))
    }

    @Throws(Exception::class)
    suspend fun searchPosts(query: String, page: Int, sort: SearchSort): PostSearchPage = withContext(ioDispatcher) {
        // search2 会忽略排序参数。最新、最热用论坛网页的服务端排序，综合搜索出错时也可用它兜底。
        if (sort == SearchSort.GENERAL) {
            try {
                return@withContext SearchParser.posts(mobileSearch(query, "posts", page))
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // 数据为空是有效结果，只有请求或解析失败才走网页。
            }
        }
        val order = when (sort) {
            SearchSort.GENERAL -> "general"
            SearchSort.LATEST -> "createtime"
            SearchSort.HOT -> "reply"
        }
        val html = fetch("$BBS_URL/search?q=${query.encodeURLParameter()}&topicId=&sortby=$order&page=$page", DESKTOP_UA)
        val json = DESKTOP_DATA_REGEX.find(html)?.groupValues?.get(1) ?: error("搜索页解析失败")
        SearchParser.posts(parseJsonObject(json).obj("searchRes") ?: error("搜索结果缺失"))
    }

    /**
     * 修复 JSON content 字段里的图片格式：
     * 1. 懒加载属性 data-src / data-original → src
     * 2. hupu 自定义格式 <center class="hupu-img" src="..."> → 标准 <img src="...">
     */
    private fun fixLazyImages(html: String): String {
        if (!html.contains("img", ignoreCase = true)) return html
        return try {
            val doc = Ksoup.parseBodyFragment(html)
            // 标准懒加载
            doc.select("img").forEach { img ->
                val actual = img.attr("data-gif").takeIf { it.isNotEmpty() }
                    ?: img.attr("data-src").takeIf { it.isNotEmpty() }
                    ?: img.attr("data-original").takeIf { it.isNotEmpty() }
                    ?: img.attr("data-lazy-src").takeIf { it.isNotEmpty() }
                if (actual != null) img.attr("src", actual)
            }
            // hupu 自定义图片节点：<center class="hupu-img" src="..."> → <img src="...">
            //
            // data-gif 必须排在 src 前面：动图节点的 src 是 OSS 转出来的**静态 jpg**
            // （`....gif?x-oss-process=image/resize,w_2048/format,jpg`，实测 content-type
            // 就是 image/jpeg），用它的话 GIF 在正文里是不会动的；data-gif 才是原始动图。
            //
            // 静态图的 src 是 600px 宽、质量 60 的 jpg 缩略图（`resize,w_600/format,jpg/quality,Q_60`），
            // 在内屏上明显发糊。data-origin 指向原图，只是带了个转 png 的参数（jpg 照片会胀到好几倍），
            // 去掉参数就是原始文件。
            doc.select("center.hupu-img, [data-hupu-node='image'] center").forEach { center ->
                val src = center.attr("data-gif").takeIf { it.isNotEmpty() }
                    ?: center.attr("data-origin").substringBefore("?x-oss-process").takeIf { it.isNotEmpty() }
                    ?: center.attr("data_url").takeIf { it.isNotEmpty() }
                    ?: center.attr("src").takeIf { it.isNotEmpty() }
                    ?: return@forEach
                center.before("""<img src="${src.replace("\"", "&quot;")}">""")
                center.remove()
            }
            doc.body().html()
        } catch (_: Exception) { html }
    }

    /**
     * 兜底：从整页 HTML 提取正文图片/视频。
     * 只取带 data-src/data-original 的懒加载图片——静态 UI 图（logo、icon）不用懒加载，
     * 这样能大幅减少误抓推荐区、热榜区等无关图片。
     */
    private fun extractMediaHtml(pageHtml: String): String = try {
        val doc = Ksoup.parse(pageHtml)
        // 移除已知非正文区块
        doc.select("header, nav, footer, script, style, noscript").remove()
        doc.select("[class*='reply' i],[class*='comment' i],[class*='Reply' i],[class*='Comment' i]").remove()
        doc.select("[class*='tab' i],[class*='toolbar' i],[class*='Toolbar' i]").remove()
        doc.select("[class*='relate' i],[class*='recommend' i],[class*='hot' i]").remove()
        doc.select("[class*='aside' i],[class*='sidebar' i],[class*='banner' i]").remove()

        val imgUrls = mutableListOf<String>()
        val videoUrls = mutableListOf<String>()

        // 选所有 img，但跳过在 <li>/<ul> 里的（相关推荐缩略图通常在列表结构中）
        doc.select("img").forEach { img ->
            if (img.parents().any { it.tagName() in listOf("li", "ul") }) return@forEach
            val src = img.attr("data-src").takeIf { it.isNotEmpty() }
                ?: img.attr("data-original").takeIf { it.isNotEmpty() }
                ?: img.attr("src").takeIf { it.isNotEmpty() }
                ?: return@forEach
            val url = if (src.startsWith("//")) "https:$src" else src
            if (!url.startsWith("http") || url.startsWith("data:")) return@forEach
            val lower = url.lowercase()
            if (listOf("avatar", "head_img", "default_head", "logo", "placeholder", ".svg",
                        "/user/")
                    .any { lower.contains(it) }) return@forEach
            imgUrls.add(url)
        }

        // video 标签
        doc.select("video").forEach { video ->
            val src = video.attr("src").takeIf { it.isNotEmpty() }
                ?: video.selectFirst("source")?.attr("src")
                ?: return@forEach
            videoUrls.add(if (src.startsWith("//")) "https:$src" else src)
        }

        val sb = StringBuilder()
        if (imgUrls.isNotEmpty()) {
            sb.append("""<div class="img-grid">""")
            imgUrls.forEach { url -> sb.append("""<img src="$url">""") }
            sb.append("</div>")
        }
        videoUrls.forEach { url ->
            sb.append("""<video controls><source src="$url"></video>""")
        }
        sb.toString()
    } catch (_: Exception) { "" }

    private fun parseComment(o: JsonObject): Comment? {
        if (o.bool_("isHidden") == true || o.bool_("isDelete") == true || o.bool_("isSelfDelete") == true) return null
        val pid = o.str("pid")?.takeIf { it.isNotBlank() } ?: return null
        val user = o.obj("user")
        val quote = o.replyQuote()
        return Comment(
            pid = pid,
            username = user?.str("username") ?: "",
            avatar = user?.str("header") ?: "",
            content = o.str("content") ?: "",
            lights = o.int_("allLightCount") ?: o.int_("light") ?: 0,
            replyCount = o.str("replies")?.toIntOrNull() ?: 0,
            time = o.str("createDt") ?: "",
            location = o.str("location") ?: "",
            isAuthor = (o.int_("is_lz") ?: 0) == 1,
            authorPuid = user?.str("puid") ?: user?.str("uid") ?: "",
            quoteUsername = quote?.username,
            quoteContent  = quote?.content,
            quotePid      = quote?.pid
        )
    }
}
