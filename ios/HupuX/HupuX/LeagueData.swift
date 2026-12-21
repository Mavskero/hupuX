import Foundation

nonisolated struct StandingRow: Sendable {
    let rank: String
    let name: String
    var logo = ""
    let values: [String]
    var teamID: String?
}

nonisolated struct StandingGroup: Sendable {
    let title: String
    let columns: [String]
    let rows: [StandingRow]
}

nonisolated struct Standings: Sendable {
    let source: String
    let groups: [StandingGroup]
}

nonisolated struct LeagueRound: Sendable, Hashable {
    let name: String
    let url: URL
}

nonisolated struct LeagueFixture: Identifiable, Sendable {
    let id: String
    let date: Date
    let timeKnown: Bool
    let state: String
    let home: String
    let away: String
    let homeLogo: String
    let awayLogo: String
    let homeScore: String
    let awayScore: String
}

nonisolated struct LeagueFixtures: Sendable {
    let current: LeagueRound
    let rounds: [LeagueRound]
    let matches: [LeagueFixture]
}

nonisolated enum LeagueError: LocalizedError {
    case unavailable
    case invalidResponse
    var errorDescription: String? {
        self == .unavailable ? "此赛事暂未公布数据" : "赛事数据加载失败，请稍后重试"
    }
}

