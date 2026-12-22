import Foundation

/// 沿用现有赛事的 businessId，升级时保留「评分」的分区顺序和显隐设置。
nonisolated enum SportsLeague: String, CaseIterable, Identifiable, Sendable {
    case nba, cba, epl, ucl = "chlg", spain, italy, germany, france, csl
    case worldCup = "worldcup", asiaCup = "asiacup", asianFootball
    case lol, lpl, lck, kog, pubg, val, tennis, wnba, cuba, wcba
    case europa, acl, chinaLeague, netherlands, portugal, saudi, mls
    case cs2, nfl, mlb
    case nbl, nblAustralia, ncaa, fiba, fibaWomen, fibaAsiaQualifying
    case brazil, argentina, leagueTwo, championship, euro

    var id: String { rawValue }
    var businessId: String { rawValue }
    var label: String {
        switch self {
        case .nba: "NBA"
        case .cba: "CBA"
        case .epl: "英超"
        case .ucl: "欧冠"
        case .spain: "西甲"
        case .italy: "意甲"
        case .germany: "德甲"
        case .france: "法甲"
        case .csl: "中超"
        case .worldCup: "世界杯"
        case .asiaCup: "男篮亚洲杯"
        case .asianFootball: "足球亚洲杯"
        case .lol: "英雄联盟"
        case .lpl: "LPL"
        case .lck: "LCK"
        case .kog: "王者荣耀"
        case .pubg: "绝地求生"
        case .val: "无畏契约"
        case .tennis: "网球"
        case .wnba: "WNBA"
        case .cuba: "CUBAL"
        case .wcba: "WCBA"
        case .europa: "欧联"
        case .acl: "亚冠精英"
        case .chinaLeague: "中甲"
        case .netherlands: "荷甲"
        case .portugal: "葡超"
        case .saudi: "沙特联"
        case .mls: "美职联"
        case .cs2: "CS2"
        case .nfl: "NFL"
        case .mlb: "MLB"
        case .nbl: "中国 NBL"
        case .nblAustralia: "澳洲 NBL"
        case .ncaa: "NCAA 男篮"
        case .fiba: "男篮世界杯"
        case .fibaWomen: "女篮世界杯"
        case .fibaAsiaQualifying: "男篮世亚预"
        case .brazil: "巴甲"
        case .argentina: "阿超"
        case .leagueTwo: "中乙"
        case .championship: "英冠"
        case .euro: "欧洲杯"
        }
    }

    var sportCategory: String {
        switch self {
        case .nba, .cba, .wnba, .wcba, .cuba, .asiaCup, .nbl, .nblAustralia, .ncaa,
             .fiba, .fibaWomen, .fibaAsiaQualifying: "篮球"
        case .lol, .lpl, .lck, .kog, .pubg, .val, .cs2: "电竞"
        case .tennis: "网球"
        case .nfl: "橄榄球"
        case .mlb: "棒球"
        default: "足球"
        }
    }

    var tableTitle: String {
        switch self {
        case .nba, .wnba, .cuba, .nfl, .mlb, .ncaa: "战绩榜"
        case .lol, .val: "战力榜"
        case .tennis, .cs2: "世界排名"
        default: "积分榜"
        }
    }

    /// 「数据」里有没有球员单项榜。网球的世界排名本身就是球员榜；其余没有的是还没有公开数据来源。
    var hasPlayerStats: Bool {
        switch self {
        case .nba, .cba, .wnba, .wcba, .ncaa, .nfl, .mlb, .lol, .lpl, .lck, .pubg: true
        default: sportCategory == "足球"
        }
    }

    var usesDailyScoreboard: Bool { self == .mlb || self == .ncaa }
    var usesESPN: Bool { self == .nfl || usesDailyScoreboard }

    // 懂球帝公开联赛页的稳定 ID，赛季和轮次从页面实时读取。
    var dataID: Int? {
        switch self {
        case .epl: 1
        case .spain: 3
        case .italy: 2
        case .germany: 4
        case .france: 10
        case .csl: 231
        case .ucl: 5
        case .worldCup: 9
        case .asianFootball: 28
        case .cba: 235
        case .wnba: 233458
        case .wcba: 233454
        case .asiaCup: 233408
        case .europa: 6
        case .acl: 7
        case .chinaLeague: 24
        case .netherlands: 16
        case .portugal: 17
        case .saudi: 83
        case .mls: 26
        case .nbl: 233463
        case .nblAustralia: 233384
        case .fiba: 210
        case .fibaWomen: 233409
        case .fibaAsiaQualifying: 233370
        case .brazil: 20
        case .argentina: 21
        case .leagueTwo: 25
        case .championship: 12
        case .euro: 46
        default: nil
        }
    }

    static func forZone(_ topic: Int32, name: String) -> SportsLeague? {
        switch topic {
        case 177, 179, 502, 509, 838...841, 843: .nba
        case 173, 480: .cba
        case 175: .asiaCup
        case 178: .ncaa
        case 299: .fibaAsiaQualifying
        case 464: .nbl
        case 176: .cuba
        case 298: .wnba
        case 475: .wcba
        // 184 足球话题区、185 足球场、482 国际足球资讯是综合区，不归到某一个联赛。
        case 187...193, 571, 808, 853, 854: .epl
        case 195...199, 468: .spain
        case 202...206, 852: .italy
        case 207...209: .germany
        case 213, 214: .france
        case 474, 709: .netherlands
        case 710: .portugal
        case 797: .argentina
        case 798: .brazil
        case 809: .mls
        case 810: .saudi
        case 220, 222...225, 228, 232, 233, 235, 692, 783...786, 807, 845...847, 850, 851: .csl
        case 238: .chinaLeague
        case 239: .asianFootball
        case 85: .lol
        case 88: .kog
        case 93: .pubg
        case 803, 869: .val
        case 245: .tennis
        case 242: .nfl
        case 705: .mlb
        case 302: .cs2
        default: allCases.first { name == $0.label || name == $0.label + "专区" }
        }
    }
}
