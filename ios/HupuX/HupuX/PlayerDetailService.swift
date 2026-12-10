//
//  PlayerDetailService.swift
//  HupuX
//
//  虎扑官方移动端球员详情完整数据服务（支持 NBA / CBA / 国家队）：
//  覆盖头部资料与梗标签 + 6 大 Tab（数据 / 投篮 / 生涯 / 比赛 / 动态 / 资料）+ 单项联盟排名榜。
//

import Foundation
import Shared

// MARK: - 头部 & 资料模型

nonisolated struct PlayerTeamHistory: Identifiable, Hashable, Sendable {
    let id: String
    let teamId: String
    let leagueType: String
    let teamName: String
    let teamFullName: String
    let bbr: String
    let dayColor: String
    let nightColor: String
    let logoLink: String
}

nonisolated struct PlayerPageTabMeta: Identifiable, Hashable, Sendable {
    let id: String      // "data" | "shot" | "season" | "games" | "news" | "info"
    let title: String
    let show: Bool
}

nonisolated struct PlayerProfileData: Hashable, Sendable {
    let playerId: String
    let name: String
    let alias: String
    let engName: String
    let photo: String
    let bigPhoto: String
    let position: String
    let number: String
    let age: String
    let height: String
    let weight: String
    let wingspan: String
    let standingReach: String
    let birthDate: String
    let country: String
    let nativePlace: String
    let collegeSchool: String
    let highSchool: String
    let draftYear: String
    let draftRound: Int?
    let draftPick: Int?
    let cbaDraftYear: String
    let cbaDraftRound: Int?
    let cbaDraftPick: Int?
    let nbaFirstYear: String
    let cbaFirstYear: String
    let salary: Int64?
    let salaryRank: Int?
    let wage: String
    let contractDetails: String
    let cbaContractDetails: String
    let bioInfo: String
    let teamId: String
    let teamName: String
    let teamLogoLink: String
    let teamDayColor: String
    let teamNightColor: String
    let teamInfoList: [PlayerTeamHistory]
    let encyclItemId: String
    let sameCountryCount: Int?
    let sameNativePlaceCount: Int?
    let sameCollegeCount: Int?

    /// 统一生成高分头像 URL（3x 居中人像裁切，与列表缩略图共用同一目标 URL 避免重载闪烁与重影）。
    static func portraitAvatarURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let secure: String = {
            if trimmed.hasPrefix("//") { return "https:" + trimmed }
            if trimmed.hasPrefix("http://") { return "https://" + trimmed.dropFirst(7) }
            return trimmed
        }()
        guard secure.contains("hoopchina.com.cn") else { return secure }
        // 去掉原有 OSS 缩略参数，统一申请 240 高、195 宽居中裁切（与 78×96 头像框等比）
        let base = secure.components(separatedBy: "?").first ?? secure
        return base + "?x-oss-process=image/resize,m_lfit,h_240/crop,w_195,g_center"
    }

    /// 统一生成圆形头像 URL：去掉虎扑附带的窄竖裁切（如 `h_88/crop,w_65,g_center`，它会导致
    /// 圆形 `scaledToFill` 额外放大 1.35×、脸部偏大且削顶），统一按原图比例缩放到高 180px，
    /// 与无裁切参数的新头像（.avif 等）保持一致的头部大小与 3x 清晰度。
    static func circleAvatarURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let secure: String = {
            if trimmed.hasPrefix("//") { return "https:" + trimmed }
            if trimmed.hasPrefix("http://") { return "https://" + trimmed.dropFirst(7) }
            return trimmed
        }()
        guard secure.contains("hoopchina.com.cn") else { return secure }
        let base = secure.components(separatedBy: "?").first ?? secure
        return base + "?x-oss-process=image/resize,m_lfit,h_180"
    }

    var displayAvatar: String {
        let raw = bigPhoto.isEmpty ? photo : bigPhoto
        return Self.portraitAvatarURL(raw)
    }

    /// 将虎扑返回的米制数值（如 "2.03" / "2.11"）格式化为官方同款 "203cm" / "211cm"。
    private static func formatCentimeters(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s != "0", s != "0.0", s != "0.00" else { return "" }
        if s.lowercased().contains("cm") || s.contains("米") { return s }
        if let v = Double(s), v > 0 {
            if v < 10 {
                return "\(Int((v * 100).rounded()))cm"
            }
            return "\(Int(v.rounded()))cm"
        }
        return s
    }

    var formattedHeight: String { Self.formatCentimeters(height) }
    var formattedWingspan: String { Self.formatCentimeters(wingspan) }
    var formattedStandingReach: String { Self.formatCentimeters(standingReach) }

    var formattedWeight: String {
        let s = weight.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s != "0", s != "0.0" else { return "" }
        if s.lowercased().contains("kg") || s.contains("公斤") { return s }
        if let v = Double(s), v > 0 {
            return v == floor(v) ? "\(Int(v))kg" : String(format: "%.1fkg", v)
        }
        return s
    }

    /// 从 "1998年03月03日" / "1998-03-03" 提取 "03-03" 和 "03月03日"，供同天生日查询使用。
    var birthdayMonthDay: (api: String, display: String)? {
        let digits = birthDate.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
        guard digits.count >= 3,
              let m = Int(digits[1]), (1...12).contains(m),
              let d = Int(digits[2]), (1...31).contains(d) else { return nil }
        return (String(format: "%02d-%02d", m, d), String(format: "%02d月%02d日", m, d))
    }

    var shortName: String {
        if !alias.isEmpty { return alias }
        return PlayerNameFormat.shortName(name)
    }

    /// 格式化选秀顺位文案，例如「2017年 第1轮第3顺位」。
    var draftDisplayText: String {
        if !draftYear.isEmpty && draftYear != "0" {
            if let r = draftRound, let p = draftPick, r > 0, p > 0 {
                return "\(draftYear)年 第\(r)轮第\(p)顺位"
            }
            return "\(draftYear)年"
        }
        if !cbaDraftYear.isEmpty && cbaDraftYear != "0" {
            if let r = cbaDraftRound, let p = cbaDraftPick, r > 0, p > 0 {
                return "CBA \(cbaDraftYear)年 第\(r)轮第\(p)顺位"
            }
            return "CBA \(cbaDraftYear)年"
        }
        return ""
    }

    /// 格式化本赛季年薪，例如「5846万美元」。
    var formattedSalary: String {
        if let s = salary, s > 0 {
            if s >= 10000 {
                let wan = Double(s) / 10000.0
                if wan == floor(wan) {
                    return "\(Int(wan))万美元"
                }
                return String(format: "%.0f万美元", wan)
            }
            return "\(s)美元"
        }
        if !wage.isEmpty { return wage }
        return ""
    }

    /// 解析逐年合同行，例如 ["5年3.14亿美元，2024年签约", "2026-27赛季  5846万美元", ...]。
    var contractLines: [String] {
        let raw = contractDetails.isEmpty ? cbaContractDetails : contractDetails
        guard !raw.isEmpty else { return [] }
        return raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "^#", with: "", options: .regularExpression) }
            .filter { !$0.isEmpty }
    }
}