private typealias Fields = [String: Any]
private nonisolated extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String {
        if let number = self[key] as? NSNumber { return number.stringValue }
        return (self[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func object(_ key: String) -> Fields { self[key] as? Fields ?? [:] }
    func objects(_ key: String) -> [Fields] { self[key] as? [Fields] ?? [] }
}

/// 公开数据页包含当季分区、赛制和相邻轮次。不将外部比赛编号传给虎扑的详情和评分接口。
nonisolated enum LeagueData {
    private static func store(_ data: Data, id: Int) throws -> Fields {
        let html = String(decoding: data, as: UTF8.self)
        guard let start = html.range(of: "window.__INITIAL_STATE__=")?.upperBound,
              let end = html[start...].range(of: "</script>")?.lowerBound else { throw LeagueError.invalidResponse }
        // 部分页面会在 JSON 赋值后追加清理当前 script 节点的函数。
        let jsonEnd = html[start..<end].range(of: ";(function")?.lowerBound ?? end
        let raw = html[start..<jsonEnd].trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.init(charactersIn: ";")))
        guard let root = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? Fields,
              let store = root["statListStore"] as? Fields,
              store.object("statInfo").string("id") == String(id) else { throw LeagueError.invalidResponse }
        return store
    }

    static func standings(_ data: Data, id: Int) throws -> Standings {
        let store = try store(data, id: id)
        let season = store.object("statInfo").object("season").string("title")
        var groups: [StandingGroup] = []
        let stages = store.objects("statListFull")
        let multiStage = stages.filter { ["team_point_ranking_regular", "team_point_ranking_group", "ranking_template_common"].contains($0.string("template")) }.count > 1
        for stage in stages {
            let content = stage.object("content")
            func title(_ label: String) -> String {
                let name = content.string("name")
                if label.isEmpty { return name }
                return multiStage && !name.isEmpty ? name + " · " + label : label
            }
            let items = content.objects("data")
            switch stage.string("template") {
            case "team_point_ranking_regular":
                groups.append(football(content.string("name"), teams: items))
            case "team_point_ranking_group":
                groups += items.map { football(title($0.string("name")), teams: $0.objects("data")) }
            case "ranking_template_common":
                for group in items {
                    let labels = group.objects("header").dropFirst().map { $0.string("value") }
                    let rows: [StandingRow] = group.objects("list").compactMap {
                        let cells = $0.objects("data")
                        guard cells.count == labels.count + 2, !labels.isEmpty,
                              !cells[1].string("value").isEmpty else { return nil }
                        return StandingRow(rank: cells[0].string("value"), name: cells[1].string("value"),
                                           logo: cells[1].string("logo"), values: cells.dropFirst(2).map { $0.string("value") })
                    }
                    let name = group.string("title")
                    groups.append(StandingGroup(title: title(name), columns: labels, rows: rows))
                }
            default: break // 淘汰赛对阵不计入联赛和小组积分
            }
        }
        groups.removeAll { $0.rows.isEmpty }
        guard !groups.isEmpty else { throw LeagueError.unavailable }
        return Standings(source: ["懂球帝", season].filter { !$0.isEmpty }.joined(separator: " · "), groups: groups)
    }

    private static func football(_ name: String, teams: [Fields]) -> StandingGroup {
        let rows: [StandingRow] = teams.compactMap { row in
            guard !row.string("team_name").isEmpty, !row.string("rank").isEmpty else { return nil }
            let results = ["matches_won", "matches_draw", "matches_lost"].map(row.string).joined(separator: "/")
            let scored = row.string("goals_pro"), conceded = row.string("goals_against")
            let difference = Int(scored).flatMap { a in Int(conceded).map { String(a - $0) } } ?? "–"
            // 使用实际公布的积分，保留罚分等赛会调整。
            return StandingRow(rank: row.string("rank"), name: row.string("team_name"), logo: row.string("team_logo"),
                               values: [row.string("matches_total"), results, "\(scored)/\(conceded)", difference, row.string("points")])
        }
        return StandingGroup(title: name, columns: ["赛", "胜/平/负", "进/失", "净胜", "积分"], rows: rows)
    }

    private static func round(_ item: Fields) -> LeagueRound? {
        guard let url = URL(string: item.string("url")), url.scheme == "https",
              url.host == "sport-data.dongqiudi.com", url.path == "/soccer/biz/data/schedule",
              url.user == nil, url.port == nil, !item.string("name").isEmpty else { return nil }
        return LeagueRound(name: item.string("name"), url: url)
    }

    static func initialFixtures(_ data: Data, id: Int) throws -> LeagueFixtures {
        let state = try store(data, id: id)
        let adjacent = ["statScheduleLastRound", "statScheduleCurrentRounds", "statScheduleNextRound"]
        guard let current = round(state.object("statScheduleCurrentRounds")) else { throw LeagueError.unavailable }
        return LeagueFixtures(current: current, rounds: adjacent.compactMap { round(state.object($0)) },
                              matches: matches(state.objects("statScheduleList")))
    }

    static func fixtures(_ data: Data, requested: LeagueRound) throws -> LeagueFixtures {
        guard let root = try JSONSerialization.jsonObject(with: data) as? Fields else { throw LeagueError.invalidResponse }
        let content = root.object("content")
        let rounds = content.objects("rounds").compactMap(round)
        guard let current = rounds.first(where: { $0.url == requested.url }) ?? rounds.first(where: { $0.name == requested.name })
        else { throw LeagueError.invalidResponse }
        return LeagueFixtures(current: current, rounds: rounds, matches: matches(content.objects("matches")))
    }

    private static func matches(_ items: [Fields]) -> [LeagueFixture] {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = TimeZone(secondsFromGMT: 0)
        clock.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var seen = Set<String>()
        return items.compactMap { row -> LeagueFixture? in
            let id = row.string("match_id")
            guard let date = clock.date(from: row.string("date_utc") + " " + row.string("time_utc")),
                  !id.isEmpty, id != "0", seen.insert(id).inserted else { return nil }
            let state: String
            switch row.string("status").lowercased() {
            case "played", "finished", "afterpenalties", "afterextratime": state = "已结束"
            case "playing", "live", "halftime", "inplay": state = "进行中"
            case "postponed", "suspended": state = "延期"
            case "cancelled", "canceled": state = "取消"
            case "fixture", "scheduled": state = "未开始"
            default: state = "待定"
            }
            func team(_ side: String) -> String {
                let shortName = row.string("team_\(side)_short_name")
                return shortName.isEmpty ? row.string("team_\(side)_name") : shortName
            }
            let score = state == "已结束" || state == "进行中"
            return LeagueFixture(id: id, date: date, timeKnown: row.string("suretime") != "0" && state != "待定", state: state,
                                 home: team("A"), away: team("B"), homeLogo: row.string("team_A_logo"),
                                 awayLogo: row.string("team_B_logo"), homeScore: score ? row.string("fs_A") : "",
                                 awayScore: score ? row.string("fs_B") : "")
        }.sorted { $0.date < $1.date }
    }

    static func tennis(_ data: Data, tour: String) throws -> StandingGroup {
        guard let root = try JSONSerialization.jsonObject(with: data) as? Fields,
              let result = root.objects("rankings").first(where: { $0.string("name") == tour }) else { throw LeagueError.invalidResponse }
        let rows: [StandingRow] = result.objects("ranks").compactMap {
            let name = $0.object("athlete").string("displayName")
            guard !name.isEmpty else { return nil }
            return StandingRow(rank: $0.string("current"), name: name, values: [$0.string("previous"), $0.string("points")])
        }
        guard !rows.isEmpty else { throw LeagueError.unavailable }
        return StandingGroup(title: "\(tour) 单打 · \(result.string("update").prefix(10))", columns: ["上期", "积分"], rows: rows)
    }
}

