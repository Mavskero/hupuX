import Foundation

/// 榜单和按轮次查询的赛程只读取公开页面，不发送虎扑登录信息。
actor LeagueFeeds {
    static let shared = LeagueFeeds()
    private let session: URLSession
    private var tables: [SportsLeague: (Date, Standings)] = [:]
    private var playerTables: [SportsLeague: (Date, [LeaguePlayerCategory])] = [:]
    private var rankings: [String: (Date, [LeaguePlayerLeader])] = [:]

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 14
        config.timeoutIntervalForResource = 24
        session = URLSession(configuration: config)
    }

    private func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              !data.isEmpty else { throw LeagueError.invalidResponse }
        try Task.checkCancellation()
        return data
    }

    private func html(_ address: String) async throws -> String {
        guard let url = URL(string: address) else { throw LeagueError.invalidResponse }
        return String(decoding: try await get(url), as: UTF8.self)
    }

    func schedule(league: SportsLeague, round: LeagueRound? = nil) async throws -> LeagueFixtures {
        if league.usesESPN {
            let url = round?.url ?? URL(string: AmericanLeagues.scoreboard(league))!
            return try AmericanLeagues.schedule(await get(url), league: league, requested: round)
        }
        guard let id = league.dataID else { throw LeagueError.unavailable }
        if let round {
            return try LeagueData.fixtures(await get(round.url), requested: round)
        }
        let url = URL(string: "https://m.dongqiudi.com/stat/\(id)/rankingSchedule")!
        let first = try LeagueData.initialFixtures(await get(url), id: id)
        // 页面先给出当前轮和前后两轮。该轮的公开赛程还包含完整的可选轮次。
        do {
            return try LeagueData.fixtures(await get(first.current.url), requested: first.current)
        } catch {
            try Task.checkCancellation()
            return first
        }
    }

    func standings(for league: SportsLeague, refresh: Bool) async throws -> Standings {
        if !refresh, let (time, table) = tables[league], Date().timeIntervalSince(time) < 180 { return table }
        let result: Standings
        if let id = league.dataID {
            let url = URL(string: "https://m.dongqiudi.com/stat/\(id)/rankingTeam")!
            result = try LeagueData.standings(await get(url), id: id)
        } else {
            switch league {
            case .nfl, .mlb, .ncaa:
                let url = URL(string: "https://site.api.espn.com/apis/v2/sports/\(AmericanLeagues.path(league))/standings")!
                result = try AmericanLeagues.standings(await get(url), league: league)
            case .cs2:
                result = try await counterStrike()
            case .lpl, .lck:
                result = try EsportsTables.regional(await html("https://leggends.lol/zh/competitions/\(league.id)/"), league: league)
            case .lol, .val:
                let domain = league == .lol ? "lolesports.com" : "valorantesports.com"
                result = try EsportsTables.power(await html("https://\(domain)/en-US/gpr"))
            case .pubg:
                let root = "https://cn.pubgesports.com/esports"
                let page = try await html(root)
                guard let tournament = EsportsTables.tournament(page) else { throw LeagueError.unavailable }
                let stats = try await html("\(root)/tournament/\(tournament)/stats?scope=finals")
                result = try EsportsTables.battleRoyale(stats, tournament: tournament)
            case .tennis:
                async let atp = tour("ATP")
                async let wta = tour("WTA")
                let groups = await [atp, wta].compactMap { $0 }
                guard !groups.isEmpty else { throw LeagueError.unavailable }
                result = Standings(source: "ESPN", groups: groups)
            default: throw LeagueError.unavailable
            }
        }
        try Task.checkCancellation()
        tables[league] = (.now, result)
        return result
    }

    /// 球员单项目录。懂球帝的名次要按单项再取（见 `ranking`），其余来源一次给全。
    func players(for league: SportsLeague, refresh: Bool) async throws -> [LeaguePlayerCategory] {
        if !refresh, let (time, saved) = playerTables[league], Date().timeIntervalSince(time) < 180 { return saved }
        let result: [LeaguePlayerCategory]
        if let id = league.dataID {
            let page = try await get(URL(string: "https://m.dongqiudi.com/stat/\(id)/rankingTeam")!)
            guard let index = try LeagueData.playerIndex(page, id: id) else { throw LeagueError.unavailable }
            result = try LeagueData.playerCategories(await get(index))
        } else {
            switch league {
            case .nfl, .mlb, .ncaa:
                let url = URL(string: "https://site.api.espn.com/apis/site/v3/sports/\(AmericanLeagues.path(league))/leaders")!
                result = try AmericanLeagues.leaders(await get(url), league: league)
            case .lol, .lpl, .lck:
                let query = league == .lol ? "" : "?c=" + league.id
                result = try EsportsTables.players(await html("https://leggends.lol/zh/stats/players/" + query))
            case .pubg:
                let root = "https://cn.pubgesports.com/esports"
                guard let tournament = EsportsTables.tournament(try await html(root)) else { throw LeagueError.unavailable }
                result = try EsportsTables.battleRoyalePlayers(await html("\(root)/tournament/\(tournament)/stats?scope=finals"))
            default: throw LeagueError.unavailable
            }
        }
        try Task.checkCancellation()
        playerTables[league] = (.now, result)
        return result
    }

    func ranking(_ address: String, refresh: Bool) async throws -> [LeaguePlayerLeader] {
        if !refresh, let (time, saved) = rankings[address], Date().timeIntervalSince(time) < 180 { return saved }
        guard let url = URL(string: address) else { throw LeagueError.invalidResponse }
        let result = try LeagueData.players(await get(url))
        rankings[address] = (.now, result)
        return result
    }

    private func counterStrike() async throws -> Standings {
        let repo = "ValveSoftware/counter-strike_regional_standings"
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        for y in [year, year - 1] {
            let directory = URL(string: "https://api.github.com/repos/\(repo)/contents/live/\(y)")!
            guard let index = try? await get(directory),
                  let files = try JSONSerialization.jsonObject(with: index) as? [[String: Any]],
                  let name = files.compactMap({ $0["name"] as? String }).filter({
                      $0.range(of: #"^standings_global_\d{4}_\d{2}_\d{2}\.md$"#, options: .regularExpression) != nil
                  }).max() else { try Task.checkCancellation(); continue }
            let markdown = try await html("https://raw.githubusercontent.com/\(repo)/main/live/\(y)/\(name)")
            let rows = markdown.split(separator: "\n").compactMap { line -> StandingRow? in
                let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                guard cells.count >= 3, Int(cells[0]) != nil, Int(cells[1]) != nil else { return nil }
                return StandingRow(rank: cells[0], name: cells[2], values: [cells[1]])
            }
            guard !rows.isEmpty else { throw LeagueError.unavailable }
            let date = name.dropFirst("standings_global_".count).dropLast(3).replacingOccurrences(of: "_", with: "-")
            return Standings(source: "Valve · \(date)", groups: [
                StandingGroup(title: "全球排名 VRS", columns: ["积分"], rows: rows)
            ])
        }
        throw LeagueError.unavailable
    }

    private func tour(_ name: String) async -> StandingGroup? {
        let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/tennis/\(name.lowercased())/rankings")!
        return try? LeagueData.tennis(await get(url), tour: name)
    }
}