nonisolated struct PlayerHeadBundle: Sendable {
    let player: PlayerProfileData
    let tabs: [PlayerPageTabMeta]
    let tagId: Int64
    let tagName: String
    let tagThreadCount: Int
}

// MARK: - 梗标签模型

nonisolated struct PlayerMemeItem: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let desc: String
    let image: String
    let hotCommentText: String
    let hotCommentImage: String
    let lightCount: Int
}

// MARK: - 联赛 / 赛季选项模型

nonisolated struct PlayerLeagueSeasons: Identifiable, Hashable, Sendable {
    var id: String { league }
    let league: String
    let currentSeason: String
    let seasons: [String]
}

// MARK: - Tab 1: 赛季数据 & 单项排名

nonisolated struct PlayerStatMetric: Identifiable, Hashable, Sendable {
    let id: String          // "\(dimension).\(name)"
    let dimension: String   // "basic" | "advanced" | "max"
    let name: String        // "ptsAvg"
    let cnName: String      // "得分"
    let quota: String       // "31.6"
    let rank: Int?          // 2
    let rankType: String?   // "basic.ptsAvg"
}

nonisolated struct PlayerStatDimension: Identifiable, Hashable, Sendable {
    var id: String { key }
    let key: String         // "basic" | "advanced" | "max"
    let cnName: String      // "基础数据" | "进阶数据" | "生涯最高" | "生涯总数"
    let stageMetrics: [String: [PlayerStatMetric]]
}

nonisolated struct PlayerSeasonStatsBundle: Sendable {
    let season: String
    let anchorStage: String
    let dimensions: [PlayerStatDimension]
    let availableStages: [String]
}

nonisolated struct PlayerSingleRankEntry: Identifiable, Hashable, Sendable {
    let id: String
    let rank: Int
    let playerId: String
    let playerName: String
    let photo: String
    let teamName: String
    let value: String
    let detailLine: String
}

nonisolated struct PlayerSingleRankBundle: Sendable {
    let chineseName: String
    let entries: [PlayerSingleRankEntry]
}

// MARK: - Tab 2: 投篮热图（14 分区）

nonisolated struct PlayerHotMapZone: Identifiable, Hashable, Sendable {
    let id: String      // "1" ... "14"
    let areaIndex: Int  // 0 ... 13
    let fgs: String     // 出手数
    let fgm: String     // 命中数
    let fgp: String     // 命中率 "56.7%"
    let level: Int      // 1=高于平均(橙) 2=平均(黄) 3=低于平均(蓝)
    let colorHex: String
}

nonisolated struct PlayerShootHotMapBundle: Sendable {
    let season: String
    let stage: String
    let availableStages: [String]
    let lastUpdate: String
    let zones: [PlayerHotMapZone]
}

// MARK: - Tab 3 & Tab 4: 表格模型（历年赛季 / 逐场比赛）

nonisolated struct PlayerStatsTable: Hashable, Sendable {
    let headers: [String]
    let rows: [[String]]
}

nonisolated struct PlayerAllSeasonBundle: Sendable {
    /// stage ("REGULAR" / "PLAYOFF" / "ALLSTAR" / "PRESEASON") -> ("AVG" / "SUM") -> table
    let stages: [String: [String: PlayerStatsTable]]
    let orderedStages: [String]
}

nonisolated struct PlayerCareerStatsBundle: Sendable {
    let anchorStage: String
    let dimensions: [PlayerStatDimension]
    let availableStages: [String]
}

nonisolated struct PlayerAwardItem: Identifiable, Hashable, Sendable {
    let id: String
    let awardName: String
    let awardDesc: String
    let awardCount: Int
    let seasons: [String]
}

nonisolated struct PlayerGameLogBundle: Sendable {
    let season: String
    let anchorStage: String
    let orderedStages: [String]
    let tablesByStage: [String: PlayerStatsTable]
}

// MARK: - Tab 5: 动态资讯

nonisolated struct PlayerNewsItem: Identifiable, Hashable, Sendable {
    let id: String
    let nid: String
    let tid: String
    let title: String
    let img: String
    let replies: Int
    let lights: Int
    let publishTime: String
    let addTime: Int64
}

nonisolated struct PlayerNewsPage: Sendable {
    let items: [PlayerNewsItem]
    let nextPage: Int
}

// MARK: - Tab 6: 伤病记录

nonisolated struct PlayerInjuryItem: Identifiable, Hashable, Sendable {
    let id: String
    let date: String
    let detail: String
    let status: String
    let part: String
}

// MARK: - 历年获奖名单 / 同属性球员 / 同届选秀 / 薪资榜模型

nonisolated struct PlayerAwardWinnerItem: Identifiable, Hashable, Sendable {
    let id: String
    let playerId: String
    let playerName: String
    let photo: String
    let teamName: String
    let season: String
    let awardDate: String
}

nonisolated struct PlayerAwardWinnersBundle: Sendable {
    let awardDesc: String
    let winners: [PlayerAwardWinnerItem]
}

nonisolated struct PlayerSameAttributeEntry: Identifiable, Hashable, Sendable {
    let id: String
    let playerId: String
    let playerName: String
    let photo: String
    let careerSummary: String
    let extraLabel: String
}

nonisolated struct PlayerSameAttributePage: Sendable {
    let totalCount: Int
    let items: [PlayerSameAttributeEntry]
}

nonisolated struct PlayerDraftEntry: Identifiable, Hashable, Sendable {
    let id: String
    let round: Int
    let pick: Int
    let playerId: String
    let playerName: String
    let photo: String
    let position: String
    let heightText: String
    let draftTeamName: String
    let careerSummary: String
}

nonisolated struct PlayerDraftClassBundle: Sendable {
    let year: String
    let rounds: [(round: Int, picks: [PlayerDraftEntry])]
}

nonisolated struct PlayerSalaryRankEntry: Identifiable, Hashable, Sendable {
    let id: String
    let rank: Int
    let playerId: String
    let playerName: String
    let photo: String
    let teamName: String
    let formattedSalary: String
}

// MARK: - 球员简称工具（供本场数据帝 / 详情页共用）

enum PlayerNameFormat {
    /// 只显示球员简称（姓氏）：如「杰森-塔图姆」→「塔图姆」、「维克托-文班亚马」→「文班亚马」，
    /// 中文名不含分隔符（如「胡明轩」「周琦」）原样保留。
    static func shortName(_ raw: String, alias: String = "") -> String {
        let trimmedAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAlias.isEmpty { return trimmedAlias }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        for sep in ["-", "·", "•", " "] {
            if let range = trimmed.range(of: sep, options: .backwards) {
                let suffix = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !suffix.isEmpty { return suffix }
            }
        }
        return trimmed
    }