/// NFL 按赛季周次切换，MLB 和 NCAA 按赛事当地日历切换。开赛时间转换为设备本地时间。
nonisolated enum AmericanLeagues {
    static func path(_ league: SportsLeague) -> String {
        switch league {
        case .nfl: "football/nfl"
        case .ncaa: "basketball/mens-college-basketball"
        default: "baseball/mlb"
        }
    }

    static func scoreboard(_ league: SportsLeague) -> String {
        let base = "https://site.api.espn.com/apis/site/v2/sports/\(path(league))/scoreboard"
        return league == .ncaa ? base + "?groups=50&limit=220" : base
    }

    static func standings(_ data: Data, league: SportsLeague) throws -> Standings {
        guard let root = try JSONSerialization.jsonObject(with: data) as? Fields else { throw LeagueError.invalidResponse }
        let names = ["American Football Conference": "美联 AFC", "National Football Conference": "国联 NFC",
                     "American League": "美联 AL", "National League": "国联 NL"]
        let groups = root.objects("children").compactMap { group -> StandingGroup? in
            var teams: [(String, String, [String: String])] = []
            for entry in group.object("standings").objects("entries") {
                let team = entry.object("team")
                var stats = [String: String]()
                // NCAA 在总战绩后还会用同名字段返回主客场等分项。
                for cell in entry.objects("stats") where stats[cell.string("name")] == nil {
                    stats[cell.string("name")] = cell.string("displayValue")
                }
                guard !team.string("shortDisplayName").isEmpty, stats["wins"] != nil else { continue }
                teams.append((team.string("shortDisplayName"), team.objects("logos").first?.string("href") ?? "", stats))
            }
            guard !teams.isEmpty else { return nil }
            teams.sort { (Double($0.2["winPercent"] ?? "") ?? 0) > (Double($1.2["winPercent"] ?? "") ?? 0) }
            let rows = teams.enumerated().map { index, entry in
                let (name, logo, stats) = entry
                let keys = league == .nfl ? ["wins", "losses", "ties"] : ["wins", "losses"]
                let record = keys.map { stats[$0] ?? "–" }.joined(separator: "/")
                return StandingRow(rank: String(index + 1), name: name, logo: logo,
                                   values: [record, stats["pointDifferential"] ?? "–", stats["winPercent"] ?? "–"])
            }
            let title = league == .ncaa ? group.string("shortName") : group.string("name")
            return StandingGroup(title: names[title] ?? title,
                                 columns: [league == .nfl ? "胜/负/平" : "胜/负", "净胜", "胜率"], rows: rows)
        }
        guard !groups.isEmpty else { throw LeagueError.unavailable }
        let season = root.objects("children").first?.object("standings").string("seasonDisplayName") ?? ""
        return Standings(source: "ESPN · \(season) 常规赛 · 按胜率", groups: groups)
    }

    static func gameDay(_ date: Date, league: SportsLeague) -> LeagueRound {
        let day = MatchDateFormat.day.string(from: date)
        let query = league == .ncaa ? "&dates=" : "?dates="
        return LeagueRound(name: day, url: URL(string: scoreboard(league) + query + day.replacingOccurrences(of: "-", with: ""))!)
    }

    static func schedule(_ data: Data, league: SportsLeague, requested: LeagueRound?) throws -> LeagueFixtures {
        guard let root = try JSONSerialization.jsonObject(with: data) as? Fields, root["events"] is [Fields] else {
            throw LeagueError.invalidResponse
        }
        let info = root.objects("leagues").first ?? [:]
        var rounds = [LeagueRound]()
        var current = requested
        if league == .nfl {
            let season = root.object("season")
            let year = Int(season.string("year")) ?? Int(info.object("season").string("year"))
            guard let year else { throw LeagueError.invalidResponse }
            for stage in info.objects("calendar") {
                guard let type = Int(stage.string("value")), (1...3).contains(type) else { continue }
                let label = ["", "季前赛", "常规赛", "季后赛"][type]
                for item in stage.objects("entries") {
                    guard let week = Int(item.string("value")) else { continue }
                    let url = URL(string: scoreboard(league) + "?dates=\(year)&seasontype=\(type)&week=\(week)")!
                    let round = LeagueRound(name: "\(label) 第\(week)周", url: url)
                    rounds.append(round)
                    if requested == nil, type == Int(season.string("type")), week == Int(root.object("week").string("number")) {
                        current = round
                    }
                }
            }
        } else {
            let day = requested?.name ?? String(root.object(league == .ncaa ? "eventsDate" : "day").string("date").prefix(10))
            guard let date = MatchDateFormat.day.date(from: day) else { throw LeagueError.invalidResponse }
            current = gameDay(date, league: league)
            rounds = (-1...1).compactMap { offset in
                Calendar.current.date(byAdding: .day, value: offset, to: date).map { gameDay($0, league: league) }
            }
        }
        guard let current, rounds.contains(current) else { throw LeagueError.unavailable }
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyy-MM-dd'T'HH:mmX"
        let matches = root.objects("events").compactMap { event -> LeagueFixture? in
            let sides = event.objects("competitions").first?.objects("competitors") ?? []
            guard let date = clock.date(from: event.string("date")), !event.string("id").isEmpty,
                  let home = sides.first(where: { $0.string("homeAway") == "home" }),
                  let away = sides.first(where: { $0.string("homeAway") == "away" }) else { return nil }
            let status = event.object("status").object("type")
            let state: String
            switch status.string("name") {
            case "STATUS_POSTPONED", "STATUS_DELAYED": state = "延期"
            case "STATUS_CANCELED": state = "取消"
            default: state = ["pre": "未开始", "post": "已结束", "in": "进行中"][status.string("state")] ?? "待定"
            }
            let hasScore = state == "已结束" || state == "进行中"
            return LeagueFixture(id: event.string("id"), date: date, timeKnown: status.string("shortDetail") != "TBD",
                                 state: state, home: home.object("team").string("shortDisplayName"),
                                 away: away.object("team").string("shortDisplayName"),
                                 homeLogo: home.object("team").string("logo"), awayLogo: away.object("team").string("logo"),
                                 homeScore: hasScore ? home.string("score") : "", awayScore: hasScore ? away.string("score") : "")
        }.sorted { $0.date < $1.date }
        return LeagueFixtures(current: current, rounds: rounds, matches: matches)
    }
}

nonisolated enum MatchDateFormat {
    static let day: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format
    }()
}
