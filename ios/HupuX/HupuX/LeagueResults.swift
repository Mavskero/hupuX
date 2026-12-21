import Foundation

/// 只用虎扑同一届、同一赛段的已完赛比分统计。淘汰赛不套用循环赛积分规则。
nonisolated enum LeagueResults {
    struct Side {
        let name: String
        let logo: String
        let score: Int
    }

    struct Game {
        let stage: String
        let year: String
        let a: Side
        let b: Side

        var winner: Side { a.score > b.score ? a : b }
        var loser: Side { a.score > b.score ? b : a }
    }

    static func college(_ games: [Game]) throws -> Standings {
        let finals = games.filter { $0.stage == "CUBAL决赛" }
        guard let final = finals.max(by: { $0.year < $1.year }) else { throw LeagueError.unavailable }
        let bronze = games.first { $0.stage == "CUBAL季军赛" && $0.year == final.year }
        var rows = [StandingRow]()
        for game in [final, bronze].compactMap({ $0 }) {
            for (team, opponent) in [(game.winner, game.loser), (game.loser, game.winner)] {
                rows.append(StandingRow(rank: String(rows.count + 1), name: team.name, logo: team.logo,
                                        values: [game.stage == "CUBAL决赛" ? "决赛" : "季军赛", "\(team.score)–\(opponent.score)"]))
            }
        }
        return Standings(source: "虎扑赛果 · \(final.year)", groups: [
            StandingGroup(title: "全国赛 · 最终排位", columns: ["场次", "比分"], rows: rows)
        ])
    }

    private struct Record {
        let team: Side
        var wins = 0
        var losses = 0
        var margin = 0
        var tiebreak = 0
    }

    static func kpl(_ games: [Game]) throws -> Standings {
        let stage = games.filter { $0.stage == "KPL年度总决赛擂台赛" }
        guard let year = stage.map(\.year).max() else { throw LeagueError.unavailable }
        let current = stage.filter { $0.year == year }
        // 擂台赛 BO5 左列为大师组，右列为精英组。组内 BO1 加赛仅用于同分排序。
        let regular = current.filter { $0.winner.score == 3 }
        let master = Set(regular.map(\.a.name)), elite = Set(regular.map(\.b.name))
        guard !regular.isEmpty, master.isDisjoint(with: elite) else { throw LeagueError.unavailable }
        var records = [String: Record]()
        var pairs = Set<[String]>()
        for game in regular {
            guard pairs.insert([game.a.name, game.b.name]).inserted else { continue }
            let winner = game.winner, loser = game.loser
            records[winner.name, default: Record(team: winner)].wins += 1
            records[loser.name, default: Record(team: loser)].losses += 1
            records[winner.name]?.margin += winner.score - loser.score
            records[loser.name]?.margin -= winner.score - loser.score
        }
        for game in current where game.winner.score == 1 && game.loser.score == 0 {
            records[game.winner.name]?.tiebreak += 1
        }
        func group(_ name: String, members: Set<String>) -> StandingGroup {
            let sorted = members.compactMap { records[$0] }.sorted {
                if $0.wins != $1.wins { return $0.wins > $1.wins }
                if $0.margin != $1.margin { return $0.margin > $1.margin }
                if $0.tiebreak != $1.tiebreak { return $0.tiebreak > $1.tiebreak }
                return $0.team.name < $1.team.name
            }
            var rank = 0
            let rows = sorted.enumerated().map { index, record in
                if index == 0 || record.wins != sorted[index - 1].wins || record.margin != sorted[index - 1].margin
                    || record.tiebreak != sorted[index - 1].tiebreak { rank = index + 1 }
                return StandingRow(rank: String(rank), name: record.team.name, logo: record.team.logo,
                                   values: ["\(record.wins)/\(record.losses)", String(record.margin), String(record.wins)])
            }
            return StandingGroup(title: name, columns: ["胜/负", "净胜局", "积分"], rows: rows)
        }
        return Standings(source: "虎扑赛果统计 · \(year) KPL 年度总决赛擂台赛", groups: [
            group("大师组", members: master), group("精英组", members: elite)
        ])
    }
}
