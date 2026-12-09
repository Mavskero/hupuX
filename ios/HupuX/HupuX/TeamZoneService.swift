//
//  TeamZoneService.swift
//  HupuX
//
//  NBA（30 队）与 CBA（20 队）球队专区完整数据抓取服务：
//  对接虎扑官方 m.hupu.com/{nba|cba}/team/entry/{teamId}，单次请求返回
//  排名战绩、近期赛程卡片、资讯、全赛季赛程、球员阵容与场均、球队数据与历史、薪资结构、队史资料。
//

import Foundation
import Shared

nonisolated struct TeamZoneTarget: Sendable, Hashable {
    let league: String   // "nba" | "cba"
    let teamId: String
}

nonisolated struct TeamHeaderInfo: Sendable, Hashable {
    let teamId: String
    let name: String
    let fullName: String
    let enName: String
    let arena: String
    let dayColor: String
    let nightColor: String
    let rank: Int?
    let area: String      // "W" / "E" / ""
    let wins: Int?
    let losses: Int?
    let homeWins: Int?
    let homeLosses: Int?
    let awayWins: Int?
    let awayLosses: Int?
    let logoLink: String
    let followedUserNum: Int

    var rankDisplayText: String {
        guard let rank, rank > 0 else { return "-" }
        switch area.uppercased() {
        case "W": return "西部第 \(rank)"
        case "E": return "东部第 \(rank)"
        default:  return "第 \(rank)"
        }
    }

    var hasStandingRecord: Bool {
        rank != nil || (wins != nil && losses != nil)
    }
}

nonisolated struct TeamNewsItem: Sendable, Hashable, Identifiable {
    let id: String
    let tid: String
    let title: String
    let img: String
    let replies: Int
    let lights: Int
    let publishTime: String
}

nonisolated struct TeamScheduleMatch: Sendable, Hashable, Identifiable {
    let id: String
    let matchId: String
    let dayKey: String
    let dayBlock: String
    let matchStatus: String         // "NOTSTARTED" | "COMPLETED" | "INPROGRESS" | ...
    let matchStatusChinese: String  // "未开始" | "已结束" | ...
    let frontStatusDesc: String     // "今天10:30" 等
    let matchTime: String           // "2026-12-05 10:30:00"
    let startTimeMillis: Int64
    let homeTeamId: String
    let awayTeamId: String
    let homeTeamName: String
    let awayTeamName: String
    let homeTeamLogo: String
    let awayTeamLogo: String
    let homeScore: Int
    let awayScore: Int
    let leagueType: String
    let competitionStageType: String
    let competitionStageDesc: String
    let liveUrl: String

    var isFinished: Bool { matchStatus == "COMPLETED" || matchStatus == "END" }
    var isLive: Bool { matchStatus == "INPROGRESS" || matchStatus == "LIVING" || matchStatus == "IN_PROGRESS" }
    var isUpcoming: Bool { !isFinished && !isLive }

    var liveStatusText: String {
        let f = frontStatusDesc.trimmingCharacters(in: .whitespacesAndNewlines)
        if !f.isEmpty && f != "进行中" { return f }
        let c = matchStatusChinese.trimmingCharacters(in: .whitespacesAndNewlines)
        return c.isEmpty ? "进行中" : c
    }

    /// 头部卡片显示的比赛时间/日期标题，例如 "今天 10:30" 或 "12月5日 10:30"。
    var headerTimeText: String {
        let trimmed = frontStatusDesc.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            // 虎扑有时返回 "今天10:30"（无空格），加一个空格更清晰
            if trimmed.hasPrefix("今天") && !trimmed.hasPrefix("今天 ") && trimmed.count > 2 {
                return "今天 " + trimmed.dropFirst(2)
            }
            if trimmed.hasPrefix("明天") && !trimmed.hasPrefix("明天 ") && trimmed.count > 2 {
                return "明天 " + trimmed.dropFirst(2)
            }
            return trimmed
        }
        if matchTime.count >= 16 {
            let parts = matchTime.split(separator: " ")
            if parts.count >= 2 {
                let dParts = parts[0].split(separator: "-")
                let hm = String(parts[1].prefix(5))
                if dParts.count == 3, let m = Int(dParts[1]), let d = Int(dParts[2]) {
                    return "\(m)月\(d)日 \(hm)"
                }
                return hm
            }
        }
        return dayBlock
    }

    var shortDateText: String {
        if dayBlock.hasPrefix("今天") || dayBlock.hasPrefix("明天") || dayBlock.hasPrefix("昨天") {
            return dayBlock
        }
        if matchTime.count >= 10 {
            let dParts = matchTime.prefix(10).split(separator: "-")
            if dParts.count == 3, let m = Int(dParts[1]), let d = Int(dParts[2]) {
                return "\(m)月\(d)日"
            }
        }
        return dayBlock
    }

    var timeOnlyText: String {
        if matchTime.count >= 16 {
            return String(matchTime.dropFirst(11).prefix(5))
        }
        return ""
    }

    var monthKey: String {
        if dayKey.count >= 6 {
            let y = dayKey.prefix(4)
            let m = Int(dayKey.dropFirst(4).prefix(2)) ?? 0
            return "\(y)年\(m)月"
        }
        return "赛程"
    }

    /// 转换为 Shared.MatchItem，供点击直达完整比赛详情页（BoxScore / 投篮热区 / 评分 / 战报）。
    func toMatchItem() -> MatchItem {
        let away = MatchSide(
            name: awayTeamName,
            logo: awayTeamLogo,
            score: isUpcoming ? "" : "\(awayScore)",
            seriesScore: "",
            memberId: awayTeamId
        )
        let home = MatchSide(
            name: homeTeamName,
            logo: homeTeamLogo,
            score: isUpcoming ? "" : "\(homeScore)",
            seriesScore: "",
            memberId: homeTeamId
        )
        let winnerId: String
        if isFinished {
            winnerId = homeScore >= awayScore ? homeTeamId : awayTeamId
        } else {
            winnerId = ""
        }
        let dateStr = matchTime.count >= 10 ? String(matchTime.prefix(10)) : ""
        let comp = competitionStageDesc.isEmpty ? leagueType : "\(leagueType)\(competitionStageDesc)"
        return MatchItem(
            matchId: matchId,
            status: matchStatus,
            statusDesc: matchStatusChinese.isEmpty ? frontStatusDesc : matchStatusChinese,
            startTimeMillis: startTimeMillis,
            competition: comp,
            sides: [away, home],
            winnerMemberId: winnerId,
            scoreCountText: "",
            topScoreName: "",
            topScoreNum: "",
            topScoreComment: "",
            topScoreLogo: "",
            scoreBizType: "",
            scoreBizNo: "",
            businessType: "basketball",
            subBusinessType: "basketball",
            liveRoomLink: liveUrl,
            matchDate: dateStr
        )
    }
}

