package com.hupux.data.model

/** 比赛的一方（球队 / 战队） */
data class MatchSide(
    val name: String,
    val logo: String,
    /** 比分；未开赛时为空 */
    val score: String,
    /** 系列赛大比分，形如 "[1]"；没有则为空 */
    val seriesScore: String,
    val memberId: String = ""
)

/** 赛程里的一场比赛 */
data class MatchItem(
    val matchId: String,
    /** COMPLETED / NOTSTARTED / PENDING / INPROGRESS */
    val status: String,
    val statusDesc: String,
    val startTimeMillis: Long,
    /** 赛事名，如「NBA常规赛」 */
    val competition: String,
    val sides: List<MatchSide>,
    val winnerMemberId: String,
    /** 如「67.2万人评分」 */
    val scoreCountText: String,
    // ── 当场最高分条目（虎扑在赛程卡片上展示的「评分」摘要）──
    val topScoreName: String,
    val topScoreNum: String,
    val topScoreComment: String,
    val topScoreLogo: String,
    /** 评分条目的业务键，用于拉取整场评分（basketball_item 等） */
    val scoreBizType: String,
    val scoreBizNo: String,
    /** 赛事大类：basketball / football / esports / common_match */
    val businessType: String = "",
    /** 子类：basketball / football / lol / kog / common_match */
    val subBusinessType: String = "",
    /** 原生直播间 schema（含 gdcId / league 等信息） */
    val liveRoomLink: String = "",
    /** 比赛日期 yyyy-MM-dd */
    val matchDate: String = ""
) {
    val hasScore: Boolean get() = scoreBizType.isNotEmpty() && scoreBizNo.isNotEmpty()
    val isFinished: Boolean get() = status == "COMPLETED" || status == "END"
    val isLive: Boolean get() = status == "INPROGRESS" || status == "LIVING" || status == "IN_PROGRESS"
    val isBasketball: Boolean
        get() = businessType == "basketball" ||
            subBusinessType == "basketball" ||
            liveRoomLink.contains("bball/live") ||
            competition.contains("NBA", ignoreCase = true) ||
            competition.contains("CBA", ignoreCase = true) ||
            competition.contains("WNBA", ignoreCase = true)
    val isFootball: Boolean
        get() = businessType == "football" ||
            subBusinessType == "football" ||
            liveRoomLink.contains("soccer")
    val gdcId: String
        get() {
            val idx = liveRoomLink.indexOf("gdcId=")
            if (idx < 0) return ""
            return liveRoomLink.substring(idx + 6).substringBefore('&')
        }
}

/** 按日期分组的赛程 */
data class MatchDay(
    /** 2026-06-04 */
    val date: String,
    /** 6月4日 周四；当天虎扑给的是「今天 周六」 */
    val label: String,
    val matches: List<MatchItem>
) {
    val isToday: Boolean get() = label.startsWith("今天")
}

/**
 * 一个分区的完整赛程。
 *
 * 赛程横跨整个赛季（英超实测 53 天、CBA 67 天），从几个月前一直排到几个月后，
 * 所以列表不能从头开始看——[anchorMatchId] 是虎扑自己给的定位锚点，
 * 指向「今天附近」那场比赛，界面进来就滚到它。
 */
data class MatchSchedule(
    val days: List<MatchDay>,
    /** 定位锚点的 matchId；"0" 或空表示没给 */
    val anchorMatchId: String
) {
    companion object {
        val Empty = MatchSchedule(emptyList(), "")
    }
}

/** 评分榜里的球队分组（来自 score_tree/getSubGroups） */
data class ScoreTeamGroup(
    val groupId: Long,
    val name: String,
    val logo: String,
    val teamId: String
)

/** 单个被评分的对象（球员 / 教练 / 裁判） */
data class ScoredItem(
    /** 评分对象自身的 bizKey，用于进入详情页打分/评论；为空表示不可进入 */
    val bizType: String,
    val bizNo: String,
    val name: String,
    val avatar: String,
    val teamLogo: String,
    val score: Double,
    val scoreCount: Int,
    val commentCount: Int,
    /** 技术统计摘要，如「30分 3篮板 2助攻 · 37:03」；没有则为空 */
    val stats: String,
    /** 虎扑给的标签，如「得分机器」 */
    val label: String,
    /** 对应球员/教练 ID（infoJson.itemId），用于和 BoxScore 互相关联 */
    val itemId: String = "",
    /** 所属球队 ID（infoJson.teamId），用于按主客队分组 */
    val teamId: String = "",
    /** 角色：player / coach / referee */
    val roleType: String = "",
    /** 当场热评摘要（来自 teamMatchRosterScoreStats） */
    val hotComment: String = ""
)

/** 一场比赛的评分榜 */
data class MatchScoreBoard(
    /** 如「马刺 95-105 尼克斯」 */
    val title: String,
    val raterText: String,
    val items: List<ScoredItem>,
    val matchBizType: String = "",
    val matchBizNo: String = "",
    val groups: List<ScoreTeamGroup> = emptyList()
)