    static func stageLabel(_ code: String) -> String {
        switch code.uppercased() {
        case "PRESEASON": return "季前赛"
        case "REGULAR":   return "常规赛"
        case "PLAYOFF":   return "季后赛"
        case "ALLSTAR":   return "全明星赛"
        case "RELEGATION": return "保级赛"
        case "IN_SEASON", "NBA_CUP": return "季中赛"
        default: return code
        }
    }
}

// MARK: - 网络请求服务

actor PlayerDetailService {
    static let shared = PlayerDetailService()

    private static let baseAPI = "https://games.mobileapi.hupu.com/1/8.2.10/basketballapi"
    private static let memeAPI = "https://item.mobileapi.hupu.com/3/8.2.10/itemallapi/bff/item/meme/list"
    private static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    private static let cacheTTL: TimeInterval = 180

    private static let awardOrder: [String] = [
        "NBA_Total_champion", "CBA_Total_champion",
        "NBA_Most_Valuable_Player", "CBA_Most_Valuable_Player",
        "NBA_Finals_Most_Valuable_Player", "CBA_Finals_Most_Valuable_Player",
        "NBA_All_Star_Most_Valuable_Player", "CBA_All_Star_Most_Valuable_Player",
        "NBA_Defensive_Player_of_the_Year", "CBA_Defensive_Player_of_the_Year",
        "NBA_Sixth_Man_of_the_Year", "NBA_Most_Improved_Player", "All_Rookie",
        "All_NBA_1", "All_NBA_2", "All_NBA_3",
        "All_Defensive_Team_1", "All_Defensive_Team_2",
        "All_Rookie_Team_1", "All_Rookie_Team_2",
        "NBA_pts_king", "NBA_reb_king", "NBA_assists_king", "NBA_stl_king", "NBA_blk_king",
        "NBA_ALL_STAR", "CBA_ALL_STAR",
        "NBA_Player_of_the_Month", "NBA_Player_of_the_Week", "NBA_Rookie_of_the_Month",
        "NBA_All_star_three_point_contest_champion",
        "NBA_All_star_dunk_contest_champion",
        "NBA_The_winner_of_the_all_star_skills_contest",
        "Hall_of_Fame_Inductee"
    ]

    private var headCache: [String: (Date, PlayerHeadBundle)] = [:]
    private var infoCache: [String: (Date, PlayerProfileData)] = [:]
    private var seasonStatsCache: [String: (Date, PlayerSeasonStatsBundle)] = [:]
    private var leagueSeasonCache: [String: (Date, [PlayerLeagueSeasons])] = [:]
    private var hotMapCache: [String: (Date, PlayerShootHotMapBundle)] = [:]
    private var allSeasonCache: [String: (Date, PlayerAllSeasonBundle)] = [:]
    private var careerStatsCache: [String: (Date, PlayerCareerStatsBundle)] = [:]
    private var awardCache: [String: (Date, [PlayerAwardItem])] = [:]
    private var gameLogCache: [String: (Date, PlayerGameLogBundle)] = [:]
    private var injuryCache: [String: (Date, [PlayerInjuryItem])] = [:]
    private var memeCache: [String: (Date, [PlayerMemeItem])] = [:]

    // MARK: 头部资料

    func fetchHead(playerId: String, league: String, force: Bool = false) async throws -> PlayerHeadBundle {
        let lg = league.uppercased()
        let key = "\(playerId)|\(lg)"
        if !force, let (at, cached) = headCache[key], Date().timeIntervalSince(at) < Self.cacheTTL {
            return cached
        }
        let json = try await requestJSON("\(Self.baseAPI)/playerPageHeadInfo", query: [
            "playerId": playerId,
            "leagueType": lg
        ])
        guard let res = json["result"] as? [String: Any],
              let pDict = res["player"] as? [String: Any] else {
            throw NSError(domain: "PlayerDetail", code: -1, userInfo: [NSLocalizedDescriptionKey: "未获取到球员资料"])
        }
        let profile = parseProfile(pDict, fallbackPlayerId: playerId)
        let rawTabs = res["pageTab"] as? [[String: Any]] ?? []
        let tabs: [PlayerPageTabMeta] = rawTabs.compactMap { t in
            let link = str(t["pageLink"]).replacingOccurrences(of: "/", with: "")
            let title = str(t["title"])
            guard !link.isEmpty, !title.isEmpty else { return nil }
            let show = (t["show"] as? Bool) ?? true
            return PlayerPageTabMeta(id: link, title: title, show: show)
        }
        let bundle = PlayerHeadBundle(
            player: profile,
            tabs: tabs,
            tagId: optInt64(res["tagId"]) ?? 0,
            tagName: str(res["tagName"]),
            tagThreadCount: optInt(res["tagThreadCount"]) ?? 0
        )
        headCache[key] = (Date(), bundle)
        return bundle
    }

    // MARK: 完整资料（含薪资排名等字段）

    func fetchPlayerInfo(playerId: String, league: String, force: Bool = false) async throws -> PlayerProfileData {
        let lg = league.uppercased()
        let key = "\(playerId)|\(lg)"
        if !force, let (at, cached) = infoCache[key], Date().timeIntervalSince(at) < Self.cacheTTL {
            return cached
        }
        let json = try await requestJSON("\(Self.baseAPI)/playerInfo", query: [
            "playerId": playerId,
            "leagueType": lg
        ])
        guard let res = json["result"] as? [String: Any] else {
            throw NSError(domain: "PlayerDetail", code: -1, userInfo: [NSLocalizedDescriptionKey: "暂无球员详细资料"])
        }
        let profile = parseProfile(res, fallbackPlayerId: playerId)
        infoCache[key] = (Date(), profile)
        return profile
    }

    // MARK: 梗标签

    func fetchMemes(encyclItemId: String, force: Bool = false) async -> [PlayerMemeItem] {
        guard !encyclItemId.isEmpty else { return [] }
        if !force, let (at, cached) = memeCache[encyclItemId], Date().timeIntervalSince(at) < Self.cacheTTL {
            return cached
        }
        guard let json = try? await requestJSON(Self.memeAPI, query: ["itemId": encyclItemId]),
              let outer = json["data"] as? [String: Any],
              let arr = outer["data"] as? [[String: Any]] else {
            return []
        }
        let items: [PlayerMemeItem] = arr.compactMap { m in
            let name = str(m["name"])
            guard !name.isEmpty else { return nil }
            let hotList = m["hotCommentModels"] as? [[String: Any]] ?? []
            let topHot = hotList.first
            let contentType = str(topHot?["contentType"]).uppercased()
            let content = str(topHot?["content"])
            let hotImg = contentType == "IMAGE" ? https(content) : ""
            let hotTxt = contentType == "IMAGE" ? "" : content
            let lightCount = optInt(topHot?["lightCount"]) ?? 0
            return PlayerMemeItem(
                id: str(m["itemId"], fallback: name),
                name: name,
                desc: str(m["desc"]),
                image: https(str(m["image"])),
                hotCommentText: hotTxt,
                hotCommentImage: hotImg,
                lightCount: lightCount
            )
        }
        memeCache[encyclItemId] = (Date(), items)
        return items
    }

    // MARK: 联赛与赛季列表

    func fetchLeagueSeasons(playerId: String, league: String, force: Bool = false) async -> [PlayerLeagueSeasons] {
        let lg = league.uppercased()
        let key = "\(playerId)|\(lg)"
        if !force, let (at, cached) = leagueSeasonCache[key], Date().timeIntervalSince(at) < Self.cacheTTL {
            return cached
        }
        guard let json = try? await requestJSON("\(Self.baseAPI)/player/leagueSeason", query: [
            "playerId": playerId,
            "leagueType": lg
        ]),
              let res = json["result"] as? [String: Any],
              let list = res["leagueSeasonList"] as? [[String: Any]] else {
            return []
        }
        let parsed: [PlayerLeagueSeasons] = list.compactMap { item in
            let leagueName = str(item["league"])
            guard !leagueName.isEmpty else { return nil }
            let seasons = (item["switchSeasonList"] as? [Any] ?? []).map { str($0) }.filter { !$0.isEmpty }
            return PlayerLeagueSeasons(
                league: leagueName,
                currentSeason: str(item["currentSeason"], fallback: seasons.first ?? ""),
                seasons: seasons
            )
        }
        leagueSeasonCache[key] = (Date(), parsed)
        return parsed
    }

    // MARK: Tab 1 · 本赛季数据（基础 + 进阶）

    func fetchSeasonStats(playerId: String, league: String, force: Bool = false) async throws -> PlayerSeasonStatsBundle {
        let lg = league.uppercased()
        let key = "\(playerId)|\(lg)"
        if !force, let (at, cached) = seasonStatsCache[key], Date().timeIntervalSince(at) < Self.cacheTTL {
            return cached
        }
        let json = try await requestJSON("\(Self.baseAPI)/playerSeasonStats", query: [
            "competitionLeagueType": lg,
            "competitionType": lg,
            "playerId": playerId
        ])
        let res = json["result"] as? [String: Any] ?? [:]
        let season = str(res["season"])
        let anchor = str(res["anchorCompetitionStageType"], fallback: "REGULAR")
        let dimMap = res["dataDimensionMap"] as? [String: Any] ?? [:]

        let preferredDimOrder = ["basic", "advanced", "criticalMoment", "hustle"]
        var keys = preferredDimOrder.filter { dimMap[$0] != nil }
        for k in dimMap.keys.sorted() where !keys.contains(k) { keys.append(k) }

        var stageSet = Set<String>()
        var dimensions: [PlayerStatDimension] = []

        for dk in keys {
            guard let dv = dimMap[dk] as? [String: Any] else { continue }
            let cnName = str(dv["cnName"], fallback: dk == "basic" ? "基础数据" : "进阶数据")
            let stageMap = dv["competitionStagePackListMap"] as? [String: Any] ?? [:]
            var parsedStageMetrics: [String: [PlayerStatMetric]] = [:]
            for (sk, rawArr) in stageMap {
                guard let arr = rawArr as? [[String: Any]], !arr.isEmpty else { continue }
                let metrics = parseMetrics(arr, dimension: dk)
                if !metrics.isEmpty {
                    parsedStageMetrics[sk] = metrics
                    stageSet.insert(sk)
                }
            }
            if !parsedStageMetrics.isEmpty {
                dimensions.append(PlayerStatDimension(key: dk, cnName: cnName, stageMetrics: parsedStageMetrics))
            }
        }

        let stageOrder = ["PRESEASON", "REGULAR", "PLAYOFF", "ALLSTAR"]
        var orderedStages = stageOrder.filter { stageSet.contains($0) }
        for s in stageSet.sorted() where !orderedStages.contains(s) { orderedStages.append(s) }

        let resolvedAnchor = orderedStages.contains(anchor) ? anchor : (orderedStages.contains("REGULAR") ? "REGULAR" : (orderedStages.first ?? "REGULAR"))
        let bundle = PlayerSeasonStatsBundle(
            season: season,
            anchorStage: resolvedAnchor,
            dimensions: dimensions,
            availableStages: orderedStages
        )
        seasonStatsCache[key] = (Date(), bundle)
        return bundle
    }

    // MARK: 单项指标联盟排名榜（赛季「联盟第 N >」 & 生涯「历史第 N >」）

    func fetchSingleDimensionRank(league: String, stage: String, rankType: String, isCareerHistory: Bool = false) async throws -> PlayerSingleRankBundle {
        let lg = league.uppercased()
        let path = isCareerHistory ? "singleDimensionPlayerCareerRank" : "playerSingleDimensionSeasonRank"
        let json = try await requestJSON("\(Self.baseAPI)/\(path)", query: [
            "competitionLeagueType": lg,
            "competitionType": lg,
            "competitionStageType": stage,
            "rankType": rankType
        ])
        let res = json["result"] as? [String: Any] ?? [:]
        let container = (res["dataDimension"] as? [String: Any]) ?? res
        let cnName = str(container["chineseName"], fallback: rankType)
        let list = container["rankInfoList"] as? [[String: Any]] ?? []
        let entries: [PlayerSingleRankEntry] = list.enumerated().compactMap { idx, item in
            let pid = str(item["playerId"])
            let pName = str(item["playerName"])
            guard !pName.isEmpty else { return nil }
            let team = str(item["teamShortName"], fallback: str(item["teamName"]))
            let pts = str(item["pts"])
            let reb = str(item["reb"])
            let ast = str(item["ast"])
            let detail = [
                pts.isEmpty ? nil : "\(pts)分",
                reb.isEmpty ? nil : "\(reb)板",
                ast.isEmpty ? nil : "\(ast)助"
            ].compactMap { $0 }.joined(separator: " · ")
            return PlayerSingleRankEntry(
                id: "\(idx)-\(pid.isEmpty ? pName : pid)",
                rank: optInt(item["rank"]) ?? (idx + 1),
                playerId: pid,
                playerName: pName,
                photo: https(str(item["photo"], fallback: str(item["bigPhoto"]))),
                teamName: team,
                value: str(item["value"], fallback: "-"),
                detailLine: detail
            )
        }
        return PlayerSingleRankBundle(chineseName: cnName, entries: entries)
    }

    // MARK: 历年奖项获奖名单（Tab 3 荣誉「历年名单 >」）

    func fetchAwardWinners(awardName: String, league: String) async throws -> PlayerAwardWinnersBundle {
        let lg = league.uppercased()
        let json = try await requestJSON("\(Self.baseAPI)/playerSingleAwardList", query: [
            "awardName": awardName,
            "leagueType": lg,
            "competitionType": lg,
            "competitionLeagueType": lg
        ])
        let res = json["result"] as? [String: Any] ?? [:]
        let desc = str(res["awardDesc"], fallback: awardName)
        let arr = res["playerAwardDetailDTOList"] as? [[String: Any]] ?? []
        let winners: [PlayerAwardWinnerItem] = arr.enumerated().compactMap { idx, item in
            let name = str(item["playerName"])
            guard !name.isEmpty else { return nil }
            let pid = str(item["playerId"])
            return PlayerAwardWinnerItem(
                id: "\(idx)-\(pid)-\(str(item["season"]))-\(str(item["awardDate"]))",
                playerId: pid,
                playerName: name,
                photo: https(str(item["photo"], fallback: str(item["bigPhoto"]))),
                teamName: str(item["teamName"]),
                season: str(item["season"]),
                awardDate: str(item["awardDate"])
            )
        }
        return PlayerAwardWinnersBundle(awardDesc: desc, winners: winners)
    }

    // MARK: 同属性球员（同天生日 / 同国籍 / 同籍贯 / 同校校友）

    func fetchSameAttributePlayers(
        itemTypeCode: String,
        itemStr: String,
        league: String,
        page: Int = 1
    ) async throws -> PlayerSameAttributePage {
        let lg = league.uppercased()
        let json = try await requestJSON("\(Self.baseAPI)/players/sameItem", query: [
            "pageNo": "\(page)",
            "itemTypeCode": itemTypeCode,
            "itemStr": itemStr,
            "leagueType": lg
        ])
        let res = json["result"] as? [String: Any] ?? [:]
        let total = optInt(res["totalRowsCount"]) ?? 0
        let rows = res["pageRows"] as? [[String: Any]] ?? []
        let items: [PlayerSameAttributeEntry] = rows.enumerated().compactMap { idx, row in
            let name = str(row["playerName"])
            guard !name.isEmpty else { return nil }
            let pid = str(row["playerId"])
            let careerStr = formatCareerInfoMap(row["careerInfoMap"] as? [String: Any], preferredLeague: lg)
            let extra = row["extraInfoMap"] as? [String: Any] ?? [:]
            let extraText = extra.compactMap { k, v -> String? in
                let val = str(v)
                guard !val.isEmpty, val != "-" else { return nil }
                if k.contains("CBA") && lg == "NBA" { return nil }
                if k.contains("NBA") && lg == "CBA" { return nil }
                return "\(k) \(val)"
            }.joined(separator: " · ")
            return PlayerSameAttributeEntry(
                id: "\(page)-\(idx)-\(pid.isEmpty ? name : pid)",
                playerId: pid,
                playerName: name,
                photo: https(str(row["photo"], fallback: str(row["bigPhoto"]))),
                careerSummary: careerStr,
                extraLabel: extraText
            )
        }
        return PlayerSameAttributePage(totalCount: total, items: items)
    }

    // MARK: 同届选秀名单

    func fetchDraftClass(year: String, league: String) async throws -> PlayerDraftClassBundle {
        let lg = league.uppercased()
        let json = try await requestJSON("\(Self.baseAPI)/players/draft", query: [
            "draftYear": year,
            "leagueType": lg
        ])
        let res = json["result"] as? [String: Any] ?? [:]
        let map = res["draftMap"] as? [String: Any] ?? [:]
        let sortedRoundKeys = map.keys.sorted { (Int($0) ?? 99) < (Int($1) ?? 99) }
        var rounds: [(round: Int, picks: [PlayerDraftEntry])] = []

        for rk in sortedRoundKeys {
            guard let arr = map[rk] as? [[String: Any]], !arr.isEmpty else { continue }
            let roundNum = Int(rk) ?? 1
            let picks: [PlayerDraftEntry] = arr.enumerated().compactMap { idx, p in
                let name = str(p["playerName"])
                guard !name.isEmpty else { return nil }
                let pid = str(p["playerId"])
                let hRaw = str(p["height"])
                let hText = (hRaw.isEmpty || hRaw == "0") ? "" : (hRaw.contains("cm") ? hRaw : "\(hRaw)cm")
                let careerStr = formatCareerInfoMap(p["careerInfoMap"] as? [String: Any], preferredLeague: lg)
                return PlayerDraftEntry(
                    id: "\(roundNum)-\(idx)-\(pid.isEmpty ? name : pid)",
                    round: optInt(p["round"]) ?? roundNum,
                    pick: optInt(p["rank"]) ?? (idx + 1),
                    playerId: pid,
                    playerName: name,
                    photo: https(str(p["photo"], fallback: str(p["bigPhoto"]))),
                    position: str(p["position"]),
                    heightText: hText,
                    draftTeamName: str(p["draftTeamName"], fallback: str(p["teamName"])),
                    careerSummary: careerStr
                )
            }
            if !picks.isEmpty { rounds.append((roundNum, picks)) }
        }
        return PlayerDraftClassBundle(year: year, rounds: rounds)
    }

    // MARK: 联盟球员薪资排行榜

    func fetchSalaryRank(league: String, page: Int = 1) async throws -> [PlayerSalaryRankEntry] {
        let lg = league.uppercased()
        let json = try await requestJSON("\(Self.baseAPI)/playerSalaryList", query: [
            "leagueType": lg,
            "pageNo": "\(page)"
        ])
        let res = json["result"] as? [String: Any] ?? [:]
        let list = res["rankInfoList"] as? [[String: Any]] ?? []
        return list.enumerated().compactMap { idx, item in
            let name = str(item["playerName"])
            guard !name.isEmpty else { return nil }
            let pid = str(item["playerId"])
            let rawVal = str(item["value"])
            let formatted: String = {
                if let dollars = Double(rawVal), dollars > 0 {
                    if dollars >= 10000 {
                        return String(format: "%.0f万美元", dollars / 10000.0)
                    }
                    return "\(Int(dollars))美元"
                }
                return rawVal.isEmpty ? "-" : rawVal
            }()
            return PlayerSalaryRankEntry(
                id: "\(page)-\(idx)-\(pid.isEmpty ? name : pid)",
                rank: optInt(item["rank"]) ?? ((page - 1) * 50 + idx + 1),
                playerId: pid,
                playerName: name,
                photo: https(str(item["photo"], fallback: str(item["bigPhoto"]))),
                teamName: str(item["teamName"]),
                formattedSalary: formatted
            )
        }
    }

    private func formatCareerInfoMap(_ map: [String: Any]?, preferredLeague: String) -> String {
        guard let map,
              let info = (map[preferredLeague] as? [String: Any])
                ?? (map["NBA"] as? [String: Any])
                ?? (map.values.first as? [String: Any]) else { return "" }
        func fmt(_ key: String, _ unit: String) -> String? {
            let raw = str(info[key])
            guard let v = Double(raw), v > 0 else { return nil }
            return String(format: "%.1f%@", v, unit)
        }
        return [fmt("careerPts", "分"), fmt("careerReb", "板"), fmt("careerAst", "助")]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    // MARK: Tab 2 · 投篮热图（14 区）

    func fetchShootHotMap(
        playerId: String,
        league: String,
        season: String? = nil,
        stage: String? = nil,
        force: Bool = false
    ) async throws -> PlayerShootHotMapBundle {
        let lg = league.uppercased()
        let key = "\(playerId)|\(lg)|\(season ?? "")|\(stage ?? "")"
        if !force, let (at, cached) = hotMapCache[key], Date().timeIntervalSince(at) < Self.cacheTTL {
            return cached
        }
        var q: [String: String] = [
            "playerId": playerId,
            "competitionType": lg,
            "competitionLeagueType": lg
        ]
        if let season, !season.isEmpty { q["season"] = season }
        if let stage, !stage.isEmpty { q["competitionStageType"] = stage }

        let json = try await requestJSON("\(Self.baseAPI)/shootHotMap", query: q)
        let res = json["result"] as? [String: Any] ?? [:]

        let rawAreas = res["shootAreaDTOList"] as? [[String: Any]] ?? []
        let zones: [PlayerHotMapZone] = rawAreas.enumerated().map { idx, a in
            let aid = str(a["areaId"], fallback: "\(idx + 1)")
            let aIdx = (Int(aid) ?? (idx + 1)) - 1
            return PlayerHotMapZone(
                id: aid,
                areaIndex: aIdx,
                fgs: str(a["fgs"], fallback: "0"),
                fgm: str(a["fgm"], fallback: "0"),
                fgp: str(a["fgp"], fallback: "0.0%"),
                level: optInt(a["level"]) ?? 2,
                colorHex: str(a["color"], fallback: "#FFD600")
            )
        }.sorted { $0.areaIndex < $1.areaIndex }

        let curStageObj = res["competitionSeasonStageType"] as? [String: Any]
        let resolvedStage = str(curStageObj?["competitionStageTypeName"], fallback: stage ?? "REGULAR")
        let seasonObj = curStageObj?["competitionSeasonType"] as? [String: Any]
        let resolvedSeason = str(seasonObj?["season"], fallback: season ?? "")

        let stageObjs = res["competitionSeasonStageTypeList"] as? [[String: Any]] ?? []
        var stages = stageObjs.compactMap { str($0["competitionStageTypeName"]).isEmpty ? nil : str($0["competitionStageTypeName"]) }
        if stages.isEmpty && !resolvedStage.isEmpty { stages = [resolvedStage] }

        let bundle = PlayerShootHotMapBundle(
            season: resolvedSeason,
            stage: resolvedStage,
            availableStages: stages,
            lastUpdate: str(res["last_update"]),
            zones: zones
        )
        hotMapCache[key] = (Date(), bundle)
        return bundle
    }

    // MARK: Tab 3 · 历年赛季统计表

    func fetchAllSeasonStats(playerId: String, league: String, force: Bool = false) async throws -> PlayerAllSeasonBundle {
        let lg = league.uppercased()
        let key = "\(playerId)|\(lg)"
        if !force, let (at, cached) = allSeasonCache[key], Date().timeIntervalSince(at) < Self.cacheTTL {
            return cached
        }
        let json = try await requestJSON("\(Self.baseAPI)/playerAllSeasonStats", query: [
            "competitionLeagueType": lg,
            "competitionType": lg,
            "playerId": playerId
        ])
        let res = json["result"] as? [String: Any] ?? [:]
        let stageMap = res["competitionStageMap"] as? [String: Any] ?? [:]
        var stages: [String: [String: PlayerStatsTable]] = [:]

        for (stageKey, rawStage) in stageMap {
            guard let sDict = rawStage as? [String: Any],
                  let cMap = sDict["statsClassifyMap"] as? [String: Any] else { continue }
            var tables: [String: PlayerStatsTable] = [:]
            for (cKey, rawTable) in cMap {
                guard let tDict = rawTable as? [String: Any] else { continue }
                let table = parseStatsTable(tDict)
                if !table.rows.isEmpty { tables[cKey] = table }
            }
            if !tables.isEmpty { stages[stageKey] = tables }
        }

        let preferred = ["REGULAR", "PLAYOFF", "ALLSTAR", "PRESEASON"]
        var ordered = preferred.filter { stages[$0] != nil }
        for k in stages.keys.sorted() where !ordered.contains(k) { ordered.append(k) }

        let bundle = PlayerAllSeasonBundle(stages: stages, orderedStages: ordered)
        allSeasonCache[key] = (Date(), bundle)
        return bundle
    }

    // MARK: Tab 3 · 生涯最高 & 生涯总数

    func fetchCareerStats(playerId: String, league: String, force: Bool = false) async throws -> PlayerCareerStatsBundle {
        let lg = league.uppercased()
        let key = "\(playerId)|\(lg)"
        if !force, let (at, cached) = careerStatsCache[key], Date().timeIntervalSince(at) < Self.cacheTTL {
            return cached
        }
        let json = try await requestJSON("\(Self.baseAPI)/playerCareerStats", query: [
            "competitionLeagueType": lg,
            "competitionType": lg,
            "playerId": playerId
        ])
        let res = json["result"] as? [String: Any] ?? [:]
        let anchor = str(res["anchorCompetitionStageType"], fallback: "REGULAR")
        let dimMap = res["dataDimensionMap"] as? [String: Any] ?? [:]

        let preferred = ["max", "basic"]
        var keys = preferred.filter { dimMap[$0] != nil }
        for k in dimMap.keys.sorted() where !keys.contains(k) { keys.append(k) }

        var stageSet = Set<String>()
        var dimensions: [PlayerStatDimension] = []

        for dk in keys {
            guard let dv = dimMap[dk] as? [String: Any] else { continue }
            let cnName = str(dv["cnName"], fallback: dk == "max" ? "生涯最高" : "生涯总数")
            let stageMap = (dv["competitionStageTypePackListMap"] as? [String: Any])
                ?? (dv["competitionStagePackListMap"] as? [String: Any])
                ?? [:]
            var parsedStageMetrics: [String: [PlayerStatMetric]] = [:]
            for (sk, rawArr) in stageMap {
                guard let arr = rawArr as? [[String: Any]], !arr.isEmpty else { continue }
                let metrics = parseMetrics(arr, dimension: dk)
                if !metrics.isEmpty {
                    parsedStageMetrics[sk] = metrics
                    stageSet.insert(sk)
                }
            }
            if !parsedStageMetrics.isEmpty {
                dimensions.append(PlayerStatDimension(key: dk, cnName: cnName, stageMetrics: parsedStageMetrics))
            }
        }

        let stageOrder = ["REGULAR", "PLAYOFF", "ALLSTAR"]
        var ordered = stageOrder.filter { stageSet.contains($0) }
        for s in stageSet.sorted() where !ordered.contains(s) { ordered.append(s) }
        let resolvedAnchor = ordered.contains(anchor) ? anchor : (ordered.first ?? "REGULAR")

        let bundle = PlayerCareerStatsBundle(anchorStage: resolvedAnchor, dimensions: dimensions, availableStages: ordered)
        careerStatsCache[key] = (Date(), bundle)
        return bundle
    }

    // MARK: Tab 3 · 赛季与荣誉

    func fetchAwards(playerId: String, league: String, force: Bool = false) async -> [PlayerAwardItem] {
        let lg = league.uppercased()
        let key = "\(playerId)|\(lg)"
        if !force, let (at, cached) = awardCache[key], Date().timeIntervalSince(at) < Self.cacheTTL {
            return cached
        }
        guard let json = try? await requestJSON("\(Self.baseAPI)/playerAwardList", query: [
            "playerId": playerId,
            "competitionType": lg,
            "competitionLeagueType": lg
        ]),
              let res = json["result"] as? [String: Any],
              let list = res["awardSummaryList"] as? [[String: Any]] else {
            return []
        }

        let items: [PlayerAwardItem] = list.compactMap { a in
            let desc = str(a["awardDesc"])
            guard !desc.isEmpty else { return nil }
            let details = a["awardDetailList"] as? [[String: Any]] ?? []
            let seasons = details.compactMap { d -> String? in
                let date = str(d["awardDate"])
                let season = str(d["season"])
                let text = date.isEmpty ? season : date
                return text.isEmpty ? nil : text
            }
            return PlayerAwardItem(
                id: str(a["awardName"], fallback: desc),
                awardName: str(a["awardName"]),
                awardDesc: desc,
                awardCount: optInt(a["awardCount"]) ?? seasons.count,
                seasons: seasons
            )
        }.sorted { lhs, rhs in
            let li = Self.awardOrder.firstIndex(of: lhs.awardName) ?? 999
            let ri = Self.awardOrder.firstIndex(of: rhs.awardName) ?? 999
            if li != ri { return li < ri }
            return lhs.awardCount > rhs.awardCount
        }
        awardCache[key] = (Date(), items)
        return items
    }

    // MARK: Tab 4 · 逐场比赛日志

    func fetchGameLog(playerId: String, league: String, season: String? = nil, force: Bool = false) async throws -> PlayerGameLogBundle {
        let lg = league.uppercased()
        let key = "\(playerId)|\(lg)|\(season ?? "")"
        if !force, let (at, cached) = gameLogCache[key], Date().timeIntervalSince(at) < Self.cacheTTL {
            return cached
        }
        var q: [String: String] = [
            "playerId": playerId,
            "competitionType": lg,
            "competitionLeagueType": lg
        ]
        if let season, !season.isEmpty { q["season"] = season }

        let json = try await requestJSON("\(Self.baseAPI)/playerAllMatchStats", query: q)
        let res = json["result"] as? [String: Any] ?? [:]
        let resolvedSeason = str(res["season"], fallback: season ?? "")
        let anchor = str(res["anchorClassify"], fallback: "REGULAR")
        let list = res["statsClassifyList"] as? [[String: Any]] ?? []

        var tables: [String: PlayerStatsTable] = [:]
        var stages: [String] = []
        for item in list {
            let classify = str(item["classify"])
            guard !classify.isEmpty else { continue }
            let table = parseStatsTable(item)
            if !table.rows.isEmpty {
                tables[classify] = table
                if !stages.contains(classify) { stages.append(classify) }
            }
        }
        let resolvedAnchor = stages.contains(anchor) ? anchor : (stages.first ?? "REGULAR")
        let bundle = PlayerGameLogBundle(
            season: resolvedSeason,
            anchorStage: resolvedAnchor,
            orderedStages: stages,
            tablesByStage: tables
        )
        gameLogCache[key] = (Date(), bundle)
        return bundle
    }

    // MARK: Tab 5 · 球员动态资讯（分页）

    func fetchNews(playerId: String, page: Int = 1, lastNewsId: String? = nil) async throws -> PlayerNewsPage {
        var q: [String: String] = [
            "cateGoryCode": "basketball",
            "playerId": playerId,
            "page": "\(page)"
        ]
        if let lastNewsId, !lastNewsId.isEmpty {
            q["newsId"] = lastNewsId
        }
        let json = try await requestJSON("\(Self.baseAPI)/news/v3/playerNewsById", query: q)
        let res = json["result"] as? [String: Any] ?? [:]
        let arr = res["data"] as? [[String: Any]] ?? []
        let items: [PlayerNewsItem] = arr.compactMap { n in
            let tid = str(n["tid"])
            let title = str(n["title"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tid.isEmpty, !title.isEmpty else { return nil }
            let nid = str(n["nid"], fallback: tid)
            return PlayerNewsItem(
                id: "\(nid)-\(tid)",
                nid: nid,
                tid: tid,
                title: title,
                img: https(str(n["img"])),
                replies: optInt(n["replies"]) ?? 0,
                lights: optInt(n["lights"]) ?? 0,
                publishTime: str(n["publishTime"]),
                addTime: optInt64(n["addTime"]) ?? 0
            )
        }
        let nextPage = optInt(res["nextPage"]) ?? (page + 1)
        return PlayerNewsPage(items: items, nextPage: nextPage)
    }

    // MARK: Tab 6 · 伤病记录

    func fetchInjuries(playerId: String, league: String, force: Bool = false) async -> [PlayerInjuryItem] {
        let lg = league.uppercased()
        let key = "\(playerId)|\(lg)"
        if !force, let (at, cached) = injuryCache[key], Date().timeIntervalSince(at) < Self.cacheTTL {
            return cached
        }
        guard let json = try? await requestJSON("\(Self.baseAPI)/playerInjuryList", query: [
            "leagueType": lg,
            "competitionType": lg,
            "playerId": playerId
        ]),
              let res = json["result"] as? [String: Any],
              let list = res["playerInjuryDTOList"] as? [[String: Any]] else {
            return []
        }
        let items: [PlayerInjuryItem] = list.enumerated().compactMap { idx, item in
            let detail = str(item["injuryDetail"], fallback: str(item["detail"], fallback: str(item["reason"])))
            let part = str(item["injuryPart"], fallback: str(item["part"]))
            let date = str(item["injuryDate"], fallback: str(item["date"], fallback: str(item["updateTime"])))
            let status = str(item["injuryStatus"], fallback: str(item["status"], fallback: str(item["statusDesc"])))
            guard !detail.isEmpty || !part.isEmpty || !date.isEmpty else { return nil }
            return PlayerInjuryItem(
                id: "\(idx)-\(date)-\(part)",
                date: date,
                detail: detail,
                status: status,
                part: part
            )
        }
        injuryCache[key] = (Date(), items)
        return items
    }

    // MARK: - 内部解析 & HTTP 工具

    private func requestJSON(_ baseURL: String, query: [String: String]) async throws -> [String: Any] {
        guard var comps = URLComponents(string: baseURL) else {
            throw URLError(.badURL)
        }
        comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = comps.url else { throw URLError(.badURL) }

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue(Self.ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://offline-download.hupu.com/", forHTTPHeaderField: "Referer")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")

        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "PlayerDetail", code: -2, userInfo: [NSLocalizedDescriptionKey: "数据格式异常"])
        }
        return obj
    }

    private func parseProfile(_ d: [String: Any], fallbackPlayerId: String) -> PlayerProfileData {
        let rawTeams = d["teamInfoList"] as? [[String: Any]] ?? []
        let teams: [PlayerTeamHistory] = rawTeams.enumerated().compactMap { idx, t in
            let tid = str(t["teamId"])
            let tName = str(t["teamName"])
            guard !tName.isEmpty else { return nil }
            return PlayerTeamHistory(
                id: "\(idx)-\(tid)-\(tName)",
                teamId: tid,
                leagueType: str(t["leagueType"]),
                teamName: tName,
                teamFullName: str(t["teamFullName"]),
                bbr: str(t["bbr"]),
                dayColor: str(t["dayColor"]),
                nightColor: str(t["nightColor"]),
                logoLink: https(str(t["logoLink"]))
            )
        }

        let primaryTeam = teams.first
        let teamId = str(d["team_id"], fallback: primaryTeam?.teamId ?? "")
        let teamName = str(d["teamName"], fallback: primaryTeam?.teamName ?? "")

        return PlayerProfileData(
            playerId: str(d["playerId"], fallback: fallbackPlayerId),
            name: str(d["name"]),
            alias: str(d["alias"]),
            engName: str(d["eng_name"]),
            photo: https(str(d["photo"])),
            bigPhoto: https(str(d["big_photo"])),
            position: str(d["position"]),
            number: str(d["number"]),
            age: str(d["age"]),
            height: str(d["height"]),
            weight: str(d["weight"]),
            wingspan: str(d["wingspan"]),
            standingReach: str(d["standing_reach"]),
            birthDate: str(d["birth_date"]),
            country: str(d["country"]),
            nativePlace: str(d["nativePlace"]),
            collegeSchool: str(d["college_school"]),
            highSchool: str(d["high_school"]),
            draftYear: str(d["draft_year"]),
            draftRound: optInt(d["draftRound"]),
            draftPick: optInt(d["draftPick"]),
            cbaDraftYear: str(d["cbaDraftYear"]),
            cbaDraftRound: optInt(d["cbaDraftRound"]),
            cbaDraftPick: optInt(d["cbaDraftPick"]),
            nbaFirstYear: str(d["nba_first_year"]),
            cbaFirstYear: str(d["cba_first_year"]),
            salary: optInt64(d["salary"]),
            salaryRank: optInt(d["salaryRank"]),
            wage: str(d["wage"]),
            contractDetails: str(d["contractDetails"]),
            cbaContractDetails: str(d["cbaContractDetails"]),
            bioInfo: str(d["info"]),
            teamId: teamId,
            teamName: teamName,
            teamLogoLink: https(str(d["teamLogoLink"], fallback: primaryTeam?.logoLink ?? "")),
            teamDayColor: str(d["teamDayColor"], fallback: primaryTeam?.dayColor ?? ""),
            teamNightColor: str(d["teamNightColor"], fallback: primaryTeam?.nightColor ?? ""),
            teamInfoList: teams,
            encyclItemId: str(d["encyclItemId"]),
            sameCountryCount: optInt(d["sameCountryCount"]),
            sameNativePlaceCount: optInt(d["sameNativePlaceCount"]),
            sameCollegeCount: optInt(d["sameCollegeCount"])
        )
    }

    private func parseMetrics(_ arr: [[String: Any]], dimension: String) -> [PlayerStatMetric] {
        arr.enumerated().compactMap { idx, item in
            let cn = str(item["cnName"])
            guard !cn.isEmpty else { return nil }
            let metricName = str(item["name"], fallback: "\(idx)")
            let rawQuota = str(item["quota"], fallback: "-")
            let rank = optInt(item["rank"])
            let url = str(item["url"])
            let rankType = extractRankType(from: url) ?? (rank != nil ? "\(dimension).\(metricName)" : nil)
            return PlayerStatMetric(
                id: "\(dimension).\(metricName).\(idx)",
                dimension: dimension,
                name: metricName,
                cnName: cn,
                quota: rawQuota.isEmpty ? "-" : rawQuota,
                rank: (rank ?? 0) > 0 ? rank : nil,
                rankType: rankType
            )
        }
    }

    private func parseStatsTable(_ dict: [String: Any]) -> PlayerStatsTable {
        let headers = (dict["headerStrList"] as? [Any] ?? []).map { str($0) }
        let rawRows = dict["statsRowList"] as? [[String: Any]] ?? []
        let rows: [[String]] = rawRows.compactMap { row in
            guard let quotas = row["quotaList"] as? [Any], !quotas.isEmpty else { return nil }
            return quotas.map { s in
                let v = str(s)
                return v.isEmpty ? "-" : v
            }
        }
        return PlayerStatsTable(headers: headers, rows: rows)
    }

    private func extractRankType(from urlString: String) -> String? {
        guard !urlString.isEmpty,
              let comps = URLComponents(string: urlString),
              let val = comps.queryItems?.first(where: { $0.name == "rankType" })?.value,
              !val.isEmpty else {
            return nil
        }
        return val
    }

    private func str(_ v: Any?, fallback: String = "") -> String {
        if let s = v as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return (t.isEmpty || t == "null" || t == "<null>") ? fallback : t
        }
        if let n = v as? NSNumber {
            // 避免把 Bool 当数字输出
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return fallback }
            return n.stringValue
        }
        return fallback
    }

    private func optInt(_ v: Any?) -> Int? {
        if let n = v as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            return n.intValue
        }
        if let s = v as? String { return Int(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private func optInt64(_ v: Any?) -> Int64? {
        if let n = v as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            return n.int64Value
        }
        if let s = v as? String { return Int64(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private func https(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "" }
        if s.hasPrefix("//") { return "https:" + s }
        if s.hasPrefix("http://") { return "https://" + s.dropFirst(7) }
        return s
    }
}