nonisolated struct TeamRosterPlayer: Sendable, Hashable, Identifiable {
    let id: String
    let name: String
    let avatar: String
    let number: String
    let position: String
    let isInjured: Bool
    let gamesPlayedStart: String
    let minutes: String
    let pts: String
    let reb: String
    let ast: String
    let fgp: String
    let tpp: String
    let ftp: String
    let stl: String
    let blk: String
    let turnover: String

    var ptsDouble: Double { Double(pts) ?? -1 }
    var rebDouble: Double { Double(reb) ?? -1 }
    var astDouble: Double { Double(ast) ?? -1 }
    var minDouble: Double { Double(minutes) ?? -1 }
    var numberInt: Int { Int(number) ?? 999 }
}

nonisolated struct TeamManager: Sendable, Hashable, Identifiable {
    let id: String
    let name: String
    let engName: String
    let categoryName: String
    let photo: String
}

nonisolated struct TeamStatMetric: Sendable, Hashable, Identifiable {
    let id: String
    let name: String
    let cnName: String
    let quota: String
    let rank: Int
    let leagueAvgValue: String
    let leagueMaxValue: String
    let category: String
}

nonisolated struct TeamSalaryPlate: Sendable, Hashable, Identifiable {
    let id: String
    let title: String
    let value: String
    let allianceRankingNum: Int?
    let details: [(name: String, value: String)]

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.value == rhs.value
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(title)
        hasher.combine(value)
    }
}

nonisolated struct TeamSeasonSalaryCell: Sendable, Hashable {
    let seasonSalary: String
    let salaryOption: String
    let restrictedType: String
}

nonisolated struct TeamSalaryPlayer: Sendable, Hashable, Identifiable {
    let id: String
    let playerName: String
    let avatarUrl: String
    let age: String
    let seasonSalaries: [TeamSeasonSalaryCell]
}

