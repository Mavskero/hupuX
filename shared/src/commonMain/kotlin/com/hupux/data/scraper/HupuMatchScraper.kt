package com.hupux.data.scraper

import com.fleeksoft.ksoup.Ksoup
import com.hupux.data.CookieStorage
import com.hupux.data.compareVersions
import com.hupux.data.model.BasketballPlayerBoxScore
import com.hupux.data.model.FootballLineupPlayer
import com.hupux.data.model.FootballTeamLineup
import com.hupux.data.model.HomeMatch
import com.hupux.data.model.MatchBattleEvent
import com.hupux.data.model.MatchBattleReport
import com.hupux.data.model.MatchDay
import com.hupux.data.model.MatchDetailData
import com.hupux.data.model.MatchItem
import com.hupux.data.model.MatchQuarterScore
import com.hupux.data.model.MatchSchedule
import com.hupux.data.model.MatchScoreBoard
import com.hupux.data.model.MatchScoreTrend
import com.hupux.data.model.MatchSide
import com.hupux.data.model.MatchTeamStat
import com.hupux.data.model.PlayerMatchShotData
import com.hupux.data.model.PlayerQuarterStat
import com.hupux.data.model.PlayerShotPoint
import com.hupux.data.model.ScoreComment
import com.hupux.data.model.ScoreCommentPage
import com.hupux.data.model.ScoreItemDetail
import com.hupux.data.model.ScoreTeamGroup
import com.hupux.data.model.ScoreTrendEvent
import com.hupux.data.model.ScoreTrendQuarter
import com.hupux.data.model.ScoredItem
import com.hupux.data.nowMillis
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.head
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.client.statement.request
import io.ktor.http.ContentType
import io.ktor.http.contentType
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.datetime.Clock
import kotlinx.datetime.DateTimeUnit
import kotlinx.datetime.TimeZone
import kotlinx.datetime.minus
import kotlinx.datetime.plus
import kotlinx.datetime.toLocalDateTime
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlin.math.abs

private const val MATCH_API = "https://match-api.hupu.com/1/8.2.10/matchallapi/bff/standard"
private const val BASKETBALL_API = "https://games.mobileapi.hupu.com/1/8.2.10/basketballapi"
private const val FOOTBALL_API = "https://football-api.hupu.com/3/8.0.73"
private const val SCORE_API = "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/score_tree"
private const val COMMENT_API = "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/comment"

// 写接口的起始版本号。虎扑按 URL 里的版本拦截旧客户端，打分那条实测必须 8.2.99
// （8.0.99 会被判「应用版本过旧」），其余写接口 8.0.99 可用。
private const val BASE_WRITE_VERSION = "8.0.99"
private const val SCORE_WRITE_VERSION = "8.2.99"

private const val MOBILE_UA =
    "Mozilla/5.0 (Linux; Android 12; Pixel 6) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/112.0.0.0 Mobile Safari/537.36"

// www.hupu.com 见到移动端 UA 会 302 跳去 m.hupu.com（那边没有 cardDataList），必须用桌面 UA
private const val DESKTOP_UA =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

/**
 * 赛程分区。businessId 是按赛事划分的，下面均为实测返回有效赛程的赛事 ID。
 */
enum class MatchTag(val businessId: String, val label: String) {
    NBA("nba", "NBA"),
    CBA("cba", "CBA"),
    EPL("epl", "英超"),
    UCL("chlg", "欧冠"),
    WORLD_CUP("worldcup", "世界杯"),
    ASIA_CUP("asiacup", "男篮亚洲杯"),
    LOL("lol", "英雄联盟"),
    LPL("lpl", "LPL"),
    LCK("lck", "LCK"),
    KOG("kog", "王者荣耀"),
    PUBG("pubg", "绝地求生"),
    TENNIS("tennis", "网球"),
    WNBA("wnba", "WNBA"),
    CUBA("cuba", "CUBA"),
    VAL("val", "无畏契约"),
    CS2("cs2", "CS2")
}

/**
 * 赛程 + 比赛详情（BoxScore / 球队统计 / 足球阵容与战报）+ 比赛内球员评分（按主客队分组 + 打分评论）。
 */
