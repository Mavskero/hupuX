// From ios/: swiftc -parse-as-library HupuX/HupuX/{SportsLeague,LeagueData,LeagueFeeds,LeagueResults}.swift Tests/LeagueDataTests.swift -o /tmp/leagues && /tmp/leagues
import Foundation

@main
struct LeagueDataTests {
    static func main() throws {
        precondition(SportsLeague.forZone(197, name: "巴萨专区") == .spain)
        precondition(SportsLeague.forZone(173, name: "CBA专区") == .cba)
        precondition(SportsLeague.forZone(85, name: "英雄联盟") == .lol)
        precondition(SportsLeague.forZone(1, name: "步行街主干道") == nil)
        precondition(SportsLeague.forZone(184, name: "足球话题区") == nil)
        precondition(SportsLeague.forZone(188, name: "曼联专区") == .epl)
        precondition(SportsLeague.csl.hasPlayerStats && !SportsLeague.kog.hasPlayerStats)
        precondition(SportsLeague.asiaCup.sportCategory == "篮球")
        precondition(SportsLeague.asianFootball.sportCategory == "足球")
        try groups()
        try rounds()
        try collegeBasketball()
        try esports()
        try results()
        try players()
        print("League data tests passed")
    }

    static func state(_ fields: String) -> Data {
        Data("""
        <script>window.__INITIAL_STATE__={"statListStore":{"statInfo":{"id":3,"season":{"title":"26/27"}},\(fields)}};(function(){})()</script>
        """.utf8)
    }

    static func groups() throws {
        let team = """
        {"team_name":"甲队","rank":1,"matches_total":3,"matches_won":2,"matches_draw":1,"matches_lost":0,
         "goals_pro":6,"goals_against":2,"points":4}
        """
        let data = state("""
        "statListFull":[{"template":"team_point_ranking_group","content":{"data":[
          {"name":"A组","data":[\(team)]},{"name":"B组","data":[\(team)]}
        ]}},{"template":"knockout","content":{"data":[\(team)]}}]
        """)
        let table = try LeagueData.standings(data, id: 3)
        precondition(table.groups.map(\.title) == ["A组", "B组"])
        // 积分含处罚，不能根据胜场擅自改为 7 分。
        precondition(table.groups[0].rows[0].values == ["3", "2/1/0", "6/2", "4", "4"])
        do {
            _ = try LeagueData.standings(data, id: 5)
            preconditionFailure("Should not show a different competition")
        } catch LeagueError.invalidResponse {}
        let basketball = state("""
        "statListFull":[{"template":"ranking_template_common","content":{"name":"常规赛","data":[{
          "header":[{"value":"球队"},{"value":"胜/负"},{"value":"积分"}],
          "list":[{"data":[]},{"data":[{"value":1},{"value":"乙队"},{"value":"3/1"},{"value":7}]}]
        }]}}]
        """)
        let group = try LeagueData.standings(basketball, id: 3).groups[0]
        precondition(group.rows.count == 1 && group.columns == ["胜/负","积分"] && group.rows[0].values == ["3/1","7"])
    }

    static func rounds() throws {
        let round = #"{"name":"第1轮","url":"https://sport-data.dongqiudi.com/soccer/biz/data/schedule?round=1"}"#
        let fixture = """
        {"match_id":"88","date_utc":"2026-12-20","time_utc":"18:30:00","team_A_name":"甲队",
        "team_B_short_name":"乙","status":"Fixture","fs_A":0,"fs_B":0,"suretime":1}
        """
        let data = state("""
        "statScheduleLastRound":{"name":"错误轮次","url":"https://example.org/"},
        "statScheduleCurrentRounds":\(round),"statScheduleList":[\(fixture),\(fixture)]
        """)
        let schedule = try LeagueData.initialFixtures(data, id: 3)
        precondition(schedule.rounds.count == 1 && schedule.matches.count == 1)
        let match = schedule.matches[0]
        precondition(match.home == "甲队" && match.away == "乙" && match.homeScore.isEmpty)
        precondition(match.date == ISO8601DateFormatter().date(from: "2026-12-20T18:30:00Z"))
        let played = fixture.replacingOccurrences(of: "Fixture", with: "Played")
        let more = Data("""
        {"content":{"rounds":[\(round)],"matches":[\(played)]}}
        """.utf8)
        let next = try LeagueData.fixtures(more, requested: schedule.current)
        precondition(next.matches[0].homeScore == "0" && next.matches[0].state == "已结束")
    }

