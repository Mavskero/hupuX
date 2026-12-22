//
//  HomeChannelService.swift
//  HupuX
//
//  虎扑官方移动端首页频道体系与数据服务：
//  - 对齐虎扑移动 App 官方频道顺序（热榜 / 推荐 / NBA[默认] / 国际足球 / 英雄联盟 / CBA / 中国足球 / 步行街 / ...）；
//  - 各分区推荐流直连官方移动端算法接口：
//    · 推荐：games.mobileapi.hupu.com/1/8.2.10/buffer/hotList（支持自定义专区）
//    · NBA/国际足球/英雄联盟/CBA/中国足球/王者荣耀/无畏契约/绝地求生/数码/游戏等：
//      games.mobileapi.hupu.com/1/8.2.99/basketballapi/news/v2/newsList?tagCode=...&preCount=...
//    · 步行街：m.hupu.com/api/v2/bbs/walkingStreet/threads
//    · 自动过滤小游戏 / 活动推广等非帖子条目（linkType == CUSTOM 或 activity-static 等）
//  - 分区赛程严格按对应联赛隔离（NBA 只展示 NBA，国际足球只展示国际足球，英雄联盟只展示 LOL/LPL/LCK，绝不混放）
//  - 联赛数据榜（m.hupu.com/{nba|cba}/team-rank & player-rank）+ 主队配置
//

import Foundation
import Observation
import Shared

// MARK: - 首页频道定义

nonisolated enum HomeChannel: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case hot       = "hot"
    case recommend = "recommend"
    case nba       = "nba"
    case fifa      = "fifa"
    case lol       = "lol"
    case cba       = "cba"
    case csl       = "csl"
    case gambia    = "gambia"
    case kog       = "kog"
    case val       = "val"
    case pubg      = "pubg"
    case digital   = "digital"
    case games     = "games"
    // 以下为可选扩展频道（可在顶部 ≡ 频道管理中按需开启）
    case epl       = "epl"
    case chlg      = "chlg"
    case ai        = "ai"

    var id: String { rawValue }

    /// 默认首页展示的频道列表及官方顺序（默认落点为 NBA）。
    static let defaultEnabled: [HomeChannel] = [
        .hot, .recommend, .nba, .fifa, .lol,
        .cba, .csl, .gambia, .kog, .val, .pubg, .digital, .games
    ]

    var title: String {
        switch self {
        case .hot:       "热榜"
        case .recommend: "推荐"
        case .nba:       "NBA"
        case .fifa:      "国际足球"
        case .lol:       "英雄联盟"
        case .cba:       "CBA"
        case .csl:       "中国足球"
        case .gambia:    "步行街"
        case .kog:       "王者荣耀"
        case .val:       "无畏契约"
        case .pubg:      "绝地求生"
        case .digital:   "数码"
        case .games:     "游戏"
        case .epl:       "英超"
        case .chlg:      "欧冠"
        case .ai:        "AI工坊"
        }
    }

    var sidebarIcon: String {
        switch self {
        case .hot:       "flame"
        case .recommend: "sparkles"
        case .nba:       "basketball"
        case .fifa:      "soccerball"
        case .lol:       "gamecontroller"
        case .cba:       "figure.basketball"
        case .csl:       "sportscourt"
        case .gambia:    "bubble.left.and.bubble.right"
        case .kog:       "crown"
        case .val:       "scope"
        case .pubg:      "target"
        case .digital:   "desktopcomputer"
        case .games:     "dpad"
        case .epl:       "soccerball.inverse"
        case .chlg:      "star.circle"
        case .ai:        "cpu"
        }
    }

    /// 对应 `basketballapi/news/v2/newsList` 的 tagCode（nil 表示走专用接口）。
    var newsTagCode: String? {
        switch self {
        case .nba:     "nba"
        case .fifa:    "fifa"
        case .lol:     "lol"
        case .cba:     "cba"
        case .csl:     "csl"
        case .kog:     "kog"
        case .val:     "val"
        case .pubg:    "pubg"
        case .digital: "digital"
        case .games:   "games"
        case .epl:     "epl"
        case .chlg:    "chlg"
        case .hot, .recommend, .gambia, .ai: nil
        }
    }

    /// 是否有该频道专属的顶部比分卡片（绝不跨联赛混放）。
    var hasLeagueMatches: Bool {
        switch self {
        case .nba, .fifa, .lol, .cba, .kog, .epl, .chlg, .val: true
        default: false
        }
    }

    /// 对应的主赛程页 MatchTag（点击「查看近期N场热门比赛」或「赛程」时使用）。
    var primaryMatchTag: MatchTag? {
        switch self {
        case .nba:  .nba
        case .cba:  .cba
        case .fifa: .epl
        case .epl:  .epl
        case .chlg: .ucl
        case .lol:  .lol
        case .kog:  .kog
        case .val:  .val
        case .pubg: .pubg
        default:    nil
        }
    }

    var sportsLeague: SportsLeague? {
        if self == .csl { return .csl }
        return primaryMatchTag.flatMap { SportsLeague(rawValue: $0.businessId) }
    }

    /// 不可关闭的核心频道（保证默认 NBA / 推荐 / 热榜始终可用）。
    var isCore: Bool {
        self == .nba || self == .recommend || self == .hot
    }
}

// MARK: - 首页频道顺序与显隐偏好

@MainActor
@Observable
final class HomeChannelPreferences {
    static let shared = HomeChannelPreferences()

    private static let orderKey = "home.channels.order.v1"
    private static let enabledKey = "home.channels.enabled.v1"
    private let defaults = UserDefaults.standard

    private(set) var allOrdered: [HomeChannel]
    private(set) var enabledSet: Set<HomeChannel>

    var visibleChannels: [HomeChannel] {
        let list = allOrdered.filter { enabledSet.contains($0) }
        return list.isEmpty ? HomeChannel.defaultEnabled : list
    }

    var isCustomized: Bool {
        allOrdered != HomeChannel.allCases || enabledSet != Set(HomeChannel.defaultEnabled)
    }

    private init() {
        let savedOrder = (defaults.stringArray(forKey: Self.orderKey) ?? []).compactMap(HomeChannel.init(rawValue:))
        var merged = savedOrder.unique(by: \.self)
        for ch in HomeChannel.allCases where !merged.contains(ch) {
            merged.append(ch)
        }
        self.allOrdered = merged

        if let rawEnabled = defaults.stringArray(forKey: Self.enabledKey) {
            var set = Set(rawEnabled.compactMap(HomeChannel.init(rawValue:)))
            set.insert(.nba)
            self.enabledSet = set
        } else {
            self.enabledSet = Set(HomeChannel.defaultEnabled)
        }
    }