class HupuMatchScraper(
    private val client: HttpClient,
    private val cookieStorage: CookieStorage
) {

    /** 被服务端接受过的写接口版本号，命中后本次进程复用，避免每次都从头试 */
    private var healedVersion: String? = null

    /** 赛程内存缓存（供首页「今日比分」点击时快速匹配 matchId） */
    private val scheduleCache = mutableMapOf<MatchTag, Pair<Long, MatchSchedule>>()

    private suspend fun fetch(url: String, referer: String, ua: String = MOBILE_UA): String =
        client.get(url) {
            header("User-Agent", ua)
            header("Accept", "application/json, text/plain, */*")
            header("Referer", referer)
        }.bodyAsText()

    /**
     * 拉取某个分区的赛程，按日期分组。
     */
    @Throws(Exception::class)
    suspend fun fetchSchedule(tag: MatchTag): MatchSchedule {
        val body = fetch(
            "$MATCH_API/getScheduleListByTagForH5" +
                "?businessType=common&datasource=navigation&businessId=${tag.businessId}",
            "https://bbs.hupu.com/"
        )
        val result = parseJsonObject(body).obj("result") ?: return MatchSchedule.Empty
        val days = result.arr("dayGameData") ?: return MatchSchedule.Empty
        val parsed = days.mapNotNull { dayEl ->
            val day = dayEl.obj
            val dayTime = day.str("dayTime") ?: ""
            val matches = (day.arr("matchData") ?: EmptyJsonArray).mapNotNull { parseMatch(it.obj, dayTime) }
                .filter { match ->
                    // 聚合接口还会混入国家队预选赛、其他赛区和非比赛的讨论室。
                    val name = match.competition
                    when (tag) {
                        MatchTag.CBA -> name.startsWith("CBA", ignoreCase = true)
                        MatchTag.LPL, MatchTag.LCK -> name.startsWith(tag.label, ignoreCase = true)
                        MatchTag.KOG, MatchTag.LOL, MatchTag.VAL -> !name.startsWith("讨论室") && !name.startsWith("休赛期")
                        else -> true
                    }
                }
            if (matches.isEmpty()) null
            else MatchDay(
                date = dayTime,
                label = day.str("dateBlock") ?: "",
                matches = matches
            )
        }
        val schedule = MatchSchedule(
            days = parsed,
            anchorMatchId = result.str("anchorMatchId")?.takeIf { it != "0" } ?: ""
        )
        scheduleCache[tag] = nowMillis() to schedule
        return schedule
    }

    private fun parseMatch(o: JsonObject, fallbackDate: String): MatchItem? {
        val matchId = o.str("matchId") ?: return null
        val against = o.obj("againstInfo")
        val sides = (against?.arr("memberInfos") ?: EmptyJsonArray).map { el ->
            val m = el.obj
            MatchSide(
                name = m.str("memberName") ?: "",
                logo = m.str("memberLogo") ?: "",
                score = m.str("memberBaseScore") ?: "",
                seriesScore = m.str("memberBigScore") ?: "",
                memberId = m.str("memberId") ?: ""
            )
        }
        val scoreItem = o.obj("scoreItemInfo")
        val rawStatusDesc = o.str("matchStatusDesc") ?: ""
        val liveStageDesc = extractMidGameStageDesc(o.obj("midGameStageInfo"))
        val resolvedStatusDesc = if (liveStageDesc.isNotBlank()) liveStageDesc else rawStatusDesc
        return MatchItem(
            matchId = matchId,
            status = o.str("matchStatus") ?: "",
            statusDesc = resolvedStatusDesc,
            startTimeMillis = o.str("matchStartTimeStamp")?.toLongOrNull() ?: 0L,
            competition = o.str("matchIntroduction") ?: o.str("matchName") ?: "",
            sides = sides,
            winnerMemberId = against?.str("winnerMemberId") ?: "",
            scoreCountText = o.str("scoreCountText") ?: "",
            topScoreName = scoreItem?.str("name") ?: "",
            topScoreNum = scoreItem?.str("scoreNum") ?: "",
            topScoreComment = scoreItem?.str("hotComment") ?: "",
            topScoreLogo = scoreItem?.str("logo") ?: "",
            scoreBizType = scoreItem?.str("scoreOutBizType") ?: "",
            scoreBizNo = scoreItem?.str("scoreOutBizNo") ?: "",
            businessType = o.str("businessType") ?: "",
            subBusinessType = o.str("subMatchBusinessType") ?: "",
            liveRoomLink = o.str("liveRoomLink") ?: "",
            matchDate = o.str("matchStartDate")?.takeIf { it.isNotBlank() } ?: fallbackDate
        )
    }

    /** 直播中场次若赛程接口携带 midGameStageInfo（如节次与剩余时间），优先拼出具体进度文案。 */
    private fun extractMidGameStageDesc(mid: JsonObject?): String {
        if (mid == null) return ""
        val direct = listOf("matchStatusDesc", "desc", "stageDesc", "liveDesc", "statusDesc")
            .firstNotNullOfOrNull { mid.str(it)?.takeIf { s -> s.isNotBlank() && s != "进行中" } }
        val section = listOf("sectionDesc", "quarterDesc", "stageName", "section", "quarter")
            .firstNotNullOfOrNull { mid.str(it)?.takeIf { s -> s.isNotBlank() } }
        val remain = listOf("remainTime", "restTime", "leftTime", "clock", "time", "sectionTime")
            .firstNotNullOfOrNull { mid.str(it)?.takeIf { s -> s.isNotBlank() } }
        if (direct != null) {
            return if (remain != null && !direct.contains(remain) && !direct.contains(":")) {
                "$direct 剩$remain"
            } else {
                direct
            }
        }
        if (section != null && remain != null) return "$section 剩$remain"
        return section ?: ""
    }

    // ── 完整比赛详情页：BoxScore + 球队统计 + 阵容/战报 + 比赛内球员评分 ───────────

    /**
     * 拉取一场比赛的完整详情数据，覆盖：
     * - 篮球（NBA / CBA / WNBA / CUBA）：`basketballapi/matchInfo` + `playerMatchStats`（完整 BoxScore）
     *   + `teamMatchStats`（31 项球队统计）+ `teamMatchRosterScoreStats`（球员/教练/裁判热评）
     *   + `score_tree`（分组评分树，支持点进打分与评论）+ NBA 单节比分
     * - 足球（英超 / 欧冠 / 世界杯 / 亚洲杯）：`football-api` 比赛信息 + 球队统计 + 首发/替补阵容
     *   + `battleReport` 赛况战报 + `score_tree` 分组评分树
     * - 电竞 / 网球 / 综合体育：`score_tree` 分组评分树（含 K/D/A 与综合数据）
     */
    @Throws(Exception::class)
    suspend fun fetchMatchDetail(match: MatchItem): MatchDetailData = when {
        match.isBasketball -> fetchBasketballMatchDetail(match)
        match.isFootball -> fetchFootballMatchDetail(match)
        else -> fetchGenericMatchDetail(match)
    }

    private suspend fun fetchBasketballMatchDetail(match: MatchItem): MatchDetailData = coroutineScope {
        val infoDeferred = async { runCatching { fetchBasketballMatchInfo(match.matchId) }.getOrNull() }
        val playersDeferred = async { runCatching { fetchBasketballPlayerStats(match.matchId) }.getOrNull() }
        val teamStatsDeferred = async { runCatching { fetchBasketballTeamStats(match.matchId) }.getOrNull() }
        val scoreTrendDeferred = async { runCatching { fetchBasketballScoreTrend(match.matchId) }.getOrNull() }
        val battleReportDeferred = async { runCatching { fetchBasketballBattleReport(match.matchId) }.getOrNull() }
        val scoreBoardDeferred = async {
            runCatching {
                val (mType, mNo) = resolveBasketballScoreMatchNode(match)
                if (mType.isNotEmpty() && mNo.isNotEmpty()) fetchScoreBoardByMatchNode(mType, mNo) else null
            }.getOrNull()
        }
        val quarterDeferred = async {
            if (match.competition.contains("NBA", ignoreCase = true) || match.liveRoomLink.contains("type=nba")) {
                val date = match.matchDate.ifBlank {
                    Clock.System.now().toLocalDateTime(TimeZone.currentSystemDefault()).date.toString()
                }
                runCatching { fetchNbaQuarterScore(date, match.sides) }.getOrNull()
            } else null
        }

        val info = infoDeferred.await()
        val playerStats = playersDeferred.await()
        val teamStats = teamStatsDeferred.await().orEmpty()
        val scoreTrend = scoreTrendDeferred.await()
        val battleReport = battleReportDeferred.await()
        val rawBoard = scoreBoardDeferred.await()

        val homeTeamId = info?.str("homeTeamId")
            ?: playerStats?.str("homeTeamId")
            ?: match.sides.getOrNull(1)?.memberId
            ?: ""
        val awayTeamId = info?.str("awayTeamId")
            ?: playerStats?.str("awayTeamId")
            ?: match.sides.getOrNull(0)?.memberId
            ?: ""
        val homeName = info?.str("homeTeamName")
            ?: playerStats?.str("homeTeamName")
            ?: match.sides.getOrNull(1)?.name
            ?: ""
        val awayName = info?.str("awayTeamName")
            ?: playerStats?.str("awayTeamName")
            ?: match.sides.getOrNull(0)?.name
            ?: ""
        val homeLogo = info?.str("homeTeamLogo")
            ?: playerStats?.str("homeTeamLogo")
            ?: match.sides.getOrNull(1)?.logo
            ?: ""
        val awayLogo = info?.str("awayTeamLogo")
            ?: playerStats?.str("awayTeamLogo")
            ?: match.sides.getOrNull(0)?.logo
            ?: ""
        val homeScore = info?.str("homeScore")?.takeIf { it != "null" }
            ?: match.sides.firstOrNull { it.memberId == homeTeamId }?.score
            ?: match.sides.getOrNull(1)?.score
            ?: ""
        val awayScore = info?.str("awayScore")?.takeIf { it != "null" }
            ?: match.sides.firstOrNull { it.memberId == awayTeamId }?.score
            ?: match.sides.getOrNull(0)?.score
            ?: ""

        // 并行拉取主客队评分热评与教练/裁判摘要（teamMatchRosterScoreStats）
        val homeRosterDeferred = async {
            if (homeTeamId.isNotEmpty()) runCatching { fetchRosterScoreComments(match.matchId, homeTeamId) }.getOrNull() else null
        }
        val awayRosterDeferred = async {
            if (awayTeamId.isNotEmpty()) runCatching { fetchRosterScoreComments(match.matchId, awayTeamId) }.getOrNull() else null
        }

        val homeRoster = homeRosterDeferred.await()
        val awayRoster = awayRosterDeferred.await()
        val hotCommentsById = linkedMapOf<String, String>()
        homeRoster?.hotCommentsById?.let(hotCommentsById::putAll)
        awayRoster?.hotCommentsById?.let(hotCommentsById::putAll)

        // 建立 playerId / name -> score_tree 条目的映射，让 BoxScore 每一行都能直接点进评分详情
        val scoreByItemId = rawBoard?.items
            ?.filter { it.itemId.isNotEmpty() && it.bizNo.isNotEmpty() }
            ?.associateBy { it.itemId }
            ?: emptyMap()
        val scoreByName = rawBoard?.items
            ?.filter { it.name.isNotEmpty() && it.bizNo.isNotEmpty() }
            ?.associateBy { it.name }
            ?: emptyMap()

        val homeBox = parseBasketballPlayers(
            arr = playerStats?.arr("homePlayers"),
            hotComments = hotCommentsById,
            scoreByItemId = scoreByItemId,
            scoreByName = scoreByName
        )
        val awayBox = parseBasketballPlayers(
            arr = playerStats?.arr("awayPlayers"),
            hotComments = hotCommentsById,
            scoreByItemId = scoreByItemId,
            scoreByName = scoreByName
        )

        val enrichedBoard = rawBoard?.let { board ->
            val enrichedItems = board.items.map { item ->
                val comment = hotCommentsById[item.itemId]
                    ?: hotCommentsById[item.name]
                    ?: item.hotComment
                if (comment.isNotEmpty() && comment != item.hotComment) item.copy(hotComment = comment)
                else item
            }
            val groups = board.groups.ifEmpty {
                buildList {
                    if (awayTeamId.isNotEmpty() && awayName.isNotEmpty()) {
                        add(ScoreTeamGroup(1L, awayName, awayLogo, awayTeamId))
                    }
                    if (homeTeamId.isNotEmpty() && homeName.isNotEmpty()) {
                        add(ScoreTeamGroup(2L, homeName, homeLogo, homeTeamId))
                    }
                }
            }
            board.copy(items = enrichedItems, groups = groups)
        }

        val quarter = quarterDeferred.await()?.let { q ->
            // 按 home / away 校准单节比分行顺序
            val matchQuarter = q[homeName] to q[awayName]
            if (matchQuarter.first != null && matchQuarter.second != null) {
                MatchQuarterScore(
                    labels = q.labels,
                    awayScores = matchQuarter.second!!,
                    homeScores = matchQuarter.first!!
                )
            } else null
        } ?: scoreTrend?.let { deriveQuarterScoreFromTrend(it, homeScore, awayScore) }

        val attendanceNum = info?.int_("attendance") ?: 0
        val attendanceText = if (attendanceNum > 0) "观众 ${attendanceNum}人" else ""
        val costTime = info?.str("costTime")?.takeIf { it.isNotBlank() }?.let { "用时 $it" } ?: ""
        val scoreNum = info?.long_("scoreNumber") ?: 0L
        val raterText = enrichedBoard?.raterText?.takeIf { it.isNotBlank() }
            ?: info?.str("score")?.takeIf { it.isNotBlank() }
            ?: if (scoreNum > 0) "${formatCount(scoreNum)}人参与评分" else match.scoreCountText

        val resolvedStatus = info?.str("matchStatus") ?: match.status
        val isLiveMatch = resolvedStatus == "INPROGRESS" || resolvedStatus == "LIVING" || resolvedStatus == "IN_PROGRESS"
        val frontDesc = info?.obj("frontEndMatchStatus")?.str("desc")?.takeIf { it.isNotBlank() }
        val cnDesc = info?.str("matchStatusChinese")?.takeIf { it.isNotBlank() }
        val liveClockDesc = if (isLiveMatch) {
            deriveBasketballLiveClockDesc(
                frontDesc = frontDesc,
                cnDesc = cnDesc,
                currentQuarter = info?.int_("currentQuarter") ?: 0,
                trend = scoreTrend
            )
        } else null

        MatchDetailData(
            matchId = match.matchId,
            businessType = "basketball",
            competition = info?.str("competitionTypeCn")?.takeIf { it.isNotBlank() } ?: match.competition,
            stageDesc = info?.str("competitionStageDesc") ?: "",
            status = resolvedStatus,
            statusDesc = liveClockDesc ?: frontDesc ?: cnDesc ?: match.statusDesc,
            matchTime = info?.str("matchTime") ?: "",
            venue = info?.str("arenaCity") ?: "",
            attendance = attendanceText,
            costTime = costTime,
            raterText = raterText,
            homeTeamId = homeTeamId,
            homeName = homeName,
            homeLogo = homeLogo,
            homeScore = homeScore,
            homeColor = info?.str("homeTeamDayColor") ?: "",
            awayTeamId = awayTeamId,
            awayName = awayName,
            awayLogo = awayLogo,
            awayScore = awayScore,
            awayColor = info?.str("awayTeamDayColor") ?: "",
            homeFrontTeam = info?.bool_("homeFrontTeam") ?: false,
            quarterScore = quarter,
            scoreTrend = scoreTrend,
            teamStats = teamStats,
            homeBoxScore = homeBox,
            awayBoxScore = awayBox,
            battleReport = battleReport,
            scoreBoard = enrichedBoard
        )
    }

    private suspend fun fetchFootballMatchDetail(match: MatchItem): MatchDetailData = coroutineScope {
        val infoDeferred = async { runCatching { fetchFootballMatchInfo(match.matchId) }.getOrNull() }
        val statsDeferred = async { runCatching { fetchFootballTeamStats(match.matchId) }.getOrNull() }
        val lineupDeferred = async { runCatching { fetchFootballLineup(match.matchId) }.getOrNull() }
        val reportDeferred = async { runCatching { fetchMatchBattleReport(match.matchId) }.getOrNull() }
        val scoreBoardDeferred = async {
            runCatching {
                val (mType, mNo) = resolveFootballScoreMatchNode(match)
                if (mType.isNotEmpty() && mNo.isNotEmpty()) fetchScoreBoardByMatchNode(mType, mNo) else null
            }.getOrNull()
        }

        val info = infoDeferred.await()
        val teamStats = statsDeferred.await().orEmpty()
        val lineupJson = lineupDeferred.await()
        val report = reportDeferred.await()
        val board = scoreBoardDeferred.await()

        val scoreByItemId = board?.items
            ?.filter { it.itemId.isNotEmpty() && it.bizNo.isNotEmpty() }
            ?.associateBy { it.itemId }
            ?: emptyMap()
        val scoreByName = board?.items
            ?.filter { it.name.isNotEmpty() && it.bizNo.isNotEmpty() }
            ?.associateBy { it.name }
            ?: emptyMap()

        val homeTeamId = info?.str("homeTeamId") ?: match.sides.getOrNull(0)?.memberId ?: ""
        val awayTeamId = info?.str("awayTeamId") ?: match.sides.getOrNull(1)?.memberId ?: ""
        val homeName = info?.str("homeTeamName") ?: match.sides.getOrNull(0)?.name ?: ""
        val awayName = info?.str("awayTeamName") ?: match.sides.getOrNull(1)?.name ?: ""
        val homeLogo = info?.str("homeLogo") ?: match.sides.getOrNull(0)?.logo ?: ""
        val awayLogo = info?.str("awayLogo") ?: match.sides.getOrNull(1)?.logo ?: ""
        val homeScore = info?.str("homeScore")?.takeIf { it != "null" } ?: match.sides.getOrNull(0)?.score ?: ""
        val awayScore = info?.str("awayScore")?.takeIf { it != "null" } ?: match.sides.getOrNull(1)?.score ?: ""

        val homeLineup = lineupJson?.obj("homeTeamMatchLineupDTO")?.let {
            parseFootballLineup(it, homeTeamId, homeName, scoreByItemId, scoreByName)
        }
        val awayLineup = lineupJson?.obj("awayTeamMatchLineupDTO")?.let {
            parseFootballLineup(it, awayTeamId, awayName, scoreByItemId, scoreByName)
        }

        val venue = info?.obj("venueDTO")?.str("name") ?: ""
        val referee = info?.obj("refereeDTO")?.str("name")?.takeIf { it.isNotBlank() }?.let { "主裁 $it" } ?: ""
        val round = info?.int_("round") ?: 0
        val stageDesc = info?.str("matchDesc")?.takeIf { it.isNotBlank() }
            ?: if (round > 0) "第${round}轮" else info?.str("stageName") ?: ""

        MatchDetailData(
            matchId = match.matchId,
            businessType = "football",
            competition = info?.str("competitionShortName")?.takeIf { it.isNotBlank() }
                ?: info?.str("competitionName")
                ?: match.competition,
            stageDesc = stageDesc,
            status = info?.str("thirdPCStatus") ?: info?.str("status") ?: match.status,
            statusDesc = info?.str("statusDesc")?.takeIf { it.isNotBlank() } ?: match.statusDesc,
            matchTime = info?.str("date") ?: "",
            venue = venue,
            attendance = referee,
            costTime = "",
            raterText = board?.raterText?.takeIf { it.isNotBlank() }
                ?: info?.str("pv")?.takeIf { it.isNotBlank() }
                ?: match.scoreCountText,
            homeTeamId = homeTeamId,
            homeName = homeName,
            homeLogo = homeLogo,
            homeScore = homeScore,
            homeColor = "",
            awayTeamId = awayTeamId,
            awayName = awayName,
            awayLogo = awayLogo,
            awayScore = awayScore,
            awayColor = "",
            homeFrontTeam = true,
            teamStats = teamStats,
            homeLineup = homeLineup,
            awayLineup = awayLineup,
            battleReport = report,
            scoreBoard = board
        )
    }

    private suspend fun fetchGenericMatchDetail(match: MatchItem): MatchDetailData = coroutineScope {
        val board = if (match.hasScore) {
            runCatching { fetchScoreBoard(match.scoreBizType, match.scoreBizNo) }.getOrNull()
        } else null

        val side0 = match.sides.getOrNull(0)
        val side1 = match.sides.getOrNull(1)
        MatchDetailData(
            matchId = match.matchId,
            businessType = match.businessType.ifBlank { "other" },
            competition = match.competition,
            stageDesc = "",
            status = match.status,
            statusDesc = match.statusDesc,
            matchTime = match.matchDate,
            venue = "",
            attendance = "",
            costTime = "",
            raterText = board?.raterText?.takeIf { it.isNotBlank() } ?: match.scoreCountText,
            homeTeamId = side0?.memberId ?: "",
            homeName = side0?.name ?: "",
            homeLogo = side0?.logo ?: "",
            homeScore = side0?.score ?: "",
            homeColor = "",
            awayTeamId = side1?.memberId ?: "",
            awayName = side1?.name ?: "",
            awayLogo = side1?.logo ?: "",
            awayScore = side1?.score ?: "",
            awayColor = "",
            homeFrontTeam = true,
            scoreBoard = board
        )
    }

    // ── 篮球官方详情 / BoxScore / 球队统计 / 热评 ─────────────────────────────

    private suspend fun fetchBasketballMatchInfo(matchId: String): JsonObject? {
        val body = fetch("$BASKETBALL_API/matchInfo?matchId=$matchId", "https://m.hupu.com/")
        return parseJsonObject(body).obj("result")
    }

    private suspend fun fetchBasketballPlayerStats(matchId: String): JsonObject? {
        val body = fetch("$BASKETBALL_API/playerMatchStats?matchId=$matchId", "https://m.hupu.com/")
        return parseJsonObject(body).obj("result")
    }

    private suspend fun fetchBasketballTeamStats(matchId: String): List<MatchTeamStat> {
        val body = fetch("$BASKETBALL_API/teamMatchStats?matchId=$matchId", "https://m.hupu.com/")
        val data = parseJsonObject(body).obj("result")?.arr("data") ?: return emptyList()
        return data.mapNotNull { el ->
            if (!el.isObj) return@mapNotNull null
            val o = el.obj
            val name = o.str("name")?.trim() ?: return@mapNotNull null
            MatchTeamStat(
                type = o.str("type") ?: "",
                name = name,
                home = o.str("home") ?: "-",
                away = o.str("away") ?: "-",
                homeVal = o.double_("homeVal") ?: o.str("home")?.toDoubleOrNull() ?: 0.0,
                awayVal = o.double_("awayVal") ?: o.str("away")?.toDoubleOrNull() ?: 0.0
            )
        }
    }

    /** 比分走势折线图 + 得分文字事件（basketballapi/teamMatchScoreTrendStats） */
    private suspend fun fetchBasketballScoreTrend(matchId: String): MatchScoreTrend? {
        val body = fetch("$BASKETBALL_API/teamMatchScoreTrendStats?matchId=$matchId", "https://m.hupu.com/")
        val res = parseJsonObject(body).obj("result") ?: return null
        val rawEvents = res.arr("pointsEventList") ?: return null
        val events = rawEvents.mapNotNull { el ->
            if (!el.isObj) return@mapNotNull null
            val o = el.obj
            ScoreTrendEvent(
                time = o.int_("time") ?: return@mapNotNull null,
                quarter = o.str("quarter") ?: "",
                homeScore = o.int_("homeScore") ?: 0,
                awayScore = o.int_("awayScore") ?: 0,
                event = o.str("event")?.trim() ?: ""
            )
        }
        if (events.isEmpty()) return null
        val xObj = res.obj("x")
        val yObj = res.obj("y")
        val quarters = (xObj?.arr("intervals") ?: EmptyJsonArray).mapNotNull { el ->
            if (!el.isObj) return@mapNotNull null
            val o = el.obj
            val label = o.str("quarter")?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
            ScoreTrendQuarter(
                label = label,
                start = o.int_("start") ?: 0,
                end = o.int_("end") ?: 0
            )
        }
        val maxScore = events.maxOf { maxOf(it.homeScore, it.awayScore) }
        val yInterval = yObj?.int_("interval")?.takeIf { it > 0 } ?: 30
        val yMax = yObj?.int_("max")?.takeIf { it >= maxScore }
            ?: (((maxScore / yInterval) + 1) * yInterval).coerceAtLeast(yInterval * 2)
        val xMax = xObj?.int_("max")?.takeIf { it > 0 }
            ?: quarters.maxOfOrNull { it.end }?.takeIf { it > 0 }
            ?: events.maxOf { it.time }.coerceAtLeast(2880)
        return MatchScoreTrend(
            xMax = xMax,
            yMax = yMax,
            yInterval = yInterval,
            quarters = quarters,
            events = events,
            homeColor = res.str("homeTeamDayColor") ?: "",
            awayColor = res.str("awayTeamDayColor") ?: ""
        )
    }

    /** 直播中拼出精确的「第几节 剩几分几秒」：优先用 matchInfo 返回的 frontEndMatchStatus/matchStatusChinese，否则从走势图推算剩余时间。 */
    private fun deriveBasketballLiveClockDesc(
        frontDesc: String?,
        cnDesc: String?,
        currentQuarter: Int,
        trend: MatchScoreTrend?
    ): String? {
        fun hasClock(s: String?): Boolean {
            if (s.isNullOrBlank()) return false
            return s.contains(":") || s.contains("剩") || s.contains("半场") || s.contains("中场") || s.contains("节间")
        }
        if (hasClock(frontDesc)) return frontDesc
        if (hasClock(cnDesc)) return cnDesc
        val lastEv = trend?.events?.lastOrNull()
        if (trend != null && lastEv != null) {
            val q = trend.quarters.firstOrNull { lastEv.time in it.start..it.end }
                ?: trend.quarters.firstOrNull { it.label == lastEv.quarter }
            if (q != null) {
                val remain = (q.end - lastEv.time).coerceAtLeast(0)
                val mins = remain / 60
                val secs = remain % 60
                val secsStr = if (secs < 10) "0$secs" else "$secs"
                val label = lastEv.quarter.ifBlank { q.label }
                return "$label 剩$mins:$secsStr"
            }
        }
        if (!frontDesc.isNullOrBlank() && frontDesc != "进行中") return frontDesc
        if (!cnDesc.isNullOrBlank() && cnDesc != "进行中") return cnDesc
        if (currentQuarter in 1..4) return "第${currentQuarter}节"
        if (currentQuarter > 4) return "加时${currentQuarter - 4}"
        return null
    }

    /** 由比分走势推算各节得分，作为 CBA 或历史 NBA 比赛的单节比分兜底 */
    private fun deriveQuarterScoreFromTrend(
        trend: MatchScoreTrend,
        totalHome: String,
        totalAway: String
    ): MatchQuarterScore? {
        if (trend.quarters.isEmpty() || trend.events.isEmpty()) return null
        val labels = mutableListOf<String>()
        val homeList = mutableListOf<String>()
        val awayList = mutableListOf<String>()
        var prevHome = 0
        var prevAway = 0
        for (q in trend.quarters) {
            val endEv = trend.events.lastOrNull { it.time <= q.end } ?: continue
            val shortLabel = q.label.removePrefix("第").removeSuffix("节")
            labels.add(shortLabel.ifBlank { q.label })
            homeList.add((endEv.homeScore - prevHome).coerceAtLeast(0).toString())
            awayList.add((endEv.awayScore - prevAway).coerceAtLeast(0).toString())
            prevHome = endEv.homeScore
            prevAway = endEv.awayScore
        }
        if (labels.isEmpty()) return null
        labels.add("总分")
        homeList.add(totalHome.ifBlank { prevHome.toString() })
        awayList.add(totalAway.ifBlank { prevAway.toString() })
        return MatchQuarterScore(labels = labels, awayScores = awayList, homeScores = homeList)
    }

    /** 篮球赛后战报（basketballapi/matchBattleReport） */
    private suspend fun fetchBasketballBattleReport(matchId: String): MatchBattleReport? {
        val body = fetch("$BASKETBALL_API/matchBattleReport?matchId=$matchId", "https://m.hupu.com/")
        val res = parseJsonObject(body).obj("result") ?: return null
        val title = res.str("title")?.trim().orEmpty()
        val rawRecap = res.str("recap")?.trim().orEmpty()
        if (rawRecap.isEmpty()) return null
        val doc = Ksoup.parseBodyFragment(rawRecap)
        val paragraphs = doc.select("p").map { p ->
            p.html()
                .replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), "\n")
                .let { Ksoup.parseBodyFragment(it).text().replace(" ", " ") }
                .trim()
        }.filter { it.isNotEmpty() }
        val summary = buildString {
            if (title.isNotEmpty()) {
                append(title)
                append("\n\n")
            }
            if (paragraphs.isNotEmpty()) {
                append(paragraphs.joinToString("\n\n"))
            } else {
                append(doc.text())
            }
        }.trim()
        return if (summary.isNotEmpty()) MatchBattleReport(summary = summary, events = emptyList(), lineupText = "") else null
    }

    /**
     * 拉取单个篮球球员的本场数据与投篮出手位置分布（`basketballapi/playerMatchShootPointsStats`）。
     * 点击 BoxScore 中的球员名字时调用。
     */
    @Throws(Exception::class)
    suspend fun fetchPlayerMatchShotData(matchId: String, playerId: String): PlayerMatchShotData? {
        val body = fetch(
            "$BASKETBALL_API/playerMatchShootPointsStats?matchId=$matchId&playerId=$playerId",
            "https://m.hupu.com/"
        )
        val res = parseJsonObject(body).obj("result") ?: return null
        val name = res.str("name")?.takeIf { it.isNotBlank() } ?: return null
        val quarterList = (res.arr("quarterList") ?: EmptyJsonArray)
            .mapNotNull { it.asStr?.takeIf { s -> s.isNotBlank() } }
        val points = (res.arr("pointsList") ?: EmptyJsonArray).mapNotNull { el ->
            if (!el.isObj) return@mapNotNull null
            val o = el.obj
            val x = o.double_("x") ?: return@mapNotNull null
            val y = o.double_("y") ?: return@mapNotNull null
            PlayerShotPoint(
                quarter = o.str("quarter") ?: "",
                x = x,
                y = y,
                made = (o.int_("points") ?: 0) > 0
            )
        }
        val quarterStats = (res.arr("quarterStatsList") ?: EmptyJsonArray).mapNotNull { el ->
            if (!el.isObj) return@mapNotNull null
            val o = el.obj
            val fgm = o.int_("fgm") ?: 0
            val fga = o.int_("fga") ?: 0
            val tpm = o.int_("tpm") ?: 0
            val tpa = o.int_("tpa") ?: 0
            val rawTwopm = o.int_("twopm") ?: 0
            val rawTwopa = o.int_("twopa") ?: 0
            val twopa = if (rawTwopa > 0) rawTwopa else (fga - tpa).coerceAtLeast(0)
            val twopm = if (rawTwopa > 0) rawTwopm else (fgm - tpm).coerceAtLeast(0)
            PlayerQuarterStat(
                quarter = o.str("quarter") ?: "0",
                min = o.int_("min") ?: 0,
                pts = o.int_("pts") ?: 0,
                reb = o.int_("reb") ?: 0,
                ast = o.int_("asts") ?: 0,
                stl = o.int_("stl") ?: 0,
                blk = o.int_("blk") ?: 0,
                pf = o.int_("pf") ?: 0,
                to = o.int_("to") ?: 0,
                fgm = fgm,
                fga = fga,
                fgp = o.str("fgp")?.takeIf { it.isNotBlank() } ?: "-",
                twopm = twopm,
                twopa = twopa,
                tpm = tpm,
                tpa = tpa,
                ftm = o.int_("ftm") ?: 0,
                fta = o.int_("fta") ?: 0,
                jump = o.int_("jump") ?: 0,
                jumpa = o.int_("jumpa") ?: 0,
                dunk = o.int_("dunk") ?: 0,
                dunka = o.int_("dunka") ?: 0,
                layup = o.int_("layup") ?: 0,
                layupa = o.int_("layupa") ?: 0,
                tip = o.int_("tip") ?: 0,
                tipa = o.int_("tipa") ?: 0,
                hook = o.int_("hook") ?: 0,
                hooka = o.int_("hooka") ?: 0,
                other = o.int_("other") ?: 0,
                othera = o.int_("othera") ?: 0
            )
        }
        return PlayerMatchShotData(
            matchId = matchId,
            playerId = res.str("playerId") ?: playerId,
            name = name,
            alias = res.str("alias")?.takeIf { it.isNotBlank() } ?: name,
            avatar = res.str("logoUrl") ?: "",
            teamName = res.str("teamName") ?: "",
            position = res.str("position") ?: "",
            shirtNumber = res.str("shirtNumber") ?: "",
            leagueType = res.str("leagueType") ?: "NBA",
            matchTime = res.str("matchTime") ?: "",
            homeTeamName = res.str("homeTeamName") ?: "",
            awayTeamName = res.str("awayTeamName") ?: "",
            homeScore = res.str("homeScore")?.takeIf { it != "null" } ?: "",
            awayScore = res.str("awayScore")?.takeIf { it != "null" } ?: "",
            homeFrontTeam = res.bool_("homeFrontTeam") ?: false,
            teamDayColor = res.str("teamDayColor") ?: "",
            teamNightColor = res.str("teamNightColor") ?: "",
            quarterList = quarterList,
            points = points,
            quarterStats = quarterStats
        )
    }

    private data class RosterComments(val hotCommentsById: Map<String, String>)

    private suspend fun fetchRosterScoreComments(matchId: String, teamId: String): RosterComments {
        val body = fetch(
            "$BASKETBALL_API/teamMatchRosterScoreStats?matchId=$matchId&teamId=$teamId",
            "https://m.hupu.com/"
        )
        val result = parseJsonObject(body).obj("result") ?: return RosterComments(emptyMap())
        val map = linkedMapOf<String, String>()
        fun collect(arr: JsonArray?) {
            (arr ?: return).forEach { el ->
                if (!el.isObj) return@forEach
                val o = el.obj
                val comment = o.obj("comment")?.str("commentContent")?.trim().orEmpty()
                if (comment.isEmpty()) return@forEach
                val id = o.str("playerOrStaffId") ?: o.obj("stats")?.str("playerId") ?: o.obj("stats")?.str("staffId")
                val name = o.obj("stats")?.str("name")
                if (!id.isNullOrBlank()) map[id] = comment
                if (!name.isNullOrBlank()) map[name] = comment
            }
        }
        collect(result.arr("players"))
        collect(result.arr("staffs"))
        return RosterComments(map)
    }

    private fun parseBasketballPlayers(
        arr: JsonArray?,
        hotComments: Map<String, String>,
        scoreByItemId: Map<String, ScoredItem>,
        scoreByName: Map<String, ScoredItem>
    ): List<BasketballPlayerBoxScore> {
        if (arr == null) return emptyList()
        return arr.mapNotNull { el ->
            if (!el.isObj) return@mapNotNull null
            val o = el.obj
            val playerId = o.str("playerId") ?: return@mapNotNull null
            val name = o.str("name") ?: return@mapNotNull null
            // 虎扑 playerMatchStats 末尾会附带「xxx总计」与「命中率」汇总行（playerId 带 -team-），排除出球员列表
            if (playerId.contains("-team-") || name == "命中率" || name.endsWith("总计")) {
                return@mapNotNull null
            }
            val linked = scoreByItemId[playerId] ?: scoreByName[name]
            val scoreAvg = o.double_("userScoreAvg")
                ?: linked?.score
                ?: 0.0
            val scoreCount = o.int_("userScoreCount")
                ?: linked?.scoreCount
                ?: 0
            BasketballPlayerBoxScore(
                playerId = playerId,
                teamId = o.str("teamId") ?: "",
                name = name,
                alias = o.str("alias")?.takeIf { it.isNotBlank() } ?: name,
                number = o.str("number") ?: "",
                position = o.str("position") ?: "",
                avatar = o.str("logoUrl")?.takeIf { it.isNotBlank() }
                    ?: o.str("photo")?.takeIf { it.isNotBlank() }
                    ?: linked?.avatar
                    ?: "",
                starter = (o.int_("starter") ?: 0) == 1,
                onCourt = (o.int_("onCourt") ?: 0) == 1,
                dnp = (o.int_("dnp") ?: 0) == 1,
                mins = o.str("mins") ?: "0",
                pts = o.int_("pts") ?: 0,
                reb = o.int_("reb") ?: 0,
                ast = o.int_("asts") ?: 0,
                stl = o.int_("stl") ?: 0,
                blk = o.int_("blk") ?: 0,
                to = o.int_("to") ?: 0,
                pf = o.int_("pf") ?: 0,
                oreb = o.int_("oreb") ?: 0,
                dreb = o.int_("dreb") ?: 0,
                fg = o.str("twoPoints") ?: "-",
                fgPct = o.str("fgp") ?: "-",
                threePt = o.str("threePoints") ?: "-",
                threePct = o.str("tpp") ?: "-",
                ft = o.str("ft") ?: "-",
                ftPct = o.str("ftp") ?: "-",
                plusMinus = o.str("plusMinus") ?: "0",
                efgPct = o.str("efgp") ?: "-",
                tsPct = o.str("tsp") ?: "-",
                scoreAvg = scoreAvg,
                scoreCount = scoreCount,
                hotComment = hotComments[playerId] ?: hotComments[name] ?: "",
                scoreBizType = linked?.bizType ?: "",
                scoreBizNo = linked?.bizNo ?: ""
            )
        }
    }

    private data class NbaQuarterTable(
        val labels: List<String>,
        val scoresByTeam: Map<String, List<String>>
    ) {
        operator fun get(teamName: String): List<String>? {
            scoresByTeam[teamName]?.let { return it }
            return scoresByTeam.entries.firstOrNull { (k, _) ->
                k.isNotEmpty() && (teamName.contains(k) || k.contains(teamName))
            }?.value
        }
    }

    private suspend fun fetchNbaQuarterScore(date: String, sides: List<MatchSide>): NbaQuarterTable? {
        if (!Regex("""\d{4}-\d{2}-\d{2}""").matches(date)) return null
        val html = fetch("https://nba.hupu.com/games/$date", "https://nba.hupu.com/", DESKTOP_UA)
        val doc = Ksoup.parse(html)
        val sideNames = sides.map { it.name }.filter { it.isNotEmpty() }
        for (table in doc.select("table")) {
            val rows = table.select("tr").map { tr ->
                tr.select("th,td").map { it.text().trim() }
            }
            if (rows.size < 3) continue
            val header = rows[0]
            if (header.size < 5 || !header.contains("一") || !header.contains("总分")) continue
            val labels = header.drop(1)
            val map = linkedMapOf<String, List<String>>()
            for (r in rows.drop(1)) {
                if (r.size >= labels.size + 1 && r[0].isNotEmpty()) {
                    map[r[0]] = r.drop(1).take(labels.size)
                }
            }
            val matchesThisGame = sideNames.isEmpty() || sideNames.all { sn ->
                map.keys.any { k -> k == sn || k.contains(sn) || sn.contains(k) }
            }
            if (matchesThisGame && map.size >= 2) {
                return NbaQuarterTable(labels, map)
            }
        }
        return null
    }

    // ── 足球官方详情 / 球队统计 / 首发替补阵容 / 战报 ──────────────────────────

    private suspend fun fetchFootballMatchInfo(matchId: String): JsonObject? {
        val body = fetch("$FOOTBALL_API/match/info?matchId=$matchId", "https://m.hupu.com/")
        return parseJsonObject(body).obj("result")
    }

    private suspend fun fetchFootballTeamStats(matchId: String): List<MatchTeamStat> {
        val body = fetch("$FOOTBALL_API/match/teamMatchStats?matchId=$matchId", "https://m.hupu.com/")
        val list = parseJsonObject(body).obj("result")?.arr("itemList") ?: return emptyList()
        return list.mapNotNull { el ->
            if (!el.isObj) return@mapNotNull null
            val o = el.obj
            val name = o.str("name")?.trim() ?: return@mapNotNull null
            val hStr = o.str("homeVal") ?: "0"
            val aStr = o.str("awayVal") ?: "0"
            MatchTeamStat(
                type = o.str("statsId") ?: name,
                name = name,
                home = hStr,
                away = aStr,
                homeVal = hStr.removeSuffix("%").toDoubleOrNull() ?: 0.0,
                awayVal = aStr.removeSuffix("%").toDoubleOrNull() ?: 0.0
            )
        }
    }

    private suspend fun fetchFootballLineup(matchId: String): JsonObject? {
        val body = fetch("$FOOTBALL_API/match/matchLineup?matchId=$matchId", "https://m.hupu.com/")
        return parseJsonObject(body).obj("result")
    }

    private fun parseFootballLineup(
        dto: JsonObject,
        teamId: String,
        teamName: String,
        scoreByItemId: Map<String, ScoredItem>,
        scoreByName: Map<String, ScoredItem>
    ): FootballTeamLineup {
        fun parseList(arr: JsonArray?, starter: Boolean): List<FootballLineupPlayer> =
            (arr ?: EmptyJsonArray).mapNotNull { el ->
                if (!el.isObj) return@mapNotNull null
                val item = el.obj
                val p = item.obj("playerDTO") ?: return@mapNotNull null
                val pid = p.str("playerId") ?: p.str("newId") ?: ""
                val name = p.str("name") ?: return@mapNotNull null
                val linked = scoreByItemId[pid] ?: scoreByName[name]
                val events = (item.arr("eventList") ?: EmptyJsonArray).mapNotNull { evEl ->
                    if (!evEl.isObj) return@mapNotNull null
                    val ev = evEl.obj
                    val min = ev.int_("timeMin")?.let { "${it}'" } ?: ""
                    when (ev.str("eventCode")) {
                        "GOAL", "PENALTY_GOAL" -> "⚽ $min"
                        "OWN_GOAL" -> "⚽(乌龙) $min"
                        "ASSIST" -> "👟 $min"
                        "YELLOW_CARD" -> "🟨 $min"
                        "RED_CARD", "YELLOW_RED_CARD" -> "🟥 $min"
                        "SUBSTITUTION_IN" -> "⬆️ $min"
                        "SUBSTITUTION_OUT" -> "⬇️ $min"
                        else -> null
                    }
                }
                FootballLineupPlayer(
                    playerId = pid,
                    name = name,
                    avatar = p.str("avatar") ?: "",
                    number = item.str("shirtNumber") ?: p.str("shirtNumber") ?: "",
                    position = item.str("position")?.takeIf { it.isNotBlank() } ?: p.str("position") ?: "",
                    starter = starter,
                    rating = item.str("rating")?.takeIf { it.isNotBlank() && it != "0" && it != "0.0" } ?: "",
                    events = events,
                    scoreBizType = linked?.bizType ?: "",
                    scoreBizNo = linked?.bizNo ?: ""
                )
            }

        return FootballTeamLineup(
            teamId = teamId,
            teamName = teamName,
            formation = dto.str("formation") ?: "",
            starters = parseList(dto.arr("starterList"), starter = true),
            subs = parseList(dto.arr("substituteList"), starter = false)
        )
    }

    private suspend fun fetchMatchBattleReport(matchId: String): MatchBattleReport? {
        for (relType in listOf("BATTLE_REPORT", "HALF_BATTLE_REPORT")) {
            val body = fetch(
                "$BASKETBALL_API/news/battleReport?relationId=$matchId&relationType=$relType",
                "https://m.hupu.com/"
            )
            val result = parseJsonObject(body).obj("result") ?: continue
            val summary = result.str("beginContent")?.trim() ?: ""
            val events = buildList {
                fun addEvents(arr: JsonArray?, isKey: Boolean) {
                    (arr ?: return).forEach { el ->
                        if (!el.isObj) return@forEach
                        val e = el.obj
                        val title = e.str("title")?.trim().orEmpty()
                        if (title.isEmpty()) return@forEach
                        val gifs = (e.arr("gifImgs") ?: EmptyJsonArray)
                            .mapNotNull { it.asStr?.takeIf { u -> u.startsWith("http") } }
                        add(
                            MatchBattleEvent(
                                time = e.str("eventTimeStr") ?: "",
                                title = title,
                                eventCode = e.str("eventCode") ?: "",
                                gifs = gifs,
                                isKey = isKey
                            )
                        )
                    }
                }
                addEvents(result.arr("keyEvent"), isKey = true)
                addEvents(result.arr("normalEvent"), isKey = false)
            }
            val lineupText = result.str("teamLineup")?.trim() ?: ""
            if (summary.isNotEmpty() || events.isNotEmpty() || lineupText.isNotEmpty()) {
                return MatchBattleReport(summary = summary, events = events, lineupText = lineupText)
            }
        }
        return null
    }

    // ── 评分树节点解析（支持从 scoreItemInfo 或直接从 matchId 解析） ───────────

    private suspend fun resolveBasketballScoreMatchNode(match: MatchItem): Pair<String, String> {
        if (match.hasScore) return resolveMatchNode(match.scoreBizType, match.scoreBizNo)
        val league = if (match.competition.contains("CBA", ignoreCase = true) || match.liveRoomLink.contains("type=cba")) {
            "cba"
        } else {
            "nba"
        }
        val url = "https://m.hupu.com/$league/live/${match.matchId}"
        return try {
            val resp = client.head(url) { header("User-Agent", MOBILE_UA) }
            val params = resp.request.url.parameters
            val bt = params["outBizType"]
            val bn = params["outBizNo"]
            if (!bt.isNullOrBlank() && !bn.isNullOrBlank()) bt to bn else "" to ""
        } catch (_: Exception) {
            "" to ""
        }
    }

    private suspend fun resolveFootballScoreMatchNode(match: MatchItem): Pair<String, String> {
        if (match.hasScore) return resolveMatchNode(match.scoreBizType, match.scoreBizNo)
        return try {
            val body = fetch("$FOOTBALL_API/match/queryMatchDetailScoreUrl?matchId=${match.matchId}", "https://m.hupu.com/")
            val targetUrl = parseJsonObject(body).str("result") ?: return "" to ""
            val bt = queryParam(targetUrl, "outBizType")
            val bn = queryParam(targetUrl, "outBizNo")
            if (bt.isNotEmpty() && bn.isNotEmpty()) bt to bn else "" to ""
        } catch (_: Exception) {
            "" to ""
        }
    }

    private fun queryParam(url: String, name: String): String {
        val qs = url.substringAfter('?', "")
        if (qs.isEmpty()) return ""
        return qs.split('&')
            .firstOrNull { it.startsWith("$name=") }
            ?.substringAfter('=')
            .orEmpty()
    }

    /**
     * 拉取整场比赛的评分榜（含球队分组与多运动数据摘要）。
     * @param itemBizType/[itemBizNo] 取自赛程的 scoreOutBizType / scoreOutBizNo（条目级或比赛级）
     */
    @Throws(Exception::class)
    suspend fun fetchScoreBoard(itemBizType: String, itemBizNo: String): MatchScoreBoard {
        val (matchType, matchNo) = resolveMatchNode(itemBizType, itemBizNo)
        return fetchScoreBoardByMatchNode(matchType, matchNo)
    }

    private suspend fun fetchScoreBoardByMatchNode(matchType: String, matchNo: String): MatchScoreBoard = coroutineScope {
        val nodesDeferred = async {
            fetch(
                "$SCORE_API/getCurAndSubNodeByBizKey" +
                    "?outBizType=$matchType&outBizNo=$matchNo&relation=CHILD&page=1&pageSize=100",
                "https://m.hupu.com/"
            )
        }
        val groupsDeferred = async {
            runCatching {
                fetch(
                    "$SCORE_API/getSubGroups?outBizType=$matchType&outBizNo=$matchNo",
                    "https://m.hupu.com/"
                )
            }.getOrNull()
        }

        val body = nodesDeferred.await()
        val data = parseJsonObject(body).obj("data")
            ?: return@coroutineScope MatchScoreBoard("", "", emptyList(), matchType, matchNo)
        val selfNode = data.obj("self")?.obj("node")
        val title = selfNode?.str("name") ?: ""
        val raters = selfNode?.long_("summedScorePersonCount") ?: 0L

        val groups = parseSubGroups(groupsDeferred.await())

        val list = data.obj("pageResult")?.arr("data") ?: EmptyJsonArray
        val items = list.mapNotNull { el ->
            val node = el.obj.obj("node") ?: return@mapNotNull null
            val info = node.obj("infoJson")
            val score = node.str("scoreAvg")?.toDoubleOrNull() ?: 0.0
            val count = node.int_("scorePersonCount") ?: 0
            if (score <= 0.0 && count == 0) return@mapNotNull null
            ScoredItem(
                bizType = node.str("bizType") ?: "",
                bizNo = node.str("bizId") ?: "",
                name = node.str("name") ?: "",
                avatar = node.arr("image")?.firstOrNull()?.asStr ?: "",
                teamLogo = info?.firstOf("teamLogo") ?: "",
                score = score,
                scoreCount = count,
                commentCount = node.int_("commentCount") ?: 0,
                stats = info?.let { buildStats(it) } ?: "",
                label = info?.labelText() ?: "",
                itemId = info?.firstOf("itemId") ?: "",
                teamId = info?.firstOf("teamId") ?: "",
                roleType = info?.firstOf("type") ?: ""
            )
        }.sortedByDescending { it.scoreCount }

        MatchScoreBoard(
            title = title,
            raterText = if (raters > 0) "${formatCount(raters)}人参与评分" else "",
            items = items,
            matchBizType = matchType,
            matchBizNo = matchNo,
            groups = groups
        )
    }

    private fun parseSubGroups(raw: String?): List<ScoreTeamGroup> {
        if (raw.isNullOrBlank()) return emptyList()
        val arr = runCatching { parseJsonObject(raw).arr("data") }.getOrNull() ?: return emptyList()
        return arr.mapNotNull { el ->
            if (!el.isObj) return@mapNotNull null
            val o = el.obj
            val name = o.str("groupName")?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
            val attrs = o.arr("groupAttributes") ?: EmptyJsonArray
            var logo = ""
            var teamId = ""
            attrs.forEach { aEl ->
                if (!aEl.isObj) return@forEach
                val a = aEl.obj
                when (a.str("attributeKey")) {
                    "logo" -> logo = a.str("attributeValue") ?: ""
                    "teamId" -> teamId = a.str("attributeValue") ?: ""
                }
            }
            ScoreTeamGroup(
                groupId = o.long_("groupId") ?: 0L,
                name = name,
                logo = logo,
                teamId = teamId
            )
        }
    }

    // ── 首页「今日比分」横条 + 点击反查 MatchItem ───────────────────────────────

    /**
     * 抓 www.hupu.com 首页里内联的 `cardDataList`。
     */
    @Throws(Exception::class)
    suspend fun fetchHomeMatches(limit: Int = 30): List<HomeMatch> {
        val html = fetch("https://www.hupu.com/", "https://www.hupu.com/", DESKTOP_UA)
        val json = extractJsonArray(html, "\"cardDataList\":") ?: return emptyList()
        val all = HupuJson.parseToJsonElement(json).let { it as? JsonArray ?: return emptyList() }
            .mapNotNull { el ->
                val o = el as? JsonObject ?: return@mapNotNull null
                val home = o.str("homeTeamName") ?: return@mapNotNull null
                HomeMatch(
                    leagueType = o.str("leagueType") ?: "",
                    status = o.str("matchStatusChinese") ?: "",
                    desc = o.str("desc") ?: "",
                    matchTime = o.str("matchTime") ?: "",
                    homeName = home,
                    awayName = o.str("awayTeamName") ?: "",
                    homeLogo = o.str("homeTeamLogo") ?: "",
                    awayLogo = o.str("awayTeamLogo") ?: "",
                    homeScore = o.str("homeScore") ?: "",
                    awayScore = o.str("awayScore") ?: ""
                )
            }
            .sortedBy { it.matchTime }
        if (all.isEmpty()) return emptyList()

        val today = Clock.System.now().toLocalDateTime(TimeZone.currentSystemDefault()).date
        val window = setOf(
            today.minus(1, DateTimeUnit.DAY).toString(),
            today.toString(),
            today.plus(1, DateTimeUnit.DAY).toString()
        )
        val near = all.filter { it.date in window }
        if (near.isNotEmpty()) return near.take(limit)

        val todayStr = today.toString()
        return all.sortedBy { d(it.date, todayStr) }.take(limit).sortedBy { it.matchTime }
    }

    /**
     * 将首页「今日比分」里点击的 [HomeMatch] 反查匹配为赛程里的 [MatchItem]（带 matchId / scoreBizKey），
     * 让首页比分条可以直接点进完整的比赛详情 / BoxScore / 评分页。
     */
    @Throws(Exception::class)
    suspend fun resolveHomeMatch(homeMatch: HomeMatch): MatchItem? {
        val tag = guessMatchTag(homeMatch.leagueType) ?: return null
        val cached = scheduleCache[tag]?.takeIf { nowMillis() - it.first < 120_000L }?.second
        val schedule = cached ?: runCatching { fetchSchedule(tag) }.getOrNull() ?: return null

        val allMatches = schedule.days.flatMap { day -> day.matches.map { day.date to it } }
        val candidates = allMatches.filter { (_, m) ->
            val names = m.sides.map { it.name }
            names.any { teamNamesMatch(it, homeMatch.homeName) } &&
                names.any { teamNamesMatch(it, homeMatch.awayName) }
        }
        if (candidates.isEmpty()) return null
        val targetDate = homeMatch.date
        return candidates.minByOrNull { (dayDate, _) -> d(dayDate, targetDate) }?.second
    }

    private fun guessMatchTag(leagueType: String): MatchTag? {
        val u = leagueType.uppercase()
        return when {
            u.contains("WNBA") -> MatchTag.WNBA
            u.contains("NBA") -> MatchTag.NBA
            u.contains("CUBA") || u.contains("CUBAL") -> MatchTag.CUBA
            u.contains("CBA") -> MatchTag.CBA
            leagueType.contains("英超") -> MatchTag.EPL
            leagueType.contains("欧冠") -> MatchTag.UCL
            leagueType.contains("世界杯") -> MatchTag.WORLD_CUP
            leagueType.contains("亚洲杯") -> MatchTag.ASIA_CUP
            u.contains("LPL") -> MatchTag.LPL
            u.contains("LCK") -> MatchTag.LCK
            u.contains("LOL") || leagueType.contains("英雄联盟") -> MatchTag.LOL
            u.contains("KPL") || leagueType.contains("王者") -> MatchTag.KOG
            leagueType.contains("无畏契约") || u.contains("VALORANT") -> MatchTag.VAL
            u.contains("CS2") -> MatchTag.CS2
            u.contains("PUBG") || leagueType.contains("绝地") -> MatchTag.PUBG
            leagueType.contains("网球") || u.contains("ATP") || u.contains("WTA") -> MatchTag.TENNIS
            else -> null
        }
    }

    private fun teamNamesMatch(a: String, b: String): Boolean {
        val x = a.trim()
        val y = b.trim()
        if (x.isEmpty() || y.isEmpty()) return false
        return x == y || x.contains(y) || y.contains(x)
    }

    /** 粗略的日期距离：按字符串比较足够用于排序取「最近」 */
    private fun d(a: String, b: String): Int {
        val x = a.replace("-", "").toIntOrNull() ?: return Int.MAX_VALUE
        val y = b.replace("-", "").toIntOrNull() ?: return Int.MAX_VALUE
        return abs(x - y)
    }

    /** 从 HTML 里按方括号配对截出 `key` 后面的那个 JSON 数组 */
    private fun extractJsonArray(html: String, key: String): String? {
        val at = html.indexOf(key).takeIf { it >= 0 } ?: return null
        val start = html.indexOf('[', at).takeIf { it >= 0 } ?: return null
        var depth = 0
        var inStr = false
        var esc = false
        for (i in start until html.length) {
            val c = html[i]
            if (inStr) {
                when {
                    esc -> esc = false
                    c == '\\' -> esc = true
                    c == '"' -> inStr = false
                }
                continue
            }
            when (c) {
                '"' -> inStr = true
                '[', '{' -> depth++
                ']', '}' -> {
                    depth--
                    if (depth == 0) return html.substring(start, i + 1)
                }
            }
        }
        return null
    }

    /** 条目节点 → 所属比赛节点；拿不到就退回条目本身 */
    private suspend fun resolveMatchNode(bizType: String, bizNo: String): Pair<String, String> {
        if (bizType.endsWith("_match") || bizType.endsWith("_bo") || bizType.endsWith("_first")) {
            return bizType to bizNo
        }
        return try {
            val body = fetch(
                "$SCORE_API/getSelfByBizKey?outBizType=$bizType&outBizNo=$bizNo",
                "https://m.hupu.com/"
            )
            val links = parseJsonObject(body).obj("data")?.arr("linkNodes") ?: EmptyJsonArray
            val parent = links.map { it.obj }
                .firstOrNull { it.str("target") == "PARENT" }
                ?.obj("outBizKey")
            val t = parent?.str("outBizType")
            val n = parent?.str("outBizNo")
            if (t != null && n != null) t to n else bizType to bizNo
        } catch (_: Exception) {
            bizType to bizNo
        }
    }

    // ── infoJson 里所有值都是字符串数组，取第一个 ────────────────────────────

    private fun JsonObject.firstOf(key: String): String? =
        (this[key] as? JsonArray)?.firstOrNull()?.asStr?.takeIf { it.isNotBlank() && it != "null" }

    private fun JsonObject.labelText(): String =
        ((this["playerLabel"] as? JsonArray)?.firstOrNull() as? JsonObject)?.str("text") ?: ""

    /**
     * 按运动类型拼出简洁的数据摘要：
     * - 篮球：29分 13板 3助 2帽 · -14 · 34:17
     * - 足球：⚽1 👟1 · ⬆️46'
     * - 电竞：9/2/6 · 第3局
     * - 综合体育：直接取 desc（如「30分11板0助1断2帽」）
     */
    private fun buildStats(info: JsonObject): String {
        // 1. 篮球
        val bball = buildList {
            info.firstOf("pts")?.let { add("${it}分") }
            info.firstOf("reb")?.let { add("${it}板") }
            info.firstOf("ast")?.let { add("${it}助") }
            info.firstOf("stl")?.takeIf { it != "0" }?.let { add("${it}断") }
            info.firstOf("blk")?.takeIf { it != "0" }?.let { add("${it}帽") }
        }
        if (bball.isNotEmpty() || info.firstOf("minutes") != null) {
            val tail = buildList {
                info.firstOf("plusMinus")?.let { pm ->
                    val signed = if (!pm.startsWith("-") && !pm.startsWith("+") && pm != "0") "+$pm" else pm
                    add("正负 $signed")
                }
                info.firstOf("minutes")?.let { add(it) }
            }
            return (listOf(bball.joinToString(" ")).filter { it.isNotEmpty() } + tail).joinToString(" · ")
        }

        // 2. 足球
        val fb = buildList {
            info.firstOf("goal")?.takeIf { it != "0" }?.let { add("⚽$it") }
            info.firstOf("assist")?.takeIf { it != "0" }?.let { add("👟$it") }
            info.firstOf("yellowCard")?.takeIf { it != "0" }?.let { add("🟨$it") }
            info.firstOf("redCard")?.takeIf { it != "0" }?.let { add("🟥$it") }
            info.firstOf("substitutionIn")?.let { add("⬆️$it") }
            info.firstOf("substitutionOut")?.let { add("⬇️$it") }
        }
        if (fb.isNotEmpty()) return fb.joinToString(" ")

        // 3. 电竞（LOL / KOG）
        val k = info.firstOf("killCount")
        val d = info.firstOf("deathCount")
        val a = info.firstOf("assistCount")
        if (k != null && d != null && a != null) {
            val bo = info.firstOf("lol_bo")
            return if (bo != null) "KDA $k/$d/$a · $bo" else "KDA $k/$d/$a"
        }

        // 4. 综合体育
        return info.firstOf("desc") ?: ""
    }

    private fun formatCount(n: Long): String = when {
        n >= 10_000 -> "${(n / 1000) / 10.0}万"
        else -> n.toString()
    }

    // ── 打分 / 评论（需要登录）──────────────────────────────────────────────

    /** 拉取单个评分条目的详情（带登录态时会回显自己的打分 userScore） */
    @Throws(Exception::class)
    suspend fun fetchItemDetail(bizType: String, bizNo: String): ScoreItemDetail {
        val body = authGet("$SCORE_API/getSelfByBizKey?outBizType=$bizType&outBizNo=$bizNo")
        val node = parseJsonObject(body).obj("data")?.obj("detail")
            ?: return ScoreItemDetail(bizType, bizNo, "", "", "", "", "", 0.0, 0, 0, 0, false, false)
        val info = node.obj("infoJson")
        return ScoreItemDetail(
            bizType = bizType,
            bizNo = bizNo,
            name = node.str("name") ?: "",
            avatar = node.arr("image")?.firstOrNull()?.asStr ?: "",
            teamLogo = info?.firstOf("teamLogo") ?: "",
            stats = info?.let { buildStats(it) } ?: "",
            label = info?.labelText() ?: "",
            scoreAvg = node.str("scoreAvg")?.toDoubleOrNull() ?: 0.0,
            scoreCount = node.int_("scorePersonCount") ?: 0,
            commentCount = node.int_("commentCount") ?: 0,
            myScore = node.int_("userScore") ?: 0,
            canScore = node.bool_("canScore") ?: false,
            canComment = node.bool_("canComment") ?: false
        )
    }

    /** 打分。score 为 1~10 的整数（界面是五星，每星 2 分）。成功返回 null，失败返回提示文案 */
    @Throws(Exception::class)
    suspend fun saveScore(bizType: String, bizNo: String, score: Int): String? {
        val body = buildJsonObject {
            put("outBizKey", buildJsonObject {
                put("outBizType", bizType)
                put("outBizNo", bizNo)
            })
            put("score", score)
            put("source", "")
        }.toString()
        return writeWithVersionHealing("/bpl/score/save", body, SCORE_WRITE_VERSION)
    }

    /** 取消自己的打分。成功返回 null */
    @Throws(Exception::class)
    suspend fun deleteScore(bizType: String, bizNo: String): String? {
        val body = buildJsonObject {
            put("outBizType", bizType)
            put("outBizNo", bizNo)
            put("type", "score")
        }.toString()
        return writeWithVersionHealing("/bpl/user/record/comment/delete", body, BASE_WRITE_VERSION)
    }

    /**
     * 发评论或回复。
     */
    @Throws(Exception::class)
    suspend fun publishComment(
        bizType: String,
        bizNo: String,
        content: String,
        parentCommentId: String = "",
        subjectId: String = ""
    ): String? {
        val body = buildJsonObject {
            put("content", content)
            put("outBizKey", buildJsonObject {
                put("outBizType", bizType)
                put("outBizNo", bizNo)
            })
            put("subjectId", subjectId)
            put("source", "m")
            if (parentCommentId.isNotEmpty()) put("parentCommentId", parentCommentId)
        }.toString()
        return writeWithVersionHealing("/bpl/comment/m/publish", body, BASE_WRITE_VERSION)
    }

    /** 点亮 / 取消点亮评论。[subjectId] 取自评论自身的 commentKey.subjectId */
    @Throws(Exception::class)
    suspend fun lightComment(subjectId: String, commentId: String, on: Boolean): String? {
        val body = buildJsonObject {
            put("commentKey", buildJsonObject {
                put("subjectId", subjectId)
                put("commentId", commentId)
            })
        }.toString()
        val path = if (on) "/bpl/comment/light" else "/bpl/comment/cancelLight"
        return writeWithVersionHealing(path, body, BASE_WRITE_VERSION)
    }

    /**
     * 「最亮」评论（网页版评分页顶上那一组，约 50 条），按点亮数从高到低。不分页。
     * 列表接口本身没有按热度排的参数（网页的「最亮」排序要登录），所以热度排序先放这一组，再接按时间的列表。
     */
    @Throws(Exception::class)
    suspend fun fetchHottestComments(bizType: String, bizNo: String): List<ScoreComment> {
        val body = authGet(
            "$COMMENT_API/list/primarySingleRow/hottest?outBizType=$bizType&outBizNo=$bizNo&clientCode=&cid="
        )
        val list = parseJsonObject(body).arr("data") ?: return emptyList()
        return list.mapNotNull { parseComment(it.obj) }.sortedByDescending { it.lightCount }
    }

    /** 拉取评论列表。[cursor] 传上一页返回的 cursor 继续翻页；[earliest] 为按时间正序 */
    @Throws(Exception::class)
    suspend fun fetchComments(
        bizType: String,
        bizNo: String,
        cursor: Long = 0L,
        earliest: Boolean = false
    ): ScoreCommentPage {
        val queryType = if (earliest) "earliest" else "latest"
        val order = if (earliest) "asc" else "desc"
        val publishTime = when {
            cursor > 0 -> cursor
            earliest -> 0L
            else -> nowMillis()
        }
        val body = authGet(
            "$COMMENT_API/list/primarySingleRow" +
                "?outBizType=$bizType&outBizNo=$bizNo&order=$order&queryType=$queryType" +
                "&publishTime=$publishTime&page=1&pageSize=20&clientCode=&cid="
        )
        val data = parseJsonObject(body).obj("data")
            ?: return ScoreCommentPage(emptyList(), 0, 0, false)
        val comments = (data.arr("comments") ?: EmptyJsonArray).mapNotNull { parseComment(it.obj) }
        val next = data.obj("cursor")?.long_("publishTime") ?: 0L
        return ScoreCommentPage(
            comments = comments,
            totalCount = data.long_("commentCount") ?: 0L,
            cursor = next,
            hasMore = (data.bool_("hasMore") ?: (next > 0)) && comments.isNotEmpty()
        )
    }

    private fun parseComment(c: JsonObject): ScoreComment? {
        val id = c.str("commentId") ?: return null
        val content = c.str("commentContent") ?: ""
        val images = (c.arr("commentContentImages") ?: EmptyJsonArray).mapNotNull { el ->
            val a = el.obj
            if (a.str("commentContentType") != "IMAGE") return@mapNotNull null
            a.str("commentContent")?.takeIf { it.isNotBlank() && it != "null" }
        }
        if (content.isBlank() && images.isEmpty()) return null
        return ScoreComment(
            commentId = id,
            userName = c.str("commentUserName")?.ifEmpty { null } ?: "虎扑JR",
            userHead = c.str("commentUserHeadImg") ?: "",
            userId = c.str("commentUserId") ?: "",
            content = content,
            images = images,
            score = c.int_("score") ?: 0,
            lightCount = c.long_("lightCount") ?: 0L,
            date = c.str("commentDate") ?: "",
            ipLocation = c.str("ipLocation") ?: "",
            subCommentCount = c.int_("subCommentCount") ?: 0,
            parentCommentId = c.str("parentCommentId") ?: "",
            subjectId = c.obj("commentKey")?.str("subjectId")?.ifEmpty { null }
                ?: c.str("subjectId") ?: "",
            hasLight = c.bool_("hasLight") ?: false
        )
    }

    // ── 带登录态的请求 ──────────────────────────────────────────────────────

    private suspend fun authGet(url: String): String =
        client.get(url) {
            header("User-Agent", DESKTOP_UA)
            header("Accept", "application/json, text/plain, */*")
            header("Referer", "https://m.hupu.com/score/detail.html")
            val ck = cookieStorage.effectiveCookie
            if (ck.isNotEmpty()) header("Cookie", ck)
        }.bodyAsText()

    private suspend fun writeWithVersionHealing(path: String, body: String, base: String): String? {
        val start = healedVersion?.takeIf { compareVersions(it, base) >= 0 } ?: base
        val candidates = listOf(start) + versionLadder(start)
        var lastError: String? = null
        for (v in candidates) {
            val resp = try {
                postJson("https://games.mobileapi.hupu.com/1/$v/bplcommentapi$path", body)
            } catch (e: Exception) {
                return e.message ?: "网络异常，请稍后再试"
            }
            val root = try {
                parseJsonObject(resp)
            } catch (_: Exception) {
                return "返回内容无法解析"
            }
            val err = errorOf(root)
            if (err == null) {
                healedVersion = v
                return null
            }
            if (!isVersionTooOld(err)) return err
            lastError = err
        }
        return lastError ?: "操作失败"
    }

    private suspend fun postJson(url: String, body: String): String =
        client.post(url) {
            header("User-Agent", DESKTOP_UA)
            header("Referer", "https://m.hupu.com/score/detail.html")
            header("Origin", "https://m.hupu.com")
            contentType(ContentType.Application.Json)
            val ck = cookieStorage.effectiveCookie
            if (ck.isNotEmpty()) header("Cookie", ck)
            setBody(body)
        }.bodyAsText()

    private fun errorOf(root: JsonObject): String? {
        val code = root.int_("code") ?: -1
        if (code == 1 || code == 200) return null
        if (root.str("type") == "LOGIN" || code == 401) return "请先登录"
        return root.str("msg")?.ifEmpty { null }
            ?: root.str("message")?.ifEmpty { null }
            ?: "操作失败（code=$code）"
    }

    private fun isVersionTooOld(msg: String) =
        msg.contains("版本过旧") || msg.contains("升级到最新版本")

    private fun versionLadder(base: String): List<String> {
        val p = base.split(".")
        if (p.size != 3) return emptyList()
        val major = p[0].toIntOrNull() ?: return emptyList()
        val minor = p[1].toIntOrNull() ?: return emptyList()
        val patch = p[2]
        return buildList {
            for (i in 1..6) add("$major.${minor + i}.$patch")
            add("${major + 1}.$minor.$patch")
            add("${major + 2}.$minor.$patch")
        }
    }
}