/** 单节比分（NBA / CBA 等篮球比赛） */
data class MatchQuarterScore(
    val labels: List<String>,
    val awayScores: List<String>,
    val homeScores: List<String>
)

/** 比分走势图里的单节区间 */
data class ScoreTrendQuarter(
    val label: String,
    val start: Int,
    val end: Int
)

/** 比分走势图里的单次得分事件 */
data class ScoreTrendEvent(
    /** 全场累计秒数（1..2880+） */
    val time: Int,
    /** 如「第1节」 */
    val quarter: String,
    val homeScore: Int,
    val awayScore: Int,
    /** 如「巴迪-希尔德投中三分跳投（杰伦-史密斯助攻）」 */
    val event: String
)

/** 完整比分走势折线图数据（来自 basketballapi/teamMatchScoreTrendStats） */
data class MatchScoreTrend(
    val xMax: Int,
    val yMax: Int,
    val yInterval: Int,
    val quarters: List<ScoreTrendQuarter>,
    val events: List<ScoreTrendEvent>,
    val homeColor: String = "",
    val awayColor: String = ""
)

/** 单个投篮出手点（基于虎扑 690x646 半场坐标系） */
data class PlayerShotPoint(
    val quarter: String,
    val x: Double,
    val y: Double,
    val made: Boolean
)

/** 球员按节/全场的详细投篮与技术统计（quarter == "0" 代表全场） */
data class PlayerQuarterStat(
    val quarter: String,
    val min: Int,
    val pts: Int,
    val reb: Int,
    val ast: Int,
    val stl: Int,
    val blk: Int,
    val pf: Int,
    val to: Int,
    val fgm: Int,
    val fga: Int,
    val fgp: String,
    val twopm: Int,
    val twopa: Int,
    val tpm: Int,
    val tpa: Int,
    val ftm: Int,
    val fta: Int,
    val jump: Int,
    val jumpa: Int,
    val dunk: Int,
    val dunka: Int,
    val layup: Int,
    val layupa: Int,
    val tip: Int,
    val tipa: Int,
    val hook: Int,
    val hooka: Int,
    val other: Int,
    val othera: Int
)

/** 球员单场数据与投篮分布弹窗数据（来自 basketballapi/playerMatchShootPointsStats） */
data class PlayerMatchShotData(
    val matchId: String,
    val playerId: String,
    val name: String,
    val alias: String,
    val avatar: String,
    val teamName: String,
    val position: String,
    val shirtNumber: String,
    val leagueType: String,
    val matchTime: String,
    val homeTeamName: String,
    val awayTeamName: String,
    val homeScore: String,
    val awayScore: String,
    val homeFrontTeam: Boolean,
    val teamDayColor: String,
    val teamNightColor: String,
    val quarterList: List<String>,
    val points: List<PlayerShotPoint>,
    val quarterStats: List<PlayerQuarterStat>
)

/** 球队技术统计对比项（篮球 31 项 / 足球 9 项） */
data class MatchTeamStat(
    val type: String,
    val name: String,
    val home: String,
    val away: String,
    val homeVal: Double,
    val awayVal: Double
)

/** 篮球球员完整 BoxScore 行（来自 basketballapi/playerMatchStats + score_tree 关联） */
data class BasketballPlayerBoxScore(
    val playerId: String,
    val teamId: String,
    val name: String,
    val alias: String,
    val number: String,
    val position: String,
    val avatar: String,
    val starter: Boolean,
    val onCourt: Boolean,
    val dnp: Boolean,
    val mins: String,
    val pts: Int,
    val reb: Int,
    val ast: Int,
    val stl: Int,
    val blk: Int,
    val to: Int,
    val pf: Int,
    val oreb: Int,
    val dreb: Int,
    /** 投篮命中-出手，如 "13-20"（虎扑字段名 twoPoints） */
    val fg: String,
    val fgPct: String,
    /** 三分命中-出手，如 "3-11" */
    val threePt: String,
    val threePct: String,
    /** 罚球命中-出手，如 "5-7" */
    val ft: String,
    val ftPct: String,
    val plusMinus: String,
    val efgPct: String,
    val tsPct: String,
    val scoreAvg: Double,
    val scoreCount: Int,
    val hotComment: String = "",
    /** 关联到评分树条目，点击行可直接进入球员打分/评论页 */
    val scoreBizType: String = "",
    val scoreBizNo: String = ""
) {
    val hasScorePage: Boolean get() = scoreBizType.isNotEmpty() && scoreBizNo.isNotEmpty()
}

/** 足球首发/替补阵容球员 */
data class FootballLineupPlayer(
    val playerId: String,
    val name: String,
    val avatar: String,
    val number: String,
    val position: String,
    val starter: Boolean,
    val rating: String,
    val events: List<String>,
    val scoreBizType: String = "",
    val scoreBizNo: String = ""
) {
    val hasScorePage: Boolean get() = scoreBizType.isNotEmpty() && scoreBizNo.isNotEmpty()
}

/** 足球单队阵容 */
data class FootballTeamLineup(
    val teamId: String,
    val teamName: String,
    val formation: String,
    val starters: List<FootballLineupPlayer>,
    val subs: List<FootballLineupPlayer>
)