nonisolated struct TeamSalaryData: Sendable, Hashable {
    let lastModifyDate: String
    let plates: [TeamSalaryPlate]
    let seasonHeads: [String]
    let items: [TeamSalaryPlayer]

    var hasContent: Bool {
        !plates.isEmpty || !items.isEmpty
    }
}

nonisolated struct TeamRecordItem: Sendable, Hashable, Identifiable {
    let id: String
    let chineseName: String
    let playerName: String
    let photo: String
    let value: String
}

nonisolated struct TeamHonorItem: Sendable, Hashable, Identifiable {
    let id: String
    let title: String
    let seasons: [String]
}

nonisolated struct TeamRetiredPlayer: Sendable, Hashable, Identifiable {
    let id: String
    let shirtNumber: String
    let playerName: String
    let position: String
    let careerTime: String
    let retiredTime: String
}

nonisolated struct TeamEntryData: Sendable {
    let isNBA: Bool
    let league: String
    let teamId: String
    let header: TeamHeaderInfo
    let anchorMatchId: String
    let anchorMatch: TeamScheduleMatch?
    let news: [TeamNewsItem]
    let matches: [TeamScheduleMatch]
    let players: [TeamRosterPlayer]
    let managers: [TeamManager]
    let currentSeason: String
    let regularStats: [TeamStatMetric]
    let playoffStats: [TeamStatMetric]
    let historyAvgRegular: [[String]]
    let historyAvgPlayoff: [[String]]
    let historySumRegular: [[String]]
    let historySumPlayoff: [[String]]
    let salary: TeamSalaryData
    let recordsRegular: [TeamRecordItem]
    let recordsPlayoff: [TeamRecordItem]
    let honors: [TeamHonorItem]
    let retiredPlayers: [TeamRetiredPlayer]
}