    static func collegeBasketball() throws {
        let raw = Data("""
        {"season":{"year":2027},"children":[{"shortName":"A","standings":{"seasonDisplayName":"2026","entries":[
          {"team":{"shortDisplayName":"甲队"},"stats":[
            {"name":"wins","displayValue":"8"},{"name":"losses","displayValue":"5"},
            {"name":"winPercent","displayValue":".615"},{"name":"wins","displayValue":"4"}]},
          {"team":{"shortDisplayName":"乙队"},"stats":[
            {"name":"wins","displayValue":"10"},{"name":"losses","displayValue":"2"},
            {"name":"winPercent","displayValue":".833"}]}
        ]}}]}
        """.utf8)
        let table = try AmericanLeagues.standings(raw, league: .ncaa)
        precondition(table.source.contains("2026"))
        precondition(table.groups[0].rows.map(\.name) == ["乙队", "甲队"])
        precondition(table.groups[0].rows[1].values[0] == "8/5")
        let games = Data("""
        {"eventsDate":{"date":"2026-12-31T16:00Z"},"events":[
          {"id":"1","date":"2026-12-31T19:30Z","status":{"type":{"state":"pre"}},"competitions":[{
            "competitors":[{"homeAway":"away","score":"0","team":{"shortDisplayName":"乙队"}},
                           {"homeAway":"home","score":"0","team":{"shortDisplayName":"甲队"}}]
          }]}
        ]}
        """.utf8)
        let schedule = try AmericanLeagues.schedule(games, league: .ncaa, requested: nil)
        precondition(schedule.rounds.last?.name == "2027-01-01")
        precondition(schedule.matches.first?.home == "甲队" && schedule.matches.first?.homeScore == "")
    }

    static func esports() throws {
        let html = """
        <table><caption>积分榜 · LPL 第三赛段</caption>
        <tr><td>1</td><td><span>ABC</span> 甲队</td><td>6–1</td><td>86%</td><td>12–2</td><td>胜3</td></tr></table>
        """
        let table = try EsportsTables.regional(html, league: .lpl)
        precondition(table.groups[0].rows.first?.name == "ABC")
        do {
            _ = try EsportsTables.regional(html, league: .lck)
            preconditionFailure("Expected no LCK results")
        } catch LeagueError.unavailable {}
    }

    static func players() throws {
        let base = "https://sport-data.dongqiudi.com/soccer/biz/data/"
        let page = Data("""
        <script>window.__INITIAL_STATE__={"statListStore":{"statInfo":{"id":3,"sub_tabs":[
          {"title":"球员榜","url":"\(base)ranking/person?season_id=9"}]}}};(function(){})()</script>
        """.utf8)
        let address = try LeagueData.playerIndex(page, id: 3)
        precondition(address?.query == "season_id=9")
        let index = Data("""
        {"content":{"data":[{"name":"红牌","url":"\(base)person_ranking?type=red_cards"},
          {"name":"射手榜","url":"\(base)person_ranking?type=goals"},
          {"name":"助攻榜","url":"https://example.org/person_ranking"},{"name":"触球","url":"\(base)person_ranking?type=x"}]}}
        """.utf8)
        let names = try LeagueData.playerCategories(index).map(\.name)
        precondition(names == ["射手榜", "红牌"])
        let rows = (1...12).map { #"{"rank":"\#($0)","count":"\#(20 - $0)","person_id":"\#($0)","person_name":"球员\#($0)","team_name":"甲队"}"# }
        let top = try LeagueData.players(Data(#"{"content":{"data":[\#(rows.joined(separator: ","))]}}"#.utf8))
        precondition(top.count == 10 && top[9].playerName == "球员10" && top[0].value == "19")

        let espn = Data("""
        {"leaders":{"categories":[{"name":"avg","leaders":[
          {"value":0.31569,"athlete":{"displayName":"A"},"team":{"shortDisplayName":"X"}},
          {"value":0.31561,"athlete":{"displayName":"B"}},{"value":0.3,"athlete":{"displayName":"C"}}]}]}}
        """.utf8)
        let batting = try AmericanLeagues.leaders(espn, league: .mlb)[0]
        precondition(batting.name == "打击率" && batting.players.map(\.rank) == [1, 1, 3] && batting.players[0].value == "0.316")

        func line(_ n: Int, _ name: String, _ kda: String) -> String {
            "<tr>" + ["\(n)", name, "AB", "中单", "40", "60%", kda, "70%", "9.1", "700", "440", "1.2"].map { "<td>\($0)</td>" }.joined() + "</tr>"
        }
        let lol = try EsportsTables.players("<table><tr><th>KDA</th><th>参团率</th></tr>\(line(1, "甲", "4.10"))\(line(2, "乙", "10.20"))</table>")
        precondition(lol[0].name == "KDA" && lol[0].players.map(\.playerName) == ["乙", "甲"])
    }

    static func results() throws {
        func game(_ stage: String, _ a: String, _ b: String, _ x: Int, _ y: Int) -> LeagueResults.Game {
            .init(stage: stage, year: "2026", a: .init(name: a, logo: "", score: x), b: .init(name: b, logo: "", score: y))
        }
        let stage = "KPL年度总决赛擂台赛"
        let kpl = try LeagueResults.kpl([
            game(stage, "A", "X", 3, 1), game(stage, "B", "Y", 3, 1), game(stage, "B", "Y", 3, 1),
            game(stage, "A", "B", 0, 1), game("KPL年度总决赛淘汰赛", "A", "B", 4, 1)
        ])
        precondition(kpl.groups[0].rows.map(\.name) == ["B", "A"])
        precondition(kpl.groups[0].rows[0].values == ["1/0", "2", "1"])
        let college = try LeagueResults.college([game("CUBAL决赛", "A", "B", 88, 90), game("CUBAL季军赛", "C", "D", 77, 68)])
        precondition(college.groups[0].rows.map(\.name) == ["B", "A", "C", "D"])
    }
}