nonisolated enum EsportsTables {
    private static func captures(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    private static func plain(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func tables(_ html: String) -> [String] {
        captures(#"<table\b[^>]*>(.*?)</table>"#, in: html)
    }

    private static func rows(_ table: String) -> [[String]] {
        captures(#"<tr\b[^>]*>(.*?)</tr>"#, in: table).map {
            captures(#"<td\b[^>]*>(.*?)</td>"#, in: $0)
        }
    }

    static func regional(_ html: String, league: SportsLeague) throws -> Standings {
        var groups: [StandingGroup] = []
        for table in tables(html) {
            guard let caption = captures(#"<caption\b[^>]*>(.*?)</caption>"#, in: table).first.map(plain),
                  caption.contains("积分榜"), caption.contains(league.label) else { continue }
            let teams = rows(table).compactMap { cells -> StandingRow? in
                guard cells.count == 6, Int(plain(cells[0])) != nil, plain(cells[3]).contains("%"),
                      let name = plain(cells[1]).split(separator: " ").first else { return nil }
                return StandingRow(rank: plain(cells[0]), name: String(name), values: cells.dropFirst(2).map(plain))
            }
            if !teams.isEmpty {
                groups.append(StandingGroup(title: caption.replacingOccurrences(of: "积分榜 · ", with: ""),
                                            columns: ["大场", "胜率", "小局", "近况"], rows: teams))
            }
        }
        guard !groups.isEmpty else { throw LeagueError.unavailable }
        return Standings(source: "LEGGENDS", groups: groups)
    }

    private static func leaderboard(_ name: String, _ rows: [(name: String, team: String, detail: String, text: String)]) -> LeaguePlayerCategory? {
        func number(_ text: String) -> Double { Double(text.filter { $0.isNumber || $0 == "." }) ?? 0 }
        let top = rows.enumerated().sorted {
            let a = number($0.element.text), b = number($1.element.text)
            return a == b ? $0.offset < $1.offset : a > b
        }.prefix(10).map(\.element)
        guard !top.isEmpty else { return nil }
        return LeaguePlayerCategory(id: name, name: name, players: top.enumerated().map { index, row in
            LeaguePlayerLeader(id: "\(index)-" + row.name, rank: top.firstIndex { $0.text == row.text }! + 1,
                               playerName: row.name, teamName: row.team, value: row.text, detailLine: row.detail)
        })
    }

    /// 选手数据表：第 5 列起依次是局数、胜率、KDA、参团率、分均补刀、伤害、经济、视野。
    static func players(_ html: String) throws -> [LeaguePlayerCategory] {
        guard let table = tables(html).first(where: { $0.contains("KDA") && $0.contains("参团率") }) else { throw LeagueError.unavailable }
        let players = rows(table).map { $0.map(plain) }.filter { $0.count == 12 && Int($0[0]) != nil }
        let result = [("KDA", 6), ("分均伤害", 9), ("参团率", 7), ("分均补刀", 8), ("分均经济", 10), ("分均视野", 11), ("胜率", 5)].compactMap { name, column in
            leaderboard(name, players.map { ($0[1], $0[2], "\($0[3]) · \($0[4]) 局", $0[column]) })
        }
        guard !result.isEmpty else { throw LeagueError.unavailable }
        return result
    }

    static func battleRoyalePlayers(_ html: String) throws -> [LeaguePlayerCategory] {
        guard let table = tables(html).first(where: { $0.contains("选手") && $0.contains("伤害") }) else { throw LeagueError.unavailable }
        let players = rows(table).map { $0.map(plain) }.filter { $0.count == 6 && Int($0[2]) != nil }
        let result = [("淘汰", 3), ("伤害", 4), ("助攻", 5)].compactMap { name, column in
            leaderboard(name, players.map { ($0[0], $0[1], "\($0[2]) 局", $0[column]) })
        }
        guard !result.isEmpty else { throw LeagueError.unavailable }
        return result
    }

    static func power(_ html: String) throws -> Standings {
        guard let table = tables(html).first(where: { $0.contains("Power Score") }) else { throw LeagueError.unavailable }
        let teams = rows(table).compactMap { cells -> StandingRow? in
            guard cells.count >= 4, let rank = plain(cells[0]).split(separator: " ").first, Int(rank) != nil else { return nil }
            let names = captures(#"<p\b[^>]*>(.*?)</p>"#, in: cells[1]).map(plain)
            guard names.count >= 3, !names[1].isEmpty else { return nil }
            let points = plain(cells[2]).replacingOccurrences(of: " pts", with: "")
            let record = plain(cells[3]).prefix(while: { $0 != "(" }).replacingOccurrences(of: " ", with: "")
            return StandingRow(rank: String(rank), name: names[1], values: [names.last ?? "", record, points])
        }
        guard !teams.isEmpty else { throw LeagueError.unavailable }
        return Standings(source: "Riot Games", groups: [
            StandingGroup(title: "全球战力排名 · GPR", columns: ["赛区", "胜负", "战力分"], rows: teams)
        ])
    }

    static func tournament(_ html: String) -> String? {
        captures(#"href="/esports/tournament/([a-z0-9-]+)""#, in: html).first
    }

    static func battleRoyale(_ html: String, tournament: String) throws -> Standings {
        guard let table = tables(html).first(where: { $0.contains("排名分") && $0.contains("总分") }) else { throw LeagueError.unavailable }
        let teams = rows(table).compactMap { cells -> StandingRow? in
            guard cells.count == 5, Int(plain(cells[0])) != nil else { return nil }
            return StandingRow(rank: plain(cells[0]), name: plain(cells[1]), values: cells.dropFirst(2).map(plain))
        }
        guard !teams.isEmpty else { throw LeagueError.unavailable }
        let title = tournament.uppercased().replacingOccurrences(of: "-", with: " ")
        return Standings(source: "PUBG 赛事中心", groups: [
            StandingGroup(title: "\(title) 总决赛", columns: ["淘汰", "排名分", "总分"], rows: teams)
        ])
    }
}