actor TeamZoneService {
    static let shared = TeamZoneService()

    /// 全部 30 支 NBA 球队 + 20 支 CBA 球队的虎扑专区 topicId → (league, teamId) 映射表。
    nonisolated static let topicToTeam: [Int32: TeamZoneTarget] = [
        // NBA (30 teams)
        123: TeamZoneTarget(league: "nba", teamId: "1901000000501311"), // 火箭
        124: TeamZoneTarget(league: "nba", teamId: "1901000000501331"), // 勇士
        125: TeamZoneTarget(league: "nba", teamId: "1901000000501288"), // 骑士
        126: TeamZoneTarget(league: "nba", teamId: "1901000000501317"), // 马刺
        127: TeamZoneTarget(league: "nba", teamId: "1901000000501323"), // 湖人
        128: TeamZoneTarget(league: "nba", teamId: "1901000000501263"), // 凯尔特人
        129: TeamZoneTarget(league: "nba", teamId: "1901000000501329"), // 雷霆
        130: TeamZoneTarget(league: "nba", teamId: "1901000000501333"), // 快船
        131: TeamZoneTarget(league: "nba", teamId: "1901000000501315"), // 森林狼
        132: TeamZoneTarget(league: "nba", teamId: "1901000000501300"), // 独行侠
        133: TeamZoneTarget(league: "nba", teamId: "1901000000501273"), // 尼克斯
        134: TeamZoneTarget(league: "nba", teamId: "1901000000501286"), // 公牛
        135: TeamZoneTarget(league: "nba", teamId: "1901000000501336"), // 篮网
        136: TeamZoneTarget(league: "nba", teamId: "1901000000501281"), // 76人
        137: TeamZoneTarget(league: "nba", teamId: "1901000000501320"), // 爵士
        138: TeamZoneTarget(league: "nba", teamId: "1901000000501292"), // 步行者
        139: TeamZoneTarget(league: "nba", teamId: "1901000000501325"), // 开拓者
        140: TeamZoneTarget(league: "nba", teamId: "1901000000501267"), // 热火
        141: TeamZoneTarget(league: "nba", teamId: "1901000000501327"), // 太阳
        142: TeamZoneTarget(league: "nba", teamId: "1901000000501313"), // 灰熊
        143: TeamZoneTarget(league: "nba", teamId: "1901000000501283"), // 奇才
        144: TeamZoneTarget(league: "nba", teamId: "1901000000501296"), // 鹈鹕
        145: TeamZoneTarget(league: "nba", teamId: "1901000000501294"), // 雄鹿
        146: TeamZoneTarget(league: "nba", teamId: "1901000000501321"), // 国王
        147: TeamZoneTarget(league: "nba", teamId: "1901000000501298"), // 猛龙
        148: TeamZoneTarget(league: "nba", teamId: "1901000000501301"), // 掘金
        149: TeamZoneTarget(league: "nba", teamId: "1901000000501284"), // 老鹰
        150: TeamZoneTarget(league: "nba", teamId: "1901000000501334"), // 黄蜂
        151: TeamZoneTarget(league: "nba", teamId: "1901000000501290"), // 活塞
        152: TeamZoneTarget(league: "nba", teamId: "1901000000501279"), // 魔术
        // CBA (20 teams)
        153: TeamZoneTarget(league: "cba", teamId: "1902000003703693"), // 广东
        154: TeamZoneTarget(league: "cba", teamId: "1902000003703827"), // 辽宁
        155: TeamZoneTarget(league: "cba", teamId: "1902000003703794"), // 新疆
        156: TeamZoneTarget(league: "cba", teamId: "1902000003703898"), // 上海
        157: TeamZoneTarget(league: "cba", teamId: "1902000003703393"), // 山东
        158: TeamZoneTarget(league: "cba", teamId: "1902000003703741"), // 北京
        159: TeamZoneTarget(league: "cba", teamId: "1902000003704000"), // 北控
        160: TeamZoneTarget(league: "cba", teamId: "1902000003703766"), // 江苏
        161: TeamZoneTarget(league: "cba", teamId: "1902000003703513"), // 山西
        162: TeamZoneTarget(league: "cba", teamId: "1902000003703554"), // 广厦
        163: TeamZoneTarget(league: "cba", teamId: "1902000003703468"), // 深圳
        164: TeamZoneTarget(league: "cba", teamId: "1902000003703643"), // 四川
        165: TeamZoneTarget(league: "cba", teamId: "1902000003703965"), // 福建
        166: TeamZoneTarget(league: "cba", teamId: "1902000003703870"), // 吉林
        168: TeamZoneTarget(league: "cba", teamId: "1902000003703430"), // 广州
        169: TeamZoneTarget(league: "cba", teamId: "1902000003703922"), // 南京
        170: TeamZoneTarget(league: "cba", teamId: "1902000003703242"), // 浙江
        171: TeamZoneTarget(league: "cba", teamId: "1902000003703612"), // 青岛
        172: TeamZoneTarget(league: "cba", teamId: "1902000003703584"), // 天津
        757: TeamZoneTarget(league: "cba", teamId: "896450245704024064") // 宁波
    ]

    nonisolated static func target(for topicId: Int32) -> TeamZoneTarget? {
        topicToTeam[topicId]
    }

    nonisolated static let teamIdToTopic: [String: Int32] = {
        var map: [String: Int32] = [:]
        for (topicId, target) in topicToTeam {
            map[target.teamId] = topicId
        }
        return map
    }()

    nonisolated static func topicId(forTeamId teamId: String) -> Int32? {
        teamIdToTopic[teamId]
    }

    private var cache: [Int32: (fetchedAt: Date, data: TeamEntryData)] = [:]
    private let cacheTTL: TimeInterval = 180

    func fetch(topicId: Int32, forceRefresh: Bool = false) async throws -> TeamEntryData? {
        guard let target = Self.target(for: topicId) else { return nil }
        if !forceRefresh, let cached = cache[topicId], Date().timeIntervalSince(cached.fetchedAt) < cacheTTL {
            return cached.data
        }
        guard let url = URL(string: "https://m.hupu.com/\(target.league)/team/entry/\(target.teamId)") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let html = String(data: data, encoding: .utf8) else { return nil }
        let parsed = try Self.parse(html: html, target: target)
        cache[topicId] = (Date(), parsed)
        return parsed
    }

    // MARK: - __NEXT_DATA__ 解析

    private static func parse(html: String, target: TeamZoneTarget) throws -> TeamEntryData {
        let marker = #"<script id="__NEXT_DATA__" type="application/json">"#
        guard let startRange = html.range(of: marker),
              let endRange = html.range(of: "</script>", range: startRange.upperBound..<html.endIndex) else {
            throw NSError(domain: "TeamZoneService", code: 1, userInfo: [NSLocalizedDescriptionKey: "未找到球队数据"])
        }
        let jsonString = String(html[startRange.upperBound..<endRange.lowerBound])
        guard let jsonData = jsonString.data(using: .utf8),
              let root = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pp = props["pageProps"] as? [String: Any] else {
            throw NSError(domain: "TeamZoneService", code: 2, userInfo: [NSLocalizedDescriptionKey: "球队数据解析失败"])
        }

        let isNBA = (pp["isNBA"] as? Bool) ?? (target.league == "nba")
        let hd = pp["headerData"] as? [String: Any] ?? [:]
        let header = TeamHeaderInfo(
            teamId: str(hd["teamId"], fallback: target.teamId),
            name: str(hd["name"]),
            fullName: str(hd["full_name"], fallback: str(hd["name"])),
            enName: str(hd["en_name"]),
            arena: str(hd["arena"]).trimmingCharacters(in: .whitespacesAndNewlines),
            dayColor: str(hd["dayColor"], fallback: "1D3FE0"),
            nightColor: str(hd["nightColor"], fallback: str(hd["dayColor"], fallback: "1D3FE0")),
            rank: optInt(hd["rank"]),
            area: str(hd["area"]),
            wins: optInt(hd["wins"]),
            losses: optInt(hd["losses"]),
            homeWins: optInt(hd["homeWins"]),
            homeLosses: optInt(hd["homeLosses"]),
            awayWins: optInt(hd["awayWins"]),
            awayLosses: optInt(hd["awayLosses"]),
            logoLink: https(str(hd["logoLink"])),
            followedUserNum: optInt(hd["followedUserNum"]) ?? 0
        )

        let anchorMatchId = str(pp["anchorMatchId"])
        let rawDays = pp["gameList"] as? [[String: Any]] ?? []
        var allMatches: [TeamScheduleMatch] = []
        var anchorMatch: TeamScheduleMatch?

        for day in rawDays {
            let dayKey = str(day["day"])
            let dayBlock = str(day["dayBlock"])
            let list = day["matchList"] as? [[String: Any]] ?? []
            for m in list {
                let mid = str(m["matchId"])
                guard !mid.isEmpty else { continue }
                let front = m["frontEndMatchStatus"] as? [String: Any]
                let item = TeamScheduleMatch(
                    id: mid,
                    matchId: mid,
                    dayKey: dayKey,
                    dayBlock: dayBlock,
                    matchStatus: str(m["matchStatus"]),
                    matchStatusChinese: str(m["matchStatusChinese"]),
                    frontStatusDesc: str(front?["desc"]),
                    matchTime: str(m["matchTime"]),
                    startTimeMillis: optInt64(m["chinaStartTime"]) ?? ((optInt64(m["beginTime"]) ?? 0) * 1000),
                    homeTeamId: str(m["homeTeamId"]),
                    awayTeamId: str(m["awayTeamId"]),
                    homeTeamName: str(m["homeTeamName"]),
                    awayTeamName: str(m["awayTeamName"]),
                    homeTeamLogo: https(str(m["homeTeamLogo"])),
                    awayTeamLogo: https(str(m["awayTeamLogo"])),
                    homeScore: optInt(m["homeScore"]) ?? 0,
                    awayScore: optInt(m["awayScore"]) ?? 0,
                    leagueType: str(m["leagueType"], fallback: target.league.uppercased()),
                    competitionStageType: str(m["competitionStageType"]),
                    competitionStageDesc: str(m["competitionStageDesc"]),
                    liveUrl: str(m["liveUrl"])
                )
                allMatches.append(item)
                if !anchorMatchId.isEmpty && mid == anchorMatchId {
                    anchorMatch = item
                }
            }
        }
        if anchorMatch == nil {
            anchorMatch = allMatches.first(where: { $0.isLive || $0.isUpcoming }) ?? allMatches.last
        }

        let rawNews = pp["newData"] as? [[String: Any]] ?? []
        let news: [TeamNewsItem] = rawNews.compactMap { n in
            let tid = str(n["tid"])
            let title = str(n["title"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tid.isEmpty, !title.isEmpty else { return nil }
            return TeamNewsItem(
                id: str(n["nid"], fallback: tid),
                tid: tid,
                title: title,
                img: https(str(n["img"])),
                replies: optInt(n["replies"]) ?? 0,
                lights: optInt(n["lights"]) ?? 0,
                publishTime: str(n["publishTime"])
            )
        }

        let rawPlayers = pp["players"] as? [[String: Any]] ?? []
        let players: [TeamRosterPlayer] = rawPlayers.enumerated().compactMap { idx, p in
            let name = str(p["player_name"])
            guard !name.isEmpty else { return nil }
            return TeamRosterPlayer(
                id: str(p["playerId"], fallback: "\(idx)-\(name)"),
                name: name,
                avatar: https(str(p["player_header"], fallback: str(p["player_header_big"]))),
                number: str(p["number"]),
                position: str(p["position"]),
                isInjured: (optInt(p["is_injured"]) ?? 0) != 0,
                gamesPlayedStart: str(p["game_played_start"]),
                minutes: str(p["min"], fallback: "-"),
                pts: str(p["pts"], fallback: "-"),
                reb: str(p["reb"], fallback: "-"),
                ast: str(p["asts"], fallback: "-"),
                fgp: str(p["fgp"], fallback: "-"),
                tpp: str(p["tpp"], fallback: "-"),
                ftp: str(p["ftp"], fallback: "-"),
                stl: str(p["stl"], fallback: "-"),
                blk: str(p["blk"], fallback: "-"),
                turnover: str(p["to"], fallback: "-")
            )
        }

        let rawManagers = pp["managers"] as? [[String: Any]] ?? []
        let managers: [TeamManager] = rawManagers.enumerated().compactMap { idx, m in
            let name = str(m["name"])
            guard !name.isEmpty else { return nil }
            return TeamManager(
                id: str(m["id"], fallback: "\(idx)-\(name)"),
                name: name,
                engName: str(m["eng_name"]),
                categoryName: str(m["category_name"], fallback: "教练"),
                photo: https(str(m["photo"]))
            )
        }

        let curData = pp["currentData"] as? [String: Any] ?? [:]
        let currentSeason = str(curData["season"])
        let regularStats = parseMetrics(curData["regular"] as? [[String: Any]] ?? [])
        let playoffStats = parseMetrics(curData["playoff"] as? [[String: Any]] ?? [])

        let hist = pp["historyData"] as? [String: Any] ?? [:]
        let histAvg = hist["avg"] as? [String: Any] ?? [:]
        let histSum = hist["sum"] as? [String: Any] ?? [:]
        let historyAvgRegular = parseMatrix(histAvg["regular"])
        let historyAvgPlayoff = parseMatrix(histAvg["playoff"])
        let historySumRegular = parseMatrix(histSum["regular"])
        let historySumPlayoff = parseMatrix(histSum["playoff"])

        let rawSalary = pp["salaryData"] as? [String: Any] ?? [:]
        let plates: [TeamSalaryPlate] = (rawSalary["salaryGeneralViewPlate"] as? [[String: Any]] ?? []).enumerated().map { idx, pl in
            let subItems = (pl["items"] as? [[String: Any]] ?? []).map {
                (name: str($0["name"]), value: str($0["value"]))
            }
            return TeamSalaryPlate(
                id: "\(idx)-\(str(pl["title"]))",
                title: str(pl["leftTitle"], fallback: str(pl["title"])),
                value: str(pl["value"]),
                allianceRankingNum: optInt(pl["allianceRankingNum"]),
                details: subItems
            )
        }
        let seasonHeads = (rawSalary["seasonSalaryHeads"] as? [Any] ?? []).map { str($0) }
        let salaryPlayers: [TeamSalaryPlayer] = (rawSalary["items"] as? [[String: Any]] ?? []).enumerated().compactMap { idx, sp in
            let name = str(sp["playerName"])
            guard !name.isEmpty else { return nil }
            let cells = (sp["seasonSalaryInfos"] as? [[String: Any]] ?? []).map { c in
                TeamSeasonSalaryCell(
                    seasonSalary: str(c["seasonSalary"], fallback: "-"),
                    salaryOption: str(c["salaryOption"]),
                    restrictedType: str(c["restrictedType"])
                )
            }
            return TeamSalaryPlayer(
                id: str(sp["playerId"], fallback: "\(idx)-\(name)"),
                playerName: name,
                avatarUrl: https(str(sp["playerAvatarUrl"])),
                age: str(sp["age"]),
                seasonSalaries: cells
            )
        }
        let salary = TeamSalaryData(
            lastModifyDate: str(rawSalary["lastModifyDate"]),
            plates: plates,
            seasonHeads: seasonHeads,
            items: salaryPlayers
        )

        let rawRecords = pp["teamRecords"] as? [String: Any] ?? [:]
        let recordsRegular = parseRecords(rawRecords["regular"] as? [[String: Any]] ?? [])
        let recordsPlayoff = parseRecords(rawRecords["playoff"] as? [[String: Any]] ?? [])

        let honors: [TeamHonorItem] = (pp["teamHonor"] as? [[String: Any]] ?? []).enumerated().compactMap { idx, h in
            let title = str(h["cnTeamAwardType"])
            let seasons = (h["seasonList"] as? [Any] ?? []).map { str($0) }.filter { !$0.isEmpty }
            guard !title.isEmpty, !seasons.isEmpty else { return nil }
            return TeamHonorItem(id: "\(idx)-\(title)", title: title, seasons: seasons)
        }

        let retiredPlayers: [TeamRetiredPlayer] = (pp["playerRetired"] as? [[String: Any]] ?? []).enumerated().compactMap { idx, r in
            let name = str(r["player_name"])
            guard !name.isEmpty else { return nil }
            return TeamRetiredPlayer(
                id: str(r["id"], fallback: "\(idx)-\(name)"),
                shirtNumber: str(r["shirt_number"]),
                playerName: name,
                position: str(r["positionZhName"]),
                careerTime: str(r["careertime"]),
                retiredTime: str(r["retiredtime"])
            )
        }

        return TeamEntryData(
            isNBA: isNBA,
            league: target.league,
            teamId: target.teamId,
            header: header,
            anchorMatchId: anchorMatchId,
            anchorMatch: anchorMatch,
            news: news,
            matches: allMatches,
            players: players,
            managers: managers,
            currentSeason: currentSeason,
            regularStats: regularStats,
            playoffStats: playoffStats,
            historyAvgRegular: historyAvgRegular,
            historyAvgPlayoff: historyAvgPlayoff,
            historySumRegular: historySumRegular,
            historySumPlayoff: historySumPlayoff,
            salary: salary,
            recordsRegular: recordsRegular,
            recordsPlayoff: recordsPlayoff,
            honors: honors,
            retiredPlayers: retiredPlayers
        )
    }

    private static func parseMetrics(_ raw: [[String: Any]]) -> [TeamStatMetric] {
        raw.enumerated().compactMap { idx, item in
            let cnName = str(item["cnName"])
            guard !cnName.isEmpty else { return nil }
            return TeamStatMetric(
                id: "\(idx)-\(str(item["name"], fallback: cnName))",
                name: str(item["name"]),
                cnName: cnName,
                quota: str(item["quota"], fallback: "-"),
                rank: optInt(item["rank"]) ?? 0,
                leagueAvgValue: str(item["leagueAvgValue"]),
                leagueMaxValue: str(item["leagueMaxValue"]),
                category: str(item["category"], fallback: "其他数据")
            )
        }
    }

    private static func parseRecords(_ raw: [[String: Any]]) -> [TeamRecordItem] {
        raw.enumerated().compactMap { idx, r in
            let cn = str(r["chineseName"])
            let player = str(r["playerName"])
            guard !cn.isEmpty else { return nil }
            return TeamRecordItem(
                id: "\(idx)-\(cn)",
                chineseName: cn,
                playerName: player,
                photo: https(str(r["photo"])),
                value: str(r["value"])
            )
        }
    }

    private static func parseMatrix(_ raw: Any?) -> [[String]] {
        guard let rows = raw as? [[Any]] else { return [] }
        return rows.map { row in row.map { str($0) } }
    }

    private static func str(_ raw: Any?, fallback: String = "") -> String {
        if let s = raw as? String { return s }
        if let n = raw as? NSNumber { return n.stringValue }
        return fallback
    }

    private static func optInt(_ raw: Any?) -> Int? {
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    private static func optInt64(_ raw: Any?) -> Int64? {
        if let n = raw as? NSNumber { return n.int64Value }
        if let s = raw as? String { return Int64(s) }
        return nil
    }

    private static func https(_ url: String) -> String {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") { return "https://" + trimmed.dropFirst(7) }
        if trimmed.hasPrefix("//") { return "https:" + trimmed }
        return trimmed
    }
}