    func isEnabled(_ ch: HomeChannel) -> Bool {
        enabledSet.contains(ch)
    }

    func setEnabled(_ ch: HomeChannel, enabled: Bool) {
        if !enabled && ch.isCore { return }
        if enabled {
            enabledSet.insert(ch)
        } else {
            enabledSet.remove(ch)
        }
        persist()
    }

    func canMoveUp(_ ch: HomeChannel) -> Bool {
        guard let idx = allOrdered.firstIndex(of: ch) else { return false }
        return idx > 0
    }

    func canMoveDown(_ ch: HomeChannel) -> Bool {
        guard let idx = allOrdered.firstIndex(of: ch) else { return false }
        return idx < allOrdered.count - 1
    }

    func moveUp(_ ch: HomeChannel) {
        guard let idx = allOrdered.firstIndex(of: ch), idx > 0 else { return }
        allOrdered.swapAt(idx, idx - 1)
        persist()
    }

    func moveDown(_ ch: HomeChannel) {
        guard let idx = allOrdered.firstIndex(of: ch), idx < allOrdered.count - 1 else { return }
        allOrdered.swapAt(idx, idx + 1)
        persist()
    }

    func resetToDefault() {
        allOrdered = HomeChannel.allCases
        enabledSet = Set(HomeChannel.defaultEnabled)
        defaults.removeObject(forKey: Self.orderKey)
        defaults.removeObject(forKey: Self.enabledKey)
    }

    private func persist() {
        defaults.set(allOrdered.map(\.rawValue), forKey: Self.orderKey)
        defaults.set(Array(enabledSet).map(\.rawValue), forKey: Self.enabledKey)
    }
}

// MARK: - 主队配置（NBA 30 队 / CBA 20 队）

nonisolated struct FavoriteTeamOption: Codable, Hashable, Identifiable, Sendable {
    let topicId: Int32
    let shortName: String
    let zoneName: String
    let logo: String
    let league: String // "nba" | "cba"

    var id: Int32 { topicId }
}

@MainActor
@Observable
final class FavoriteTeamStore {
    static let shared = FavoriteTeamStore()

    private static let nbaKey = "home.favoriteTeam.nba.v1"
    private static let cbaKey = "home.favoriteTeam.cba.v1"
    private let defaults = UserDefaults.standard

    private(set) var nbaTeam: FavoriteTeamOption?
    private(set) var cbaTeam: FavoriteTeamOption?