/** 比赛战报事件（进球、红黄牌、关键回合 + GIF） */
data class MatchBattleEvent(
    val time: String,
    val title: String,
    val eventCode: String,
    val gifs: List<String>,
    val isKey: Boolean
)

/** 比赛战报 */
data class MatchBattleReport(
    val summary: String,
    val events: List<MatchBattleEvent>,
    val lineupText: String
)

/** 完整比赛详情页数据（比赛头 + 单节比分 + 球员 BoxScore + 球队统计 + 阵容 + 战报 + 球员评分榜） */
data class MatchDetailData(
    val matchId: String,
    val businessType: String,
    val competition: String,
    val stageDesc: String,
    val status: String,
    val statusDesc: String,
    val matchTime: String,
    val venue: String,
    val attendance: String,
    val costTime: String,
    val raterText: String,
    val homeTeamId: String,
    val homeName: String,
    val homeLogo: String,
    val homeScore: String,
    val homeColor: String,
    val awayTeamId: String,
    val awayName: String,
    val awayLogo: String,
    val awayScore: String,
    val awayColor: String,
    /** true 表示主队在左（如足球/CBA），false 表示客队在左（NBA 习惯） */
    val homeFrontTeam: Boolean,
    val quarterScore: MatchQuarterScore? = null,
    val scoreTrend: MatchScoreTrend? = null,
    val teamStats: List<MatchTeamStat> = emptyList(),
    val homeBoxScore: List<BasketballPlayerBoxScore> = emptyList(),
    val awayBoxScore: List<BasketballPlayerBoxScore> = emptyList(),
    val homeLineup: FootballTeamLineup? = null,
    val awayLineup: FootballTeamLineup? = null,
    val battleReport: MatchBattleReport? = null,
    val scoreBoard: MatchScoreBoard? = null
) {
    val hasBoxScore: Boolean get() = homeBoxScore.isNotEmpty() || awayBoxScore.isNotEmpty()
    val hasFootballStats: Boolean get() = homeLineup != null || awayLineup != null || teamStats.isNotEmpty()
    val hasStatsTab: Boolean get() = hasBoxScore || teamStats.isNotEmpty() || homeLineup != null || awayLineup != null
    val hasBattleReport: Boolean get() = battleReport != null && (battleReport.summary.isNotEmpty() || battleReport.events.isNotEmpty())
}

/**
 * 虎扑首页顶部滚动条里的比分卡片。
 *
 * 与 [MatchItem] 的区别：这份数据来自 www.hupu.com 首页内联的 `cardDataList`，
 * **联赛覆盖更全**（含西甲/德甲/意甲/法甲/中超等赛程接口没有的联赛），
 * 点击时会通过 `resolveHomeMatch()` 匹配到赛程里的 `MatchItem` 打开完整比赛详情页。
 */
data class HomeMatch(
    /** "CBA" / "英超第5轮" / "西甲第6轮" */
    val leagueType: String,
    /** "未开始" / "已结束" / "已经取消" */
    val status: String,
    /** "11月1号 19:35" */
    val desc: String,
    /** "2026-11-01 19:35:00" */
    val matchTime: String,
    val homeName: String,
    val awayName: String,
    val homeLogo: String,
    val awayLogo: String,
    /** 未开赛为空 */
    val homeScore: String,
    val awayScore: String
) {
    val hasScore: Boolean get() = homeScore.isNotEmpty() && awayScore.isNotEmpty()
    /** yyyy-MM-dd */
    val date: String get() = matchTime.substringBefore(' ')
}

/** 评分条目（球员/教练/裁判）的详情，含当前登录用户自己的打分 */
data class ScoreItemDetail(
    val bizType: String,
    val bizNo: String,
    val name: String,
    val avatar: String,
    val teamLogo: String,
    /** 技术统计摘要 */
    val stats: String,
    val label: String,
    val scoreAvg: Double,
    val scoreCount: Int,
    val commentCount: Int,
    /** 当前用户的打分，0 表示未打分（10 分制） */
    val myScore: Int,
    val canScore: Boolean,
    val canComment: Boolean
)

/** 评分区的一条评论 */
data class ScoreComment(
    val commentId: String,
    val userName: String,
    val userHead: String,
    val userId: String,
    val content: String,
    val images: List<String>,
    /** 该用户给这个对象打的分，0 表示没打分 */
    val score: Int,
    val lightCount: Long,
    val date: String,
    val ipLocation: String,
    val subCommentCount: Int,
    val parentCommentId: String,
    /**
     * 回复这条评论时必须用它自带的 subjectId，**不等于** outBizNo。
     * 这是参考实现实测踩出来的坑。
     */
    val subjectId: String,
    val hasLight: Boolean
)

/** 评论分页。[cursor] 为下一页的 publishTime，0 表示没有更多 */
data class ScoreCommentPage(
    val comments: List<ScoreComment>,
    val totalCount: Long,
    val cursor: Long,
    val hasMore: Boolean
)