    static let nbaTeams: [FavoriteTeamOption] = [
        FavoriteTeamOption(topicId: 132, shortName: "独行侠", zoneName: "独行侠专区", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-rh5bjw.png", league: "nba"),
        FavoriteTeamOption(topicId: 127, shortName: "湖人", zoneName: "湖人专区", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-36vphj.png", league: "nba"),
        FavoriteTeamOption(topicId: 124, shortName: "勇士", zoneName: "勇士专区", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-qhnob2.png", league: "nba"),
        FavoriteTeamOption(topicId: 123, shortName: "火箭", zoneName: "火箭专区", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-wvx2mg.png", league: "nba"),
        FavoriteTeamOption(topicId: 126, shortName: "马刺", zoneName: "马刺专区", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-bsdt4r.png", league: "nba"),
        FavoriteTeamOption(topicId: 128, shortName: "凯尔特人", zoneName: "凯尔特人专区", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-4q3fmt.png", league: "nba"),
        FavoriteTeamOption(topicId: 129, shortName: "雷霆", zoneName: "雷霆专区", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-9aj0wz.png", league: "nba"),
        FavoriteTeamOption(topicId: 130, shortName: "快船", zoneName: "快船专区", logo: "https://i5.hoopchina.com.cn/newsPost/26625-g4a22hrc-upload-1782357707353-3.png", league: "nba"),
        FavoriteTeamOption(topicId: 125, shortName: "骑士", zoneName: "骑士专区", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-yr0mtt.png", league: "nba"),
        FavoriteTeamOption(topicId: 148, shortName: "掘金", zoneName: "掘金专区", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-8tzt6m.png", league: "nba"),
        FavoriteTeamOption(topicId: 131, shortName: "森林狼", zoneName: "森林狼专区", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-pypk6l.png", league: "nba"),
        FavoriteTeamOption(topicId: 133, shortName: "尼克斯", zoneName: "尼克斯专区", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-y1aoau.png", league: "nba"),
        FavoriteTeamOption(topicId: 136, shortName: "76人", zoneName: "76人专区", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-6f8jvt.png", league: "nba"),
        FavoriteTeamOption(topicId: 145, shortName: "雄鹿", zoneName: "雄鹿专区", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-weq0ue.png", league: "nba"),
        FavoriteTeamOption(topicId: 140, shortName: "热火", zoneName: "热火专区", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-oupj8l.png", league: "nba"),
        FavoriteTeamOption(topicId: 141, shortName: "太阳", zoneName: "太阳专区", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-5r1tt4.png", league: "nba"),
        FavoriteTeamOption(topicId: 142, shortName: "灰熊", zoneName: "灰熊专区", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-5g9k36.png", league: "nba"),
        FavoriteTeamOption(topicId: 134, shortName: "公牛", zoneName: "公牛专区", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-hxmeyk.png", league: "nba"),
        FavoriteTeamOption(topicId: 135, shortName: "篮网", zoneName: "篮网专区", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-w6ubt6.png", league: "nba"),
        FavoriteTeamOption(topicId: 137, shortName: "爵士", zoneName: "爵士专区", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-desw3x.png", league: "nba"),
        FavoriteTeamOption(topicId: 138, shortName: "步行者", zoneName: "步行者专区", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-d7ymao.png", league: "nba"),
        FavoriteTeamOption(topicId: 139, shortName: "开拓者", zoneName: "开拓者专区", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-5mk6le.png", league: "nba"),
        FavoriteTeamOption(topicId: 143, shortName: "奇才", zoneName: "奇才专区", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-0zfxcr.png", league: "nba"),
        FavoriteTeamOption(topicId: 144, shortName: "鹈鹕", zoneName: "鹈鹕专区", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-3fivkj.png", league: "nba"),
        FavoriteTeamOption(topicId: 146, shortName: "国王", zoneName: "国王专区", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-k4b30j.png", league: "nba"),
        FavoriteTeamOption(topicId: 147, shortName: "猛龙", zoneName: "猛龙专区", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-p2k3am.png", league: "nba"),
        FavoriteTeamOption(topicId: 149, shortName: "老鹰", zoneName: "老鹰专区", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-1roikc.png", league: "nba"),
        FavoriteTeamOption(topicId: 150, shortName: "黄蜂", zoneName: "黄蜂专区", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-xho1p6.png", league: "nba"),
        FavoriteTeamOption(topicId: 151, shortName: "活塞", zoneName: "活塞专区", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-nuv1t7.png", league: "nba"),
        FavoriteTeamOption(topicId: 152, shortName: "魔术", zoneName: "魔术专区", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-v79pkm.png", league: "nba")
    ]

    static let cbaTeams: [FavoriteTeamOption] = [
        FavoriteTeamOption(topicId: 153, shortName: "广东", zoneName: "广东华南虎", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-rq9owt.png", league: "cba"),
        FavoriteTeamOption(topicId: 154, shortName: "辽宁", zoneName: "辽宁飞豹", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-tg7q9d.png", league: "cba"),
        FavoriteTeamOption(topicId: 158, shortName: "北京", zoneName: "北京首钢", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-9g3xon.png", league: "cba"),
        FavoriteTeamOption(topicId: 155, shortName: "新疆", zoneName: "新疆飞虎", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-ivba68.png", league: "cba"),
        FavoriteTeamOption(topicId: 156, shortName: "上海", zoneName: "上海大鲨鱼", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-q77e93.png", league: "cba"),
        FavoriteTeamOption(topicId: 162, shortName: "广厦", zoneName: "浙江雄狮", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-wk3pom.png", league: "cba"),
        FavoriteTeamOption(topicId: 170, shortName: "浙江", zoneName: "浙江金牛", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-qxogcf.png", league: "cba"),
        FavoriteTeamOption(topicId: 157, shortName: "山东", zoneName: "山东麒麟", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-i5t4xu.png", league: "cba"),
        FavoriteTeamOption(topicId: 159, shortName: "北控", zoneName: "北京紫禁勇士", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-qakc6z.png", league: "cba"),
        FavoriteTeamOption(topicId: 161, shortName: "山西", zoneName: "山西猛龙", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-yff164.png", league: "cba"),
        FavoriteTeamOption(topicId: 163, shortName: "深圳", zoneName: "深圳烈豹", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-698rjr.png", league: "cba"),
        FavoriteTeamOption(topicId: 168, shortName: "广州", zoneName: "广州龙狮", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-9shi29.png", league: "cba"),
        FavoriteTeamOption(topicId: 171, shortName: "青岛", zoneName: "青岛雄鹰", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-xaz3ig.png", league: "cba"),
        FavoriteTeamOption(topicId: 169, shortName: "南京", zoneName: "南京大圣", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-55ygqu.png", league: "cba"),
        FavoriteTeamOption(topicId: 166, shortName: "吉林", zoneName: "吉林东北虎", logo: "https://i1.hoopchina.com.cn/marketing-activity/25318-rsgi25.png", league: "cba"),
        FavoriteTeamOption(topicId: 165, shortName: "福建", zoneName: "福建中华鲟", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-2rlhcr.png", league: "cba"),
        FavoriteTeamOption(topicId: 160, shortName: "江苏", zoneName: "江苏龙", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-tzxokd.png", league: "cba"),
        FavoriteTeamOption(topicId: 172, shortName: "天津", zoneName: "天津先行者", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-6e2296.png", league: "cba"),
        FavoriteTeamOption(topicId: 164, shortName: "四川", zoneName: "四川蓝鲸", logo: "https://i3.hoopchina.com.cn/marketing-activity/25318-if4zwq.png", league: "cba"),
        FavoriteTeamOption(topicId: 757, shortName: "宁波", zoneName: "宁波火箭", logo: "https://i5.hoopchina.com.cn/marketing-activity/25318-5kcvon.png", league: "cba")
    ]

    private init() {
        if let id = defaults.object(forKey: Self.nbaKey) as? Int {
            nbaTeam = Self.nbaTeams.first { $0.topicId == Int32(id) }
        }
        if let id = defaults.object(forKey: Self.cbaKey) as? Int {
            cbaTeam = Self.cbaTeams.first { $0.topicId == Int32(id) }
        }
    }

    func team(for league: String) -> FavoriteTeamOption? {
        league == "cba" ? cbaTeam : nbaTeam
    }

    func select(_ option: FavoriteTeamOption) {
        if option.league == "cba" {
            cbaTeam = option
            defaults.set(Int(option.topicId), forKey: Self.cbaKey)
        } else {
            nbaTeam = option
            defaults.set(Int(option.topicId), forKey: Self.nbaKey)
        }
    }

    static func teams(for league: String) -> [FavoriteTeamOption] {
        league == "cba" ? cbaTeams : nbaTeams
    }
}

// MARK: - 首页资讯 / 比赛数据模型

nonisolated struct HomeNewsBadge: Hashable, Sendable {
    let name: String
    let colorHex: String
}

nonisolated struct HomeNewsItem: Identifiable, Hashable, Sendable {
    let nid: String
    let tid: String
    let title: String
    let img: String
    let replies: Int
    let lights: Int
    let isPinned: Bool
    let badges: [HomeNewsBadge]
    let isVideo: Bool
    let publishTime: String
    let addTime: Int64

    var id: String { tid.isEmpty ? nid : tid }
}

nonisolated struct HomeChannelMatchBundle: Sendable {
    let featured: [MatchItem]
    let totalRecentCount: Int
    let scheduleTag: MatchTag?

    static let empty = HomeChannelMatchBundle(featured: [], totalRecentCount: 0, scheduleTag: nil)
}

// MARK: - 虎扑官方移动端首页资讯 & 频道赛程抓取服务

actor HomeFeedService {
    static let shared = HomeFeedService()

    private static let mobileAppUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 kanqiu/8.2.99"
    private static let mobileWebUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    /// 拉取虎扑官方移动端分频道算法推荐流（basketballapi/news/v2/newsList）。
    /// 自动剔除小游戏、H5 活动页等非帖子推广卡片。
    func fetchNewsChannel(
        tagCode: String,
        preCount: Int = 0,
        pageSize: Int = 20
    ) async throws -> (items: [HomeNewsItem], rawCount: Int, hasMore: Bool) {
        let encoded = tagCode.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? tagCode
        guard let url = URL(
            string: "https://games.mobileapi.hupu.com/1/8.2.99/basketballapi/news/v2/newsList?tagCode=\(encoded)&preCount=\(preCount)&pageSize=\(pageSize)"
        ) else {
            return ([], 0, false)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 18
        request.setValue(Self.mobileAppUA, forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        let cookie = await MainActor.run { Deps.shared.cookieStorage.effectiveCookie }
        if !cookie.isEmpty {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let arr = result["data"] as? [[String: Any]] else {
            return ([], 0, false)
        }

        var items: [HomeNewsItem] = []
        var seenTids = Set<String>()
        for obj in arr {
            guard let item = Self.parseNewsItem(obj) else { continue }
            if seenTids.insert(item.tid).inserted {
                items.append(item)
            }
        }
        return (items, arr.count, arr.count >= max(6, pageSize / 2))
    }

    private static func parseNewsItem(_ obj: [String: Any]) -> HomeNewsItem? {
        let linkType = (obj["linkType"] as? String)?.uppercased() ?? ""
        let link = (obj["link"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // 过滤小游戏、互动卡片、活动落地页等非社区帖子内容
        if linkType == "CUSTOM" || linkType == "GAME" || linkType == "AD" { return nil }
        if link.contains("activity-static.hupu.com") || link.contains("minigame") { return nil }

        let rawTid = Self.stringValue(obj["tid"]) ?? Self.extractTid(from: link)
        guard let tid = rawTid, !tid.isEmpty, tid.allSatisfy(\.isNumber) else { return nil }

        guard let title = (obj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else { return nil }

        let nid = Self.stringValue(obj["nid"]) ?? tid
        let img = Self.normalizeURL(obj["img"] as? String ?? "")
        let replies = Self.intValue(obj["replies"]) ?? 0
        let lights = Self.intValue(obj["lights"]) ?? 0
        let rawType = (obj["type"] as? String)?.uppercased() ?? ""
        let isVideo = rawType == "VIDEO" || Self.intValue(obj["img_show_play"]) == 1
        let topFlag = (obj["top"] as? Bool) ?? (Self.stringValue(obj["is_top"]) == "1")
        let publishTime = (obj["publishTime"] as? String) ?? ""
        let addTime = Self.int64Value(obj["addTime"]) ?? 0

        var isPinned = topFlag
        var badges: [HomeNewsBadge] = []
        if let rawBadges = obj["badge"] as? [[String: Any]] {
            for b in rawBadges {
                let name = (b["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if name.isEmpty { continue }
                if name == "置顶" || name == "顶" {
                    isPinned = true
                    continue
                }
                // 过滤广告角标
                if name == "广告" || name == "推广" { return nil }
                let hex = (b["v2DayColor"] as? String) ?? (b["color"] as? String) ?? "2A9DF4"
                badges.append(HomeNewsBadge(name: name, colorHex: hex))
            }
        }

        return HomeNewsItem(
            nid: nid,
            tid: tid,
            title: title,
            img: img,
            replies: replies,
            lights: lights,
            isPinned: isPinned,
            badges: badges,
            isVideo: isVideo,
            publishTime: publishTime,
            addTime: addTime
        )
    }

    /// 步行街官方移动端流（m.hupu.com/api/v2/bbs/walkingStreet/threads）。
    func fetchWalkingStreet(cursor: String?) async throws -> (posts: [Post], nextCursor: String?, hasMore: Bool) {
        var urlStr = "https://m.hupu.com/api/v2/bbs/walkingStreet/threads"
        if let cursor, !cursor.isEmpty {
            let encoded = cursor.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? cursor
            urlStr += "?cursor=\(encoded)"
        }
        guard let url = URL(string: urlStr) else { return ([], nil, false) }
        var request = URLRequest(url: url)
        request.timeoutInterval = 18
        request.setValue(Self.mobileWebUA, forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = root["data"] as? [String: Any],
              let list = d["threadList"] as? [[String: Any]] else {
            return ([], nil, false)
        }

        var posts: [Post] = []
        var seen = Set<String>()
        var lastCursor: String?
        for item in list {
            guard let tid = Self.stringValue(item["tid"]), !tid.isEmpty, seen.insert(tid).inserted else { continue }
            let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !title.isEmpty else { continue }
            var pics: [String] = []
            if let rawPics = item["picList"] as? [[String: Any]] {
                for p in rawPics {
                    let u = Self.normalizeURL((p["url"] as? String) ?? "")
                    if !u.isEmpty { pics.append(u) }
                }
            }
            let replies = Self.intValue(item["replies"]) ?? 0
            let rec = Self.intValue(item["recommendCount"]) ?? 0
            let username = (item["userName"] as? String) ?? ""
            let time = (item["time"] as? String) ?? ""
            let isVideo = (item["videoThread"] as? Bool) ?? false
            let topicId = Int32(Self.intValue(item["topicId"]) ?? 1)
            let label = (item["topicName"] as? String) ?? "步行街"
            posts.append(
                Post(
                    tid: tid,
                    title: title,
                    url: "https://m.hupu.com/bbs/\(tid).html",
                    label: label,
                    lights: Int32(rec),
                    replies: Int32(replies),
                    type: "",
                    images: pics,
                    isNews: false,
                    username: username,
                    recommendNum: Int32(rec),
                    time: time,
                    isVideo: isVideo,
                    isVote: false,
                    hotReplyAuthor: "",
                    hotReplyContent: "",
                    hotReplyLights: 0,
                    videoDuration: "",
                    topicId: topicId,
                    visits: 0
                )
            )
            if let stamp = Self.stringValue(item["lastPostTime"]) ?? Self.stringValue(item["createTime"]) {
                lastCursor = stamp
            }
        }
        let nextPage = (d["nextPage"] as? Bool) ?? false
        let stampCursor = Self.stringValue(d["stamp"]).flatMap { $0 == "0" ? nil : $0 }
        let nextCursor = stampCursor ?? lastCursor ?? (posts.isEmpty ? nil : String(Int(Date().timeIntervalSince1970) - posts.count * 120))
        return (posts, nextCursor, nextPage && !posts.isEmpty)
    }

    // MARK: - 分频道隔离赛程（绝不混放其他赛事）

    func fetchChannelMatches(for channel: HomeChannel, favoriteTeamName: String?) async -> HomeChannelMatchBundle {
        guard channel.hasLeagueMatches else { return .empty }
        switch channel {
        case .nba:
            return await fetchTagBundle(tag: .nba, favoriteTeamName: favoriteTeamName)
        case .cba:
            return await fetchTagBundle(tag: .cba, favoriteTeamName: favoriteTeamName)
        case .epl:
            return await fetchTagBundle(tag: .epl, favoriteTeamName: favoriteTeamName)
        case .chlg:
            return await fetchTagBundle(tag: .ucl, favoriteTeamName: favoriteTeamName)
        case .fifa:
            return await fetchInternationalFootballBundle()
        case .lol:
            return await fetchEsportsBundle(tags: [.lol, .lpl, .lck], primaryTag: .lol)
        case .kog:
            return await fetchEsportsBundle(tags: [.kog], primaryTag: .kog)
        case .val:
            return await fetchEsportsBundle(tags: [.val], primaryTag: .val)
        default:
            return .empty
        }
    }

    private func fetchTagBundle(tag: MatchTag, favoriteTeamName: String?) async -> HomeChannelMatchBundle {
        guard let schedule = try? await Deps.shared.matchScraper.fetchSchedule(tag: tag) else {
            return .empty
        }
        let days = schedule.days
        guard !days.isEmpty else { return .empty }

        let anchorId = schedule.anchorMatchId
        let targetIndex: Int = {
            // 过了 0 点，当天有比赛就显示当天的（虎扑的锚点要到当天第一场开打前后才换过来）。
            if let idx = MatchDayPick.todayIndex(days, where: Self.isValidVersusMatch) {
                return idx
            }
            if !anchorId.isEmpty,
               let idx = days.firstIndex(where: { $0.matches.contains { $0.matchId == anchorId } }) {
                return idx
            }
            if let idx = days.firstIndex(where: { $0.isToday }) {
                return idx
            }
            return days.count - 1
        }()

        let primaryMatches = days[targetIndex].matches.filter(Self.isValidVersusMatch)
        let sorted = Self.sortFeaturedMatches(primaryMatches, anchorId: anchorId, favoriteTeamName: favoriteTeamName)

        // 若当天有效比赛不足 2 场，从相邻一天补齐（仅限同一联赛）
        var pool = sorted
        if pool.count < 2 {
            let neighborIndices = [targetIndex + 1, targetIndex - 1].filter { days.indices.contains($0) }
            var seen = Set(pool.map(\.matchId))
            for nIdx in neighborIndices {
                for m in days[nIdx].matches where Self.isValidVersusMatch(m) && seen.insert(m.matchId).inserted {
                    pool.append(m)
                }
            }
        }

        let featuredCount = min(pool.count, pool.contains(where: \.isLive) ? 3 : 2)
        let featured = Array(pool.prefix(featuredCount))
        let liveBasketball = featured.filter { $0.isLive && $0.isBasketball }
        if !liveBasketball.isEmpty {
            Task { @MainActor in
                for m in liveBasketball {
                    LiveMatchClockStore.shared.ensureClock(
                        matchId: m.matchId,
                        currentStatusDesc: m.statusDesc,
                        isBasketball: true,
                        force: true
                    )
                }
            }
        }
        let totalRecent = max(primaryMatches.count, featured.count)
        return HomeChannelMatchBundle(featured: featured, totalRecentCount: totalRecent, scheduleTag: tag)
    }

    private func fetchInternationalFootballBundle() async -> HomeChannelMatchBundle {
        async let eplSchedule = try? Deps.shared.matchScraper.fetchSchedule(tag: .epl)
        async let uclSchedule = try? Deps.shared.matchScraper.fetchSchedule(tag: .ucl)
        async let soccerPageMatches = fetchMobileSoccerSchedules()

        var pool: [MatchItem] = []
        var seen = Set<String>()

        // 先用 match-api 的英超/欧冠（字段最完整，带 scoreCountText 与评分业务键）
        for sched in [await eplSchedule, await uclSchedule].compactMap({ $0 }) {
            let targetDay = MatchDayPick.todayIndex(sched.days, where: Self.isValidVersusMatch).map { sched.days[$0] } ?? sched.days.first { day in
                !sched.anchorMatchId.isEmpty && day.matches.contains { $0.matchId == sched.anchorMatchId }
            } ?? sched.days.first(where: \.isToday) ?? sched.days.last
            if let targetDay {
                for m in targetDay.matches where Self.isValidVersusMatch(m) && seen.insert(m.matchId).inserted {
                    pool.append(m)
                }
            }
        }

        // 补充 m.hupu.com/soccer 推荐赛程（包含五大联赛当日实时/未开赛热门场次）
        for m in await soccerPageMatches where Self.isValidVersusMatch(m) && seen.insert(m.matchId).inserted {
            pool.append(m)
        }

        let sorted = Self.sortFeaturedMatches(pool, anchorId: "", favoriteTeamName: nil)
        let featured = Array(sorted.prefix(sorted.contains(where: \.isLive) ? 3 : 2))
        return HomeChannelMatchBundle(
            featured: featured,
            totalRecentCount: max(pool.count, featured.count),
            scheduleTag: .epl
        )
    }

    private func fetchEsportsBundle(tags: [MatchTag], primaryTag: MatchTag) async -> HomeChannelMatchBundle {
        var pool: [MatchItem] = []
        var seen = Set<String>()
        var chosenTag = primaryTag

        for tag in tags {
            guard let sched = try? await Deps.shared.matchScraper.fetchSchedule(tag: tag) else { continue }
            // 从最近日期往前找真实两队对阵（排除「讨论室-休赛期」等空队名占位项）
            let anchorIdx = MatchDayPick.todayIndex(sched.days, where: Self.isValidVersusMatch) ?? sched.days.firstIndex { day in
                !sched.anchorMatchId.isEmpty && day.matches.contains { $0.matchId == sched.anchorMatchId }
            } ?? (sched.days.count - 1)

            var foundForTag: [MatchItem] = []
            if sched.days.indices.contains(anchorIdx) {
                foundForTag.append(contentsOf: sched.days[anchorIdx].matches.filter(Self.isValidVersusMatch))
            }
            if foundForTag.isEmpty {
                for day in sched.days.reversed() {
                    let valid = day.matches.filter(Self.isValidVersusMatch)
                    if !valid.isEmpty {
                        foundForTag.append(contentsOf: valid)
                        break
                    }
                }
            }
            if !foundForTag.isEmpty && pool.isEmpty {
                chosenTag = tag
            }
            for m in foundForTag where seen.insert(m.matchId).inserted {
                pool.append(m)
            }
        }

        guard !pool.isEmpty else { return .empty }
        let sorted = Self.sortFeaturedMatches(pool, anchorId: "", favoriteTeamName: nil)
        let featured = Array(sorted.prefix(2))
        return HomeChannelMatchBundle(featured: featured, totalRecentCount: pool.count, scheduleTag: chosenTag)
    }

    private func fetchMobileSoccerSchedules() async -> [MatchItem] {
        guard let url = URL(string: "https://m.hupu.com/soccer") else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 14
        request.setValue(Self.mobileWebUA, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let html = String(data: data, encoding: .utf8),
              let pp = Self.extractNextDataPageProps(html),
              let schedules = pp["schedules"] as? [[String: Any]] else {
            return []
        }

        var result: [MatchItem] = []
        for s in schedules {
            guard let matchId = Self.stringValue(s["currentMatchId"]), !matchId.isEmpty,
                  let home = s["home"] as? [String: Any],
                  let away = s["away"] as? [String: Any] else { continue }
            let homeName = (home["name"] as? String) ?? ""
            let awayName = (away["name"] as? String) ?? ""
            guard !homeName.isEmpty, !awayName.isEmpty else { continue }

            let bigStatus = (s["matchBigStatus"] as? [String: Any])?["txt"] as? String ?? ""
            let statusTxt = (s["status"] as? [String: Any])?["txt"] as? String ?? bigStatus
            let statusCode: String
            if bigStatus.contains("进行") || statusTxt.contains("半场") || statusTxt.contains("中场") {
                statusCode = "INPROGRESS"
            } else if bigStatus.contains("结束") || statusTxt.contains("完场") || statusTxt.contains("结束") {
                statusCode = "COMPLETED"
            } else {
                statusCode = "NOTSTARTED"
            }

            let homeScore = Self.intValue(s["home_score"]) ?? 0
            let awayScore = Self.intValue(s["away_score"]) ?? 0
            let showScore = statusCode != "NOTSTARTED"
            let homeId = Self.stringValue(home["teamId"]) ?? ""
            let awayId = Self.stringValue(away["teamId"]) ?? ""
            let winnerId: String = {
                guard statusCode == "COMPLETED", homeScore != awayScore else { return "" }
                return homeScore > awayScore ? homeId : awayId
            }()
            let beginSec = Self.int64Value(s["begin_time"]) ?? 0
            let title = (s["title"] as? String) ?? "国际足球"

            result.append(
                MatchItem(
                    matchId: matchId,
                    status: statusCode,
                    statusDesc: statusTxt,
                    startTimeMillis: beginSec * 1000,
                    competition: title,
                    sides: [
                        MatchSide(
                            name: homeName,
                            logo: Self.normalizeURL(home["logo"] as? String ?? ""),
                            score: showScore ? "\(homeScore)" : "",
                            seriesScore: "",
                            memberId: homeId
                        ),
                        MatchSide(
                            name: awayName,
                            logo: Self.normalizeURL(away["logo"] as? String ?? ""),
                            score: showScore ? "\(awayScore)" : "",
                            seriesScore: "",
                            memberId: awayId
                        )
                    ],
                    winnerMemberId: winnerId,
                    scoreCountText: "",
                    topScoreName: "",
                    topScoreNum: "",
                    topScoreComment: "",
                    topScoreLogo: "",
                    scoreBizType: "",
                    scoreBizNo: "",
                    businessType: "football",
                    subBusinessType: "football",
                    liveRoomLink: (s["url"] as? String) ?? "",
                    matchDate: ""
                )
            )
        }
        return result
    }

    private static func isValidVersusMatch(_ match: MatchItem) -> Bool {
        guard match.sides.count == 2 else { return false }
        let n0 = match.sides[0].name.trimmingCharacters(in: .whitespacesAndNewlines)
        let n1 = match.sides[1].name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !n0.isEmpty && !n1.isEmpty && n0.lowercased() != "null" && n1.lowercased() != "null"
    }

    private static func sortFeaturedMatches(
        _ matches: [MatchItem],
        anchorId: String,
        favoriteTeamName: String?
    ) -> [MatchItem] {
        let fav = favoriteTeamName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return matches.sorted { a, b in
            func rank(_ m: MatchItem) -> (Int, Int, Int, Int, Int64) {
                let isFav = !fav.isEmpty && m.sides.contains { $0.name.contains(fav) } ? 0 : 1
                let isLive = m.isLive ? 0 : 1
                let isAnchor = (!anchorId.isEmpty && m.matchId == anchorId) ? 0 : 1
                let hasScoreText = m.scoreCountText.isEmpty ? 1 : 0
                return (isFav, isLive, isAnchor, hasScoreText, -m.startTimeMillis)
            }
            return rank(a) < rank(b)
        }
    }

    // MARK: - Helpers

    fileprivate static func extractNextDataPageProps(_ html: String) -> [String: Any]? {
        let marker = #"<script id="__NEXT_DATA__" type="application/json">"#
        guard let start = html.range(of: marker),
              let end = html.range(of: "</script>", range: start.upperBound..<html.endIndex),
              let data = String(html[start.upperBound..<end.lowerBound]).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pp = props["pageProps"] as? [String: Any] else {
            return nil
        }
        return pp
    }

    private static func extractTid(from link: String) -> String? {
        guard let range = link.range(of: #"(?:topic|bbs)/(\d+)"#, options: .regularExpression) else { return nil }
        let matched = link[range]
        return matched.split(separator: "/").last.map(String.init)
    }

    fileprivate static func normalizeURL(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("https://") { return s }
        if s.hasPrefix("http://") { return "https://" + s.dropFirst(7) }
        if s.hasPrefix("//") { return "https:" + s }
        return ""
    }

    fileprivate static func stringValue(_ any: Any?) -> String? {
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return nil
    }

    fileprivate static func intValue(_ any: Any?) -> Int? {
        if let n = any as? NSNumber { return n.intValue }
        if let s = any as? String { return Int(s) }
        return nil
    }

    fileprivate static func int64Value(_ any: Any?) -> Int64? {
        if let n = any as? NSNumber { return n.int64Value }
        if let s = any as? String { return Int64(s) }
        return nil
    }
}

// MARK: - 联赛数据榜（球队战绩排行 + 球员数据榜）

nonisolated struct LeagueStandingTeam: Identifiable, Hashable, Sendable {
    let id: String
    let rank: Int
    let teamId: String
    let teamName: String
    let logo: String
    let won: Int
    let lost: Int
    let winRate: String
    let gb: String
    let streak: String
}

nonisolated struct LeagueStandingGroup: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let teams: [LeagueStandingTeam]
}

nonisolated struct LeaguePlayerLeader: Identifiable, Hashable, Sendable {
    let id: String
    let playerId: String
    let rank: Int
    let playerName: String
    let photo: String
    let teamName: String
    let value: String
    let detailLine: String
}

nonisolated struct LeaguePlayerCategory: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let players: [LeaguePlayerLeader]
    /// 完整榜单接口的查询参数（概览只给前 5 名）。
    var query = ""
}

nonisolated struct LeagueTeamStatLeader: Identifiable, Hashable, Sendable {
    let id: String
    let rank: Int
    let teamId: String
    let teamName: String
    let logo: String
    let value: String
}

nonisolated struct LeagueTeamStatCategory: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let teams: [LeagueTeamStatLeader]
}

nonisolated struct LeagueStatsData: Sendable {
    let league: String
    let standings: [LeagueStandingGroup]
    let teamStatCategories: [LeagueTeamStatCategory]
    let playerCategories: [LeaguePlayerCategory]
}

actor LeagueStatsService {
    static let shared = LeagueStatsService()

    private static let mobileWebUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    private var cache: [String: (Date, LeagueStatsData)] = [:]
    private var topCache: [String: (Date, [LeaguePlayerLeader])] = [:]

    /// 某个球员单项的前 10 名（虎扑「查看全部」用的接口，字段和概览一样）。
    func topPlayers(_ category: LeaguePlayerCategory, forceRefresh: Bool = false) async throws -> [LeaguePlayerLeader] {
        guard !category.query.isEmpty else { return Array(category.players.prefix(10)) }
        if !forceRefresh, let (at, cached) = topCache[category.query], Date().timeIntervalSince(at) < 300 {
            return cached
        }
        let json = try await fetchHTML("https://games.mobileapi.hupu.com/1/8.2.10/basketballapi/playerSingleDimensionSeasonRank?" + category.query)
        guard let root = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let list = result["rankInfoList"] as? [[String: Any]], !list.isEmpty else {
            throw URLError(.cannotParseResponse)
        }
        let players = Array(Self.players(list, category: category.name).prefix(10))
        topCache[category.query] = (Date(), players)
        return players
    }

    private static func players(_ list: [[String: Any]], category: String) -> [LeaguePlayerLeader] {
        list.enumerated().compactMap { idx, p in
            let pName = (p["playerName"] as? String) ?? ""
            guard !pName.isEmpty else { return nil }
            let detail = [("pts", "分"), ("reb", "板"), ("ast", "助")].compactMap { key, unit in
                HomeFeedService.stringValue(p[key]).map { $0 + unit }
            }.joined(separator: " · ")
            return LeaguePlayerLeader(
                id: "\(category)-\(pName)-\(idx)",
                playerId: HomeFeedService.stringValue(p["playerId"]) ?? "",
                rank: HomeFeedService.intValue(p["rank"]) ?? (idx + 1),
                playerName: pName,
                photo: HomeFeedService.normalizeURL(p["photo"] as? String ?? ""),
                teamName: (p["teamShortName"] as? String) ?? (p["teamName"] as? String) ?? "",
                value: HomeFeedService.stringValue(p["value"]) ?? "-",
                detailLine: detail
            )
        }
    }

    func fetch(league: String, forceRefresh: Bool = false) async throws -> LeagueStatsData {
        let key = league.lowercased()
        if !forceRefresh, let (at, cached) = cache[key], Date().timeIntervalSince(at) < 300 {
            return cached
        }
        async let teamRankHTML = fetchHTML("https://m.hupu.com/\(key)/team-rank")
        async let playerRankHTML = fetchHTML("https://m.hupu.com/\(key)/player-rank")

        let (tHTML, pHTML) = await (try? teamRankHTML, try? playerRankHTML)
        var standings: [LeagueStandingGroup] = []
        var teamStats: [LeagueTeamStatCategory] = []

        if let tHTML, let pp = HomeFeedService.extractNextDataPageProps(tHTML) {
            if let sArr = pp["standingDatas"] as? [[String: Any]] {
                for g in sArr {
                    let gName = (g["name"] as? String) ?? (g["title"] as? String) ?? "战绩排行"
                    guard let rows = g["data"] as? [[String: Any]], !rows.isEmpty else { continue }
                    let teams: [LeagueStandingTeam] = rows.enumerated().compactMap { idx, r in
                        let name = (r["teamShortName"] as? String) ?? (r["teamName"] as? String) ?? ""
                        guard !name.isEmpty else { return nil }
                        let teamId = HomeFeedService.stringValue(r["teamId"]) ?? "\(idx)"
                        return LeagueStandingTeam(
                            id: "\(gName)-\(teamId)-\(idx)",
                            rank: HomeFeedService.intValue(r["rank"]) ?? (idx + 1),
                            teamId: teamId,
                            teamName: name,
                            logo: HomeFeedService.normalizeURL(r["logoLink"] as? String ?? ""),
                            won: HomeFeedService.intValue(r["won"]) ?? 0,
                            lost: HomeFeedService.intValue(r["lost"]) ?? 0,
                            winRate: (r["winRate"] as? String) ?? "-",
                            gb: (r["gb"] as? String) ?? "-",
                            streak: (r["strkDesc"] as? String) ?? ""
                        )
                    }
                    if !teams.isEmpty {
                        standings.append(LeagueStandingGroup(id: gName, name: gName, teams: teams))
                    }
                }
            }
            if let dArr = pp["datas"] as? [[String: Any]] {
                for cat in dArr.prefix(10) {
                    let name = (cat["name"] as? String) ?? ""
                    guard !name.isEmpty, let rows = cat["data"] as? [[String: Any]], !rows.isEmpty else { continue }
                    let items: [LeagueTeamStatLeader] = rows.enumerated().compactMap { idx, r in
                        let tName = (r["teamShortName"] as? String) ?? (r["teamName"] as? String) ?? ""
                        guard !tName.isEmpty else { return nil }
                        let teamId = HomeFeedService.stringValue(r["teamId"]) ?? "\(idx)"
                        let val = HomeFeedService.stringValue(r["quota"]) ?? HomeFeedService.stringValue(r["value"]) ?? "-"
                        return LeagueTeamStatLeader(
                            id: "\(name)-\(teamId)-\(idx)",
                            rank: HomeFeedService.intValue(r["rank"]) ?? (idx + 1),
                            teamId: teamId,
                            teamName: tName,
                            logo: HomeFeedService.normalizeURL(r["logoLink"] as? String ?? r["logo"] as? String ?? ""),
                            value: val
                        )
                    }
                    if !items.isEmpty {
                        teamStats.append(LeagueTeamStatCategory(id: name, name: name, teams: items))
                    }
                }
            }
        }

        var playerCategories: [LeaguePlayerCategory] = []
        if let pHTML, let pp = HomeFeedService.extractNextDataPageProps(pHTML),
           let dArr = pp["datas"] as? [[String: Any]] {
            for cat in dArr.prefix(12) {
                let name = (cat["chineseName"] as? String) ?? (cat["engName"] as? String) ?? ""
                guard !name.isEmpty, let list = cat["rankInfoList"] as? [[String: Any]], !list.isEmpty else { continue }
                let players = Array(Self.players(list, category: name).prefix(10))
                let query = (cat["allUrl"] as? String)?.components(separatedBy: "playerRank?").dropFirst().first ?? ""
                if !players.isEmpty {
                    playerCategories.append(LeaguePlayerCategory(id: name, name: name, players: players, query: query))
                }
            }
        }

        let result = LeagueStatsData(
            league: key,
            standings: standings,
            teamStatCategories: teamStats,
            playerCategories: playerCategories
        )
        cache[key] = (Date(), result)
        return result
    }

    private func fetchHTML(_ urlString: String) async throws -> String {
        guard let url = URL(string: urlString) else { return "" }
        var req = URLRequest(url: url)
        req.timeoutInterval = 18
        req.setValue(Self.mobileWebUA, forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        let (data, _) = try await URLSession.shared.data(for: req)
        return String(data: data, encoding: .utf8) ?? ""
    }
}


/// 赛程里「今天」那一天：按本机日期（`MatchDay.date` 是 yyyy-MM-dd）找，找不到再看虎扑标的「今天」。
enum MatchDayPick {
    static func todayString(_ now: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 今天且有符合条件的比赛时返回它的下标。
    static func todayIndex(_ days: [MatchDay], where valid: (MatchItem) -> Bool = { _ in true }) -> Int? {
        let today = todayString()
        let idx = days.firstIndex(where: { $0.date == today }) ?? days.firstIndex(where: \.isToday)
        guard let idx, days[idx].matches.contains(where: valid) else { return nil }
        return idx
    }
}

// MARK: - 直播中比赛实时节次与剩余时间补全

/// 虎扑的赛程列表接口对进行中的篮球比赛只返回笼统的「进行中」，
/// 本服务按需轻量请求 `basketballapi/matchInfo`（以及必要时 `teamMatchScoreTrendStats`）
/// 补全精准的「第几节 剩几分几秒」（如「第四节 剩7:41」或「中场休息」），供首页比分区、赛程页、球队专区共用。
@MainActor
@Observable
final class LiveMatchClockStore {
    static let shared = LiveMatchClockStore()

    private nonisolated static let baseAPI = "https://games.mobileapi.hupu.com/1/8.2.10/basketballapi"
    private nonisolated static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15"
    private static let ttl: TimeInterval = 15

    var clocks: [String: String] = [:]
    private var fetchedAt: [String: Date] = [:]
    private var inFlight: Set<String> = []

    func displayText(for matchId: String, fallback: String) -> String {
        if let live = clocks[matchId], !live.isEmpty {
            return live
        }
        let trimmed = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return "进行中"
    }

    func ensureClock(matchId: String, currentStatusDesc: String, isBasketball: Bool, force: Bool = false) {
        guard isBasketball, !matchId.isEmpty else { return }
        if !force && Self.hasSpecificClock(currentStatusDesc) { return }
        if !force, let at = fetchedAt[matchId], Date().timeIntervalSince(at) < Self.ttl { return }
        guard inFlight.insert(matchId).inserted else { return }

        Task {
            defer { self.inFlight.remove(matchId) }
            if let text = await Self.fetchLiveClock(matchId: matchId) {
                self.clocks[matchId] = text
                self.fetchedAt[matchId] = Date()
            } else {
                self.fetchedAt[matchId] = Date()
            }
        }
    }

    nonisolated static func hasSpecificClock(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return false }
        return s.contains(":") || s.contains("剩") || s.contains("半场") || s.contains("中场") || s.contains("节间")
    }

    private nonisolated static func fetchLiveClock(matchId: String) async -> String? {
        guard let info = await fetchJSON("\(baseAPI)/matchInfo?matchId=\(matchId)") else { return nil }
        guard let res = info["result"] as? [String: Any] else { return nil }

        let status = (res["matchStatus"] as? String) ?? ""
        if status == "COMPLETED" || status == "END" {
            return "已结束"
        }

        let frontDesc = ((res["frontEndMatchStatus"] as? [String: Any])?["desc"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cnDesc = (res["matchStatusChinese"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if hasSpecificClock(frontDesc) { return frontDesc }
        if hasSpecificClock(cnDesc) { return cnDesc }

        // 兜底从比分走势接口读取最新一节与剩余秒数
        let currentQuarter: Int = {
            if let n = res["currentQuarter"] as? NSNumber { return n.intValue }
            if let s = res["currentQuarter"] as? String { return Int(s) ?? 0 }
            return 0
        }()

        if let trend = await fetchJSON("\(baseAPI)/teamMatchScoreTrendStats?matchId=\(matchId)"),
           let tRes = trend["result"] as? [String: Any] {
            let intervals = ((tRes["x"] as? [String: Any])?["intervals"] as? [[String: Any]]) ?? []
            let events = (tRes["pointsEventList"] as? [[String: Any]]) ?? []
            if let lastEv = events.last,
               let evTime = (lastEv["time"] as? NSNumber)?.intValue {
                let evQuarter = (lastEv["quarter"] as? String) ?? ""
                let matchedInterval = intervals.first(where: { iv in
                    guard let st = (iv["start"] as? NSNumber)?.intValue,
                          let ed = (iv["end"] as? NSNumber)?.intValue else { return false }
                    return evTime >= st && evTime <= ed
                }) ?? intervals.first(where: { ($0["quarter"] as? String) == evQuarter })

                if let iv = matchedInterval, let endSec = (iv["end"] as? NSNumber)?.intValue {
                    let qLabel = evQuarter.isEmpty ? ((iv["quarter"] as? String) ?? "") : evQuarter
                    // 若 currentQuarter 已经进入下一节（尚未产生新得分事件），展示新节次开始
                    if currentQuarter > 0, let qIdx = parseQuarterIndex(qLabel), currentQuarter > qIdx {
                        return quarterLabel(currentQuarter)
                    }
                    let remain = max(0, endSec - evTime)
                    let m = remain / 60
                    let s = remain % 60
                    if !qLabel.isEmpty {
                        return String(format: "%@ 剩%d:%02d", qLabel, m, s)
                    }
                }
            }
        }

        if !frontDesc.isEmpty && frontDesc != "进行中" { return frontDesc }
        if !cnDesc.isEmpty && cnDesc != "进行中" { return cnDesc }
        if currentQuarter > 0 { return quarterLabel(currentQuarter) }
        return nil
    }

    private nonisolated static func quarterLabel(_ q: Int) -> String {
        switch q {
        case 1...4: return "第\(q)节"
        default:    return "加时\(q - 4)"
        }
    }

    private nonisolated static func parseQuarterIndex(_ label: String) -> Int? {
        if label.contains("1") || label.contains("一") { return 1 }
        if label.contains("2") || label.contains("二") { return 2 }
        if label.contains("3") || label.contains("三") { return 3 }
        if label.contains("4") || label.contains("四") { return 4 }
        return nil
    }

    private nonisolated static func fetchJSON(_ urlString: String) async -> [String: Any]? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://m.hupu.com/", forHTTPHeaderField: "Referer")
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
